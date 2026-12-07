/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "movieinfo.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThreadPool>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>

#include "framedecoder.h"
#include "librarysettings.h"

using namespace Qt::StringLiterals;

namespace
{
// a lookup that found nothing is tried again after this long
constexpr qint64 RETRY_AFTER_MS = qint64(7) * 24 * 60 * 60 * 1000;
constexpr int CAST_COUNT = 8;
constexpr int DESCRIPTION_LENGTH = 460;
// counted up when the lookup got better: what found nothing before is looked up again
constexpr int LOOKUP_VERSION = 1;

QNetworkRequest makeRequest(const QUrl &url)
{
    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, u"thegallery-library/1.0"_s);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setTransferTimeout(20000);
    return request;
}

QString md5(const QString &text)
{
    return QString::fromLatin1(QCryptographicHash::hash(text.toUtf8(), QCryptographicHash::Md5).toHex());
}

// "The Mummy: Tomb of the Dragon Emperor" and "the mummy tomb of the dragon emperor" are the same
QString normalized(const QString &text)
{
    static const QRegularExpression notWord(u"[^\\p{L}\\p{N}]+"_s);
    auto result = text.toLower();
    result.replace(u'&', u" and "_s);
    result.replace(notWord, u" "_s);
    return result.simplified();
}

// the first sentences of text, as many as fit
QString shortened(QString text)
{
    text = text.simplified();
    if (text.size() <= DESCRIPTION_LENGTH) {
        return text;
    }
    const auto end = text.lastIndexOf(u". "_s, DESCRIPTION_LENGTH);
    if (end > DESCRIPTION_LENGTH / 3) {
        return text.left(end + 1);
    }
    return text.left(text.lastIndexOf(u' ', DESCRIPTION_LENGTH)) + u"…"_s;
}

// "science fiction film" -> "Science fiction"
QString genreName(QString label)
{
    static const QRegularExpression film(u"\\s+(film|movie)s?$"_s, QRegularExpression::CaseInsensitiveOption);
    label.remove(film);
    label = label.trimmed();
    if (!label.isEmpty()) {
        label[0] = label.at(0).toUpper();
    }
    return label;
}

// the values of a property of a Wikidata item
QJsonArray claimsOf(const QJsonObject &entity, const QString &property)
{
    return entity.value(u"claims"_s).toObject().value(property).toArray();
}

QJsonValue valueOf(const QJsonValue &claim)
{
    return claim.toObject().value(u"mainsnak"_s).toObject().value(u"datavalue"_s).toObject().value(u"value"_s);
}

QString labelOf(const QJsonObject &entity)
{
    return entity.value(u"labels"_s).toObject().value(u"en"_s).toObject().value(u"value"_s).toString();
}

// "Sigourney Weaver (actress)" and "sigourney weaver" are the same person
QString personKey(QString name)
{
    static const QRegularExpression brackets(u"\\s*\\([^)]*\\)\\s*$"_s);
    name.remove(brackets);
    return normalized(name);
}

// The names after "starring =" in the box at the top of a film's article, in their order.
QStringList starringOf(const QString &wikitext)
{
    static const QRegularExpression field(u"\\|\\s*starring\\s*=(.*?)(?=\\n\\s*\\|\\s*[a-z_ ]+\\s*=|\\n\\}\\})"_s,
                                          QRegularExpression::CaseInsensitiveOption | QRegularExpression::DotMatchesEverythingOption);
    const auto match = field.match(wikitext);
    if (!match.hasMatch()) {
        return {};
    }
    auto text = match.captured(1);
    static const QRegularExpression comment(u"<!--.*?-->|<ref[^>]*/>|<ref.*?</ref>"_s, QRegularExpression::DotMatchesEverythingOption);
    text.remove(comment);
    QStringList names;
    // one per line, "* [[Name (actor)|Name]]" or "* Name", or separated by <br>
    static const QRegularExpression separator(u"\\n|<br\\s*/?>"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression link(u"\\[\\[([^\\]|]+)(?:\\|[^\\]]*)?\\]\\]"_s);
    static const QRegularExpression markup(u"\\{\\{[^{}|]*\\||\\}\\}|^[\\s*|]+|'{2,}"_s);
    const auto lines = text.split(separator, Qt::SkipEmptyParts);
    for (auto line : lines) {
        const auto linked = link.match(line);
        if (linked.hasMatch()) {
            line = linked.captured(1);
        } else {
            line.remove(markup);
        }
        const auto key = personKey(line.trimmed());
        if (!key.isEmpty() && key.size() < 60 && !names.contains(key)) {
            names.append(key);
        }
    }
    return names;
}

QNetworkRequest wikidataEntities(const QStringList &ids, const QString &props)
{
    QUrl url(u"https://www.wikidata.org/w/api.php"_s);
    QUrlQuery query;
    query.addQueryItem(u"action"_s, u"wbgetentities"_s);
    query.addQueryItem(u"format"_s, u"json"_s);
    query.addQueryItem(u"ids"_s, ids.join(u'|'));
    query.addQueryItem(u"props"_s, props);
    query.addQueryItem(u"languages"_s, u"en"_s);
    query.addQueryItem(u"sitefilter"_s, u"enwiki"_s);
    url.setQuery(query);
    return makeRequest(url);
}
}

