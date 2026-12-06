/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef PRESETEQUIP_H
#define PRESETEQUIP_H

#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include <atomic>

class QQmlEngine;
class QJSEngine;

/**
 * Equips a show with a preset: copies episode files from a folder into the season folders
 * the preset describes.
 *
 * THIS IS THE ONLY CODE OF THE APP THAT WRITES INTO A LIBRARY FOLDER, and it only ever does
 * two things there, after the user pressed "Copy" on the list plan() made:
 *   - create a season folder directly inside the show's folder (one level, QDir::mkdir)
 *   - copy a video file into a season folder, under a name that is not taken (the target is
 *     opened with QIODevice::NewOnly, which fails if the file exists)
 * It never deletes, renames, moves or overwrites anything, anywhere: there is no call that
 * could. The source files are opened read-only. A copy that was cut short (the drive full,
 * unplugged) is left as it is and named in the log, for the user to look at.
 *
 * What was copied where is logged in the app's data folder, <data>/thegallery/presets/equip-logs.
 */
class PresetEquip : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

    Q_PROPERTY(bool copying READ copying NOTIFY copyingChanged)

public:
    static PresetEquip *instance();
    static PresetEquip *create(QQmlEngine *, QJSEngine *);

    bool copying() const;

    // What a file name says about its episode: { season, episode, absolute }, -1 where it
    // says nothing. "Show S12E03" -> season 12, episode 3; "Show - 215 [1080p]" -> absolute 215.
    Q_INVOKABLE static QVariantMap episodeOf(const QString &fileName);

    // The seasons of a show of the library (title as Library gives it) with the overall
    // episode numbers their files cover: [ { number, folder, first, last, count } ], first
    // and last 0 where the files don't tell.
    Q_INVOKABLE static QVariantList seasonRanges(const QVariantMap &title);

    // Where every video under sourceDir would go in the show folder targetDir.
    // seasons: the preset's [ { number, folder, first, last } ]; onlySeason: -1 for the whole show.
    // Returns { ok, error, items: [ { name, source, size, season, folder, target, status, note } ],
    //   copyCount, copyBytes, presentCount, unplacedCount, otherSeasonCount, newFolders: [],
    //   freeBytes, enoughSpace, writable }. status: "copy", "present", "conflict", "unplaced".
    // Only reads: nothing is created or changed.
    Q_INVOKABLE QVariantMap plan(const QString &sourceDir, const QString &targetDir, const QVariantList &seasons, int onlySeason,
                                 const QStringList &libraryFolders) const;

    // Copies the "copy" items of a plan, in the background. Progress and the end are signalled.
    Q_INVOKABLE void copy(const QVariantMap &plan, const QString &targetDir, const QStringList &libraryFolders);
    // stops after the file that is being copied
    Q_INVOKABLE void cancel();

Q_SIGNALS:
    void copyingChanged();
    void progress(int doneFiles, int totalFiles, double doneBytes, double totalBytes, const QString &currentFile);
    // { copied, skipped, failed, cancelled, bytes, log, problems: [ text ] }
    void finished(const QVariantMap &result);

private:
    PresetEquip();

    bool m_copying{false};
    std::atomic_bool m_cancel{false};
};

#endif // PRESETEQUIP_H
