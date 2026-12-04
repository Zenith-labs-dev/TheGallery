/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

// How many tiles per row a grid has ("Shows per row", "Episodes per row"): a small box in the
// look of the play bar's speed box. A click opens the list of numbers, the mouse wheel over
// it steps through them without opening it.
Row {
    id: root

    required property string text
    // the number in use
    required property int value
    property int from: 4
    property int to: 12

    // another number was picked, from the list or with the wheel
    signal chosen(int count)

    readonly property var choices: {
        const list = []
        for (let count = root.from; count <= root.to; ++count) {
            list.push(count)
        }
        return list
    }
    // what is left of the wheel's movement after whole notches (touchpads send small steps)
    property int wheelRest: 0

    function label(count: int) : string {
        return String(count)
    }

    // down is one more, up one less, without wrapping around
    function wheel(angleDeltaY: int) : void {
        root.wheelRest += angleDeltaY
        const notches = root.wheelRest > 0 ? Math.floor(root.wheelRest / 120) : Math.ceil(root.wheelRest / 120)
        if (notches === 0) {
            return
        }
        root.wheelRest -= notches * 120
        const next = Math.max(root.from, Math.min(root.to, root.value - notches))
        if (next !== root.value) {
            root.chosen(next)
        }
    }

    spacing: Kirigami.Units.smallSpacing

    Label {
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        color: "#c8c8c8"
        font.pointSize: 9
    }

    Item {
        id: box

        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(boxLabel.implicitWidth + Kirigami.Units.largeSpacing * 2, Kirigami.Units.gridUnit * 3)
        height: boxLabel.implicitHeight + Kirigami.Units.smallSpacing * 2

        Rectangle {
            anchors.fill: parent
            radius: Kirigami.Units.cornerRadius
            // Muon Dark: "menu highlight" on hover, "seek bar" outline
            color: boxMouseArea.containsMouse || popup.visible ? "#282828" : "transparent"
            border.width: 1
            border.color: "#505050"
        }

        Label {
            id: boxLabel

            anchors.centerIn: parent
            text: root.label(root.value)
            color: boxMouseArea.containsMouse || popup.visible ? "#ffffff" : "#e1e1e1"
            font.pointSize: 9
            font.bold: true
        }

        MouseArea {
            id: boxMouseArea

            anchors.fill: parent
            hoverEnabled: true
            onClicked: popup.visible ? popup.close() : popup.open()
            // the wheel changes the number right away, and scrolls nothing else
            onWheel: wheel => {
                root.wheel(wheel.angleDelta.y)
                wheel.accepted = true
            }
        }

        Popup {
            id: popup

            // right below the box
            x: Math.round((box.width - width) / 2)
            y: box.height + Kirigami.Units.smallSpacing
            padding: Kirigami.Units.smallSpacing
            // modal without dimming: a click outside only closes the list
            modal: true
            dim: false
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            focus: false

            // Muon Dark: "menu background"
            background: Rectangle {
                color: "#0f0f0f"
                radius: Kirigami.Units.cornerRadius
                border.width: 1
                border.color: "#2d2d2d"
            }

            contentItem: Column {
                spacing: 0

                Repeater {
                    model: root.choices

                    Rectangle {
                        id: choice

                        required property int modelData
                        readonly property bool current: root.value === modelData

                        width: Kirigami.Units.gridUnit * 5
                        height: choiceLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
                        radius: Kirigami.Units.cornerRadius
                        // Muon Dark: "menu highlight"
                        color: choiceMouseArea.containsMouse ? "#282828" : "transparent"

                        Label {
                            anchors.left: parent.left
                            anchors.leftMargin: Kirigami.Units.smallSpacing
                            anchors.verticalCenter: parent.verticalCenter
                            text: "✓"
                            visible: choice.current
                            color: "#ffffff"
                            font.pointSize: 9
                        }

                        Label {
                            id: choiceLabel

                            anchors.left: parent.left
                            anchors.leftMargin: Kirigami.Units.gridUnit * 1.5
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.label(choice.modelData)
                            color: "#ffffff"
                            font.pointSize: 9
                            font.bold: choice.current
                        }

                        MouseArea {
                            id: choiceMouseArea

                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                root.chosen(choice.modelData)
                                popup.close()
                            }
                        }
                    }
                }
            }
        }
    }
}
