/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef SEASONORDER_H
#define SEASONORDER_H

#include <QJsonObject>
#include <QObject>
#include <QStringList>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

/**
 * The order the user dragged the season folders of a show into, per show.
 *
 * Kept in the app's own data folder in the home folder, never next to the show on the drive.
 * A show that is not in it has its seasons in the usual order.
 */
class SeasonOrder : public QObject
{
    Q_OBJECT
    QML_SINGLETON
    QML_ELEMENT

    // { path of the show's folder: [ season (HiddenStore::seasonKey), ... ] }
    Q_PROPERTY(QVariantMap orders READ orders NOTIFY changed)

public:
    static SeasonOrder *instance();
    static SeasonOrder *create(QQmlEngine *, QJSEngine *);

    QVariantMap orders() const;
    bool isEmpty() const;
    // empty for a show that was never reordered
    QStringList orderFor(const QString &showPath) const;

    Q_INVOKABLE void setOrder(const QString &showPath, const QStringList &seasons);
    // back to the usual order
    Q_INVOKABLE void reset(const QString &showPath);

Q_SIGNALS:
    void changed();

private:
    SeasonOrder();
    static QString filePath();
    void load();
    void save() const;

    QJsonObject m_orders;
};

#endif // SEASONORDER_H