MovieInfo *MovieInfo::instance()
{
    static MovieInfo info;
    return &info;
}

MovieInfo *MovieInfo::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

MovieInfo::MovieInfo()
    : m_network(new QNetworkAccessManager(this))
{
}

int MovieInfo::revision() const
{
    return m_revision;
}

void MovieInfo::bump()
{
    m_revision++;
    Q_EMIT revisionChanged();
}

QString MovieInfo::folder()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/movie-info"_s;
}

QString MovieInfo::fileOf(const QString &path)
{
    return folder() + u'/' + md5(path) + u".json"_s;
}

bool MovieInfo::hasTmdbKey()
{
    return !LibrarySettings::tmdbApiKey().trimmed().isEmpty();
}

QJsonObject MovieInfo::stored(const QString &path)
{
    const auto known = m_infos.constFind(path);
    if (known != m_infos.constEnd()) {
        return known.value();
    }
    QJsonObject info;
    QFile file(fileOf(path));
    if (file.open(QIODevice::ReadOnly)) {
        info = QJsonDocument::fromJson(file.readAll()).object();
    }
    m_infos.insert(path, info);
    return info;
}

void MovieInfo::store(const QString &path, const QJsonObject &info)
{
    m_infos.insert(path, info);
    QDir().mkpath(folder());
    QSaveFile file(fileOf(path));
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(info).toJson(QJsonDocument::Indented));
        file.commit();
    }
    bump();
}

QVariantMap MovieInfo::infoFor(const QString &path)
{
    const auto info = stored(path);
    auto map = info.toVariantMap();
    QVariantList cast;
    const auto members = info.value(u"cast"_s).toArray();
    for (const auto &item : members) {
        const auto member = item.toObject();
        const auto photo = member.value(u"photoFile"_s).toString();
        cast.append(QVariantMap{
            {u"name"_s, member.value(u"name"_s).toString()},
            {u"character"_s, member.value(u"character"_s).toString()},
            {u"link"_s, member.value(u"link"_s).toString()},
            {u"photo"_s, photo.isEmpty() ? QString() : QUrl::fromLocalFile(folder() + u"/cast/"_s + photo).toString()},
        });
    }
    map.insert(u"cast"_s, cast);
    if (m_loading.contains(path)) {
        map.insert(u"state"_s, u"loading"_s);
    }
    return map;
}

void MovieInfo::request(const QString &path, const QString &name, const QString &year)
{
    if (path.isEmpty()) {
        return;
    }
    const auto info = stored(path);
    if (info.value(u"seconds"_s).toInt() <= 0) {
        readDuration(path);
    }
    if (m_loading.contains(path) || name.trimmed().isEmpty()) {
        return;
    }
    const auto state = info.value(u"state"_s).toString();
    const auto source = info.value(u"source"_s).toString();
    // (with a key that was not there before, TMDB is asked: it knows more)
    const bool betterSource = hasTmdbKey() && source != u"TMDB"_s && !info.value(u"triedTmdb"_s).toBool();
    if (state == u"ready"_s && !betterSource) {
        fetchPhotos(path);
        return;
    }
    if (state == u"none"_s && !betterSource && info.value(u"version"_s).toInt() >= LOOKUP_VERSION
        && QDateTime::currentMSecsSinceEpoch() - qint64(info.value(u"checked"_s).toDouble()) < RETRY_AFTER_MS) {
        return;
    }
    m_loading.insert(path);
    bump();
    Job job{path, name.trimmed(), year.trimmed(), {}, {}};
    if (hasTmdbKey()) {
        tmdbSearch(job);
    } else {
        wikipediaSearch(job);
    }
}

