/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "posterstore.h"

#include <memory>

#include <QBuffer>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThreadPool>
#include <QTimer>
#include <QUrlQuery>

#include "framedecoder.h"
#include "librarysettings.h"

using namespace Qt::StringLiterals;

namespace
{
// pause between background lookups, to stay well within the services' rate limits
constexpr int JOB_INTERVAL_MS = 1200;
constexpr int RETRY_INTERVAL_MS = 8000;
constexpr int MAX_ATTEMPTS = 3;
constexpr int FRAME_COUNT = 6;
// "Change poster…": at most this many posters of one show from one source
constexpr int MAX_POSTERS_PER_SHOW = 30;
// bigger downloaded posters are stored scaled down to fit this
constexpr int MAX_POSTER_SIDE = 2000;

QNetworkRequest makeRequest(const QUrl &url)
{
    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, u"haruna-library/1.0"_s);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setTransferTimeout(20000);
    return request;
}

double brightness(const QImage &image)
{
    if (image.isNull()) {
        return 0;
    }
    const auto small = image.scaled(32, 32).convertToFormat(QImage::Format_RGB32);
    double sum = 0;
    for (int y = 0; y < small.height(); ++y) {
        for (int x = 0; x < small.width(); ++x) {
            sum += qGray(small.pixel(x, y));
        }
    }
    return sum / (small.width() * small.height());
}
}

PosterStore::PosterStore(QObject *parent)
    : QObject{parent}
    , m_network{new QNetworkAccessManager(this)}
{
    // scaling down a very large poster needs more than the default 256 MB decoding allowance
    QImageReader::setAllocationLimit(2048);
    load();
}

int PosterStore::revision() const
{
    return m_revision;
}

bool PosterStore::busy() const
{
    return m_jobRunning || !m_jobs.isEmpty();
}

QString PosterStore::dataDir()
{
    // the app's own data folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/haruna"_s;
}

QString PosterStore::key(const QString &path)
{
    return QString::fromLatin1(QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Md5).toHex());
}

bool PosterStore::isAnimeCategory(const QString &category)
{
    return category.contains(u"anime"_s, Qt::CaseInsensitive);
}

bool PosterStore::isAnimationCategory(const QString &category)
{
    return isAnimeCategory(category) || category.contains(u"cartoon"_s, Qt::CaseInsensitive) || category.contains(u"animat"_s, Qt::CaseInsensitive);
}

QString PosterStore::normalized(const QString &text)
{
    QString result;
    for (const auto &c : text.toLower()) {
        if (c.isLetterOrNumber()) {
            result.append(c);
        }
    }
    return result;
}

QString PosterStore::cleanName(const QString &folderName)
{
    QString name = folderName;

    // [group] (2013) {tags}
    static const QRegularExpression brackets(u"\\[[^\\]]*\\]|\\([^)]*\\)|\\{[^}]*\\}"_s);
    name.remove(brackets);

    // dots and underscores used instead of spaces, but keep "Dr. Stone" and "Love, Death & Robots"
    name.replace(u'_', u' ');
    static const QRegularExpression dotBetweenWords(u"(?<=\\S)\\.(?=\\S)"_s);
    if (!name.contains(u' ')) {
        name.replace(dotBetweenWords, u" "_s);
    }

    // list numbering at the start: "5. Show Name"
    static const QRegularExpression numbering(u"^\\s*\\d{1,2}[.)]\\s+"_s);
    name.remove(numbering);

    // everything from the first quality/release tag on
    static const QRegularExpression tags(
        u"\\b(\\d{3,4}p|4k|uhd|x26[45]|h\\.?26[45]|hevc|avc|xvid|divx|blu-?ray|b[dr]rip|bdremux|remux|web-?dl|web-?rip|webrip|hdtv|dvd(rip)?|hdrip|"
        u"10bit|hi10p?|aac|ac3|dts|flac|dual[ -]?audio|multi[ -]?sub|complete|batch|s\\d{1,2}(e\\d{1,3})?|season\\s*\\d+|seasons?\\s*\\d+\\s*-\\s*\\d+)\\b.*$"_s,
        QRegularExpression::CaseInsensitiveOption);
    QString withoutTags = name;
    withoutTags.remove(tags);
    if (!withoutTags.trimmed().isEmpty()) {
        name = withoutTags;
    }

    // a year, unless it is the whole name (e.g. the show "1883")
    static const QRegularExpression year(u"\\b(19|20)\\d{2}\\b"_s);
    QString withoutYear = name;
    withoutYear.remove(year);
    if (!withoutYear.trimmed().isEmpty()) {
        name = withoutYear;
    }

    static const QRegularExpression trailingJunk(u"[\\s\\-–.,_]+$"_s);
    name.remove(trailingJunk);
    return name.simplified();
}

