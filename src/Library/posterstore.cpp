/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "posterstore.h"
#include "libraries.h"

#include <QHash>
#include <QMutex>

#include <memory>

#include <QBuffer>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QSet>
#include <QHash>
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
    request.setHeader(QNetworkRequest::UserAgentHeader, u"thegallery-library/1.0"_s);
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
    // the key was entered or removed in the settings
    connect(LibrarySettings::self(), &LibrarySettings::TmdbApiKeyChanged, this, &PosterStore::tmdbKeyChanged);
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
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery"_s;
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

bool PosterStore::isMovieName(const QString &name)
{
    return name.contains(u"movie"_s, Qt::CaseInsensitive) || name.contains(u"film"_s, Qt::CaseInsensitive);
}

namespace
{
// the categories of the current library: what they are known by -> a category of movies
QHash<QString, bool> s_categoryKinds;
QMutex s_categoryKindsMutex;
}

void PosterStore::setCategoryKinds(const QList<Libraries::Folder> &folders)
{
    QMutexLocker locker(&s_categoryKindsMutex);
    s_categoryKinds.clear();
    for (const auto &folder : folders) {
        s_categoryKinds.insert(Libraries::hint(folder), folder.movies);
    }
}

bool PosterStore::isMovieCategory(const QString &category)
{
    {
        // what was chosen for the category when the library was set up
        QMutexLocker locker(&s_categoryKindsMutex);
        const auto kind = s_categoryKinds.constFind(category);
        if (kind != s_categoryKinds.constEnd()) {
            return kind.value();
        }
    }
    return isMovieName(category);
}

namespace
{
// Counts up when the app gets better at finding posters: what was not found by an earlier
// version is looked up once more.
constexpr int LOOKUP_VERSION = 2;

// where the year of a movie is in its file name: "(1999)" if there is one, else the last
// year that is not at the start ("Blade Runner 2049 (2017)", "Mollys Game 2017 HDRip", "2012 (2009)")
QRegularExpressionMatch movieYearMatch(const QString &name)
{
    static const QRegularExpression inBrackets(u"[(\\[]\\s*((19|20)\\d{2})\\s*[)\\]]"_s);
    QRegularExpressionMatch found;
    auto it = inBrackets.globalMatch(name);
    while (it.hasNext()) {
        found = it.next();
    }
    if (found.hasMatch()) {
        return found;
    }
    static const QRegularExpression bare(u"\\b((19|20)\\d{2})\\b"_s);
    it = bare.globalMatch(name);
    while (it.hasNext()) {
        const auto match = it.next();
        if (match.capturedStart() > 0) {
            found = match;
        }
    }
    return found;
}

QString spaced(const QString &fileName)
{
    QString name = fileName;
    name.replace(u'_', u' ');
    if (!name.contains(u' ')) {
        name.replace(u'.', u' ');
    }
    return name;
}
}

QString PosterStore::movieYear(const QString &fileName)
{
    const auto match = movieYearMatch(spaced(fileName));
    return match.hasMatch() ? match.captured(1) : QString{};
}

QString PosterStore::movieName(const QString &fileName)
{
    auto name = spaced(fileName);
    const auto match = movieYearMatch(name);
    if (match.hasMatch()) {
        // what follows the year is about the file: "UNRATED", "1080p WEB-DL", ...
        name = name.left(match.capturedStart());
    }
    // which cut it is ("Saw I UNRATED") is not part of the name
    static const QRegularExpression cut(u"\\b(unrated|uncut|remastered|theatrical( cut)?|extended( cut| edition)?|director'?s cut)\\b"_s,
                                        QRegularExpression::CaseInsensitiveOption);
    QString withoutCut = name;
    withoutCut.remove(cut);
    if (!withoutCut.trimmed().isEmpty()) {
        name = withoutCut;
    }
    const auto cleaned = cleanName(name, true);
    return cleaned.isEmpty() ? fileName : cleaned;
}

