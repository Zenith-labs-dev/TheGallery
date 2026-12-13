/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick

// Over a button of the library's top bar: a quick click is the button's click; pressed and held
// for a moment, or pressed and moved a few pixels, the button is dragged along the bar instead
// (see TopBarLayout), and that is never a click.
MouseArea {
    id: root

    // the block of the bar this button is
    required property string key
    // the TopBarLayout of the bar
    required property var bar
    // the parent is a button (it is shown pressed, and its clicked() is the click)
    property bool isButton: true
    // Lying over a control with parts of its own to click (Plain / SE 01, 4 | 5, the preset
    // controls): a click (not a drag) goes on to the part under it.
    property bool passClicks: false
    // (this press became a drag)
    property bool dragged: false
    // the button is being dragged
    property bool held: false
    // where it was pressed, and how far the pointer goes before that is a drag
    property real pressX: 0
    readonly property real slack: 6

    function take() : void {
        if (!root.pressed || root.held || root.bar.dragging) {
            return
        }
        holdTimer.stop()
        root.look(false)
        root.held = true
        root.dragged = true
        root.bar.begin(root.key, root.pressX)
        root.bar.move(root.inRow(root.mouseX))
    }

    signal activated()

    function look(down: bool) : void {
        if (root.isButton) {
            root.parent.down = down ? true : undefined
        }
    }

    function inRow(x: real) : real {
        return root.mapToItem(root.bar.row, x, 0).x
    }

    anchors.fill: parent
    acceptedButtons: Qt.LeftButton
    preventStealing: true
    propagateComposedEvents: root.passClicks

    onPressed: mouse => {
        root.held = false
        root.dragged = false
        root.pressX = mouse.x
        root.look(true)
        holdTimer.restart()
    }
    onPositionChanged: mouse => {
        if (root.held) {
            root.bar.move(root.inRow(mouse.x))
        } else if (root.pressed) {
            if (Math.abs(mouse.x - root.pressX) > root.slack) {
                root.take()
            } else {
                root.look(root.containsMouse)
            }
        }
    }
    onReleased: {
        holdTimer.stop()
        root.look(false)
        if (root.held) {
            root.held = false
            root.bar.end()
        } else if (root.containsMouse) {
            root.activated()
        }
    }
    onCanceled: {
        holdTimer.stop()
        root.look(false)
        if (root.held) {
            root.held = false
            root.bar.cancel()
        }
    }
    onClicked: mouse => {
        mouse.accepted = !(root.passClicks && !root.dragged)
    }
    onActivated: {
        if (root.isButton) {
            root.parent.clicked()
        }
    }

    Timer {
        id: holdTimer

        interval: 250
        onTriggered: root.take()
    }
}