QString PosterStore::posterFor(const QString &path) const
{
    const auto file = m_entries.value(path).toObject().value(u"file"_s).toString();
    if (file.isEmpty()) {
        return {};
    }
    return QUrl::fromLocalFile(dataDir() + u"/posters/"_s + file).toString();
}

QVariantMap PosterStore::matchInfo(const QString &path) const
{
    return m_entries.value(path).toObject().toVariantMap();
}

void PosterStore::ensurePosters(const QVariantList &titles)
{
    const bool wasBusy = busy();
    for (const auto &item : titles) {
        const auto title = item.toMap();
        const auto path = title.value(u"path"_s).toString();
        if (path.isEmpty() || m_queuedPaths.contains(path)) {
            continue;
        }
        const auto entry = m_entries.value(path).toObject();
        const auto file = entry.value(u"file"_s).toString();
        if (!file.isEmpty() && QFileInfo::exists(dataDir() + u"/posters/"_s + file)) {
            // already cached
            continue;
        }
        if (file.isEmpty() && entry.value(u"status"_s).toString() == u"nomatch"_s) {
            // already looked up, nothing found; "Change poster…" or "Reset" tries again
            continue;
        }
        m_queuedPaths.insert(path);
        m_jobs.enqueue(Job{path, title.value(u"name"_s).toString(), title.value(u"category"_s).toString(), 0});
    }
    if (busy() != wasBusy) {
        Q_EMIT busyChanged();
    }
    if (!m_jobRunning) {
        startNextJob();
    }
}

void PosterStore::startNextJob()
{
    if (m_jobRunning || m_jobs.isEmpty()) {
        return;
    }
    m_jobRunning = true;
    const auto job = m_jobs.dequeue();
    const auto query = cleanName(job.name);
    const bool anime = isAnimeCategory(job.category);
    const bool preferAnimation = isAnimationCategory(job.category);
    const auto first = anime ? Source::AniList : Source::TVmaze;
    const auto second = anime ? Source::TVmaze : Source::AniList;

    search(first, query, [=, this](bool firstOk, const QVariantList &firstCandidates) {
        bool ambiguous = false;
        int index = exactMatch(firstCandidates, query, preferAnimation, &ambiguous);
        if (index >= 0) {
            applyAutoMatch(job, firstCandidates.at(index).toMap(), ambiguous ? u"doubtful"_s : u"matched"_s);
            return;
        }
        // no title with the same name, see if the other service has one
        search(second, query, [=, this](bool secondOk, const QVariantList &secondCandidates) {
            bool ambiguous = false;
            int index = exactMatch(secondCandidates, query, preferAnimation, &ambiguous);
            if (index >= 0) {
                applyAutoMatch(job, secondCandidates.at(index).toMap(), ambiguous ? u"doubtful"_s : u"matched"_s);
                return;
            }
            if (!firstCandidates.isEmpty()) {
                applyAutoMatch(job, firstCandidates.first().toMap(), u"doubtful"_s);
                return;
            }
            if (!secondCandidates.isEmpty()) {
                applyAutoMatch(job, secondCandidates.first().toMap(), u"doubtful"_s);
                return;
            }
            if (firstOk && secondOk) {
                setEntry(job.path, QJsonObject{{u"status"_s, u"nomatch"_s}, {u"query"_s, query}});
                finishJob(job, false);
                return;
            }
            // network problem, try again later
            finishJob(job, true);
        });
    });
}