QString PosterStore::cleanName(const QString &folderName, bool keepYears)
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
    if (!keepYears && !withoutYear.trimmed().isEmpty()) {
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
    // what is waiting for something that is no title any more is not looked up
    if (!m_jobs.isEmpty()) {
        QSet<QString> wanted;
        for (const auto &item : titles) {
            wanted.insert(item.toMap().value(u"path"_s).toString());
        }
        QQueue<Job> kept;
        for (const auto &job : std::as_const(m_jobs)) {
            if (wanted.contains(job.path)) {
                kept.enqueue(job);
            } else {
                m_queuedPaths.remove(job.path);
            }
        }
        m_jobs = kept;
    }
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
        if (file.isEmpty() && entry.value(u"status"_s).toString() == u"nomatch"_s && entry.value(u"tried"_s).toInt() >= LOOKUP_VERSION) {
            // already looked up, nothing found; "Change poster…" or "Reset" tries again
            // (and so does a version of the app that is better at finding them: once)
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
    if (isMovieCategory(job.category)) {
        startMovieJob(job);
        return;
    }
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
                setEntry(job.path, QJsonObject{{u"status"_s, u"nomatch"_s}, {u"query"_s, query}, {u"tried"_s, LOOKUP_VERSION}});
                finishJob(job, false);
                return;
            }
            // network problem, try again later
            finishJob(job, true);
        });
    });
}

// A movie's poster: TMDB when a key is set, then iTunes, then Wikipedia; the first one that
// has the movie of that name and year. Else the most likely one, marked as doubtful.
void PosterStore::startMovieJob(const Job &job)
{
    // the name and the year come from the file's name
    const auto fileName = QFileInfo(job.path).completeBaseName();
    const auto query = movieName(fileName);
    const auto year = movieYear(fileName);

    // The name as it is, then (asked only when that finds nothing) the name with words that
    // were typed together taken apart: "Fear and Loathingin Las Vegas".
    QStringList queries{query};
    queries.append(unjoinedNames(query));

    struct Source {
        std::function<void(const SearchCallback &)> search;
        QString query;
    };
    auto sources = std::make_shared<QList<Source>>();
    for (const auto &name : std::as_const(queries)) {
        if (hasTmdbKey()) {
            sources->append({[this, name, year](const SearchCallback &callback) {
                                 tmdbMovies(name, year, callback);
                             },
                             name});
        }
        sources->append({[this, name, year](const SearchCallback &callback) {
                             wikipediaMovies(name, year, callback);
                         },
                         name});
        // iTunes allows only about 20 searches a minute: asked for what Wikipedia does not have
        sources->append({[this, name](const SearchCallback &callback) {
                             itunesMovies(name, callback);
                         },
                         name});
    }

    // what the sources before the current one gave
    struct Progress {
        QVariantMap likely;
        bool allOk{true};
    };
    auto progress = std::make_shared<Progress>();
    // asks source number index; holds itself only through the callbacks that are under way
    auto ask = std::make_shared<std::function<void(int)>>();
    std::weak_ptr<std::function<void(int)>> weakAsk = ask;
    *ask = [this, job, query, year, sources, progress, weakAsk](int index) {
        if (index >= sources->size()) {
            if (!progress->likely.isEmpty()) {
                applyAutoMatch(job, progress->likely, u"doubtful"_s);
            } else if (progress->allOk) {
                setEntry(job.path, QJsonObject{{u"status"_s, u"nomatch"_s}, {u"query"_s, query}, {u"tried"_s, LOOKUP_VERSION}});
                finishJob(job, false);
            } else {
                // network problem, try again later
                finishJob(job, true);
            }
            return;
        }
        const auto self = weakAsk.lock();
        const auto asked = sources->at(index).query;
        sources->at(index).search([this, job, query, asked, year, progress, sources, self, index](bool ok, const QVariantList &candidates) {
            if (!ok) {
                progress->allOk = false;
            }
            bool sure = false;
            const int match = movieMatch(candidates, asked, year, &sure);
            if (match >= 0 && sure) {
                applyAutoMatch(job, candidates.at(match).toMap(), u"matched"_s);
                return;
            }
            // (a guess is only taken for the name as it is in the file)
            if (match >= 0 && asked == query && progress->likely.isEmpty()) {
                progress->likely = candidates.at(match).toMap();
            }
            // a likely one was found for the name as it is: the taken apart names are not asked
            if (self) {
                const bool lastOfName = index + 1 >= sources->size() || sources->at(index + 1).query != asked;
                (*self)(lastOfName && !progress->likely.isEmpty() ? int(sources->size()) : index + 1);
            }
        });
    };
    (*ask)(0);
}

