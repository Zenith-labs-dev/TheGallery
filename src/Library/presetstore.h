/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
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
 *   preset.json      { "haruna-preset": 1, "show", "aliases": [], "name", "creator",
 *                      "date", "version", "looks": [ "labelled", "plain" ], "look": "labelled",
 *                      "labelStyle": "se", "layout": { "perRow": 4, "folderSize": 4 },
 *                      "showIcon": "show.jpg",
 *                      "seasons": [ { "number": 1, "icon": "seasons/01.png",
 *                                     "folder": "Season 1", "episodes": [ 1, 20 ] } ],
 *                      "others":  [ { "name": "Clips", "icon": "other/clips.png" } ] }
 * ("name": what the preset is called, the show's name if left out. Packs made by older
 * versions may hold a "tip" link: it is ignored. "looks": the preset comes Labelled (gold labels on the folder tabs,
 * written as "labelStyle" says: SE 01) and Plain (the same folders without labels); "look"
 * is the one it is meant to be seen in. "layout": how many season folders are in a row (4
 * or 5) and how large they are (the step of "Folder size", 1 to 12): a show opens like that
 * while it uses the preset. "labelColor": "black" gives the tab labels an elegant near-black
 * (for folders that are not dark); without it they are antique gold. All of these may be
 * left out.)
 * ("episodes": the overall numbers of the season's first and last episode; "icon", "folder"
 * and "episodes" may each be left out. "named": [ 17, 14, 26 ] says that the files named
 * S17E14 to S17E26 are this season's, for shows whose files carry one season number across
 * several seasons; it may be left out too.)
 * Seasons are matched by their number, whatever their folders are called; folders without a
 * number (Specials, Clips) by their name. A pack belongs to the shows whose folder is named
 * like its show or one of its aliases (case, punctuation and years don't matter).
 *
 * Presets are only ever shown by the app: an added pack is copied into the app's data
 * folder (<data>/thegallery/presets), and whether a show uses one is remembered there too.
 * Nothing is written to the media folders and no folder icon is set or changed.
 * Packs made here are saved to ~/Gallery Presets.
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
    // where exported presets are saved, as the user knows it; empty until one was chosen
    Q_PROPERTY(QString shareFolderShown READ shareFolderShown NOTIFY shareFolderChanged)
    // false in a dev build ("flatpak build"): the app is not installed, and the system's file
    // window hands a file that exists only to an installed app
    Q_PROPERTY(bool systemPickerGivesFiles READ systemPickerGivesFiles CONSTANT)

public:
    static PresetStore *instance();
    static PresetStore *create(QQmlEngine *, QJSEngine *);

    int revision() const;
    QString exportFolder() const;
    bool systemPickerGivesFiles() const;

    // { packs: [ { id, label, title ("Name — by Creator"), name, creator, date, version } ],
    //   pack: id of the one picked, on }
    // of the show in the folder path, called name
    Q_INVOKABLE QVariantMap stateFor(const QString &path, const QString &name) const;
    Q_INVOKABLE void setOn(const QString &path, const QString &name, bool on);
    Q_INVOKABLE void choose(const QString &path, const QString &packId);

    // What the preset in use gives the show in path: the url of the show's picture, and
    // { icon, tab } of a season. Empty when the show uses no preset or it has no such picture.
    Q_INVOKABLE QString showIcon(const QString &path) const;
    Q_INVOKABLE QVariantMap seasonIcon(const QString &path, int number, const QString &seasonName) const;
    // How much of a picture (a file's url or path) is see-through at its top: the rows above
    // the first one with anything drawn in it, as a share of the picture's longer side. 0 for
    // a picture without see-through parts, or one that can't be read. Only reads.
    Q_INVOKABLE qreal clearTopOf(const QString &picture) const;
    // The layout the preset in use brings for the show in path: { pack, columns, size }.
    // Empty when the show uses no preset or the pack has no layout.
    Q_INVOKABLE QVariantMap layoutFor(const QString &path) const;
    // The colour of the tab labels the preset in use brings for the show in path: "black"
    // (elegant near-black), or "gold" (antique gold: also for a pack that says nothing, and
    // for a show without a preset).
    Q_INVOKABLE QString labelColorFor(const QString &path) const;

    // Makes a pack of show = { name, aliases, showIcon, seasons: [ { number, name, icon, folder,
    // first, last } ] } (the pictures as urls of local files; folder, first and last: the
    // season's folder name and the overall numbers of its first and last episode).
    // The pack is also added here, ready to be used. Returns { ok, file, count, error }.
    // show.presetName: what the preset is called.
    Q_INVOKABLE QVariantMap exportPreset(const QVariantMap &show, const QString &creator);

    // "Name — by Creator" (the show's name where a pack has no name of its own)
    Q_INVOKABLE static QString credit(const QString &name, const QString &show, const QString &creator);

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

    // ---- "Elegance": all the presets, and the folder they live in (exportFolder) ----

    // Adds every pack in the folder that is not added yet (a .zip someone sent, put there in
    // the file manager). Returns { added, problems: [ { file, error } ] }. Only reads the folder.
    Q_INVOKABLE QVariantMap syncFolder();
    // Every added pack, grouped by show (alphabetically), the newest version first:
    // [ { show, inLibrary, showPath, showName, category, categoryPath, packs: [ { id, title, name,
    //   creator, version, date, previews: [ url ], file (its .zip in the folder, or empty),
    //   on, perRow } ] } ] for the library in categories.
    Q_INVOKABLE QVariantList overview(const QVariantList &categories) const;
    // the show in path uses this pack (on) or stops using it (off)
    Q_INVOKABLE void use(const QString &path, const QString &packId, bool on);
    // Every picture of an added pack, to look at: { labelColor ("gold" or "black"), pictures:
    // [ { name, url, number (-1: not a numbered season), folder (false: the show's picture),
    //   tab (where the folder's tab is, for its label) } ] }: the show's first, then the
    // season folders in order, then the other folders. Only reads.
    Q_INVOKABLE QVariantMap gallery(const QString &packId) const;
    Q_INVOKABLE bool openFolder() const;
    // Deletes a pack: every show that uses it stops using it (and looks as before), its .zip
    // in the folder is moved to the Trash (never deleted for good) and the app's copy of it is
    // removed. Nothing is removed if the .zip can't be moved to the Trash. Returns { ok, error }.
    Q_INVOKABLE QVariantMap remove(const QString &packId);

    // ---- sharing: a preset as one .zip to send to someone, and adding one that was sent ----

    // "Bleach preset.zip": the name a pack is exported under
    Q_INVOKABLE QString shareName(const QString &packId) const;
    // Exported presets go into a folder the user chose once in the system's folder window
    // (the app has no standing permission to write anywhere for this); it is remembered in
    // the app's data. shareFolderState: { usable, shown, reason }; reason says why a chosen
    // folder can't be used any more (gone, not writable), empty if none was chosen yet.
    QString shareFolderShown() const;
    Q_INVOKABLE QVariantMap shareFolderState() const;
    // Takes the folder that was picked: one that is there and can be written to, never in the
    // library or on its drive. Returns { ok, error, shown }.
    Q_INVOKABLE QVariantMap setShareFolder(const QUrl &folder);
    // Writes an added pack as a .zip to share into the chosen folder, under shareName or, if
    // that is taken, "… (2)", "… (3)": never over a file, never into the library or onto its
    // drive. In it: its info and its pictures, read from its .zip in the presets folder and
    // packed anew, so that nothing else that file may hold comes along. The same kind of .zip
    // the presets folder takes.
    // The same files are also put, unpacked, into a new folder of the same name next to it.
    // Returns { ok, error, file, opens }; ok only when the file is there, whole. ask: the
    // folder has to be chosen (again) first, nothing was tried. file is the path as the user
    // knows it, opens the one the app reaches it by.
    // replace: the export of the same name that is there (its .zip and the folder it was
    // unpacked into, nothing else) is removed and this one takes its place, once the new .zip
    // is written whole.
    Q_INVOKABLE QVariantMap shareTo(const QString &packId, bool replace = false);
    // Whether the pack is in the chosen folder already, under its own name ("… preset.zip";
    // numbered copies are not looked at). Returns { state, file, opens }; state: "none" (not
    // there), "same" (there, with what an export would write now), "changed" (there, but
    // with something else), "folder" (the .zip is gone, the folder it was unpacked into is there), "ask" (no folder that can be used). Only reads.
    Q_INVOKABLE QVariantMap shareState(const QString &packId);
    // opens the file manager with the file selected (the folder alone if it can't select)
    Q_INVOKABLE bool showInFolder(const QString &file, const QString &opens) const;
    // opens the folder a file is in, in the file manager
    Q_INVOKABLE bool openFolderOf(const QString &file) const;
    // Reads and checks a .zip that was picked to be added. Returns { ok, error, token, title,
    // known (this very preset is added already), same: [ { id, title } ] (added presets of
    // the same name) }. Only reads.
    Q_INVOKABLE QVariantMap importCheck(const QUrl &file);
    // Adds the preset that was checked: its .zip is put into the presets folder (under a name
    // that is free), nowhere else. replace: the added presets of the same name go first (as
    // "Delete preset" does it: their .zip to the Trash). Returns { ok, error }.
    Q_INVOKABLE QVariantMap importAdd(const QString &token, bool replace);

Q_SIGNALS:
    void changed();
    void shareFolderChanged();
    void seasonCountsReady(const QString &showName, const QVariantList &counts);

private:
    struct Pack {
        QString show;
        QStringList aliases;
        QString creator;
        QString date;
        int version{1};
        // what the preset is called (empty: like the show)
        QString name;
        // "labelled" or "plain"; empty for a pack that says nothing about looks
        QString look;
        // the colour of its tab labels: "black", or empty for the antique gold
        QString labelColor;
        // how the season folders are laid out: 4 or 5 in a row and the step of "Folder size"
        // (1 to 12); 0 for a pack that brings no layout
        int layoutPerRow{0};
        int layoutFolderSize{0};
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
            // files named as episodes namedFirst to namedLast of season namedSeason belong
            // to this season (a show whose files carry one season number for several
            // seasons: S17E14 to S17E26 are season 18); -1 if the season has no such rule
            int namedSeason{-1};
            int namedFirst{0};
            int namedLast{0};
        };
        QMap<int, SeasonInfo> seasonInfo;
        // (name, file)
        QList<QPair<QString, QString>> others;
        // file -> its bytes, and the kind of picture it is ("png", "jpg", "webp")
        QHash<QString, QByteArray> data;
        QHash<QString, QString> formats;
        QString id;
        // the .zip it was read from
        QByteArray zip;
    };

    PresetStore();
    static QString dataDir();
    void load();
    void save() const;
    void bump();
    // Several windows of the app can be open, each with the saved data in its memory: before
    // anything is changed it is read again if another one has saved in the meantime, so that
    // one window never writes over what another one did. Returns true if it was read again.
    bool reloadIfChanged();
    // The saved copy of a pack's info is made again from its .zip in the presets folder where
    // it was made by an older version of the app (and so lacks what was added since, like the
    // colour of the labels) or lost its pictures; a pack of which nothing is left is dropped.
    void heal();
    // what the saved data looked like when it was last read or written (its time and size)
    QString savedStamp() const;
    mutable QString m_stamp;

    static QString normalized(const QString &name);
    // ids of the added packs that belong to a show called name
    QStringList packsFor(const QString &name) const;
    bool matches(const QJsonObject &pack, const QString &name) const;
    // reads a pack from the bytes of a .zip; error is set when it is not a good one
    static bool readPack(const QByteArray &zip, Pack &pack, QString &error);
    // what an export of a pack holds: its info file and its pictures, and these packed anew
    bool shareData(const QString &packId, QByteArray &zipData, QByteArray &infoData, Pack &pack, QString &error);
    QVariantMap describe(const Pack &pack, const QVariantList &categories);
    bool install(const Pack &pack, QString &error);
    // pack id -> its .zip in the folder, for the files that are there now
    QHash<QString, QString> folderFiles();
    // a pack that came from elsewhere (a file dropped on the window) gets its .zip into the folder
    void keepInFolder(const Pack &pack);
    QUrl fileUrl(const QString &packId, const QString &file) const;
    // ids of the added packs called like pack (its name, or its show's), other than itself
    QStringList sameName(const Pack &pack) const;

    // id -> { show, aliases, creator, date, version, showIcon, seasons: [ { number, file, tab } ], others: [ { name, file, tab } ] }
    QJsonObject m_packs;
    // show folder -> { pack, on }
    QJsonObject m_use;
    // .zip in the folder -> { size, time, id }: so that a file is only read again when it changed
    QJsonObject m_files;
    QHash<QString, Pack> m_pending;
    QNetworkAccessManager *m_network{nullptr};
    int m_revision{0};
    int m_tokens{0};
};

#endif // PRESETSTORE_H