void MovieInfo::readDuration(const QString &path)
{
    if (m_measuring.contains(path)) {
        return;
    }
    m_measuring.insert(path);
    QPointer self(this);
    QThreadPool::globalInstance()->start([self, path]() {
        // (the file is only opened to read how long it is)
        int seconds = 0;
        if (QFileInfo(path).isFile()) {
            FrameDecoder decoder(path, nullptr);
            if (decoder.getInitialized()) {
                seconds = decoder.getDuration();
            }
        }
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [self, path, seconds]() {
                if (!self) {
                    return;
                }
                if (seconds > 0) {
                    auto info = self->stored(path);
                    info.insert(u"seconds"_s, seconds);
                    self->store(path, info);
                }
                // (a file that can't be read now is tried again when the page is opened again)
                self->m_measuring.remove(path);
            },
            Qt::QueuedConnection);
    });
}

void MovieInfo::getJson(const QNetworkRequest &request, const Reply &callback)
{
    auto *reply = m_network->get(request);
    connect(reply, &QNetworkReply::finished, this, [reply, callback]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            callback(false, {});
            return;
        }
        callback(true, QJsonDocument::fromJson(reply->readAll()).object());
    });
}

void MovieInfo::finish(const Job &job, const QString &state)
{
    m_loading.remove(job.path);
    if (state.isEmpty()) {
        // no answer (offline?): nothing is remembered, the next time the page is opened asks again
        bump();
        return;
    }
    auto info = job.info;
    // what was known before stays when nothing new was found
    const auto before = stored(job.path);
    if (state == u"none"_s && before.value(u"state"_s).toString() == u"ready"_s) {
        info = before;
    } else {
        info.insert(u"state"_s, state);
    }
    if (before.contains(u"seconds"_s)) {
        info.insert(u"seconds"_s, before.value(u"seconds"_s));
    }
    info.insert(u"checked"_s, double(QDateTime::currentMSecsSinceEpoch()));
    info.insert(u"version"_s, LOOKUP_VERSION);
    if (hasTmdbKey()) {
        info.insert(u"triedTmdb"_s, true);
    }
    store(job.path, info);
    fetchPhotos(job.path);
}

// ---- TMDB (with a key) ----

QNetworkRequest MovieInfo::tmdbRequest(QUrl url) const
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

void MovieInfo::tmdbSearch(const Job &job)
{
    QUrl url(u"https://api.themoviedb.org/3/search/movie"_s);
    QUrlQuery query;
    query.addQueryItem(u"query"_s, QString::fromUtf8(QUrl::toPercentEncoding(job.name)));
    if (!job.year.isEmpty()) {
        query.addQueryItem(u"year"_s, job.year);
    }
    url.setQuery(query);
    getJson(tmdbRequest(url), [this, job](bool ok, const QJsonObject &json) {
        const auto results = json.value(u"results"_s).toArray();
        if (!ok || results.isEmpty()) {
            // (a wrong key, or TMDB does not know it: the free sources are asked)
            wikipediaSearch(job);
            return;
        }
        int best = 0;
        for (int i = 0; i < results.size(); ++i) {
            const auto movie = results.at(i).toObject();
            if (normalized(movie.value(u"title"_s).toString()) == normalized(job.name)
                || normalized(movie.value(u"original_title"_s).toString()) == normalized(job.name)) {
                best = i;
                break;
            }
        }
        tmdbDetails(job, results.at(best).toObject().value(u"id"_s).toInt());
    });
}