void PosterStore::applyAutoMatch(const Job &job, const QVariantMap &candidate, const QString &status)
{
    download(job.path, candidate.value(u"image"_s).toUrl(), [=, this](const QString &file) {
        if (file.isEmpty()) {
            finishJob(job, true);
            return;
        }
        // the user may have picked a poster while this one was downloading
        if (m_entries.value(job.path).toObject().value(u"userChoice"_s).toBool()) {
            QFile::remove(dataDir() + u"/posters/"_s + file);
            finishJob(job, false);
            return;
        }
        removeStoredFile(job.path);
        setEntry(job.path,
                 QJsonObject{
                     {u"status"_s, status},
                     {u"file"_s, file},
                     {u"source"_s, candidate.value(u"source"_s).toString()},
                     {u"matchedName"_s, candidate.value(u"name"_s).toString()},
                     {u"year"_s, candidate.value(u"year"_s).toString()},
                     {u"query"_s, cleanName(job.name)},
                     {u"userChoice"_s, false},
                 });
        finishJob(job, false);
    });
}

void PosterStore::finishJob(const Job &job, bool retry)
{
    m_jobRunning = false;
    int delay = JOB_INTERVAL_MS;
    if (retry && job.attempt + 1 < MAX_ATTEMPTS) {
        auto again = job;
        again.attempt++;
        m_jobs.enqueue(again);
        delay = RETRY_INTERVAL_MS;
    } else {
        m_queuedPaths.remove(job.path);
    }
    if (m_jobs.isEmpty()) {
        Q_EMIT busyChanged();
        return;
    }
    QTimer::singleShot(delay, this, &PosterStore::startNextJob);
}

int PosterStore::exactMatch(const QVariantList &candidates, const QString &query, bool preferAnimation, bool *ambiguous)
{
    const auto wanted = normalized(query);
    QList<int> exact;
    for (int i = 0; i < candidates.size(); ++i) {
        const auto candidate = candidates.at(i).toMap();
        if (candidate.value(u"image"_s).toString().isEmpty()) {
            continue;
        }
        auto names = candidate.value(u"altNames"_s).toStringList();
        names.prepend(candidate.value(u"name"_s).toString());
        for (const auto &name : std::as_const(names)) {
            if (!wanted.isEmpty() && normalized(name) == wanted) {
                exact.append(i);
                break;
            }
        }
    }
    if (exact.isEmpty()) {
        return -1;
    }
    // several shows share the name: keep the ones of the kind this folder holds (cartoon vs live action)
    QList<int> rightKind;
    for (int i : std::as_const(exact)) {
        if (candidates.at(i).toMap().value(u"animation"_s).toBool() == preferAnimation) {
            rightKind.append(i);
        }
    }
    const auto &pool = rightKind.isEmpty() ? exact : rightKind;
    *ambiguous = pool.size() > 1;
    return pool.first();
}

