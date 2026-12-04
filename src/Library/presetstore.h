/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef PRESETSTORE_H
#define PRESETSTORE_H

#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QUrl>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include <functional>

class QQmlEngine;
class QJSEngine;
class QNetworkAccessManager;

/**
 * Icon presets: ready-made pictures for a show and its seasons, shared as one .zip per show.
 *
 * A pack holds a small info file and the pictures:
 *   preset.json      { "haruna-preset": 1, "show", "aliases": [], "name", "creator", "tip",
 *                      "date", "version", "looks": [ "labelled", "plain" ], "look": "labelled",
 *                      "labelStyle": "se",
 *                      "showIcon": "show.jpg",
 *                      "seasons": [ { "number": 1, "icon": "seasons/01.png",
 *                                     "folder": "Season 1", "episodes": [ 1, 20 ] } ],
 *                      "others":  [ { "name": "Clips", "icon": "other/clips.png" } ] }
 * ("name": what the preset is called, the show's name if left out. "tip": a web address
 * where its creator can be tipped, only ever https:// and only opened by a click on the
 * button for it. "looks": the preset comes Labelled (gold labels on the folder tabs,
 * written as "labelStyle" says: SE 01) and Plain (the same folders without labels); "look"
 * is the one it is meant to be seen in. All of these may be left out.)
 * ("episodes": the overall numbers of the season's first and last episode; "icon", "folder"
 * and "episodes" may each be left out.)
 * Seasons are matched by their number, whatever their folders are called; folders without a
 * number (Specials, Clips) by their name. A pack belongs to the shows whose folder is named
 * like its show or one of its aliases (case, punctuation and years don't matter).
 *
 * Presets are only ever shown by the app: an added pack is copied into the app's data
 * folder (<data>/haruna/presets), and whether a show uses one is remembered there too.
 * Nothing is written to the media folders and no folder icon is set or changed.
 * Packs made here are saved to ~/Haruna Presets.
 */
class PresetStore : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

    // bumped whenever a pack is added or a show's preset is switched: bind to it
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    // the folder packs are saved to
    Q_PROPERTY(QString exportFolder READ exportFolder CONSTANT)

public:
    static PresetStore *instance();
    static PresetStore *create(QQmlEngine *, QJSEngine *);

    int revision() const;
    QString exportFolder() const;

    // { packs: [ { id, label, title ("Name — by Creator"), name, creator, tip, date, version } ],
    //   pack: id of the one picked, on }
    // of the show in the folder path, called name
    Q_INVOKABLE QVariantMap stateFor(const QString &path, const QString &name) const;
    Q_INVOKABLE void setOn(const QString &path, const QString &name, bool on);
    Q_INVOKABLE void choose(const QString &path, const QString &packId);

    // What the preset in use gives the show in path: the url of the show's picture, and
    // { icon, tab } of a season. Empty when the show uses no preset or it has no such picture.
    Q_INVOKABLE QString showIcon(const QString &path) const;
    Q_INVOKABLE QVariantMap seasonIcon(const QString &path, int number, const QString &seasonName) const;

    // Makes a pack of show = { name, aliases, showIcon, seasons: [ { number, name, icon, folder,
    // first, last } ] } (the pictures as urls of local files; folder, first and last: the
    // season's folder name and the overall numbers of its first and last episode).
    // The pack is also added here, ready to be used. Returns { ok, file, count, error }.
    // show.presetName: what the preset is called; tipLink: where the creator can be tipped.
    Q_INVOKABLE QVariantMap exportPreset(const QVariantMap &show, const QString &creator, const QString &tipLink);

    // "Name — by Creator" (the show's name where a pack has no name of its own)
    Q_INVOKABLE static QString credit(const QString &name, const QString &show, const QString &creator);
    // the link if it is one that may be opened (a proper https:// address), else empty
    Q_INVOKABLE static QString safeTip(const QString &link);
    // opens a tip link in the web browser; only called from a click on its button
    Q_INVOKABLE static bool openTip(const QString &link);

    // The seasons of an added pack: [ { number, folder, first, last } ], for equipping a show with it.
    Q_INVOKABLE QVariantList seasonsOf(const QString &packId) const;
    // How many episodes each season of a show has, looked up on TVmaze by the show's name
    // (only the name is sent). Answers with seasonCountsReady: [ { number, count } ].
    Q_INVOKABLE void fetchSeasonCounts(const QString &showName);

    // Reads and checks a pack. Returns { ok, error, token, show, creator, date, version, count,
    // known (added before), shows: [ { category, name, path, covered: [ { icon, folder } ],
    // bare: [ folder ], unused: [ icon ], showIcon } ] } for the library in categories.
    Q_INVOKABLE QVariantMap inspect(const QUrl &file, const QVariantList &categories);
    // adds the pack that was checked; { ok, error }
    Q_INVOKABLE QVariantMap add(const QString &token);
    Q_INVOKABLE void discard(const QString &token);

    // Community presets. source: the address of a GitHub repository (or a folder on this
    // computer) with an index.json: { "haruna-presets": 1, "packs": [ { "show", "aliases",
    // "creator", "date", "version", "file": "packs/x.zip", "previews": [ "previews/x/1.png" ] } ] }
    // Answers with indexReady: packs = [ { show, creator, date, version, previews, file,
    // inLibrary, added } ].
    Q_INVOKABLE void fetchIndex(const QString &source, const QVariantList &categories);
    // downloads, checks and adds a pack of the index; answers with getFinished
    Q_INVOKABLE void get(const QString &fileUrl);

