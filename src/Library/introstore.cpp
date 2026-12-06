/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "introstore.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QProcess>
#include <QQmlEngine>
#include <QSaveFile>
#include <QStandardPaths>

#include <csignal>

using namespace Qt::StringLiterals;

namespace
{
// 2: credits also found in the picture (see src/introscan)
constexpr int RESULT_VERSION = 2;
}

IntroStore *IntroStore::instance()
{
    static IntroStore store;
    return &store;
}

IntroStore *IntroStore::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

IntroStore::IntroStore()
    : QObject{nullptr}
{
    loadMarks();
    loadAll();
}

IntroStore::~IntroStore()
{
    if (m_process != nullptr) {
        m_process->disconnect(this);
        if (m_stopped) {
            ::kill(static_cast<pid_t>(m_process->processId()), SIGCONT);
        }
        m_process->kill();
        m_process->waitForFinished(2000);
    }
}

QString IntroStore::dataDir()
{
    // the app's own data folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/intros"_s;
}

QString IntroStore::seasonKey(const QStringList &episodes, const QString &seasonName)
{
    const auto id = QFileInfo(episodes.value(0)).absolutePath() + u'|' + seasonName;
    return QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Md5).toHex());
}

bool IntroStore::playbackActive() const
{
    return m_playbackActive;
}

void IntroStore::setPlaybackActive(bool active)
{
    if (m_playbackActive == active) {
        return;
    }
    m_playbackActive = active;
    Q_EMIT playbackActiveChanged();
    pauseOrResume();
    startNext();
}

int IntroStore::pendingCount() const
{
    return m_jobs.size() + (m_process != nullptr ? 1 : 0);
}

QVariantMap IntroStore::rangesFor(const QString &path) const
{
    return m_ranges.value(path);
}

void IntroStore::loadAll()
{
    const auto files = QDir(dataDir()).entryList({u"*.json"_s}, QDir::Files);
    for (const auto &file : files) {
        if (file != u"marks.json"_s) {
            loadResult(QFileInfo(file).completeBaseName());
        }
    }
}

void IntroStore::loadResult(const QString &key)
{
    QFile file(dataDir() + u'/' + key + u".json"_s);
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    const auto root = QJsonDocument::fromJson(file.readAll()).object();
    const auto episodes = root.value(u"episodes"_s).toObject();
    // results of an older version of the analysis are used until the season was analysed again
    const bool current = root.value(u"version"_s).toInt() >= RESULT_VERSION;
    QStringList covered;
    for (auto it = episodes.constBegin(); it != episodes.constEnd(); ++it) {
        if (current) {
            covered.append(it.key());
        }
        QVariantMap ranges;
        if (it.value().toObject().value(u"creditsOverridesChapter"_s).toBool()) {
            ranges.insert(u"creditsOverridesChapter"_s, true);
        }
        for (const auto &kind : {u"intro"_s, u"credits"_s}) {
            const auto range = it.value().toObject().value(kind);
            if (range.isObject()) {
                ranges.insert(kind, range.toObject().toVariantMap());
            }
        }
        m_ranges.insert(it.key(), ranges);
    }
    m_covered.insert(key, covered);
}

void IntroStore::loadMarks()
{
    QFile file(dataDir() + u"/marks.json"_s);
    if (file.open(QIODevice::ReadOnly)) {
        m_marks = QJsonDocument::fromJson(file.readAll()).object();
    }
}

void IntroStore::saveMarks() const
{
    QDir().mkpath(dataDir());
    QSaveFile file(dataDir() + u"/marks.json"_s);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(m_marks).toJson(QJsonDocument::Indented));
        file.commit();
    }
}