void PosterStore::search(Source source, const QString &query, const SearchCallback &callback)
{
    if (query.trimmed().isEmpty()) {
        callback(true, {});
        return;
    }

    QNetworkReply *reply = nullptr;
    if (source == Source::TVmaze) {
        QUrl url(u"https://api.tvmaze.com/search/shows"_s);
        QUrlQuery urlQuery;
        urlQuery.addQueryItem(u"q"_s, QString::fromUtf8(QUrl::toPercentEncoding(query)));
        url.setQuery(urlQuery);
        reply = m_network->get(makeRequest(url));
    } else {
        const auto graphql = u"query ($search: String) { Page(perPage: 8) { media(search: $search, type: ANIME, sort: SEARCH_MATCH) "
                             "{ id format title { romaji english } synonyms startDate { year } coverImage { extraLarge large medium } } } }"_s;
        const QJsonObject body{{u"query"_s, graphql}, {u"variables"_s, QJsonObject{{u"search"_s, query}}}};
        auto request = makeRequest(QUrl(u"https://graphql.anilist.co"_s));
        request.setHeader(QNetworkRequest::ContentTypeHeader, u"application/json"_s);
        request.setRawHeader("Accept", "application/json");
        reply = m_network->post(request, QJsonDocument(body).toJson(QJsonDocument::Compact));
    }

    connect(reply, &QNetworkReply::finished, this, [reply, source, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        const auto document = QJsonDocument::fromJson(reply->readAll());
        QVariantList candidates;
        if (source == Source::TVmaze) {
            const auto results = document.array();
            for (const auto &result : results) {
                const auto show = result.toObject().value(u"show"_s).toObject();
                const auto image = show.value(u"image"_s).toObject();
                if (image.isEmpty()) {
                    continue;
                }
                candidates.append(QVariantMap{
                    {u"source"_s, u"TVmaze"_s},
                    {u"id"_s, show.value(u"id"_s).toInt()},
                    {u"name"_s, show.value(u"name"_s).toString()},
                    {u"altNames"_s, QStringList{}},
                    {u"year"_s, show.value(u"premiered"_s).toString().left(4)},
                    {u"animation"_s, show.value(u"type"_s).toString() == u"Animation"_s},
                    {u"thumb"_s, image.value(u"medium"_s).toString()},
                    {u"image"_s, image.value(u"original"_s).toString()},
                });
            }
        } else {
            const auto results = document.object().value(u"data"_s).toObject().value(u"Page"_s).toObject().value(u"media"_s).toArray();
            for (const auto &result : results) {
                const auto media = result.toObject();
                const auto title = media.value(u"title"_s).toObject();
                const auto cover = media.value(u"coverImage"_s).toObject();
                const auto english = title.value(u"english"_s).toString();
                const auto romaji = title.value(u"romaji"_s).toString();
                QStringList altNames{romaji};
                const auto synonyms = media.value(u"synonyms"_s).toArray();
                for (const auto &synonym : synonyms) {
                    altNames.append(synonym.toString());
                }
                const int year = media.value(u"startDate"_s).toObject().value(u"year"_s).toInt();
                auto image = cover.value(u"extraLarge"_s).toString();
                if (image.isEmpty()) {
                    image = cover.value(u"large"_s).toString();
                }
                candidates.append(QVariantMap{
                    {u"source"_s, u"AniList"_s},
                    {u"id"_s, media.value(u"id"_s).toInt()},
                    {u"name"_s, english.isEmpty() ? romaji : english},
                    {u"altNames"_s, altNames},
                    {u"year"_s, year > 0 ? QString::number(year) : QString{}},
                    {u"animation"_s, true},
                    {u"thumb"_s, cover.value(u"large"_s).toString()},
                    {u"image"_s, image},
                });
            }
        }
        callback(true, candidates);
    });
}

void PosterStore::download(const QString &path, const QUrl &url, const DownloadCallback &callback)
{
    if (!url.isValid() || !url.scheme().startsWith(u"http"_s)) {
        callback({});
        return;
    }
    auto *reply = m_network->get(makeRequest(url));
    connect(reply, &QNetworkReply::finished, this, [reply, path, url, callback]() {
        reply->deleteLater();
        auto data = reply->readAll();
        if (reply->error() != QNetworkReply::NoError) {
            callback({});
            return;
        }
        // must be an image; only its header is read here, so its size doesn't matter
        QBuffer buffer(&data);
        QImageReader reader(&buffer);
        const auto size = reader.size();
        if (!reader.canRead() || !size.isValid()) {
            callback({});
            return;
        }
        auto suffix = QFileInfo(url.path()).suffix().toLower();
        if (suffix != u"png"_s && suffix != u"webp"_s) {
            suffix = u"jpg"_s;
        }
        // Some sources have posters of many thousands of pixels, which are too big to show
        // (and to load at all). Those are stored scaled down, plenty for a tile.
        if (size.width() > MAX_POSTER_SIDE || size.height() > MAX_POSTER_SIDE) {
            reader.setScaledSize(size.scaled(MAX_POSTER_SIDE, MAX_POSTER_SIDE, Qt::KeepAspectRatio));
            const auto image = reader.read();
            QByteArray scaled;
            QBuffer scaledBuffer(&scaled);
            scaledBuffer.open(QIODevice::WriteOnly);
            if (image.isNull() || !image.save(&scaledBuffer, "JPG", 90)) {
                callback({});
                return;
            }
            data = scaled;
            suffix = u"jpg"_s;
        }
        // a new file name each time, so a changed poster is never served from the image cache
        const auto file = u"%1-%2.%3"_s.arg(key(path), QString::number(QDateTime::currentMSecsSinceEpoch(), 36), suffix);
        const auto folder = dataDir() + u"/posters"_s;
        QDir().mkpath(folder);
        QSaveFile out(folder + u'/' + file);
        if (!out.open(QIODevice::WriteOnly) || out.write(data) != data.size() || !out.commit()) {
            callback({});
            return;
        }
        callback(file);
    });
}