void MovieInfo::tmdbDetails(const Job &job, int id)
{
    QUrl url(u"https://api.themoviedb.org/3/movie/%1"_s.arg(id));
    QUrlQuery query;
    query.addQueryItem(u"append_to_response"_s, u"credits"_s);
    url.setQuery(query);
    getJson(tmdbRequest(url), [this, job, id](bool ok, const QJsonObject &movie) {
        if (!ok || movie.isEmpty()) {
            wikipediaSearch(job);
            return;
        }
        auto filled = job;
        QJsonObject info{{u"source"_s, u"TMDB"_s}};
        info.insert(u"description"_s, shortened(movie.value(u"overview"_s).toString()));
        info.insert(u"runtime"_s, movie.value(u"runtime"_s).toInt());
        info.insert(u"year"_s, movie.value(u"release_date"_s).toString().left(4));
        QJsonArray genres;
        const auto genreList = movie.value(u"genres"_s).toArray();
        for (const auto &genre : genreList) {
            if (genres.size() < 3) {
                genres.append(genre.toObject().value(u"name"_s).toString());
            }
        }
        info.insert(u"genres"_s, genres);
        const auto imdb = movie.value(u"imdb_id"_s).toString();
        info.insert(u"imdb"_s, imdb.startsWith(u"tt"_s) ? u"https://www.imdb.com/title/%1/"_s.arg(imdb) : QString());
        info.insert(u"page"_s, u"https://www.themoviedb.org/movie/%1"_s.arg(id));

        auto people = movie.value(u"credits"_s).toObject().value(u"cast"_s).toArray().toVariantList();
        std::stable_sort(people.begin(), people.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value(u"order"_s).toInt() < b.toMap().value(u"order"_s).toInt();
        });
        QJsonArray cast;
        for (const auto &item : std::as_const(people)) {
            if (cast.size() >= CAST_COUNT) {
                break;
            }
            const auto person = item.toMap();
            const auto photo = person.value(u"profile_path"_s).toString();
            cast.append(QJsonObject{
                {u"name"_s, person.value(u"name"_s).toString()},
                {u"character"_s, person.value(u"character"_s).toString()},
                {u"tmdb"_s, person.value(u"id"_s).toInt()},
                {u"link"_s, u"https://www.themoviedb.org/person/%1"_s.arg(person.value(u"id"_s).toInt())},
                {u"photoUrl"_s, photo.isEmpty() ? QString() : u"https://image.tmdb.org/t/p/w185"_s + photo},
            });
        }
        info.insert(u"cast"_s, cast);
        filled.info = info;
        finish(filled, u"ready"_s);

        // each actor's IMDb page, where TMDB knows it (until then the link is their TMDB page)
        for (const auto &item : std::as_const(cast)) {
            const int person = item.toObject().value(u"tmdb"_s).toInt();
            const auto path = job.path;
            getJson(tmdbRequest(QUrl(u"https://api.themoviedb.org/3/person/%1/external_ids"_s.arg(person))),
                    [this, path, person](bool ok, const QJsonObject &ids) {
                        const auto imdb = ids.value(u"imdb_id"_s).toString();
                        if (!ok || !imdb.startsWith(u"nm"_s)) {
                            return;
                        }
                        auto info = stored(path);
                        auto cast = info.value(u"cast"_s).toArray();
                        for (int i = 0; i < cast.size(); ++i) {
                            auto member = cast.at(i).toObject();
                            if (member.value(u"tmdb"_s).toInt() == person) {
                                member.insert(u"link"_s, u"https://www.imdb.com/name/%1/"_s.arg(imdb));
                                cast.replace(i, member);
                            }
                        }
                        info.insert(u"cast"_s, cast);
                        store(path, info);
                    });
        }
    });
}

// ---- Wikipedia and Wikidata (no key) ----