void IntroStore::queueMovie(const QString &path)
{
    if (path.isEmpty()) {
        return;
    }
    const auto key = seasonKey({path}, QFileInfo(path).fileName());
    if (m_covered.value(key).contains(path) || (m_process != nullptr && m_running.key == key)) {
        return;
    }
    for (const auto &job : std::as_const(m_jobs)) {
        if (job.key == key) {
            return;
        }
    }
    m_jobs.append(Job{key, {path}, false, true});
    Q_EMIT pendingCountChanged();
    startNext();
}

void IntroStore::queueSeason(const QStringList &episodes, const QString &seasonName, bool priority)
{
    if (episodes.size() < 2) {
        // nothing to compare a single episode with
        return;
    }
    const auto key = seasonKey(episodes, seasonName);
    const auto covered = m_covered.value(key);
    const bool done = std::all_of(episodes.cbegin(), episodes.cend(), [&covered](const QString &episode) {
        return covered.contains(episode);
    });
    if (done) {
        return;
    }
    if (m_process != nullptr && m_running.key == key) {
        return;
    }
    for (int i = 0; i < m_jobs.size(); ++i) {
        if (m_jobs.at(i).key == key) {
            if (!priority || m_jobs.at(i).priority) {
                return;
            }
            m_jobs.removeAt(i);
            break;
        }
    }
    const Job job{key, episodes, priority, false};
    if (priority) {
        m_jobs.prepend(job);
        // a background season makes room for the one on screen; the fingerprints it already made are kept
        if (m_process != nullptr && !m_running.priority) {
            const auto held = m_running;
            m_process->disconnect(this);
            if (m_stopped) {
                ::kill(static_cast<pid_t>(m_process->processId()), SIGCONT);
            }
            m_process->kill();
            m_process->deleteLater();
            m_process = nullptr;
            m_stopped = false;
            m_jobs.append(held);
        }
    } else {
        m_jobs.append(job);
    }
    Q_EMIT pendingCountChanged();
    startNext();
}

void IntroStore::setManualIntro(const QStringList &episodes, const QString &seasonName, const QString &markedEpisode, double start, double end)
{
    if (episodes.isEmpty() || !episodes.contains(markedEpisode) || end - start < 3) {
        return;
    }
    const auto key = seasonKey(episodes, seasonName);
    auto marks = m_marks.value(key).toObject();
    marks.insert(u"intro"_s, QJsonObject{{u"episode"_s, markedEpisode}, {u"start"_s, start}, {u"end"_s, end}});
    m_marks.insert(key, marks);
    saveMarks();

    // works at once, at the same times in every episode; the sound comparison then fits it per episode
    for (const auto &episode : episodes) {
        auto ranges = m_ranges.value(episode);
        ranges.insert(u"intro"_s,
                      QVariantMap{{u"start"_s, start}, {u"end"_s, end}, {u"source"_s, episode == markedEpisode ? u"manual"_s : u"manual-approximate"_s}});
        m_ranges.insert(episode, ranges);
    }
    Q_EMIT changed();
    requeueMarkedSeason(key, episodes);
}

void IntroStore::setManualCredits(const QStringList &episodes, const QString &seasonName, const QString &markedEpisode, double start)
{
    if (episodes.isEmpty() || !episodes.contains(markedEpisode) || start < 0) {
        return;
    }
    const auto key = seasonKey(episodes, seasonName);
    auto marks = m_marks.value(key).toObject();
    marks.insert(u"credits"_s, QJsonObject{{u"episode"_s, markedEpisode}, {u"start"_s, start}});
    m_marks.insert(key, marks);
    saveMarks();

    // the marked episode at once; the others when the season was gone through (their length is needed)
    auto ranges = m_ranges.value(markedEpisode);
    ranges.insert(u"credits"_s, QVariantMap{{u"start"_s, start}, {u"end"_s, 1.0e9}, {u"source"_s, u"manual"_s}});
    ranges.insert(u"creditsOverridesChapter"_s, true);
    m_ranges.insert(markedEpisode, ranges);
    Q_EMIT changed();
    requeueMarkedSeason(key, episodes);
}

