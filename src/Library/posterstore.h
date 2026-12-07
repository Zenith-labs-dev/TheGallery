/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef POSTERSTORE_H
#define POSTERSTORE_H

#include <QHash>
#include <QJsonObject>
#include <QObject>

#include "libraries.h"
#include <QQueue>
#include <QSet>
#include <QUrl>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QNetworkAccessManager;
class QNetworkRequest;

/**
 * Finds, downloads and remembers a poster for each library title.
 *
 * Posters come from AniList (titles in an "Anime" folder) and TVmaze (everything else),
 * neither needs an account or API key. Only the cleaned up folder name is sent to them.
 *
 * Nothing is ever written to the media folders: posters and match data are stored in
 * the app's data folder, frames offered as poster candidates in the app's cache folder.
 */
class PosterStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // bumped whenever any poster changes, bind to it to re-evaluate posterFor()
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    // true while posters are being looked up in the background
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // a TMDB API key is stored in the settings: "Change poster…" then also offers TMDB's posters
    Q_PROPERTY(bool hasTmdbKey READ hasTmdbKey NOTIFY tmdbKeyChanged)

public:
    explicit PosterStore(QObject *parent = nullptr);

    int revision() const;
    bool busy() const;
    bool hasTmdbKey() const;
    // stores the key (a v3 API key or a v4 read access token) in the app's settings
    Q_INVOKABLE void setTmdbKey(const QString &key);

    // url of the cached poster of the title at path, empty if there is none
    Q_INVOKABLE QString posterFor(const QString &path) const;
    // { status, source, matchedName, year, userChoice } of the title at path
    Q_INVOKABLE QVariantMap matchInfo(const QString &path) const;
    // folder name without years, quality tags, brackets, dots and underscores
    Q_INVOKABLE static QString cleanName(const QString &folderName, bool keepYears = false);
    // A library folder named "Movies" (or "Films") holds movies instead of shows.
    Q_INVOKABLE static bool isMovieCategory(const QString &category);
    // by its name alone: "Movies", "Films"
    static bool isMovieName(const QString &name);
    // the categories of the current library, and which of them are movies
    static void setCategoryKinds(const QList<Libraries::Folder> &folders);
    // The title of a movie from its file name: "2. Airplane II - The Sequel (1982)" -> "Airplane II - The Sequel",
    // "Mollys.Game.2017.HDRip.XviD" -> "Mollys Game", "Blade Runner 2049 (2017)" -> "Blade Runner 2049"
    static QString movieName(const QString &fileName);
    // its year ("1982", "2017"), empty if the name has none
    static QString movieYear(const QString &fileName);
    // name with a word that looks like two typed together taken apart, see the .cpp
    static QStringList unjoinedNames(const QString &name);

    // titles: all the titles of the library, list of { path, name, category }; looks up posters
    // for the ones that have none yet. Lookups still waiting for something that is not a title
    // any more (another library, a folder changed between Shows and Movies) are dropped.
    Q_INVOKABLE void ensurePosters(const QVariantList &titles);

    // "Change poster…" dialog
    Q_INVOKABLE void searchCandidates(const QString &path, const QString &query, const QString &category);
    Q_INVOKABLE void choosePoster(const QString &path, const QVariantMap &candidate);
    Q_INVOKABLE void requestFrames(const QString &path, const QString &videoPath);
    Q_INVOKABLE void chooseFrame(const QString &path, const QString &frameUrl);
    // an image picked by the user: it is copied into the app's data folder, false if it is not an image
    Q_INVOKABLE bool chooseOwnImage(const QString &path, const QUrl &imageUrl);
    Q_INVOKABLE void resetPoster(const QString &path, const QString &name, const QString &category);

Q_SIGNALS:
    void revisionChanged();
    void busyChanged();
    // emitted several times while more posters come in, finished with the last one
    void candidatesReady(const QString &path, const QVariantList &candidates, bool finished);
    void tmdbKeyChanged();
    void framesReady(const QString &path, const QStringList &frames);

private:
    enum class Source {
        AniList,
        TVmaze,
    };
    struct Job {
        QString path;
        QString name;
        QString category;
        int attempt{0};
    };
    using SearchCallback = std::function<void(bool ok, const QVariantList &candidates)>;
    using DownloadCallback = std::function<void(const QString &file)>;

    static QString dataDir();
    static QString key(const QString &path);
    static bool isAnimeCategory(const QString &category);
    static bool isAnimationCategory(const QString &category);
    static QString normalized(const QString &text);
    // index of the candidate whose name is the same as query, -1 if there is none
    static int exactMatch(const QVariantList &candidates, const QString &query, bool preferAnimation, bool *ambiguous);

    void load();
    void save() const;
    void setEntry(const QString &path, const QJsonObject &entry);
    void removeStoredFile(const QString &path);

    void search(Source source, const QString &query, const SearchCallback &callback);
    // every poster TVmaze has for one of its shows
    void tvmazePosters(int showId, const QString &name, const QString &year, const SearchCallback &callback);
    // TMDB (needs the key): the shows matching query, and every poster of one of them
    void tmdbShows(const QString &query, const SearchCallback &callback);
    // movies: candidates { source, name, year, thumb, image }
    void tmdbMovies(const QString &query, const QString &year, const SearchCallback &callback);
    void itunesMovies(const QString &query, const SearchCallback &callback);
    void wikipediaMovies(const QString &query, const QString &year, const SearchCallback &callback);
    // The candidate that is the movie query (of year, may be empty), -1 if none is.
    // sure is set to false when it is only a likely match.
    static int movieMatch(const QVariantList &candidates, const QString &query, const QString &year, bool *sure);
    void startMovieJob(const Job &job);
    void tmdbPosters(int showId, const QString &name, const QString &year, const SearchCallback &callback);
    QNetworkRequest tmdbRequest(QUrl url) const;
    // copies a local image file into the posters folder and makes it the poster of path
    bool useLocalImage(const QString &path, const QString &sourceFile, const QString &source);
    void download(const QString &path, const QUrl &url, const DownloadCallback &callback);
    void startNextJob();
    void finishJob(const Job &job, bool retry);
    void applyAutoMatch(const Job &job, const QVariantMap &candidate, const QString &status);

    QNetworkAccessManager *m_network{nullptr};
    QJsonObject m_entries;
    QQueue<Job> m_jobs;
    QSet<QString> m_queuedPaths;
    bool m_jobRunning{false};
    int m_revision{0};
    // replies of an older search in "Change poster…" are ignored
    int m_searchSerial{0};
};

#endif // POSTERSTORE_H
