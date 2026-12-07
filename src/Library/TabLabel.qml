/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import Qt5Compat.GraphicalEffects

// What is written on the tab of a season's folder, like on a filing cabinet: "No. 3".
// The item covers the tab and the plain strip under it; the text is as large as fits there,
// starts at the left and is never cut off: it gets smaller instead.
//
// The letters look like gold foil stamped on the spine of a leather book, the same on every
// folder: solid gold, a little lighter at the top than at the bottom, a thin dark edge around
// them and a light line along their top, as if embossed.
Item {
    id: root

    property string text: ""
    // how wide the tab is, and how much room there is under the tab (the strip of the folder)
    property real tabWidth: 0
    property real roomWidth: tabWidth
    // "gold" (antique gold foil, for dark folders) or "black" (an elegant near-black pressed
    // into the folder, for folders that are not dark): the preset in use says which
    property string tone: "gold"
    readonly property bool black: tone === "black"
    // ---- the black ----
    readonly property color ink: "#1C1C1C"
    // the faint light edge under the letters, as if they were pressed in
    readonly property color pressedEdge: Qt.rgba(1, 1, 1, 0.42)

    // ---- the gold ----
    readonly property color goldTop: "#E0B65A"
    readonly property color goldBottom: "#A8741E"
    readonly property color edge: "#4A3008"
    // the light line along the top of the letters
    readonly property color highlight: "#F6E2A6"

    readonly property real padding: Math.max(2, height * 0.14)
    readonly property real smallestSize: 9
    // The size of the letters: what suits the height of the tab and its strip; a longer text
    // (No. 01, Specials) is made smaller until it fits the tab. On a very small tile it stays
    // at a size that can be read and runs past the tab over the strip, and only when even
    // the strip is too short for that it gets smaller still.
    readonly property real letterSize: {
        const widthAt = size => probe.advanceWidth * size / 100
        let size = Math.max(1, height * 0.6)
        const tabRoom = Math.max(1, tabWidth - 2 * padding)
        if (widthAt(size) > tabRoom) {
            size = size * tabRoom / widthAt(size)
        }
        size = Math.max(root.smallestSize, size)
        const room = Math.max(1, roomWidth - 2 * padding)
        if (widthAt(size) > room) {
            size = size * room / widthAt(size)
        }
        return Math.max(4, Math.floor(size))
    }

    width: roomWidth

    // the text at 100 px: how wide it is, and where its letters begin and end in the line
    TextMetrics {
        id: probe

        text: root.text
        font.bold: true
        font.pixelSize: 100
    }

    component Letters: Text {
        text: root.text
        textFormat: Text.PlainText
        font.bold: true
        font.pixelSize: root.letterSize
        maximumLineCount: 1
    }

    Item {
        x: root.padding
        y: Math.round((root.height - height) / 2)
        width: fill.implicitWidth
        height: fill.implicitHeight

        // black: a faint light edge just under the letters, then the letters in near-black
        Letters {
            visible: root.black
            y: Math.max(1, Math.round(root.letterSize * 0.06))
            color: root.pressedEdge
        }
        Letters {
            visible: root.black
            color: root.ink
        }

        // the thin dark edge around the letters
        Letters {
            visible: !root.black
            color: root.edge
            style: Text.Outline
            styleColor: root.edge
        }

        // the letters themselves, only as the shape the gold is cut to
        Letters {
            id: fill

            visible: false
            color: "#ffffff"
        }

        // Solid gold, lighter at the top of the letters and deeper at their bottom,
        // with the light line right at the top.
        LinearGradient {
            // where the letters are in the line, from the top of the tallest to the baseline
            readonly property real lettersTop: fill.baselineOffset + probe.tightBoundingRect.y * root.letterSize / 100
            readonly property real lettersBottom: fill.baselineOffset

            visible: !root.black
            anchors.fill: fill
            source: fill
            start: Qt.point(0, lettersTop)
            end: Qt.point(0, Math.max(lettersTop + 1, lettersBottom))
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.highlight }
                GradientStop { position: 0.16; color: root.goldTop }
                GradientStop { position: 1.0; color: root.goldBottom }
            }
        }
    }
}
