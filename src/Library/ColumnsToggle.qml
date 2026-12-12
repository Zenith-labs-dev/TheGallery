/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

// How many season folders are in a row on a show's page: a small "4 | 5" toggle on the
// library's bar, the one in use is filled. Made to go with the controls next to it
// (RulerSlider, TabLabelBox): their greys, their font.
Row {
    id: root

    // the number in use
    required property int value
    property var choices: [4, 5]
    // without the name in front, where the bar is short of room
    property bool compact: false

    // how large it is drawn: 1 as it was made, larger with a taller top bar
    property real zoom: 1

    signal chosen(int count)

    readonly property color ink: "#e6e6e6"

    spacing: Math.round((root.compact ? 7 : 10) * root.zoom)
    height: Math.round(24 * root.zoom)

    Label {
        visible: !root.compact
        anchors.verticalCenter: parent.verticalCenter
        text: "Per row"
        color: "#c8c8c8"
        font.pointSize: 9 * root.zoom
    }

    Row {
        anchors.verticalCenter: parent.verticalCenter
        // they share the line between them
        spacing: -Math.round(1 * root.zoom)

        Repeater {
            model: root.choices

            Rectangle {
                id: part

                required property int modelData

                readonly property bool inUse: modelData === root.value

                width: Math.round(22 * root.zoom)
                height: Math.round(18 * root.zoom)
                color: inUse ? root.ink : partMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
                border.width: Math.round(1 * root.zoom)
                border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 185 / 255)

                Label {
                    anchors.centerIn: parent
                    text: part.modelData
                    color: part.inUse ? "#141414" : root.ink
                    font.pixelSize: Math.round(11 * root.zoom)
                    font.bold: part.inUse
                }

                MouseArea {
                    id: partMouseArea

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    onClicked: {
                        if (!part.inUse) {
                            root.chosen(part.modelData)
                        }
                    }
                }
            }
        }
    }
}
