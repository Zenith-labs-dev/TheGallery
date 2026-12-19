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
#include <QHash>
#include <QPointer>
#include <QProcess>
#include <QStandardPaths>
#include <QImage>
#include <QRect>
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

// A frame says nothing when it landed on a fade or a flash: nearly all black, white or one
// flat colour, perhaps with a small splotch. From this share of one colour on it is such a frame.
constexpr double FLAT_SHARE = 0.78;
// where in the video another frame is looked for then (percent of its length), in this order
constexpr int OTHER_POINTS[] = {15, 30, 45, 60, 75};

// How much of a thumbnail is one colour: the share (0 to 1) of its picture that is close to
// its most common colour. The film strip at its sides is left out. 1 for a file that is no picture.
double flatShare(const QString &fileName)
{
    const QImage full(fileName);
    if (full.isNull()) {
        return 1.0;
    }
    const QRect middle(int(full.width() * 0.14), int(full.height() * 0.06), int(full.width() * 0.72), int(full.height() * 0.88));
    const auto image = full.copy(middle).scaled(48, 32, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
    if (image.isNull()) {
        return 1.0;
    }
    // the most common colour: the fullest of 8 x 8 x 8 boxes of colours, and the mean of what is in it
    QHash<int, int> boxes;
    const auto boxOf = [](QRgb pixel) {
        return ((qRed(pixel) >> 5) << 6) | ((qGreen(pixel) >> 5) << 3) | (qBlue(pixel) >> 5);
    };
    for (int y = 0; y < image.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            ++boxes[boxOf(line[x])];
        }
    }
    int fullest = 0;
    int most = 0;
    for (auto it = boxes.constBegin(); it != boxes.constEnd(); ++it) {
        if (it.value() > most) {
            most = it.value();
            fullest = it.key();
        }
    }
    double red = 0;
    double green = 0;
    double blue = 0;
    for (int y = 0; y < image.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            if (boxOf(line[x]) == fullest) {
                red += qRed(line[x]);
                green += qGreen(line[x]);
                blue += qBlue(line[x]);
            }
        }
    }
    red /= most;
    green /= most;
    blue /= most;
    int close = 0;
    for (int y = 0; y < image.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            if (qAbs(qRed(line[x]) - red) <= 28 && qAbs(qGreen(line[x]) - green) <= 28 && qAbs(qBlue(line[x]) - blue) <= 28) {
                ++close;
            }
        }
    }
    return double(close) / (image.width() * image.height());
}