bool PosterStore::hasTmdbKey() const
{
    return !LibrarySettings::tmdbApiKey().trimmed().isEmpty();
}

void PosterStore::setTmdbKey(const QString &key)
{
    LibrarySettings::setTmdbApiKey(key.trimmed());
    LibrarySettings::self()->save();
    Q_EMIT tmdbKeyChanged();
}

QNetworkRequest PosterStore::tmdbRequest(QUrl url) const
{
    const auto key = LibrarySettings::tmdbApiKey().trimmed();
    // a v4 "API read access token" is a long JWT sent as a header, a v3 "API key" goes in the address
    const bool isToken = key.size() > 60;
    if (!isToken) {
        QUrlQuery query(url);
        query.addQueryItem(u"api_key"_s, key);
        url.setQuery(query);
    }
    auto request = makeRequest(url);
    request.setRawHeader("Accept", "application/json");
    if (isToken) {
        request.setRawHeader("Authorization", "Bearer " + key.toUtf8());
    }
    return request;
}

void PosterStore::tvmazePosters(int showId, const QString &name, const QString &year, const SearchCallback &callback)
{
    auto *reply = m_network->get(makeRequest(QUrl(u"https://api.tvmaze.com/shows/%1/images"_s.arg(showId))));
    connect(reply, &QNetworkReply::finished, this, [reply, name, year, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        QVariantList posters;
        const auto images = QJsonDocument::fromJson(reply->readAll()).array();
        for (const auto &item : images) {
            const auto image = item.toObject();
            if (image.value(u"type"_s).toString() != u"poster"_s) {
                continue;
            }
            const auto resolutions = image.value(u"resolutions"_s).toObject();
            const auto original = resolutions.value(u"original"_s).toObject().value(u"url"_s).toString();
            auto medium = resolutions.value(u"medium"_s).toObject().value(u"url"_s).toString();
            if (original.isEmpty()) {
                continue;
            }
            if (medium.isEmpty()) {
                medium = original;
            }
            posters.append(QVariantMap{
                {u"source"_s, u"TVmaze"_s},
                {u"name"_s, name},
                {u"year"_s, year},
                {u"thumb"_s, medium},
                {u"image"_s, original},
            });
        }
        callback(true, posters);
    });
}

void PosterStore::tmdbShows(const QString &query, const SearchCallback &callback)
{
    QUrl url(u"https://api.themoviedb.org/3/search/tv"_s);
    QUrlQuery urlQuery;
    urlQuery.addQueryItem(u"query"_s, QString::fromUtf8(QUrl::toPercentEncoding(query)));
    urlQuery.addQueryItem(u"include_adult"_s, u"false"_s);
    url.setQuery(urlQuery);
    auto *reply = m_network->get(tmdbRequest(url));
    connect(reply, &QNetworkReply::finished, this, [reply, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        QVariantList shows;
        const auto results = QJsonDocument::fromJson(reply->readAll()).object().value(u"results"_s).toArray();
        for (const auto &item : results) {
            const auto show = item.toObject();
            shows.append(QVariantMap{
                {u"id"_s, show.value(u"id"_s).toInt()},
                {u"name"_s, show.value(u"name"_s).toString()},
                {u"year"_s, show.value(u"first_air_date"_s).toString().left(4)},
            });
        }
        callback(true, shows);
    });
}

void PosterStore::tmdbPosters(int showId, const QString &name, const QString &year, const SearchCallback &callback)
{
    QUrl url(u"https://api.themoviedb.org/3/tv/%1/images"_s.arg(showId));
    QUrlQuery urlQuery;
    // posters in English and the ones without any text
    urlQuery.addQueryItem(u"include_image_language"_s, u"en,null"_s);
    url.setQuery(urlQuery);
    auto *reply = m_network->get(tmdbRequest(url));
    connect(reply, &QNetworkReply::finished, this, [reply, name, year, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        QVariantList posters;
        const auto images = QJsonDocument::fromJson(reply->readAll()).object().value(u"posters"_s).toArray();
        for (const auto &item : images) {
            const auto file = item.toObject().value(u"file_path"_s).toString();
            if (file.isEmpty()) {
                continue;
            }
            posters.append(QVariantMap{
                {u"source"_s, u"TMDB"_s},
                {u"name"_s, name},
                {u"year"_s, year},
                {u"thumb"_s, QString(u"https://image.tmdb.org/t/p/w342"_s + file)},
                {u"image"_s, QString(u"https://image.tmdb.org/t/p/w780"_s + file)},
            });
            if (posters.size() >= MAX_POSTERS_PER_SHOW) {
                break;
            }
        }
        callback(true, posters);
    });
}

