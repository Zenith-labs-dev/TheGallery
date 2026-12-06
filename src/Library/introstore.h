/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef INTROSTORE_H
#define INTROSTORE_H

#include <QHash>
#include <QJsonObject>
#include <QList>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QProcess;
class QQmlEngine;
class QJSEngine;

/**
 * Where the intro and the credits of each episode are, found by comparing the audio of the
 * episodes of a season (see src/introscan), or marked by hand.
 *
 * Seasons are analysed one at a time by a separate low priority process. The season being
 * watched goes first; the rest of the library is only worked on while nothing is playing.
 * Results are kept in the app's data folder (<data>/thegallery/intros), fingerprints in its cache
 * folder; a season is analysed once, and again when episodes are added to it.
 */
class IntroStore : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

    // background work is held back while a video plays
    Q_PROPERTY(bool playbackActive READ playbackActive WRITE setPlaybackActive NOTIFY playbackActiveChanged)
    // seasons still to analyse
    Q_PROPERTY(int pendingCount READ pendingCount NOTIFY pendingCountChanged)

public:
    static IntroStore *instance();
    static IntroStore *create(QQmlEngine *, QJSEngine *);

    bool playbackActive() const;
    void setPlaybackActive(bool active);
    int pendingCount() const;

    // { intro: { start, end, source }, credits: { ... } } of the episode at path, either may be missing
    Q_INVOKABLE QVariantMap rangesFor(const QString &path) const;
    // Analyse the season with these episodes (in order) if that wasn't done yet for all of them.
    // priority: it is being watched, do it now.
    Q_INVOKABLE void queueSeason(const QStringList &episodes, const QString &seasonName, bool priority);
    // A movie is analysed on its own, for where its credits start (from the picture and its chapters).
    Q_INVOKABLE void queueMovie(const QString &path);
    // The intro of one episode was marked by hand: use it for the whole season, at the same
    // times at first, then adjusted per episode by sound.
    Q_INVOKABLE void setManualIntro(const QStringList &episodes, const QString &seasonName, const QString &markedEpisode, double start, double end);
    // The start of the credits of one episode was marked by hand: used for the whole season,
    // found per episode by sound, else at the same distance from the end.
    Q_INVOKABLE void setManualCredits(const QStringList &episodes, const QString &seasonName, const QString &markedEpisode, double start);

Q_SIGNALS:
    void changed();
    void playbackActiveChanged();
    void pendingCountChanged();

private:
    struct Job {
        QString key;
        QStringList episodes;
        bool priority{false};
        bool movie{false};
    };

    IntroStore();
    ~IntroStore() override;
    static QString dataDir();
    static QString seasonKey(const QStringList &episodes, const QString &seasonName);
    void loadAll();
    void loadResult(const QString &key);
    void loadMarks();
    void saveMarks() const;
    void startNext();
    void pauseOrResume();
    void requeueMarkedSeason(const QString &key, const QStringList &episodes);

    // path -> { intro, credits }
    QHash<QString, QVariantMap> m_ranges;
    // season key -> the episodes its result covers
    QHash<QString, QStringList> m_covered;
    // season key -> { intro: { episode, start, end }, credits: { episode, start } }: marked by hand
    QJsonObject m_marks;
    QList<Job> m_jobs;
    QProcess *m_process{nullptr};
    Job m_running;
    bool m_stopped{false};
    bool m_playbackActive{false};
};

#endif // INTROSTORE_H
