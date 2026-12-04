/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.haruna.settings

// The look of the season folders, on the library's bar: one button that flips between
// "Labelled" (the gold labels on the folder tabs; the button shows how they are written,
// "SE 01") and "Plain" (the same folders without labels), and shows which one is on.
// Only the shows on the list in the settings have labels. How the labels are written
// (No. / S / SE, two digits) is chosen in Settings → General; this is the same on / off
// setting as there. Made to go with the per-row slider (RulerSlider): its greys and font.
Row {
    id: root

    readonly property color ink: "#e6e6e6"
    readonly property bool labelled: LibrarySettings.seasonTabLabels
    // how a label reads with the settings as they are: "SE 01", "No. 1", ...
    readonly property string sample: {
        const style = LibrarySettings.seasonTabLabelStyle
        const letters = style === "short" ? "S" : style === "number" ? "No." : "SE"
        return "%1 %2".arg(letters).arg(LibrarySettings.seasonTabLabelTwoDigits ? "01" : "1")
    }

    // without the name in front, where the bar is short of room
    property bool compact: false

    function flip() : void {
        LibrarySettings.seasonTabLabels = !root.labelled
        LibrarySettings.save()
    }

    spacing: root.compact ? 7 : 10
    height: 24

    Label {
        visible: !root.compact
        anchors.verticalCenter: parent.verticalCenter
        text: "Folders"
        color: "#c8c8c8"
        font.pointSize: 9
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        // as wide as the wider of its two texts: it does not jump when flipped
        width: Math.max(sampleMetrics.width, plainMetrics.width) + 18
        height: 18
        // filled while the labels are on, like the part in use of a toggle
        color: root.labelled ? (flipMouseArea.containsMouse ? "#ffffff" : root.ink)
                             : flipMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
        border.width: 1
        border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 185 / 255)

        TextMetrics {
            id: sampleMetrics

            font: flipLabel.font
            text: root.sample
        }

        TextMetrics {
            id: plainMetrics

            font: flipLabel.font
            text: "Plain"
        }

        Label {
            id: flipLabel

            anchors.centerIn: parent
            text: root.labelled ? root.sample : "Plain"
            color: root.labelled ? "#141414" : root.ink
            font.pixelSize: 11
            font.bold: true
        }

        MouseArea {
            id: flipMouseArea

            anchors.fill: parent
            anchors.margins: -3
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: root.flip()
        }

        ToolTip.text: root.labelled ? "Folder look: Labelled (%1). Click for Plain.".arg(root.sample)
                                    : "Folder look: Plain. Click for Labelled (%1).".arg(root.sample)
        ToolTip.visible: flipMouseArea.containsMouse
        ToolTip.delay: 600
    }
}