void MovieInfo::wikipediaSearch(const Job &job)
{
    QUrl url(u"https://en.wikipedia.org/w/api.php"_s);
    QUrlQuery query;
    query.addQueryItem(u"action"_s, u"query"_s);
    query.addQueryItem(u"format"_s, u"json"_s);
    query.addQueryItem(u"generator"_s, u"search"_s);
    query.addQueryItem(u"gsrsearch"_s, QString::fromUtf8(QUrl::toPercentEncoding(job.name + u' ' + job.year + u" film"_s)));
    query.addQueryItem(u"gsrlimit"_s, u"6"_s);
    query.addQueryItem(u"prop"_s, u"pageprops|extracts|description"_s);
    query.addQueryItem(u"ppprop"_s, u"wikibase_item"_s);
    query.addQueryItem(u"exintro"_s, u"1"_s);
    query.addQueryItem(u"explaintext"_s, u"1"_s);
    query.addQueryItem(u"exlimit"_s, u"6"_s);
    url.setQuery(query);
    getJson(makeRequest(url), [this, job](bool ok, const QJsonObject &json) {
        if (!ok) {
            finish(job, {});
            return;
        }
        const auto pages = json.value(u"query"_s).toObject().value(u"pages"_s).toObject();
        static const QRegularExpression suffix(u"\\s*\\(((19|20)\\d{2})?[^)]*film[^)]*\\)\\s*$"_s);
        static const QRegularExpression aFilm(u"\\b(film|movie)\\b(?! (series|franchise|director|producer|actor|score|soundtrack))"_s,
                                              QRegularExpression::CaseInsensitiveOption);
        // the page that is the film: of its name, best of its year too; else the first result when its year is right
        QJsonObject best;
        int bestScore = 0;
        int bestIndex = 0;
        for (const auto &item : pages) {
            const auto page = item.toObject();
            const auto description = page.value(u"description"_s).toString();
            if (!description.isEmpty() && !aFilm.match(description).hasMatch()) {
                continue;
            }
            auto title = page.value(u"title"_s).toString();
            const auto match = suffix.match(title);
            QString years = description;
            if (match.hasMatch()) {
                years += u' ' + match.captured(1);
                title = title.left(match.capturedStart());
            }
            const int index = page.value(u"index"_s).toInt();
            const bool sameName = normalized(title) == normalized(job.name);
            const bool sameYear = !job.year.isEmpty() && years.contains(job.year);
            int score = (sameName ? 4 : 0) + (sameYear ? 2 : 0);
            if (!sameName && !(sameYear && index == 1)) {
                score = 0;
            }
            if (score > bestScore || (score == bestScore && score > 0 && index < bestIndex)) {
                best = page;
                bestScore = score;
                bestIndex = index;
            }
        }
        if (bestScore == 0) {
            finish(job, u"none"_s);
            return;
        }
        auto filled = job;
        filled.info = QJsonObject{
            {u"source"_s, u"Wikipedia"_s},
            {u"description"_s, shortened(best.value(u"extract"_s).toString())},
            {u"page"_s, u"https://en.wikipedia.org/?curid=%1"_s.arg(best.value(u"pageid"_s).toInt())},
        };
        const auto item = best.value(u"pageprops"_s).toObject().value(u"wikibase_item"_s).toString();
        if (item.isEmpty()) {
            finish(filled, u"ready"_s);
            return;
        }
        // Who stars in it, in the order of the article's box: Wikidata lists the cast in no
        // particular order, and the leads should come first.
        QUrl article(u"https://en.wikipedia.org/w/api.php"_s);
        QUrlQuery articleQuery;
        articleQuery.addQueryItem(u"action"_s, u"query"_s);
        articleQuery.addQueryItem(u"format"_s, u"json"_s);
        articleQuery.addQueryItem(u"formatversion"_s, u"2"_s);
        articleQuery.addQueryItem(u"prop"_s, u"revisions"_s);
        articleQuery.addQueryItem(u"rvprop"_s, u"content"_s);
        articleQuery.addQueryItem(u"rvslots"_s, u"main"_s);
        articleQuery.addQueryItem(u"rvsection"_s, u"0"_s);
        articleQuery.addQueryItem(u"pageids"_s, QString::number(best.value(u"pageid"_s).toInt()));
        article.setQuery(articleQuery);
        getJson(makeRequest(article), [this, filled, item](bool, const QJsonObject &json) {
            const auto text = json.value(u"query"_s).toObject().value(u"pages"_s).toArray().first().toObject()
                                  .value(u"revisions"_s).toArray().first().toObject()
                                  .value(u"slots"_s).toObject().value(u"main"_s).toObject().value(u"content"_s).toString();
            auto job = filled;
            job.starring = starringOf(text);
            wikidataMovie(job, item);
        });
    });
}

