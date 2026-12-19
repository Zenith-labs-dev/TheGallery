/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef LIBRARY_H
#define LIBRARY_H

#include <QObject>
#include <QUrl>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include "libraries.h"

/**
 * Scans the configured library folders for shows and movies.
 *
 * The media folders are treated as strictly read-only: this class only ever
 * lists directories. Everything it stores (the scan cache) goes into the
 * application's own cache folder.
 *
 * Layout it understands:
 *   <library folder>/<Show>/<episode files>
 *   <library folder>/<Show>/<Season folder>/<episode files>
 *   <library folder>/<movie file>
 * Anything nested deeper than a season folder is ignored.
 */
class Library : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // list of { name, titles: [ title ] }, one per library folder
    // title = { name, path, poster, firstVideo, isMovie, episodeCount, seasons: [ { name, episodes: [ { name, path } ] } ] }
    Q_PROPERTY(QVariantList categories READ categories NOTIFY categoriesChanged)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(QStringList folders READ folders NOTIFY foldersChanged)
    Q_PROPERTY(QStringList missingFolders READ missingFolders NOTIFY categoriesChanged)
    Q_PROPERTY(int titleCount READ titleCount NOTIFY categoriesChanged)

public:
    explicit Library(QObject *parent = nullptr);

    QVariantList categories() const;
    bool scanning() const;
    QStringList folders() const;
    QStringList missingFolders() const;
    int titleCount() const;

    // The custom icon the user gave a folder in the file manager (a url), empty if it has none.
    Q_INVOKABLE
    static QString folderIcon(const QString &folderPath);
    // (the icons are looked up afresh after each scan)
    static void forgetFolderIcons();

    // The computer runs on its battery (asked at most every half minute): nothing is read ahead then.
    Q_INVOKABLE
    static bool onBattery();
    // Reads the start and the end of the video file (a path or a file:// url) in the background, a
    // little at a time, so that the drive and the system have it at hand when it is played
    // next. Only ever reads; a newer call, or stopReadAhead(), ends one that is still going.
    Q_INVOKABLE
    static void readAhead(const QString &file);
    Q_INVOKABLE
    static void stopReadAhead();

    // Where the tab of the folder icon at iconUrl is, for the label drawn on it:
    // { x, y, width, height, stripWidth } as fractions of the picture, empty if it has none.
    static QVariantMap folderTab(const QString &iconUrl);

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void addFolder(const QUrl &folder);
    Q_INVOKABLE void removeFolder(const QString &folder);

    // the up-and-down arrows while the mouse is on the top bar's bottom edge (the app keeps
    // the plain arrow everywhere, so an item's own cursor is not shown), and back
    Q_INVOKABLE void setResizeCursor(bool shown);

Q_SIGNALS:
    void categoriesChanged();
    void scanningChanged();
    void foldersChanged();

private:
    struct ScanResult {
        QVariantList categories;
        QStringList missingFolders;
    };
    static ScanResult scan(const QList<Libraries::Folder> &folders, const QString &settingsPrefix);
    static QString cacheFilePath();
    void loadCache();
    void saveCache() const;
    void setResult(const ScanResult &result);
    // m_categories without what was removed from the library (see HiddenStore)
    void updateVisible();

    QVariantList m_categories;
    QVariantList m_visibleCategories;
    QStringList m_missingFolders;
    bool m_scanning{false};
    bool m_rescanQueued{false};
};

#endif // LIBRARY_H
