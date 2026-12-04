/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami

// TEMPORARY design tool: sliders for the spacings and sizes listed in Tuning.qml.
// A separate window, so it can be moved and resized; changes apply while dragging.
Window {
    id: root

    title: "Spacing tuning (temporary)"
    width: 620
    height: 720
    minimumWidth: 420
    minimumHeight: 300
    // floats above the player, also in full screen
    flags: Qt.Window | Qt.WindowStaysOnTopHint
    // Muon Dark: "player background"
    color: "#0f0f0f"

    property string lockInMessage: ""

    // one slider: label above, then  low word  [-]  ruler slider  [+]  high word
    component TuningSlider: ColumnLayout {
        id: row

        required property var definition
        readonly property real value: Tuning.values[definition.key]

        function change(by: real) : void {
            const next = Math.max(definition.min, Math.min(definition.max, row.value + by))
            Tuning.set(definition.key, next)
        }

        spacing: 2
        Layout.fillWidth: true

        Label {
            text: row.definition.label
            color: "#e6e6e6"
        }

        RowLayout {
            spacing: Kirigami.Units.smallSpacing
            Layout.fillWidth: true

            Label {
                text: row.definition.low
                color: "#787878"
                font: Kirigami.Theme.smallFont
                horizontalAlignment: Text.AlignRight
                Layout.preferredWidth: Kirigami.Units.gridUnit * 4
            }

            ToolButton {
                text: "−"
                focusPolicy: Qt.NoFocus
                autoRepeat: true
                onClicked: row.change(-row.definition.step)
                Layout.preferredWidth: height
            }

            // the slider gets longer when the panel is wider
            Slider {
                id: slider

                from: row.definition.min
                to: row.definition.max
                stepSize: row.definition.step
                snapMode: Slider.SnapAlways
                value: row.value
                live: true
                Layout.fillWidth: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 2

                onMoved: Tuning.set(row.definition.key, slider.value)

                // ruler: a tick per step, a taller one every 5, no numbers
                background: Item {
                    id: ruler

                    readonly property int steps: Math.round((slider.to - slider.from) / slider.stepSize)
                    // with very many steps a tick per step would be a solid line: every 2nd, 5th, ...
                    readonly property int every: Math.max(1, Math.ceil(steps / Math.max(1, slider.availableWidth / 5)))
                    readonly property real trackLeft: slider.leftPadding + handle.width / 2
                    readonly property real trackWidth: slider.availableWidth - handle.width

                    Rectangle {
                        x: ruler.trackLeft
                        y: parent.height - 3
                        width: ruler.trackWidth
                        height: 1
                        color: "#505050"
                    }

                    Repeater {
                        model: Math.floor(ruler.steps / ruler.every) + 1

                        Rectangle {
                            required property int index

                            readonly property int step: index * ruler.every
                            readonly property bool major: step % (5 * ruler.every) === 0

                            x: ruler.trackLeft + ruler.trackWidth * step / Math.max(1, ruler.steps)
                            y: parent.height - 3 - height
                            width: 1
                            height: major ? 12 : 6
                            color: major ? "#c8c8c8" : "#787878"
                        }
                    }
                }

                handle: Rectangle {
                    id: handle

                    x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                    y: 2
                    width: 10
                    height: slider.height - 8
                    radius: 2
                    color: slider.pressed ? "#ffffff" : "#e1e1e1"
                }
            }

            ToolButton {
                text: "+"
                focusPolicy: Qt.NoFocus
                autoRepeat: true
                onClicked: row.change(row.definition.step)
                Layout.preferredWidth: height
            }

            Label {
                text: row.definition.high
                color: "#787878"
                font: Kirigami.Theme.smallFont
                Layout.preferredWidth: Kirigami.Units.gridUnit * 4
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        ScrollView {
            id: scrollView

            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                width: scrollView.availableWidth
                spacing: Kirigami.Units.largeSpacing

                Repeater {
                    model: Tuning.sections

                    ColumnLayout {
                        id: section

                        required property var modelData

                        spacing: Kirigami.Units.smallSpacing
                        Layout.fillWidth: true

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: Kirigami.Units.largeSpacing

                            Kirigami.Heading {
                                text: section.modelData.title
                                level: 3
                                color: "#ffffff"
                                Layout.fillWidth: true
                            }

                            Button {
                                text: "Reset"
                                focusPolicy: Qt.NoFocus
                                onClicked: Tuning.resetSection(section.modelData.key)
                            }
                        }

                        // the grids: how many posters per row; their size follows from it
                        RowLayout {
                            visible: section.modelData.key === "grid"
                            Layout.fillWidth: true

                            // per category: the same choice as the box next to the category's title
                            Label {
                                text: Tuning.category !== "" ? "Shows per row (%1)".arg(Tuning.category)
                                                             : "Shows per row (open a category first)"
                                color: "#e6e6e6"
                            }

                            ComboBox {
                                id: perRow

                                enabled: Tuning.category !== ""
                                model: ["4", "5", "6", "7", "8", "9", "10", "11", "12"]
                                currentIndex: Tuning.showsPerRow - 4
                                onActivated: index => Tuning.setShowsPerRow(index + 4)
                                // the wheel is handled below
                                wheelEnabled: false

                                // the wheel steps like on the box next to the title, and doesn't
                                // scroll the panel; clicks go through to the dropdown
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.NoButton
                                    enabled: perRow.enabled
                                    onWheel: wheel => {
                                        Tuning.wheelShowsPerRow(wheel.angleDelta.y)
                                        wheel.accepted = true
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: Tuning.definitions.filter(definition => definition.section === section.modelData.key)

                            TuningSlider {
                                required property var modelData

                                definition: modelData
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true

            Label {
                text: root.lockInMessage
                color: "#c8c8c8"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }

            Button {
                text: "Lock in"
                focusPolicy: Qt.NoFocus
                onClicked: {
                    const file = Tuning.lockIn()
                    root.lockInMessage = file !== ""
                            ? "Saved as the new defaults in the code. They are built in the next time the app is built."
                            : "Could not write to the source folder; your values are still kept in the app's settings."
                }
            }
        }
    }
}