void MovieInfo::wikidataMovie(const Job &job, const QString &item)
{
    getJson(wikidataEntities({item}, u"claims"_s), [this, job, item](bool ok, const QJsonObject &json) {
        const auto movie = json.value(u"entities"_s).toObject().value(item).toObject();
        if (!ok || movie.isEmpty()) {
            // the description alone
            finish(job, u"ready"_s);
            return;
        }
        auto filled = job;
        // runtime (P2047), in minutes
        for (const auto &claim : claimsOf(movie, u"P2047"_s)) {
            const auto value = valueOf(claim).toObject();
            double amount = value.value(u"amount"_s).toString().toDouble();
            const auto unit = value.value(u"unit"_s).toString();
            if (unit.endsWith(u"Q11574"_s)) {
                amount /= 60;
            } else if (unit.endsWith(u"Q25235"_s)) {
                amount *= 60;
            }
            if (amount > 0) {
                filled.info.insert(u"runtime"_s, qRound(amount));
                break;
            }
        }
        // IMDb id (P345)
        const auto imdb = valueOf(claimsOf(movie, u"P345"_s).first()).toString();
        if (imdb.startsWith(u"tt"_s)) {
            filled.info.insert(u"imdb"_s, u"https://www.imdb.com/title/%1/"_s.arg(imdb));
        }
        // first shown (P577): the earliest year
        QString year;
        for (const auto &claim : claimsOf(movie, u"P577"_s)) {
            const auto found = valueOf(claim).toObject().value(u"time"_s).toString().mid(1, 4);
            if (found.size() == 4 && (year.isEmpty() || found < year)) {
                year = found;
            }
        }
        filled.info.insert(u"year"_s, year);
        // genres (P136)
        QStringList genres;
        for (const auto &claim : claimsOf(movie, u"P136"_s)) {
            const auto id = valueOf(claim).toObject().value(u"id"_s).toString();
            if (!id.isEmpty() && genres.size() < 3) {
                genres.append(id);
            }
        }
        // cast (P161), each with the character played (P453, or its name alone: P4633)
        QList<QPair<QString, QString>> cast;
        QStringList roleNames;
        for (const auto &claim : claimsOf(movie, u"P161"_s)) {
            const auto id = valueOf(claim).toObject().value(u"id"_s).toString();
            if (id.isEmpty() || cast.size() >= 40) {
                continue;
            }
            const auto qualifiers = claim.toObject().value(u"qualifiers"_s).toObject();
            const auto role = qualifiers.value(u"P453"_s).toArray().first().toObject().value(u"datavalue"_s).toObject().value(u"value"_s).toObject().value(u"id"_s).toString();
            const auto roleName = qualifiers.value(u"P4633"_s).toArray().first().toObject().value(u"datavalue"_s).toObject().value(u"value"_s).toString();
            cast.append({id, role});
            roleNames.append(roleName);
        }
        if (genres.isEmpty() && cast.isEmpty()) {
            finish(filled, u"ready"_s);
            return;
        }
        wikidataPeople(filled, genres, cast, roleNames);
    });
}

