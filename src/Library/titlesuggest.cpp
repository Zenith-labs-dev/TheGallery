/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "titlesuggest.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>
#include <memory>

#include "librarysettings.h"

using namespace Qt::StringLiterals;

namespace
{
constexpr int SUGGESTIONS = 6;

QNetworkRequest makeRequest(const QUrl &url)
{
    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, u"thegallery-library/1.0"_s);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setTransferTimeout(8000);
    return request;
}

QString normalized(const QString &text)
{
    static const QRegularExpression notWord(u"[^\\p{L}\\p{N}]+"_s);
    auto result = text.toLower();
    result.replace(notWord, u" "_s);
    return result.simplified();
}

QString keyOf(const QString &text, bool movies)
{
    return (movies ? u"m:"_s : u"s:"_s) + normalized(text);
}

QUrl wikipedia(const QList<QPair<QString, QString>> &items)
{
    QUrl url(u"https://en.wikipedia.org/w/api.php"_s);
    QUrlQuery query;
    query.addQueryItem(u"action"_s, u"query"_s);
    query.addQueryItem(u"format"_s, u"json"_s);
    query.addQueryItem(u"prop"_s, u"description"_s);
    for (const auto &item : items) {
        query.addQueryItem(item.first, QString::fromUtf8(QUrl::toPercentEncoding(item.second)));
    }
    url.setQuery(query);
    return url;
}
}

TitleSuggest::TitleSuggest(QObject *parent)
    : QObject(parent)
    , m_network(new QNetworkAccessManager(this))
{
}

void TitleSuggest::getJson(const QNetworkRequest &request, const Reply &callback)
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

void TitleSuggest::suggest(const QString &text, bool movies)
{
    const auto typed = text.simplified();
    if (typed.size() < 2) {
        Q_EMIT ready(text, movies, {});
        return;
    }
    const auto known = m_known.constFind(keyOf(typed, movies));
    if (known != m_known.constEnd()) {
        Q_EMIT ready(text, movies, known.value());
        return;
    }
    if (!LibrarySettings::tmdbApiKey().trimmed().isEmpty()) {
        askTmdb(typed, movies);
    } else {
        askWikipedia(typed, movies);
    }
}

void TitleSuggest::finish(const QString &text, bool movies, QList<Found> found)
{
    // what starts with what was typed first, then what has it somewhere, then the rest; each
    // in the order it came
    const auto typed = normalized(text);
    const auto rank = [&typed](const Found &item) {
        const auto title = normalized(item.title);
        return title.startsWith(typed) ? 0 : (title.contains(typed) ? 1 : 2);
    };
    std::stable_sort(found.begin(), found.end(), [&rank](const Found &a, const Found &b) {
        const int ra = rank(a);
        const int rb = rank(b);
        return ra != rb ? ra < rb : a.place < b.place;
    });
    QVariantList titles;
    QStringList seen;
    for (const auto &item : std::as_const(found)) {
        const auto key = normalized(item.title) + u'|' + item.year;
        if (item.title.isEmpty() || seen.contains(key)) {
            continue;
        }
        seen.append(key);
        titles.append(QVariantMap{{u"title"_s, item.title}, {u"year"_s, item.year}});
        if (titles.size() >= SUGGESTIONS) {
            break;
        }
    }
    m_known.insert(keyOf(text, movies), titles);
    Q_EMIT ready(text, movies, titles);
}

// ---- TMDB (with a key) ----

void TitleSuggest::askTmdb(const QString &text, bool movies)
{
    QUrl url(movies ? u"https://api.themoviedb.org/3/search/movie"_s : u"https://api.themoviedb.org/3/search/tv"_s);
    QUrlQuery query;
    query.addQueryItem(u"query"_s, QString::fromUtf8(QUrl::toPercentEncoding(text)));
    const auto key = LibrarySettings::tmdbApiKey().trimmed();
    // a v4 "API read access token" is a long JWT sent as a header, a v3 "API key" goes in the address
    const bool isToken = key.size() > 60;
    if (!isToken) {
        query.addQueryItem(u"api_key"_s, key);
    }
    url.setQuery(query);
    auto request = makeRequest(url);
    request.setRawHeader("Accept", "application/json");
    if (isToken) {
        request.setRawHeader("Authorization", "Bearer " + key.toUtf8());
    }
    getJson(request, [this, text, movies](bool ok, const QJsonObject &json) {
        const auto results = json.value(u"results"_s).toArray();
        if (!ok || results.isEmpty()) {
            // (a wrong key, a spelling TMDB does not forgive: the free way)
            askWikipedia(text, movies);
            return;
        }
        QList<Found> found;
        for (const auto &item : results) {
            const auto entry = item.toObject();
            found.append({entry.value(movies ? u"title"_s : u"name"_s).toString(),
                          entry.value(movies ? u"release_date"_s : u"first_air_date"_s).toString().left(4),
                          int(found.size())});
        }
        finish(text, movies, found);
    });
}

