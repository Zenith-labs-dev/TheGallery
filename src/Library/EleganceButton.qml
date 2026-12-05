/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

// The top bar's way to the Elegance page (in the library's bar and in the player's): a small
// flat button with a diamond, lit while the page is open.
ToolButton {
    id: root

    // the Elegance page is open
    property bool selected: false
    // only the diamond, no word
    property bool compact: false

    text: root.compact ? "\u25C6" : "\u25C6  Elegance"
    checked: root.selected

    // selected: a lit plate behind it and a fine line under it (the style's own "checked" hardly shows)
    Rectangle {
        anchors.fill: parent
        z: -1
        radius: Kirigami.Units.cornerRadius
        color: "#3a3a3a"
        visible: root.selected

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 3
            height: 2
            radius: 1
            color: "#e1e1e1"
        }
    }
    focusPolicy: Qt.NoFocus

    ToolTip.text: root.selected ? "Back to where you were" : "Elegance: all your presets"
    ToolTip.visible: hovered
    ToolTip.delay: Kirigami.Units.toolTipDelay
}
