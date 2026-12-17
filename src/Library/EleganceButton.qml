/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

// The top bar's way to the Presets page (in the library's bar and in the player's): a small
// flat button with just a paintbrush, lit while the page is open.
ToolButton {
    id: root

    // the Presets page is open
    property bool selected: false
    // (the button is always just its icon; kept for the bars that set it)
    property bool compact: false
    // (no tooltip while a button of the bar is dragged)
    property bool tipShown: true
    // the corners of the plate behind it while it is selected
    property real plateRadius: Kirigami.Units.cornerRadius

    text: "Presets"
    display: AbstractButton.IconOnly
    icon.source: Qt.resolvedUrl("icons/presets-brush.svg")
    // (its own greys, not tinted)
    icon.color: "transparent"
    checked: root.selected

    // selected: a lit plate behind it and a fine line under it (the style's own "checked" hardly shows)
    Rectangle {
        anchors.fill: parent
        z: -1
        radius: root.plateRadius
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

    ToolTip.text: root.selected ? "Presets: back to where you were" : "Presets"
    ToolTip.visible: hovered && root.tipShown
    ToolTip.delay: Kirigami.Units.toolTipDelay
}