Q_SIGNALS:
    void changed();
    void indexReady(const QVariantList &packs, const QString &error);
    void getFinished(const QString &fileUrl, bool ok, const QString &message);
    void seasonCountsReady(const QString &showName, const QVariantList &counts);

private:
    struct Pack {
        QString show;
        QStringList aliases;
        QString creator;
        QString date;
        int version{1};
        // what the preset is called (empty: like the show) and where its creator can be tipped (https, or empty)
        QString name;
        QString tip;
        // "labelled" or "plain"; empty for a pack that says nothing about looks
        QString look;
        // name of the file in the pack, empty if it has none
        QString showIcon;
        // number -> file, for the seasons that have a picture
        QMap<int, QString> seasons;
        // number -> the season's folder name and the overall numbers of its first and last
        // episode (0 if not known), for every season of the preset
        struct SeasonInfo {
            QString folder;
            int first{0};
            int last{0};
        };
        QMap<int, SeasonInfo> seasonInfo;
        // (name, file)
        QList<QPair<QString, QString>> others;
        // file -> its bytes, and the kind of picture it is ("png", "jpg", "webp")
        QHash<QString, QByteArray> data;
        QHash<QString, QString> formats;
        QString id;
    };

    PresetStore();
    static QString dataDir();
    void load();
    void save() const;
    void bump();

    static QString normalized(const QString &name);
    // ids of the added packs that belong to a show called name
    QStringList packsFor(const QString &name) const;
    bool matches(const QJsonObject &pack, const QString &name) const;
    // reads a pack from the bytes of a .zip; error is set when it is not a good one
    static bool readPack(const QByteArray &zip, Pack &pack, QString &error);
    QVariantMap describe(const Pack &pack, const QVariantList &categories);
    bool install(const Pack &pack, QString &error);
    QUrl fileUrl(const QString &packId, const QString &file) const;
    // the address the files of a source are under, invalid (and error set) if source is no good
    static QUrl sourceBase(const QString &source, QString &error);
    static QUrl resolved(const QUrl &base, const QString &relative);
    void fetch(const QUrl &url, qint64 limit, const std::function<void(const QByteArray &data, const QString &error)> &callback);

    // id -> { show, aliases, creator, date, version, showIcon, seasons: [ { number, file, tab } ], others: [ { name, file, tab } ] }
    QJsonObject m_packs;
    // show folder -> { pack, on }
    QJsonObject m_use;
    QHash<QString, Pack> m_pending;
    QNetworkAccessManager *m_network{nullptr};
    int m_revision{0};
    int m_tokens{0};
};

#endif // PRESETSTORE_H
