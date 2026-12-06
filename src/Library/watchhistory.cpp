/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "watchhistory.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QQmlEngine>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

WatchHistory *WatchHistory::instance()
{
    static WatchHistory history;
    return &history;
}

WatchHistory *WatchHistory::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

WatchHistory::WatchHistory()
    : QObject{nullptr}
{
    load();
}

QString WatchHistory::filePath()
{
    // the app's own data folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/watch-history.json"_s;
}

void WatchHistory::notePlaying(const QString &path)
{
    if (path.isEmpty() || path == m_playingPath) {
        // already noted, no need to write the file every second
        return;
    }
    m_playingPath = path;
    auto entry = m_entries.value(path).toObject();
    entry.insert(u"lastPlayed"_s, QDateTime::currentMSecsSinceEpoch());
    m_entries.insert(path, entry);
    save();
    Q_EMIT changed();
}

void WatchHistory::markWatched(const QString &path)
{
    if (path.isEmpty()) {
        return;
    }
    auto entry = m_entries.value(path).toObject();
    if (entry.value(u"watched"_s).toBool() && path == m_playingPath) {
        return;
    }
    m_playingPath = path;
    entry.insert(u"watched"_s, true);
    entry.insert(u"lastPlayed"_s, QDateTime::currentMSecsSinceEpoch());
    m_entries.insert(path, entry);
    save();
    Q_EMIT changed();
}

void WatchHistory::noteProgress(const QString &path, double fraction)
{
    if (path.isEmpty()) {
        return;
    }
    fraction = qBound(0.0, fraction, 1.0);
    auto entry = m_entries.value(path).toObject();
    if (qAbs(entry.value(u"progress"_s).toDouble(-1) - fraction) < 0.001) {
        return;
    }
    entry.insert(u"progress"_s, fraction);
    m_entries.insert(path, entry);
    save();
    Q_EMIT changed();
}

double WatchHistory::progress(const QString &path) const
{
    const auto entry = m_entries.value(path).toObject();
    if (entry.value(u"watched"_s).toBool()) {
        return 1.0;
    }
    return qBound(0.0, entry.value(u"progress"_s).toDouble(0), 1.0);
}

QString WatchHistory::resumeEpisode(const QStringList &episodePaths) const
{
    int last = -1;
    double lastPlayed = 0;
    for (int i = 0; i < episodePaths.size(); ++i) {
        const auto entry = m_entries.value(episodePaths.at(i)).toObject();
        const double played = entry.value(u"lastPlayed"_s).toDouble();
        if (played > lastPlayed) {
            lastPlayed = played;
            last = i;
        }
    }
    if (last < 0) {
        return {};
    }
    const bool watched = m_entries.value(episodePaths.at(last)).toObject().value(u"watched"_s).toBool();
    if (watched && last + 1 < episodePaths.size()) {
        return episodePaths.at(last + 1);
    }
    return episodePaths.at(last);
}

bool WatchHistory::isWatched(const QString &path) const
{
    return m_entries.value(path).toObject().value(u"watched"_s).toBool();
}

void WatchHistory::load()
{
    QFile file(filePath());
    if (file.open(QIODevice::ReadOnly)) {
        m_entries = QJsonDocument::fromJson(file.readAll()).object();
    }
}

void WatchHistory::save() const
{
    QDir().mkpath(QFileInfo(filePath()).absolutePath());
    QSaveFile file(filePath());
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(m_entries).toJson(QJsonDocument::Indented));
        file.commit();
    }
}

#include "moc_watchhistory.cpp"
