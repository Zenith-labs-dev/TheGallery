/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick

// Over a button of the library's top bar: a click is the button's click; pressed and moved a
// few pixels (as in Muon: 6, larger with a taller bar), the button is dragged along the bar
// instead (see TopBarLayout), and that is never a click.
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
    // (this press moved while the buttons are locked: told why nothing moves)
    property bool hinted: false
    // the button is being dragged
    property bool held: false
    // where it was pressed, and how far the pointer goes before that is a drag
    property real pressX: 0
    readonly property real slack: 6 * root.bar.zoom

    function take() : void {
        if (!root.pressed || root.held || root.bar.dragging) {
            return
        }
        root.look(false)
        root.held = true
        root.dragged = true
        // (from the left end of what is dragged: this can lie over it, beside it in the bar, and
        // then its parent is the bar)
        root.bar.begin(root.key, root.mapToItem(root.anchors.fill, root.pressX, 0).x)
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
        root.hinted = false
        root.pressX = mouse.x
        root.look(true)
    }
    onPositionChanged: mouse => {
        if (root.held) {
            root.bar.move(root.inRow(mouse.x))
        } else if (root.pressed) {
            if (Math.abs(mouse.x - root.pressX) > root.slack && root.bar.locked) {
                // (locked: no drag; let go on it, it is a click)
                if (!root.hinted) {
                    root.hinted = true
                    root.bar.lockedHint(root.inRow(mouse.x), "Buttons are locked (right-click to unlock)")
                }
                root.look(root.containsMouse)
            } else if (Math.abs(mouse.x - root.pressX) > root.slack) {
                root.take()
            } else {
                root.look(root.containsMouse)
            }
        }
    }
    onReleased: {
        root.look(false)
        if (root.held) {
            root.held = false
            root.bar.end()
        } else if (root.containsMouse) {
            root.activated()
        }
    }
    onCanceled: {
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
}
