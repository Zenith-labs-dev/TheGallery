/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef ITEMORDER_H
#define ITEMORDER_H

#include <QObject>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

/**
 * The order of an item's children, for QML (QQuickItem::stackAfter() cannot be called from
 * there). A row layout lays its children out in that order: this is how the buttons of the
 * library's top bar change places (see TopBarLayout.qml).
 */
class ItemOrder : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    // Puts the item right after the other one among their parent's children.
    Q_INVOKABLE void stackAfter(QQuickItem *item, QQuickItem *sibling) const
    {
        if (item && sibling && item != sibling && item->parentItem() && item->parentItem() == sibling->parentItem()) {
            item->stackAfter(sibling);
        }
    }
};

#endif // ITEMORDER_H