// Names with one word that looks like two typed together taken apart: a small word (in, of,
// the, and, ...) at the end or the start of a longer one. "Fear and Loathingin Las Vegas" ->
// "Fear and Loathing in Las Vegas". At most four, the likeliest first.
QStringList PosterStore::unjoinedNames(const QString &name)
{
    static const QStringList small = {u"in"_s, u"of"_s, u"the"_s, u"and"_s, u"to"_s, u"on"_s, u"at"_s, u"for"_s, u"is"_s, u"a"_s, u"an"_s, u"my"_s};
    const auto words = name.split(u' ', Qt::SkipEmptyParts);
    QStringList result;
    const auto add = [&](int index, const QString &first, const QString &second) {
        auto changed = words;
        changed[index] = first + u' ' + second;
        const auto joined = changed.join(u' ');
        if (!result.contains(joined)) {
            result.append(joined);
        }
    };
    // the longest words first: they are the likeliest to be two
    QList<int> order;
    for (int i = 0; i < words.size(); ++i) {
        order.append(i);
    }
    std::stable_sort(order.begin(), order.end(), [&words](int a, int b) {
        return words.at(a).size() > words.at(b).size();
    });
    for (int index : std::as_const(order)) {
        const auto word = words.at(index);
        const auto lower = word.toLower();
        for (const auto &part : small) {
            // what is left must be a word of its own: four letters or more
            if (lower.size() < part.size() + 4) {
                continue;
            }
            if (part.size() >= 2 && lower.endsWith(part)) {
                add(index, word.chopped(part.size()), word.right(part.size()));
            }
            if (lower.startsWith(part) && word.at(0).isUpper() && part.size() >= 2) {
                add(index, word.left(part.size()), word.mid(part.size()));
            }
        }
    }
    if (result.size() > 4) {
        result.resize(4);
    }
    return result;
}

namespace
{
// the words of a movie's name, for comparing: "The Matrix 1" -> matrix, "Clerks II" -> clerks 2,
// "Cowboys & Aliens" -> cowboys and aliens
QStringList movieWords(QString name)
{
    name = name.toLower();
    name.replace(u'&', u" and "_s);
    name.remove(u'\'');
    name.remove(u'’');
    static const QRegularExpression separators(u"[^\\p{L}\\p{N}]+"_s);
    static const QHash<QString, QString> numerals{
        {u"i"_s, u"1"_s},   {u"ii"_s, u"2"_s},   {u"iii"_s, u"3"_s}, {u"iv"_s, u"4"_s}, {u"v"_s, u"5"_s},
        {u"vi"_s, u"6"_s},  {u"vii"_s, u"7"_s},  {u"viii"_s, u"8"_s}, {u"one"_s, u"1"_s}, {u"two"_s, u"2"_s},
        {u"three"_s, u"3"_s},
    };
    QStringList words;
    const auto parts = name.split(separators, Qt::SkipEmptyParts);
    for (const auto &part : parts) {
        if (part == u"the"_s || part == u"a"_s || part == u"an"_s || part.startsWith(u"vol"_s)) {
            continue;
        }
        words.append(numerals.value(part, part));
    }
    // the first of a series: "The Matrix 1", "Saw I"
    if (words.size() > 1 && words.last() == u"1"_s) {
        words.removeLast();
    }
    return words;
}
}

