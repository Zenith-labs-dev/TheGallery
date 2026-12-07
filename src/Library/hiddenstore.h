/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef HIDDENSTORE_H
#define HIDDENSTORE_H

#include <QJsonArray>
#include <QObject>
#include <QSet>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

/**
 * What was removed from the library ("Remove from library").
 *
 * Removing only hides a show, movie, folder, season or episode inside the app: the list is
 * stored in the app's data folder, <data>/thegallery/removed-items.json. Nothing in the media
 * folders is ever deleted, moved, renamed or written.
 */
class HiddenStore : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

    // list of { path, name, kind, where }, in the order they were removed
    Q_PROPERTY(QVariantList items READ items NOTIFY changed)

public:
    static HiddenStore *instance();
    static HiddenStore *create(QQmlEngine *, QJSEngine *);

    QVariantList items() const;
    QSet<QString> paths() const;

    // kind: what it is ("Show", "Movie", ...), where: what it is in ("Movies > Classic"); both only for the list
    Q_INVOKABLE void hide(const QString &path, const QString &name, const QString &kind, const QString &where);
    Q_INVOKABLE void restore(const QString &path);

    // Forgets the removed items that are no longer on the drive. Only looks at items inside
    // one of libraryFolders that is there now (a drive that is not connected says nothing).
    void dropMissing(const QStringList &libraryFolders);

    // A season that has no folder of its own is known by its show's folder and its name.
    static QString seasonKey(const QString &titlePath, const QString &seasonPath, const QString &seasonName);

Q_SIGNALS:
    void changed();

private:
    HiddenStore();
    static QString filePath();
    void load();
    void save() const;

    QJsonArray m_items;
};

#endif // HIDDENSTORE_H