// "Change poster…": the shows matching the name on AniList and TVmaze, then every poster TVmaze
// has for the best matches, then (with a key) TMDB's. The list is sent again each time more
// arrive, so the first choices show at once and the window never waits for the slowest source.
void PosterStore::searchCandidates(const QString &path, const QString &query, const QString &category)
{
    const int serial = ++m_searchSerial;
    const bool anime = isAnimeCategory(category);
    const auto first = anime ? Source::AniList : Source::TVmaze;
    const auto second = anime ? Source::TVmaze : Source::AniList;

    auto candidates = std::make_shared<QVariantList>();
    auto seenImages = std::make_shared<QSet<QString>>();
    auto pending = std::make_shared<int>(0);

    const auto add = [candidates, seenImages](const QVariantList &more) {
        for (const auto &item : more) {
            const auto image = item.toMap().value(u"image"_s).toString();
            if (image.isEmpty() || seenImages->contains(image)) {
                continue;
            }
            seenImages->insert(image);
            candidates->append(item);
        }
    };
    const auto publish = [this, serial, path, candidates, pending]() {
        if (serial == m_searchSerial) {
            Q_EMIT candidatesReady(path, *candidates, *pending == 0);
        }
    };
    // one more source finished
    const auto done = [pending, publish, add](const QVariantList &more) {
        add(more);
        --*pending;
        publish();
    };

    // TMDB, when a key is set: the best two matching shows, all their posters
    if (hasTmdbKey()) {
        ++*pending;
        tmdbShows(query, [this, pending, done](bool, const QVariantList &shows) {
            for (const auto &item : shows.mid(0, 2)) {
                const auto show = item.toMap();
                ++*pending;
                tmdbPosters(show.value(u"id"_s).toInt(), show.value(u"name"_s).toString(), show.value(u"year"_s).toString(),
                            [done](bool, const QVariantList &posters) {
                                done(posters);
                            });
            }
            done({});
        });
    }

    ++*pending;
    search(first, query, [=, this](bool, const QVariantList &firstCandidates) {
        search(second, query, [=, this](bool, const QVariantList &secondCandidates) {
            add(firstCandidates.mid(0, 6));
            add(secondCandidates.mid(0, 4));

            // every poster of the best TVmaze matches, not just their main one
            const auto &tvmazeShows = first == Source::TVmaze ? firstCandidates : secondCandidates;
            for (const auto &item : tvmazeShows.mid(0, 3)) {
                const auto show = item.toMap();
                ++*pending;
                tvmazePosters(show.value(u"id"_s).toInt(), show.value(u"name"_s).toString(), show.value(u"year"_s).toString(),
                              [done](bool, const QVariantList &posters) {
                                  done(posters.mid(0, MAX_POSTERS_PER_SHOW));
                              });
            }
            done({});
        });
    });
}

void PosterStore::choosePoster(const QString &path, const QVariantMap &candidate)
{
    download(path, candidate.value(u"image"_s).toUrl(), [=, this](const QString &file) {
        if (file.isEmpty()) {
            return;
        }
        removeStoredFile(path);
        setEntry(path,
                 QJsonObject{
                     {u"status"_s, u"matched"_s},
                     {u"file"_s, file},
                     {u"source"_s, candidate.value(u"source"_s).toString()},
                     {u"matchedName"_s, candidate.value(u"name"_s).toString()},
                     {u"year"_s, candidate.value(u"year"_s).toString()},
                     {u"userChoice"_s, true},
                 });
    });
}

