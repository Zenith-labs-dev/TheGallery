/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef MOVIEINFO_H
#define MOVIEINFO_H

#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QNetworkAccessManager;
class QNetworkReply;
class QNetworkRequest;
class QQmlEngine;
class QJSEngine;
class QUrl;

/**
 * What a movie's page shows besides its poster: a short description, its runtime, genres,
 * IMDb id and main cast.
 *
 * From the same places as the posters: TMDB when a key is set, else Wikipedia (the text) and
 * Wikidata (runtime, genres, cast). Only the movie's name and year are sent.
 *
 * Everything is kept in the app's data folder, <data>/thegallery/movie-info (the cast's
 * photos in its "cast" folder). The movie's file is only read, for how long it is.
 */
class MovieInfo : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

    // counts up whenever something came in: bind to it to read infoFor() again
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    static MovieInfo *instance();
    static MovieInfo *create(QQmlEngine *, QJSEngine *);

    int revision() const;

    // What is known of the movie at path:
    // { state: "ready" | "none" | "loading" | "", description, runtime (minutes), genres, year,
    //   imdb (address), cast: [{ name, character, photo, link }], seconds (of the file) }
    Q_INVOKABLE QVariantMap infoFor(const QString &path);
    // Looks the movie up when that was not done yet (or found nothing a while ago), and reads
    // how long its file is. name and year are what its poster was matched to, or its file's.
    Q_INVOKABLE void request(const QString &path, const QString &name, const QString &year);

Q_SIGNALS:
    void revisionChanged();

private:
    struct Job {
        QString path;
        QString name;
        QString year;
        QJsonObject info;
        // who stars in it, in order (their names, lower case), when the article says
        QStringList starring;
    };
    using Reply = std::function<void(bool ok, const QJsonObject &json)>;

    MovieInfo();
    static QString folder();
    static QString fileOf(const QString &path);
    static bool hasTmdbKey();
    QJsonObject stored(const QString &path);
    void store(const QString &path, const QJsonObject &info);
    void bump();

    void getJson(const QNetworkRequest &request, const Reply &reply);
    QNetworkRequest tmdbRequest(QUrl url) const;
    void readDuration(const QString &path);

    void tmdbSearch(const Job &job);
    void tmdbDetails(const Job &job, int id);
    void wikipediaSearch(const Job &job);
    void wikidataMovie(const Job &job, const QString &item);
    void wikidataPeople(const Job &job, const QStringList &genres, const QList<QPair<QString, QString>> &cast, const QStringList &roleNames);
    void finish(const Job &job, const QString &state);
    // the photo of every cast member that has an address for one and no file yet
    void fetchPhotos(const QString &path);

    QNetworkAccessManager *m_network{nullptr};
    QHash<QString, QJsonObject> m_infos;
    QSet<QString> m_loading;
    QSet<QString> m_measuring;
    int m_revision{0};
};

#endif // MOVIEINFO_H
