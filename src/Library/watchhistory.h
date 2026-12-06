/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef WATCHHISTORY_H
#define WATCHHISTORY_H

#include <QJsonObject>
#include <QObject>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

/**
 * Remembers which episodes were played last and which ones were watched to the end.
 *
 * (The position inside an episode is kept by Haruna's own playback position database.)
 * Stored in the app's data folder, <data>/thegallery/watch-history.json, never next to the videos.
 */
class WatchHistory : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

public:
    static WatchHistory *instance();
    static WatchHistory *create(QQmlEngine *, QJSEngine *);

    // path is being played now
    void notePlaying(const QString &path);
    // path was watched to the end (or its credits)
    void markWatched(const QString &path);
    // how far into path playback is, 0 to 1
    void noteProgress(const QString &path, double fraction);

    // The episode to continue with, out of the episodes of a show in order:
    // the one played last, or the one after it if that one was watched to the end.
    // Empty if none of them was ever played.
    Q_INVOKABLE QString resumeEpisode(const QStringList &episodePaths) const;
    Q_INVOKABLE bool isWatched(const QString &path) const;
    // How much of path was watched, for the line on its thumbnail:
    // 0 never started, 1 watched to the end, else how far the saved position is.
    Q_INVOKABLE double progress(const QString &path) const;

Q_SIGNALS:
    void changed();

private:
    WatchHistory();
    static QString filePath();
    void load();
    void save() const;

    QJsonObject m_entries;
    QString m_playingPath;
};

#endif // WATCHHISTORY_H
