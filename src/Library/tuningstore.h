/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef TUNINGSTORE_H
#define TUNINGSTORE_H

#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QFileSystemWatcher;

/**
 * The layout choices that are saved (shows per row, episodes per row, the season folders of a
 * show), see Tuning.qml. Kept in the app's config folder (tuning.json).
 */
class TuningStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit TuningStore(QObject *parent = nullptr);

    // what was saved
    Q_INVOKABLE QVariantMap loadOverrides() const;
    Q_INVOKABLE void saveOverrides(const QVariantMap &overrides) const;
    // Changes single values in the file and returns all of what is in it then. The file is
    // read again first, so that what another window of the app (or an older one that is
    // still open) saved in the meantime is kept: only the keys given here change.
    Q_INVOKABLE QVariantMap saveValues(const QVariantMap &values) const;
    Q_INVOKABLE QVariantMap removeValues(const QStringList &keys) const;

Q_SIGNALS:
    // the file was changed, by this or by another window of the app
    void overridesChanged();

private:
    static QString overridesFile();
    void watch();

    QFileSystemWatcher *m_watcher{nullptr};
};

#endif // TUNINGSTORE_H
