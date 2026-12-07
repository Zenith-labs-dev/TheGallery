/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick

// The faint outline of a button of the library's top bar, so that it reads as a button:
// the same thin line, height and corners on every one. Only drawn, it takes no room.
Rectangle {
    // the same for the whole row
    required property real barHeight

    anchors.centerIn: parent
    width: parent.width
    height: barHeight
    radius: 4
    color: "transparent"
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.16)
}
