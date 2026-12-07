/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "episodethumbnails.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QProcess>
#include <QStandardPaths>
#include <QUrl>
#include <QtEndian>

using namespace Qt::StringLiterals;

namespace
{
// what the file manager asks its thumbnailer for ("large" thumbnails)
constexpr int THUMBNAIL_SIZE = 256;
constexpr int THUMBNAILER_TIMEOUT_MS = 45000;

// The shared freedesktop thumbnail cache of the user. The app's own XDG_CACHE_HOME is
// redirected by Flatpak, so this is always the one in the home folder. Read-only.
QString sharedThumbnailsDir()
{
    return QDir::homePath() + u"/.cache/thumbnails/large"_s;
}

// Value of a tEXt chunk of a PNG file. The thumbnail cache stores the modification time
// of the original file that way. (QImageReader::text() can't be used, it splits keys at ':'.)
QByteArray pngText(const QString &fileName, const QByteArray &keyword)
{
    QFile file(fileName);
    if (!file.open(QIODevice::ReadOnly) || file.read(8) != QByteArray::fromHex("89504e470d0a1a0a")) {
        return {};
    }
    while (true) {
        const auto header = file.read(8);
        if (header.size() != 8) {
            return {};
        }
        const quint32 length = qFromBigEndian<quint32>(header.constData());
        const auto type = header.mid(4);
        if (type == "IDAT" || type == "IEND" || length > 1024 * 1024) {
            // text chunks of thumbnails come before the image data
            return {};
        }
        if (type == "tEXt") {
            const auto data = file.read(length);
            const auto separator = data.indexOf('\0');
            if (separator > 0 && data.left(separator) == keyword) {
                return data.mid(separator + 1);
            }
            file.skip(4);
        } else {
            file.skip(length + 4);
        }
    }
}

// the app's own cache folder
QString ownThumbnailsDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/thegallery/episode-thumbnails"_s;
}
}

EpisodeThumbnails::EpisodeThumbnails(QObject *parent)
    : QObject{parent}
    , m_generation{std::make_shared<std::atomic<int>>(0)}
{
    // two at a time: quick, without hammering the drive
    m_pool.setMaxThreadCount(2);
}

EpisodeThumbnails::~EpisodeThumbnails()
{
    m_generation->fetch_add(1);
    m_pool.clear();
    m_pool.waitForDone();
}

QByteArray EpisodeThumbnails::fileUri(const QString &path)
{
    // same as g_filename_to_uri(): everything is percent-encoded except these
    static const QByteArray allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~!$&'()*+,;=:@/";
    QByteArray uri = "file://";
    const auto bytes = path.toUtf8();
    for (const char c : bytes) {
        if (allowed.contains(c)) {
            uri.append(c);
        } else {
            uri.append('%');
            uri.append(QByteArray::number(static_cast<uchar>(c), 16).rightJustified(2, '0').toUpper());
        }
    }
    return uri;
}

QString EpisodeThumbnails::request(const QString &path)
{
    const auto known = m_known.constFind(path);
    if (known != m_known.constEnd()) {
        return known.value();
    }
    if (m_pending.contains(path)) {
        return {};
    }
    m_pending.insert(path);

    QPointer self(this);
    const auto generation = m_generation;
    const int requestedIn = generation->load();
    m_pool.start([self, path, generation, requestedIn]() {
        const bool cancelled = generation->load() != requestedIn;
        const auto url = cancelled ? QString{} : lookupOrGenerate(path);
        QMetaObject::invokeMethod(qApp, [self, path, url, cancelled]() {
            if (!self) {
                return;
            }
            self->m_pending.remove(path);
            if (cancelled) {
                return;
            }
            self->m_known.insert(path, url);
            Q_EMIT self->ready(path, url);
        });
    });
    return {};
}

void EpisodeThumbnails::cancelPending()
{
    m_generation->fetch_add(1);
}

QString EpisodeThumbnails::lookupOrGenerate(const QString &path)
{
    const QFileInfo video(path);
    if (!video.isFile()) {
        return {};
    }
    const qint64 videoMTime = video.lastModified().toSecsSinceEpoch();
    const auto name = QString::fromLatin1(QCryptographicHash::hash(fileUri(path), QCryptographicHash::Md5).toHex()) + u".png"_s;

    // 1. the thumbnail the file manager already made, valid if it was made for this version of the file
    const auto shared = sharedThumbnailsDir() + u'/' + name;
    if (QFileInfo::exists(shared)) {
        bool ok = false;
        const qint64 thumbMTime = pngText(shared, "Thumb::MTime").toLongLong(&ok);
        if (ok && thumbMTime == videoMTime) {
            return QUrl::fromLocalFile(shared).toString();
        }
    }

    // 2. one this app made earlier
    const auto own = ownThumbnailsDir() + u'/' + name;
    const QFileInfo ownInfo(own);
    if (ownInfo.exists() && ownInfo.size() > 0 && ownInfo.lastModified().toSecsSinceEpoch() >= videoMTime) {
        return QUrl::fromLocalFile(own).toString();
    }

    // 3. make it the way the file manager does, into the app's own cache folder
    if (!QDir().mkpath(ownThumbnailsDir())) {
        return {};
    }
    const auto temporary = own + u".part.png"_s;
    QProcess thumbnailer;
    thumbnailer.setProgram(u"ffmpegthumbnailer"_s);
    thumbnailer.setArguments({u"-i"_s, path, u"-o"_s, temporary, u"-s"_s, QString::number(THUMBNAIL_SIZE), u"-f"_s});
    thumbnailer.setStandardOutputFile(QProcess::nullDevice());
    thumbnailer.setStandardErrorFile(QProcess::nullDevice());
    thumbnailer.start();
    if (!thumbnailer.waitForFinished(THUMBNAILER_TIMEOUT_MS)) {
        thumbnailer.kill();
        thumbnailer.waitForFinished(2000);
    }
    const bool made = thumbnailer.exitStatus() == QProcess::NormalExit && thumbnailer.exitCode() == 0 && QFileInfo(temporary).size() > 0;
    if (!made) {
        QFile::remove(temporary);
        return {};
    }
    QFile::remove(own);
    if (!QFile::rename(temporary, own)) {
        QFile::remove(temporary);
        return {};
    }
    return QUrl::fromLocalFile(own).toString();
}

#include "moc_episodethumbnails.cpp"
