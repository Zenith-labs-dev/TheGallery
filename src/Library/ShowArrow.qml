/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

// An arrow on a curtain of a show's page: to the show before or after it in its category.
// (On the episodes of a season: to the season before or after it; target is then a season.)
// A gold chevron on a near-black disc, slightly see-through until the pointer is over it;
// greyed where there is no show to go to.
Item {
    id: root

    // points to the left (the show before) or to the right (the show after)
    property bool pointsLeft: false
    // the show it goes to, null at the first / last show of the category
    property var target: null
    // said in place of a show's name where there is none
    property string endText: ""

    // being placed by the user: it is dragged about, a click on it opens no show
    property bool moving: false

    readonly property bool usable: target !== null
    readonly property color gold: "#E0B65A"
    readonly property color ink: "#1C1C1C"

    signal clicked()
    // right-clicked: its small menu is wanted
    signal menuRequested()
    // dragged so that its middle is at (x, y) of its parent; alone: without the other arrow
    signal dragged(x: real, y: real, alone: bool)
    signal dropped()

    opacity: moving ? 0.95 : (!usable ? 0.28 : (pointer.hovered ? 1.0 : 0.6))

    Behavior on opacity {
        NumberAnimation { duration: 120 }
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.ink
        opacity: root.usable && pointer.hovered ? 0.92 : 0.7
        border.width: 1
        border.color: root.usable ? Qt.alpha(root.gold, pointer.hovered ? 0.9 : 0.35) : Qt.alpha("#8a8a8a", 0.4)
    }

    Canvas {
        id: chevron

        readonly property color stroke: root.usable ? root.gold : "#8a8a8a"

        anchors.fill: parent
        onStrokeChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const reach = width * 0.15
            const middle = width / 2 + (root.pointsLeft ? -reach * 0.25 : reach * 0.25)
            const tip = root.pointsLeft ? middle - reach / 2 : middle + reach / 2
            const tail = root.pointsLeft ? middle + reach / 2 : middle - reach / 2
            ctx.lineWidth = Math.max(1.6, width * 0.055)
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.strokeStyle = stroke
            ctx.beginPath()
            ctx.moveTo(tail, height / 2 - reach * 1.25)
            ctx.lineTo(tip, height / 2)
            ctx.lineTo(tail, height / 2 + reach * 1.25)
            ctx.stroke()
        }
    }

    // a faint outline while it can be moved
    Rectangle {
        visible: root.moving
        anchors.fill: parent
        anchors.margins: -5
        radius: 4
        color: "transparent"
        border.width: 1
        border.color: Qt.alpha(root.gold, 0.45)
    }

    HoverHandler {
        id: pointer

        cursorShape: root.moving ? Qt.SizeAllCursor : (root.usable ? Qt.PointingHandCursor : Qt.ArrowCursor)
    }

    TapHandler {
        enabled: root.usable && !root.moving
        onTapped: root.clicked()
    }

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: root.menuRequested()
    }

    MouseArea {
        // where on the arrow it was taken hold of, from its middle
        property real holdX: 0
        property real holdY: 0

        anchors.fill: parent
        anchors.margins: -5
        enabled: root.moving
        visible: root.moving
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.SizeAllCursor
        preventStealing: true
        onPressed: mouse => {
            const spot = mapToItem(root, mouse.x, mouse.y)
            holdX = spot.x - root.width / 2
            holdY = spot.y - root.height / 2
        }
        onPositionChanged: mouse => {
            if (pressed) {
                const spot = mapToItem(root.parent, mouse.x, mouse.y)
                root.dragged(spot.x - holdX, spot.y - holdY, (mouse.modifiers & Qt.ShiftModifier) !== 0)
            }
        }
        onReleased: root.dropped()
    }

    ToolTip.visible: pointer.hovered && !root.moving
    ToolTip.delay: 250
    ToolTip.text: root.usable ? root.target.name : root.endText
}