void MovieInfo::wikidataPeople(const Job &job, const QStringList &genres, const QList<QPair<QString, QString>> &cast, const QStringList &roleNames)
{
    // 1: the names of the genres and of everyone in the cast
    QStringList ids = genres;
    for (const auto &member : cast) {
        ids.append(member.first);
    }
    ids.removeDuplicates();
    getJson(wikidataEntities(ids, u"labels|sitelinks"_s), [=, this](bool ok, const QJsonObject &json) {
        auto filled = job;
        if (!ok) {
            finish(filled, u"ready"_s);
            return;
        }
        const auto entities = json.value(u"entities"_s).toObject();
        QJsonArray genreNames;
        for (const auto &id : genres) {
            const auto name = genreName(labelOf(entities.value(id).toObject()));
            if (!name.isEmpty() && !genreNames.contains(name)) {
                genreNames.append(name);
            }
        }
        filled.info.insert(u"genres"_s, genreNames);

        // the ones the article says star in it first, in its order; then the others as listed
        struct Member {
            QString id;
            QString role;
            QString roleName;
            QString name;
            QString article;
            int rank;
        };
        QList<Member> members;
        for (int i = 0; i < cast.size(); ++i) {
            const auto person = entities.value(cast.at(i).first).toObject();
            Member member{cast.at(i).first, cast.at(i).second, roleNames.value(i), labelOf(person),
                          person.value(u"sitelinks"_s).toObject().value(u"enwiki"_s).toObject().value(u"title"_s).toString(), 0};
            if (member.name.isEmpty()) {
                continue;
            }
            int starring = job.starring.indexOf(personKey(member.name));
            if (starring < 0 && !member.article.isEmpty()) {
                starring = job.starring.indexOf(personKey(member.article));
            }
            member.rank = starring >= 0 ? starring : 1000 + i;
            members.append(member);
        }
        std::stable_sort(members.begin(), members.end(), [](const Member &a, const Member &b) {
            return a.rank < b.rank;
        });
        if (members.size() > CAST_COUNT) {
            members.resize(CAST_COUNT);
        }
        if (members.isEmpty()) {
            finish(filled, u"ready"_s);
            return;
        }

        // 2: of those: their picture and IMDb id, and the names of the characters
        QStringList wanted;
        for (const auto &member : std::as_const(members)) {
            wanted.append(member.id);
            if (!member.role.isEmpty()) {
                wanted.append(member.role);
            }
        }
        wanted.removeDuplicates();
        getJson(wikidataEntities(wanted, u"labels|claims"_s), [=, this](bool, const QJsonObject &details) {
            auto done = filled;
            const auto people = details.value(u"entities"_s).toObject();
            QJsonArray list;
            for (const auto &member : members) {
                const auto person = people.value(member.id).toObject();
                auto character = member.roleName;
                if (character.isEmpty() && !member.role.isEmpty()) {
                    character = labelOf(people.value(member.role).toObject());
                }
                // their IMDb page, else their Wikipedia page, else their Wikidata page
                QString link = u"https://www.wikidata.org/wiki/"_s + member.id;
                const auto imdb = valueOf(claimsOf(person, u"P345"_s).first()).toString();
                if (imdb.startsWith(u"nm"_s)) {
                    link = u"https://www.imdb.com/name/%1/"_s.arg(imdb);
                } else if (!member.article.isEmpty()) {
                    link = u"https://en.wikipedia.org/wiki/"_s + QString::fromUtf8(QUrl::toPercentEncoding(QString(member.article).replace(u' ', u'_')));
                }
                // their picture (P18), small, from Wikimedia Commons
                const auto image = valueOf(claimsOf(person, u"P18"_s).first()).toString();
                QString photo;
                if (!image.isEmpty()) {
                    photo = u"https://commons.wikimedia.org/wiki/Special:FilePath/"_s + QString::fromUtf8(QUrl::toPercentEncoding(image)) + u"?width=200"_s;
                }
                list.append(QJsonObject{
                    {u"name"_s, member.name},
                    {u"character"_s, character},
                    {u"link"_s, link},
                    {u"photoUrl"_s, photo},
                });
            }
            done.info.insert(u"cast"_s, list);
            finish(done, u"ready"_s);
        });
    });
}

void MovieInfo::fetchPhotos(const QString &path)
{
    const auto cast = stored(path).value(u"cast"_s).toArray();
    for (const auto &item : cast) {
        const auto member = item.toObject();
        const auto address = member.value(u"photoUrl"_s).toString();
        if (address.isEmpty() || !address.startsWith(u"https://"_s) || !member.value(u"photoFile"_s).toString().isEmpty()) {
            continue;
        }
        const QString fileName = md5(address) + u".jpg"_s;
        const QString target = folder() + u"/cast/"_s + fileName;
        const auto use = [this, path, address, fileName]() {
            auto info = stored(path);
            auto members = info.value(u"cast"_s).toArray();
            for (int i = 0; i < members.size(); ++i) {
                auto entry = members.at(i).toObject();
                if (entry.value(u"photoUrl"_s).toString() == address) {
                    entry.insert(u"photoFile"_s, fileName);
                    members.replace(i, entry);
                }
            }
            info.insert(u"cast"_s, members);
            store(path, info);
        };
        // (an actor of another movie: the photo is there already)
        if (QFileInfo::exists(target)) {
            use();
            continue;
        }
        auto *reply = m_network->get(makeRequest(QUrl(address)));
        connect(reply, &QNetworkReply::finished, this, [reply, target, use]() {
            reply->deleteLater();
            if (reply->error() != QNetworkReply::NoError) {
                return;
            }
            // kept small and as a JPEG, whatever it was
            QImage image;
            if (!image.loadFromData(reply->readAll())) {
                return;
            }
            if (image.width() > 240) {
                image = image.scaledToWidth(240, Qt::SmoothTransformation);
            }
            QDir().mkpath(QFileInfo(target).absolutePath());
            if (image.convertToFormat(QImage::Format_RGB32).save(target, "JPG", 88)) {
                use();
            }
        });
    }
}

#include "moc_movieinfo.cpp"
