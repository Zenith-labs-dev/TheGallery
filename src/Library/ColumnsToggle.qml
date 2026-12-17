/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.qqc2desktopstyle.private as StylePrivate

// How many season folders are in a row on a show's page: a small "4 | 5" toggle on the
// library's bar, the one in use is filled. Made to go with the controls next to it
// (RulerSlider, TabLabelBox): their greys, their font. Its name is in the same box, in front of
// the numbers; a click on that goes over to the other number. The box looks as those of the
// buttons on the bar (BarOutline), also under the mouse.
Item {
    id: root

    // the number in use
    required property int value
    property var choices: [4, 5]

    // how large it is drawn: 1 as it was made, larger with a taller top bar
    property real zoom: 1

    signal chosen(int count)

    readonly property color ink: "#e6e6e6"
    // (how far the parts go over each other; the line in the middle of that is always 1 thick)
    readonly property int line: Math.round(1 * root.zoom)
    readonly property int lineAt: Math.floor((root.line - 1) / 2)
    readonly property int partWidth: Math.round(22 * root.zoom)
    readonly property int boxHeight: Math.round(18 * root.zoom)
    // (as BarOutline)
    readonly property color lineColor: Qt.rgba(1, 1, 1, 0.16)
    // (at both sides of the name as much room as from the last number to the box's right edge)
    readonly property real namePadding: Math.round((root.partWidth + lastNumber.advanceWidth) / 2
                                                   - lastNumber.tightBoundingRect.x - lastNumber.tightBoundingRect.width)

    // (the measure of the name is a pixel more than is seen of it)
    readonly property real nameWidth: Math.round(nameText.tightBoundingRect.width) - 1 + root.namePadding * 2

    // (not asked from the row of its parts: that is not laid out while this is hidden, and the bar
    // needs to know it before)
    // (always all of it, on every page: the others on the bar make room for it)
    width: root.nameWidth - root.line + root.numbersWidth
    readonly property real numbersWidth: root.choices.length * (root.partWidth - root.line) + root.line
    height: Math.round(24 * root.zoom)

    HoverHandler {
        id: hover
    }

    TextMetrics {
        id: lastNumber

        text: root.choices[root.choices.length - 1]
        font.family: nameLabel.font.family
        font.pixelSize: Math.round(11 * root.zoom)
        font.bold: true
    }

    TextMetrics {
        id: nameText

        text: nameLabel.text
        font: nameLabel.font
    }

    // What the style draws under the mouse, as on the buttons. Its frame has round corners and
    // this box has none: only the middle of it is seen, with the same two lines around it, square.
    Rectangle {
        anchors.centerIn: parent
        width: root.width
        height: root.boxHeight
        color: "#0b0b0b"
        visible: hover.hovered

        Item {
            anchors.fill: parent
            anchors.margins: 1
            clip: true

            StylePrivate.StyleItem {
                anchors.fill: parent
                anchors.margins: -6
                control: root
                elementType: "toolbutton"
                hover: hover.hovered
                flat: true
                text: ""
            }

            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: 1
                border.color: "#323232"
            }
        }
    }

    Row {
        id: parts

        anchors.verticalCenter: parent.verticalCenter
        spacing: -root.line

        Item {
            width: root.nameWidth
            height: root.boxHeight

            Label {
                id: nameLabel

                x: root.namePadding - Math.round(nameText.tightBoundingRect.x)
                anchors.verticalCenter: parent.verticalCenter
                text: "Per row"
                color: "#c8c8c8"
                font.pointSize: 9 * root.zoom
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.ArrowCursor
                onClicked: root.chosen(root.choices.find(choice => choice !== root.value))
            }
        }

        Repeater {
            model: root.choices

            Item {
                id: part

                required property int index
                required property int modelData

                readonly property bool inUse: modelData === root.value

                width: root.partWidth
                height: root.boxHeight

                // (up to the lines around it)
                Rectangle {
                    readonly property int from: root.lineAt + 1
                    readonly property int to: part.index < root.choices.length - 1 ? part.width - root.line + root.lineAt : part.width - 1

                    visible: part.inUse
                    x: from
                    y: 1
                    width: to - from
                    height: part.height - 2
                    color: root.ink
                }

                Rectangle {
                    x: root.lineAt
                    y: 1
                    width: 1
                    height: part.height - 2
                    color: root.lineColor
                }

                Label {
                    anchors.centerIn: parent
                    text: part.modelData
                    color: part.inUse ? "#141414" : root.ink
                    font.pixelSize: Math.round(11 * root.zoom)
                    font.bold: part.inUse
                }

                MouseArea {
                    anchors.fill: parent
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

    Rectangle {
        anchors.centerIn: parent
        width: root.width
        height: root.boxHeight
        color: "transparent"
        border.width: 1
        border.color: root.lineColor
    }
}