void PosterStore::requestFrames(const QString &path, const QString &videoPath)
{
    // frames are written to the app's cache folder, the video is only read
    const auto folder = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/haruna/poster-frames"_s;
    const auto prefix = key(path);
    QPointer self(this);
    QThreadPool::globalInstance()->start([self, path, videoPath, folder, prefix]() {
        QStringList frames;
        QDir().mkpath(folder);
        FrameDecoder decoder(videoPath, nullptr);
        // before seeking, a frame has to be decoded
        if (decoder.getInitialized() && decoder.decodeVideoFrame()) {
            const int duration = decoder.getDuration();
            for (int i = 0; i < FRAME_COUNT; ++i) {
                QImage image;
                // spread over the episode, skipping intro and credits; move on a bit if the frame is nearly black
                for (int attempt = 0; attempt < 4; ++attempt) {
                    const int percent = 12 + i * 13 + attempt * 2;
                    decoder.seek(duration * percent / 100);
                    decoder.getScaledVideoFrame(960, true, image);
                    if (brightness(image) > 35) {
                        break;
                    }
                }
                if (image.isNull()) {
                    continue;
                }
                const auto file = u"%1/%2-%3.jpg"_s.arg(folder, prefix, QString::number(i));
                if (image.save(file, "JPG", 90)) {
                    // the time stamp keeps the image cache from showing frames of an earlier request
                    frames.append(QUrl::fromLocalFile(file).toString() + u"?t="_s + QString::number(QDateTime::currentMSecsSinceEpoch()));
                }
            }
        }
        QMetaObject::invokeMethod(qApp, [self, path, frames]() {
            if (self) {
                Q_EMIT self->framesReady(path, frames);
            }
        });
    });
}

void PosterStore::chooseFrame(const QString &path, const QString &frameUrl)
{
    auto url = QUrl(frameUrl);
    url.setQuery(QString{});
    useLocalImage(path, url.toLocalFile(), u"frame"_s);
}

bool PosterStore::chooseOwnImage(const QString &path, const QUrl &imageUrl)
{
    return useLocalImage(path, imageUrl.toLocalFile(), u"own"_s);
}

bool PosterStore::useLocalImage(const QString &path, const QString &sourceFile, const QString &source)
{
    // must be an image Qt can show
    const auto format = QImageReader(sourceFile).format().toLower();
    if (sourceFile.isEmpty() || format.isEmpty()) {
        return false;
    }
    auto suffix = QFileInfo(sourceFile).suffix().toLower();
    if (suffix.isEmpty()) {
        suffix = QString::fromLatin1(format);
    }
    // the copy goes into the app's data folder, the original is only read
    const auto file = u"%1-%2.%3"_s.arg(key(path), QString::number(QDateTime::currentMSecsSinceEpoch(), 36), suffix);
    const auto folder = dataDir() + u"/posters"_s;
    QDir().mkpath(folder);
    if (!QFile::copy(sourceFile, folder + u'/' + file)) {
        return false;
    }
    // a copy of a read-only file would be read-only too
    QFile::setPermissions(folder + u'/' + file, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther);
    removeStoredFile(path);
    setEntry(path,
             QJsonObject{
                 {u"status"_s, u"matched"_s},
                 {u"file"_s, file},
                 {u"source"_s, source},
                 {u"userChoice"_s, true},
             });
    return true;
}

void PosterStore::resetPoster(const QString &path, const QString &name, const QString &category)
{
    removeStoredFile(path);
    m_entries.remove(path);
    save();
    m_revision++;
    Q_EMIT revisionChanged();
    ensurePosters({QVariantMap{{u"path"_s, path}, {u"name"_s, name}, {u"category"_s, category}}});
}

void PosterStore::removeStoredFile(const QString &path)
{
    const auto file = m_entries.value(path).toObject().value(u"file"_s).toString();
    if (!file.isEmpty()) {
        // only ever a file inside the app's own posters folder
        QFile::remove(dataDir() + u"/posters/"_s + QFileInfo(file).fileName());
    }
}

void PosterStore::setEntry(const QString &path, const QJsonObject &entry)
{
    m_entries.insert(path, entry);
    save();
    m_revision++;
    Q_EMIT revisionChanged();
}

void PosterStore::load()
{
    QFile file(dataDir() + u"/posters.json"_s);
    if (file.open(QIODevice::ReadOnly)) {
        m_entries = QJsonDocument::fromJson(file.readAll()).object();
    }
}

void PosterStore::save() const
{
    QDir().mkpath(dataDir());
    QSaveFile file(dataDir() + u"/posters.json"_s);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(m_entries).toJson(QJsonDocument::Indented));
        file.commit();
    }
}

#include "moc_posterstore.cpp"
