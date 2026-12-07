/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef LIBRARIES_H
#define LIBRARIES_H

#include <QList>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

/**
 * The libraries that were set up: for each the drive (or folder) it is on and which of its
 * folders are shown as categories, under which name, as shows or as movies.
 *
 * A drive is known by its UUID and label, not only by where it is mounted, so it is found
 * again wherever it turns up and another drive at the same place is not mistaken for it.
 *
 * The list is kept in the app's data folder, <data>/thegallery/libraries.json. The drives and
 * folders themselves are only ever listed: nothing is written, renamed, moved or deleted there.
 * Posters, watch history, resume points, removed items and intros are kept by the path of what
 * they belong to, so every library has its own and gets them back when it is switched to.
 */
class Libraries : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

    // list of { id, name, root, current }
    Q_PROPERTY(QVariantList libraries READ libraries NOTIFY changed)
    Q_PROPERTY(bool hasLibrary READ hasLibrary NOTIFY changed)
    Q_PROPERTY(QString currentId READ currentId NOTIFY changed)
    Q_PROPERTY(QString currentName READ currentName NOTIFY changed)
    Q_PROPERTY(QString currentRoot READ currentRoot NOTIFY changed)
    // the drive (or folder) of the current library is there
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    // the categories of the current library, in their order: list of { path, name, movies, getMore, hidden, found }
    Q_PROPERTY(QVariantList folders READ folders NOTIFY changed)
    // why the last folder could not be added, empty when it could
    Q_PROPERTY(QString problem READ problem NOTIFY problemChanged)

public:
    struct Folder {
        QString path;
        QString name;
        bool movies{false};
        // the "Get more" button is in the top bar on it
        bool getMore{true};
        // its card is not on the first page (it stays in the library, with all its settings)
        bool hidden{false};
    };

    static Libraries *instance();
    static Libraries *create(QQmlEngine *, QJSEngine *);

    QVariantList libraries() const;
    bool hasLibrary() const;
    QString currentId() const;
    QString currentName() const;
    QString currentRoot() const;
    bool connected() const;
    QVariantList folders() const;
    QString problem() const;

    QList<Folder> currentFolders() const;
    QStringList currentFolderPaths() const;
    // the file of the current library's last scan, in the app's cache folder
    QString cacheFile() const;
    // what the per category settings ("shows per row") of the current library are kept under
    QString settingsPrefix() const;
    // what a category is known by to the poster search: its name and its folder's name
    static QString hint(const Folder &folder);

    // the drives that are plugged in: list of { name, path, known }
    Q_INVOKABLE QVariantList drives() const;
    // Looks at the folders of a drive or folder (only listing them) and guesses which are
    // categories, of shows or of movies. The answer comes with inspected().
    Q_INVOKABLE void inspect(const QString &folder);
    // the path of what a folder dialog returned
    Q_INVOKABLE static QString pathOf(const QUrl &url);
    // Makes root a library with these categories (list of { path, name, movies }, in their
    // order) and switches to it. A library that is on root already gets the categories instead.
    Q_INVOKABLE void setUp(const QString &root, const QString &name, const QVariantList &folders);
    Q_INVOKABLE void switchTo(const QString &id);
    // forgets a library: its entry in the list, nothing else (and nothing on its drive)
    Q_INVOKABLE void forget(const QString &id);
    // Adds the folder picked in a folder dialog to the current library as a category. When
    // neither its name nor what is in it says whether it holds shows or movies, nothing is
    // added yet: kindNeeded() asks (asker says who asked), and addFolderAs() adds it.
    Q_INVOKABLE void addFolder(const QUrl &folder, const QString &asker = QString());
    Q_INVOKABLE void addFolderAs(const QString &path, const QString &name, bool movies);
    Q_INVOKABLE void clearProblem();
    // another name for a library (only what it is called here)
    Q_INVOKABLE void renameLibrary(const QString &id, const QString &name);
    // takes a category out of the current library; nothing on the drive is touched
    Q_INVOKABLE void removeFolder(const QString &path);
    Q_INVOKABLE void renameFolder(const QString &path, const QString &name);
    Q_INVOKABLE void setFolderMovies(const QString &path, bool movies);
    // the "Get more" button of a category, on or off
    Q_INVOKABLE void setFolderGetMore(const QString &path, bool on);
    // The card of a category on the first page, hidden or shown. Only that: the category stays
    // in the library. The last card that is shown can't be hidden (false then).
    Q_INVOKABLE bool setFolderHidden(const QString &path, bool hidden);
    Q_INVOKABLE void moveFolder(const QString &path, int by);
    // looks for the drive of the current library again
    Q_INVOKABLE void retry();
    // asks the library screen to show "pick where your shows and movies are"
    Q_INVOKABLE void requestSetup();

Q_SIGNALS:
    void changed();
    // another library, or other categories: what is shown has to be read again
    void foldersChanged();
    // the drive of the current library came back
    void reconnected();
    void inspected(const QVariantMap &result);
    void setupRequested();
    void problemChanged();
    void kindNeeded(const QString &path, const QString &name, const QString &asker);

private:
    struct Entry {
        QString id;
        QString name;
        // of the drive it is on, empty when not known
        QString uuid;
        QString label;
        // where that drive was mounted when last seen
        QString mount;
        QString root;
        // the setup from before there were several libraries: keeps its files and settings as they were
        bool legacy{false};
        QList<Folder> folders;
    };

    Libraries();
    static QString filePath();
    void load();
    void save() const;
    // the folders from the settings of before become the first library, as they are
    void adoptSettingsFolders();
    Entry *current();
    const Entry *current() const;
    // Is the drive of entry there? Learns its UUID when not known yet, and follows it to
    // where it is mounted now. True when the entry was changed.
    bool locate(Entry &entry, bool *found) const;
    void check();
    // the current library was changed: saved, and told to everyone
    void apply(bool foldersToo);

    QList<Entry> m_entries;
    QString m_currentId;
    bool m_connected{false};
    QString m_mounted;
    QString m_problem;
    void setProblem(const QString &problem);
    QTimer m_timer;
};

#endif // LIBRARIES_H