int PosterStore::movieMatch(const QVariantList &candidates, const QString &query, const QString &year, bool *sure)
{
    const auto wanted = movieWords(query);
    const auto wantedJoined = wanted.join(QString{});
    const QSet<QString> wantedSet(wanted.cbegin(), wanted.cend());
    int best = -1;
    int bestScore = 0;
    for (int i = 0; i < candidates.size(); ++i) {
        const auto candidate = candidates.at(i).toMap();
        if (candidate.value(u"image"_s).toString().isEmpty() || wanted.isEmpty()) {
            continue;
        }
        const auto words = movieWords(candidate.value(u"name"_s).toString());
        if (words.isEmpty()) {
            continue;
        }
        const bool exact = words == wanted;
        bool close = false;
        if (!exact) {
            // "The Matrix 2" is close to "The Matrix Reloaded"
            const auto joined = words.join(QString{});
            int common = 0;
            while (common < joined.size() && common < wantedJoined.size() && joined.at(common) == wantedJoined.at(common)) {
                ++common;
            }
            // "Demon Slayer Mugen Train" is "Demon Slayer: Kimetsu no Yaiba - The Movie: Mugen Train",
            // "Indiana Jones Raiders of the Lost Ark" is "Raiders of the Lost Ark"
            const QSet<QString> set(words.cbegin(), words.cend());
            const auto shared = QSet<QString>(set).intersect(wantedSet).size();
            const auto all = QSet<QString>(set).unite(wantedSet).size();
            const auto smaller = std::min(set.size(), wantedSet.size());
            close = (common >= 4 && common >= std::min(joined.size(), wantedJoined.size()) * 0.6) || (smaller >= 2 && shared == smaller)
                || shared >= all * 0.6;
        }
        const auto candidateYear = candidate.value(u"year"_s).toString();
        const bool yearKnown = !year.isEmpty() && !candidateYear.isEmpty();
        const bool sameYear = yearKnown && std::abs(candidateYear.toInt() - year.toInt()) <= 1;

        int score = 0;
        if (exact && (sameYear || year.isEmpty())) {
            score = 5;
        } else if (exact && !yearKnown) {
            score = 4;
        } else if (close && sameYear) {
            score = 3;
        } else if (close && !yearKnown) {
            score = 2;
        } else if (exact) {
            // same name, another year: a remake or the original
            score = 1;
        }
        if (score > bestScore) {
            bestScore = score;
            best = i;
        }
    }
    *sure = bestScore >= 3;
    return best;
}

void PosterStore::tmdbMovies(const QString &query, const QString &year, const SearchCallback &callback)
{
    QUrl url(u"https://api.themoviedb.org/3/search/movie"_s);
    QUrlQuery urlQuery;
    urlQuery.addQueryItem(u"query"_s, QString::fromUtf8(QUrl::toPercentEncoding(query)));
    urlQuery.addQueryItem(u"include_adult"_s, u"false"_s);
    if (!year.isEmpty()) {
        urlQuery.addQueryItem(u"year"_s, year);
    }
    url.setQuery(urlQuery);
    auto *reply = m_network->get(tmdbRequest(url));
    connect(reply, &QNetworkReply::finished, this, [reply, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        QVariantList movies;
        const auto results = QJsonDocument::fromJson(reply->readAll()).object().value(u"results"_s).toArray();
        for (const auto &item : results) {
            const auto movie = item.toObject();
            const auto file = movie.value(u"poster_path"_s).toString();
            if (file.isEmpty()) {
                continue;
            }
            movies.append(QVariantMap{
                {u"source"_s, u"TMDB"_s},
                {u"name"_s, movie.value(u"title"_s).toString()},
                {u"year"_s, movie.value(u"release_date"_s).toString().left(4)},
                {u"thumb"_s, QString(u"https://image.tmdb.org/t/p/w342"_s + file)},
                {u"image"_s, QString(u"https://image.tmdb.org/t/p/w780"_s + file)},
            });
        }
        callback(true, movies);
    });
}

void PosterStore::itunesMovies(const QString &query, const SearchCallback &callback)
{
    QUrl url(u"https://itunes.apple.com/search"_s);
    QUrlQuery urlQuery;
    urlQuery.addQueryItem(u"term"_s, QString::fromUtf8(QUrl::toPercentEncoding(query)));
    urlQuery.addQueryItem(u"media"_s, u"movie"_s);
    urlQuery.addQueryItem(u"entity"_s, u"movie"_s);
    urlQuery.addQueryItem(u"limit"_s, u"12"_s);
    url.setQuery(urlQuery);
    auto *reply = m_network->get(makeRequest(url));
    connect(reply, &QNetworkReply::finished, this, [reply, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        QVariantList movies;
        const auto results = QJsonDocument::fromJson(reply->readAll()).object().value(u"results"_s).toArray();
        for (const auto &item : results) {
            const auto movie = item.toObject();
            // ".../100x100bb.jpg": the same picture in another size by asking for it
            const auto small = movie.value(u"artworkUrl100"_s).toString();
            if (!small.contains(u"100x100bb"_s)) {
                continue;
            }
            auto thumb = small;
            thumb.replace(u"100x100bb"_s, u"240x360bb"_s);
            auto image = small;
            image.replace(u"100x100bb"_s, u"800x1200bb"_s);
            movies.append(QVariantMap{
                {u"source"_s, u"iTunes"_s},
                {u"name"_s, movie.value(u"trackName"_s).toString()},
                {u"year"_s, movie.value(u"releaseDate"_s).toString().left(4)},
                {u"thumb"_s, thumb},
                {u"image"_s, image},
            });
        }
        callback(true, movies);
    });
}