// Makes the thumbnail of a video the way the file manager does (ffmpegthumbnailer, film
// strip), of the frame at percent of its length (0: where the thumbnailer looks itself, at
// 10%). The video is only read; the picture goes to target, in the app's cache folder.
bool makeThumbnail(const QString &video, const QString &target, int percent)
{
    QStringList arguments{u"-i"_s, video, u"-o"_s, target, u"-s"_s, QString::number(THUMBNAIL_SIZE), u"-f"_s};
    if (percent > 0) {
        arguments << u"-t"_s << QString::number(percent);
    }
    QProcess thumbnailer;
    thumbnailer.setProgram(u"ffmpegthumbnailer"_s);
    thumbnailer.setArguments(arguments);
    thumbnailer.setStandardOutputFile(QProcess::nullDevice());
    thumbnailer.setStandardErrorFile(QProcess::nullDevice());
    thumbnailer.start();
    if (!thumbnailer.waitForFinished(THUMBNAILER_TIMEOUT_MS)) {
        thumbnailer.kill();
        thumbnailer.waitForFinished(2000);
    }
    if (thumbnailer.exitStatus() == QProcess::NormalExit && thumbnailer.exitCode() == 0 && QFileInfo(target).size() > 0) {
        return true;
    }
    QFile::remove(target);
    return false;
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

void EpisodeThumbnails::prepare(const QStringList &paths)
{
    for (const auto &path : paths) {
        if (m_known.contains(path) || m_pending.contains(path) || m_looking.contains(path)) {
            continue;
        }
        m_looking.insert(path);
        QPointer self(this);
        const auto generation = m_generation;
        const int requestedIn = generation->load();
        m_pool.start([self, path, generation, requestedIn]() {
            const bool cancelled = generation->load() != requestedIn;
            const auto url = cancelled ? QString{} : lookupOrGenerate(path, false);
            QMetaObject::invokeMethod(qApp, [self, path, url]() {
                if (!self) {
                    return;
                }
                self->m_looking.remove(path);
                // (none there yet: it is made when its page asks for it, as ever)
                if (url.isEmpty() || self->m_known.contains(path)) {
                    return;
                }
                self->m_known.insert(path, url);
                Q_EMIT self->ready(path, url);
            });
        });
    }
}

QString EpisodeThumbnails::known(const QString &path) const
{
    return m_known.value(path);
}

bool EpisodeThumbnails::busy() const
{
    return !m_pending.isEmpty() || !m_looking.isEmpty();
}

QString EpisodeThumbnails::lookupOrGenerate(const QString &path, bool generate)
{
    const QFileInfo video(path);
    if (!video.isFile()) {
        return {};
    }
    const qint64 videoMTime = video.lastModified().toSecsSinceEpoch();
    const QString name = QString::fromLatin1(QCryptographicHash::hash(fileUri(path), QCryptographicHash::Md5).toHex()) + u".png"_s;

    const auto ownDir = ownThumbnailsDir();
    const auto fresh = [videoMTime](const QString &file) {
        const QFileInfo info(file);
        return info.exists() && info.size() > 0 && info.lastModified().toSecsSinceEpoch() >= videoMTime;
    };

    // 1. one that was looked at and replaced before: its frame said nothing, this one was picked for it
    const QString picked = ownDir + u'/' + name.chopped(4) + u".picked.png"_s;
    if (fresh(picked)) {
        return QUrl::fromLocalFile(picked).toString();
    }

    // 2. the thumbnail the file manager already made, valid if it was made for this version
    // of the file; else one this app made earlier; else it is made now the way the file
    // manager does, into the app's own cache folder
    QString first;
    const QString shared = sharedThumbnailsDir() + u'/' + name;
    if (QFileInfo::exists(shared)) {
        bool ok = false;
        const qint64 thumbMTime = pngText(shared, "Thumb::MTime").toLongLong(&ok);
        if (ok && thumbMTime == videoMTime) {
            first = shared;
        }
    }
    const QString own = ownDir + u'/' + name;
    if (first.isEmpty() && fresh(own)) {
        first = own;
    }
    if (!generate) {
        return !first.isEmpty() && flatShare(first) < FLAT_SHARE ? QUrl::fromLocalFile(first).toString() : QString{};
    }
    if (!QDir().mkpath(ownDir)) {
        return first.isEmpty() ? QString{} : QUrl::fromLocalFile(first).toString();
    }
    if (first.isEmpty()) {
        const QString temporary = own + u".part.png"_s;
        if (!makeThumbnail(path, temporary, 0)) {
            return {};
        }
        QFile::remove(own);
        if (!QFile::rename(temporary, own)) {
            QFile::remove(temporary);
            return {};
        }
        first = own;
    }

    // 3. A frame that says nothing (a fade, a flash: nearly all one colour) is not kept:
    // other points of the video are tried, and the first frame with a real picture is used.
    // It is saved as the picked one in the app's cache folder (the file manager's own
    // thumbnail is left as it is), so this is done once per video.
    double best = flatShare(first);
    if (best < FLAT_SHARE) {
        return QUrl::fromLocalFile(first).toString();
    }
    QString bestFile = first;
    const QString candidate = picked + u".part.png"_s;
    const QString kept = picked + u".best.png"_s;
    for (const int percent : OTHER_POINTS) {
        if (!makeThumbnail(path, candidate, percent)) {
            continue;
        }
        const double share = flatShare(candidate);
        if (share < best) {
            best = share;
            QFile::remove(kept);
            QFile::rename(candidate, kept);
            bestFile = kept;
        } else {
            QFile::remove(candidate);
        }
        if (best < FLAT_SHARE) {
            break;
        }
    }
    // (none better anywhere: the first one is the picked one, so that it is not all tried again)
    QFile::remove(picked);
    const bool saved = bestFile == kept ? QFile::rename(kept, picked) : QFile::copy(first, picked);
    QFile::remove(kept);
    return QUrl::fromLocalFile(saved ? picked : first).toString();
}

#include "moc_episodethumbnails.cpp"