// the season is analysed again, now, with the marks made by hand
void IntroStore::requeueMarkedSeason(const QString &key, const QStringList &episodes)
{
    m_covered.remove(key);
    // an automatic analysis of this season that is under way would overwrite the mark when it ends
    if (m_process != nullptr && m_running.key == key) {
        m_process->disconnect(this);
        if (m_stopped) {
            ::kill(static_cast<pid_t>(m_process->processId()), SIGCONT);
        }
        m_process->kill();
        m_process->deleteLater();
        m_process = nullptr;
        m_stopped = false;
    }
    for (int i = m_jobs.size() - 1; i >= 0; --i) {
        if (m_jobs.at(i).key == key) {
            m_jobs.removeAt(i);
        }
    }
    if (episodes.size() >= 2) {
        m_jobs.prepend(Job{key, episodes, true});
        Q_EMIT pendingCountChanged();
        startNext();
    }
}

void IntroStore::pauseOrResume()
{
    if (m_process == nullptr || m_running.priority) {
        return;
    }
    // the rest of the library waits while something is playing
    const bool shouldStop = m_playbackActive;
    if (shouldStop != m_stopped) {
        ::kill(static_cast<pid_t>(m_process->processId()), shouldStop ? SIGSTOP : SIGCONT);
        m_stopped = shouldStop;
    }
}

void IntroStore::startNext()
{
    if (m_process != nullptr || m_jobs.isEmpty()) {
        return;
    }
    // while a video plays only the season being watched is analysed
    if (m_playbackActive && !m_jobs.first().priority) {
        return;
    }
    m_running = m_jobs.takeFirst();

    QStringList arguments{u"-n"_s, u"19"_s, u"ionice"_s, u"-c"_s, u"3"_s, u"thegallery-introscan"_s,
                          u"--out"_s, dataDir() + u'/' + m_running.key + u".json"_s,
                          u"--cache"_s, QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/thegallery/fingerprints"_s};
    const auto marks = m_marks.value(m_running.key).toObject();
    const auto intro = marks.value(u"intro"_s).toObject();
    const int introIndex = m_running.episodes.indexOf(intro.value(u"episode"_s).toString());
    if (!intro.isEmpty() && introIndex >= 0) {
        arguments << u"--reference"_s << QString::number(introIndex) << QString::number(intro.value(u"start"_s).toDouble(), 'f', 2)
                  << QString::number(intro.value(u"end"_s).toDouble(), 'f', 2);
    }
    const auto credits = marks.value(u"credits"_s).toObject();
    const int creditsIndex = m_running.episodes.indexOf(credits.value(u"episode"_s).toString());
    if (!credits.isEmpty() && creditsIndex >= 0) {
        arguments << u"--credits-reference"_s << QString::number(creditsIndex) << QString::number(credits.value(u"start"_s).toDouble(), 'f', 2);
    }
    if (m_running.movie) {
        arguments << u"--movie"_s;
    }
    arguments << m_running.episodes;

    m_process = new QProcess(this);
    m_process->setStandardOutputFile(QProcess::nullDevice());
    m_process->setStandardErrorFile(QProcess::nullDevice());
    connect(m_process, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus status) {
        const auto finished = m_running;
        m_process->deleteLater();
        m_process = nullptr;
        m_stopped = false;
        if (status == QProcess::NormalExit && exitCode == 0) {
            loadResult(finished.key);
            Q_EMIT changed();
        } else {
            // not tried again in this run of the app
            m_covered.insert(finished.key, finished.episodes);
        }
        Q_EMIT pendingCountChanged();
        startNext();
    });
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart && m_process != nullptr) {
            m_covered.insert(m_running.key, m_running.episodes);
            m_process->deleteLater();
            m_process = nullptr;
            Q_EMIT pendingCountChanged();
            startNext();
        }
    });
    m_process->start(u"nice"_s, arguments);
    pauseOrResume();
}

#include "moc_introstore.cpp"
