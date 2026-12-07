/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef TITLESUGGEST_H
#define TITLESUGGEST_H

#include <QHash>
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QNetworkAccessManager;
class QNetworkRequest;
class QJsonObject;

/**
 * Titles for what is being typed in the "Get more" search box: "titan" -> "Titanic (1997)".
 *
 * Asked in the background, from TMDB when a key is set, else from Wikipedia's own title
 * completion (which forgives small spelling mistakes) and its search. Movies for a movies
 * category, shows for the others. Only what was typed is sent. Answers are remembered while
 * the app runs; when nothing comes back (or there is no connection) nothing is suggested.
 */
class TitleSuggest : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit TitleSuggest(QObject *parent = nullptr);

    // The answer comes with ready(), for the same text and kind: list of { title, year }.
    Q_INVOKABLE void suggest(const QString &text, bool movies);

Q_SIGNALS:
    void ready(const QString &text, bool movies, const QVariantList &titles);

private:
    struct Found {
        QString title;
        QString year;
        // lower is better: where it came in its list
        int place{0};
    };
    struct Round {
        QString text;
        bool movies{false};
        QList<Found> found;
        int pending{0};
        bool again{false};
    };
    using Reply = std::function<void(bool ok, const QJsonObject &json)>;

    void getJson(const QNetworkRequest &request, const Reply &reply);
    void askTmdb(const QString &text, bool movies);
    void askWikipedia(const QString &text, bool movies, const QString &corrected = QString());
    // the films or shows among the pages of a Wikipedia answer
    static QList<Found> fromPages(const QJsonObject &json, bool movies, int offset);
    void finish(const QString &text, bool movies, QList<Found> found);

    QNetworkAccessManager *m_network{nullptr};
    QHash<QString, QVariantList> m_known;
};

#endif // TITLESUGGEST_H
