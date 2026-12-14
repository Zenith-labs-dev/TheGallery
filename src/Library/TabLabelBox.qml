/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.haruna.settings

// The look of the season folders, on the library's bar: two small boxes joined into one
// control. Left: the word "Plain". Right: "Labelled", written
// the way the labels are ("SE 01", "S 01", "No. 01", as set in Settings → General) in their
// gold. The one in use is lit, the other is dim; a click on either switches straight to it.
// The labels belong to a preset's look: where no preset is switched on (applies: false) the
// whole control is greyed out. Made to go with the controls next to it (ColumnsToggle).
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

    // (kept for the bar: the control has no name in front any more, so it is the same either way)
    property bool compact: false

    // how large it is drawn: 1 as it was made, larger with a taller top bar
    property real zoom: 1
    // false on the page of a show without a preset switched on: nothing to flip there
    property bool applies: true
    // (false while something on the bar is dragged)
    property bool tipShown: true

    function choose(labelled: bool) : void {
        if (root.applies && labelled !== root.labelled) {
            LibrarySettings.seasonTabLabels = labelled
            LibrarySettings.save()
        }
    }

    // they share the line between them
    spacing: -Math.round(1 * root.zoom)
    height: Math.round(24 * root.zoom)
    opacity: root.applies ? 1 : 0.3

    component Part : Rectangle {
        id: part

        // this is the look in use
        required property bool inUse
        required property string tip
        readonly property alias hovered: partMouseArea.containsMouse

        signal picked()

        anchors.verticalCenter: parent.verticalCenter
        height: Math.round(18 * root.zoom)
        // in use: a light, bright box; the other one: dim, a little less so under the mouse
        color: inUse ? "#f4f4f4" : hovered && root.applies ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
        border.width: Math.round(1 * root.zoom)
        border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, inUse ? 1 : 110 / 255)
        z: inUse ? 1 : 0

        MouseArea {
            id: partMouseArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: part.picked()
        }

        ToolTip.text: root.applies ? part.tip : "Switch a preset on for this show first"
        ToolTip.visible: hovered && root.tipShown
        ToolTip.delay: 600
    }

    // Plain: the word, written like the label next to it
    Part {
        id: plainPart

        width: plainLabel.implicitWidth + Math.round(14 * root.zoom)
        inUse: !root.labelled
        tip: "Plain folders"
        onPicked: root.choose(false)

        Label {
            id: plainLabel

            anchors.centerIn: parent
            text: "Plain"
            color: plainPart.inUse ? "#141414" : root.ink
            opacity: plainPart.inUse ? 1 : plainPart.hovered && root.applies ? 0.75 : 0.5
            font.pixelSize: Math.round(11 * root.zoom)
            font.bold: true
        }
    }

    // Labelled: how the labels read, in their gold
    Part {
        id: labelledPart

        width: sampleLabel.implicitWidth + Math.round(14 * root.zoom)
        inUse: root.labelled
        tip: "Labelled folders"
        onPicked: root.choose(true)

        Label {
            id: sampleLabel

            anchors.centerIn: parent
            text: root.sample
            // the gold of the tab labels: its deep end on the lit box (to be read on white), its light end when dim
            color: labelledPart.inUse ? "#8F5F12" : "#E0B65A"
            opacity: labelledPart.inUse ? 1 : labelledPart.hovered && root.applies ? 0.75 : 0.5
            font.pixelSize: Math.round(11 * root.zoom)
            font.bold: true
        }
    }
}
