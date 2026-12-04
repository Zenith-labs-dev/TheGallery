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

/**
 * Storage behind the (temporary) spacing tuning panel, see Tuning.qml.
 *
 * - the values being tried out are kept in the app's config folder (tuning.json)
 * - "Lock in" writes them to src/Library/tuning-defaults.json in the source folder, which is
 *   compiled into the app as the new defaults at the next build
 */
class TuningStore : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit TuningStore(QObject *parent = nullptr);

    // the defaults compiled into the app (what was locked in before the last build)
    Q_INVOKABLE QVariantMap lockedDefaults() const;
    // the values changed in the panel
    Q_INVOKABLE QVariantMap loadOverrides() const;
    Q_INVOKABLE void saveOverrides(const QVariantMap &overrides) const;
    // writes values as the new defaults into the source folder, returns the file written or an empty string
    Q_INVOKABLE QString lockIn(const QVariantMap &values) const;

private:
    static QString overridesFile();
};

#endif // TUNINGSTORE_H