// ---- Wikipedia (no key) ----

QList<TitleSuggest::Found> TitleSuggest::fromPages(const QJsonObject &json, bool movies, int offset)
{
    // "Titanic (1997 film)", described as "1997 film by James Cameron";
    // "Bleach (TV series)", described as "Japanese anime television series"
    static const QRegularExpression aFilm(u"\\b(film|movie)\\b(?! (series|franchise|director|producer|actor|actress|score|soundtrack|studio|company|festival|award|critic))"_s,
                                          QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression aShow(u"\\b(television|tv|anime|animated|web|streaming|drama)\\b.*\\b(series|show|sitcom|miniseries|drama|program|programme|serial|anime)\\b|\\b(sitcom|miniseries|telenovela|anime)\\b"_s,
                                          QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression notIt(u"\\b(episode|season|character|soundtrack|album|song|video game|list of|actor|actress|director|channel|network|station|award)\\b"_s,
                                          QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression suffix(u"\\s*\\(([^)]*)\\)\\s*$"_s);
    static const QRegularExpression aYear(u"\\b((19|20)\\d{2})\\b"_s);

    QList<Found> found;
    const auto pages = json.value(u"query"_s).toObject().value(u"pages"_s).toObject();
    for (const auto &item : pages) {
        const auto page = item.toObject();
        const auto description = page.value(u"description"_s).toString();
        auto title = page.value(u"title"_s).toString();
        QString inBrackets;
        const auto match = suffix.match(title);
        if (match.hasMatch()) {
            inBrackets = match.captured(1);
            title = title.left(match.capturedStart());
        }
        const auto about = description + u' ' + inBrackets;
        if (description.isEmpty() || notIt.match(about).hasMatch() || title.startsWith(u"List of"_s)) {
            continue;
        }
        if (!(movies ? aFilm : aShow).match(about).hasMatch()) {
            continue;
        }
        // the year: in the brackets of the title, else the first one in the description
        auto year = aYear.match(inBrackets).captured(1);
        if (year.isEmpty()) {
            year = aYear.match(description).captured(1);
        }
        found.append({title, year, offset + page.value(u"index"_s).toInt()});
    }
    return found;
}

void TitleSuggest::askWikipedia(const QString &text, bool movies, const QString &corrected)
{
    // Two questions at once: titles that start like what was typed (this one forgives small
    // spelling mistakes), and a search for it with the last word unfinished.
    const auto asked = corrected.isEmpty() ? text : corrected;
    auto round = std::make_shared<Round>();
    round->text = text;
    round->movies = movies;
    round->pending = 2;
    round->again = corrected.isEmpty();

    const auto kind = movies ? u"film"_s : u"television series"_s;
    const auto done = [this, round, kind]() {
        if (--round->pending > 0) {
            return;
        }
        if (!round->found.isEmpty() || !round->again) {
            finish(round->text, round->movies, round->found);
            return;
        }
        // Nothing: was it misspelled? The search says what was meant ("titanc film" ->
        // "titanic film"), and that is asked once more.
        QUrl url(u"https://en.wikipedia.org/w/api.php"_s);
        QUrlQuery query;
        query.addQueryItem(u"action"_s, u"query"_s);
        query.addQueryItem(u"format"_s, u"json"_s);
        query.addQueryItem(u"list"_s, u"search"_s);
        query.addQueryItem(u"srsearch"_s, QString::fromUtf8(QUrl::toPercentEncoding(round->text + u' ' + kind)));
        query.addQueryItem(u"srlimit"_s, u"1"_s);
        query.addQueryItem(u"srinfo"_s, u"suggestion"_s);
        query.addQueryItem(u"srprop"_s, QString());
        url.setQuery(query);
        getJson(makeRequest(url), [this, round, kind](bool, const QJsonObject &json) {
            auto meant = json.value(u"query"_s).toObject().value(u"searchinfo"_s).toObject().value(u"suggestion"_s).toString();
            if (meant.endsWith(kind)) {
                meant.chop(kind.size());
            }
            meant = meant.simplified();
            if (meant.isEmpty() || meant == round->text.toLower()) {
                finish(round->text, round->movies, {});
                return;
            }
            askWikipedia(round->text, round->movies, meant);
        });
    };

    getJson(makeRequest(wikipedia({{u"generator"_s, u"prefixsearch"_s}, {u"gpssearch"_s, asked}, {u"gpslimit"_s, u"20"_s}})),
            [round, done](bool, const QJsonObject &json) {
                round->found.append(fromPages(json, round->movies, 0));
                done();
            });
    getJson(makeRequest(wikipedia({{u"generator"_s, u"search"_s}, {u"gsrsearch"_s, asked + u"* "_s + kind}, {u"gsrlimit"_s, u"20"_s}})),
            [round, done](bool, const QJsonObject &json) {
                round->found.append(fromPages(json, round->movies, 100));
                done();
            });
}

#include "moc_titlesuggest.cpp"