void PosterStore::wikipediaMovies(const QString &query, const QString &year, const SearchCallback &callback)
{
    // the picture of the articles found for "<name> <year> film", which for a film is its poster
    QUrl url(u"https://en.wikipedia.org/w/api.php"_s);
    QUrlQuery urlQuery;
    urlQuery.addQueryItem(u"action"_s, u"query"_s);
    urlQuery.addQueryItem(u"format"_s, u"json"_s);
    urlQuery.addQueryItem(u"generator"_s, u"search"_s);
    urlQuery.addQueryItem(u"gsrsearch"_s, QString::fromUtf8(QUrl::toPercentEncoding(query + u' ' + year + u" film"_s)));
    urlQuery.addQueryItem(u"gsrlimit"_s, u"5"_s);
    urlQuery.addQueryItem(u"prop"_s, u"pageimages|description"_s);
    urlQuery.addQueryItem(u"piprop"_s, u"thumbnail"_s);
    urlQuery.addQueryItem(u"pithumbsize"_s, u"600"_s);
    urlQuery.addQueryItem(u"pilicense"_s, u"any"_s);
    url.setQuery(urlQuery);
    auto *reply = m_network->get(makeRequest(url));
    connect(reply, &QNetworkReply::finished, this, [reply, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        const auto pages = QJsonDocument::fromJson(reply->readAll()).object().value(u"query"_s).toObject().value(u"pages"_s).toObject();
        // in the order of the search's results
        QMap<int, QVariantMap> ordered;
        static const QRegularExpression suffix(u"\\s*\\(((19|20)\\d{2})?[^)]*film[^)]*\\)\\s*$"_s);
        for (const auto &item : pages) {
            const auto page = item.toObject();
            const auto image = page.value(u"thumbnail"_s).toObject().value(u"source"_s).toString();
            if (image.isEmpty()) {
                continue;
            }
            // "Alien (film)", "The Mummy (1999 film)"
            auto name = page.value(u"title"_s).toString();
            const auto match = suffix.match(name);
            QString year;
            if (match.hasMatch()) {
                year = match.captured(1);
                name = name.left(match.capturedStart());
            }
            // "1999 film by the Wachowskis"; a soundtrack, an actor or a series of films is not the film
            const auto description = page.value(u"description"_s).toString();
            static const QRegularExpression aFilm(u"\\b(film|movie)\\b(?! (series|franchise|director|producer|actor|score|soundtrack))"_s,
                                                  QRegularExpression::CaseInsensitiveOption);
            if (!description.isEmpty() && !aFilm.match(description).hasMatch()) {
                continue;
            }
            static const QRegularExpression aYear(u"\\b((19|20)\\d{2})\\b"_s);
            const auto yearMatch = aYear.match(description);
            if (year.isEmpty() && yearMatch.hasMatch()) {
                year = yearMatch.captured(1);
            }
            ordered.insert(page.value(u"index"_s).toInt(),
                           QVariantMap{
                               {u"source"_s, u"Wikipedia"_s},
                               {u"name"_s, name},
                               {u"year"_s, year},
                               {u"thumb"_s, image},
                               {u"image"_s, image},
                           });
        }
        QVariantList movies;
        for (const auto &movie : std::as_const(ordered)) {
            movies.append(movie);
        }
        callback(true, movies);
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
                     {u"query"_s, isMovieCategory(job.category) ? movieName(QFileInfo(job.path).completeBaseName()) : cleanName(job.name)},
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
    if (isMovieCategory(category)) {
        // movies: what each of the movie sources finds for the name (and the year of the file, if any)
        const auto year = movieYear(QFileInfo(path).completeBaseName());
        auto candidates = std::make_shared<QVariantList>();
        auto pending = std::make_shared<int>(hasTmdbKey() ? 3 : 2);
        const auto done = [this, serial, path, candidates, pending](bool, const QVariantList &more) {
            candidates->append(more.mid(0, 8));
            --*pending;
            if (serial == m_searchSerial) {
                Q_EMIT candidatesReady(path, *candidates, *pending == 0);
            }
        };
        if (hasTmdbKey()) {
            tmdbMovies(query, {}, done);
        }
        itunesMovies(query, done);
        wikipediaMovies(query, year, done);
        return;
    }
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
    const auto folder = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/thegallery/poster-frames"_s;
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
