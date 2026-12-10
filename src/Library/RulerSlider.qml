/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

// A small ruler slider for a whole number:
//   (−)  a ruler with a tick per step and a grip  (+)   and the number centred under the ruler.
// Its sizes, colours and behaviour:
//  - the ticks up to the number are bright, the ones after it faint; every 5th is taller
//  - a press anywhere on the ruler puts the grip there and drags it, step by step
//  - − and + in small rings move one step
//  - the mouse wheel over it moves one step, up is one more, and scrolls nothing else
// On top of that, a click on the number lets one be typed (Enter takes it, Esc leaves it).
Item {
    id: root

    // the number in use
    required property int value
    property int from: 4
    property int to: 12

    // how the number is written; one that is not written as a whole number can't be typed
    property var textOf: count => String(count)
    property bool typed: true
    // once it was pressed, the arrow keys move it a step too
    property bool arrowKeys: false

    // another number was picked: by dragging, with a button, with the wheel or typed
    signal chosen(int count)

    // ---- measures (at scale 1) ----
    readonly property color ink: "#e6e6e6"            // its "menu text"
    readonly property int buttonSize: 16              // the − / + rings
    readonly property int buttonGap: 8                // ring to ruler
    property real stepWidth: 10.6                     // from one number to the next
    property int tickEvery: 1                         // a tick every so many numbers
    readonly property int rowHeight: 24               // the ruler's row, where a press grabs it
    readonly property int tickHeight: 5
    readonly property int tallTickHeight: 9           // every 5th
    readonly property int gripWidth: 4
    readonly property int gripHeight: 15
    // the ticks stand on this line
    readonly property int base: Math.round(rowHeight / 2 + 5)

    readonly property int steps: Math.max(1, root.to - root.from)
    readonly property int at: Math.max(0, Math.min(steps, root.value - root.from))
    readonly property int trackWidth: Math.round(steps * stepWidth)

    // what is left of the wheel's movement after whole notches (touchpads send small steps)
    property int wheelRest: 0

    function pick(count: int) : void {
        // a number that is being typed is dropped
        number.done(false)
        const next = Math.max(root.from, Math.min(root.to, count))
        if (next !== root.value) {
            root.chosen(next)
        }
    }

    // up is one more, down one less, without wrapping around
    function wheel(angleDeltaY: int) : void {
        root.wheelRest += angleDeltaY
        const notches = root.wheelRest > 0 ? Math.floor(root.wheelRest / 120) : Math.ceil(root.wheelRest / 120)
        if (notches === 0) {
            return
        }
        root.wheelRest -= notches * 120
        root.pick(root.value + notches)
    }

    function takeKeys() : void {
        if (root.arrowKeys) {
            root.forceActiveFocus()
        }
    }

    // the step of an arrow key, 0 for any other key
    function keyStep(event: var) : int {
        if (!root.arrowKeys || (event.modifiers & ~Qt.KeypadModifier) !== Qt.NoModifier) {
            return 0
        }
        return event.key === Qt.Key_Right || event.key === Qt.Key_Up ? 1
             : event.key === Qt.Key_Left || event.key === Qt.Key_Down ? -1 : 0
    }

    // (the arrows are for the slider then, not for the window's shortcuts)
    Keys.onShortcutOverride: event => event.accepted = root.keyStep(event) !== 0
    Keys.onPressed: event => {
        const step = root.keyStep(event)
        event.accepted = step !== 0
        if (step !== 0) {
            root.pick(root.value + step)
        }
    }

    // "−" or "+" in a small ring
    component StepButton: Item {
        id: button

        required property bool plus
        signal stepped()

        y: Math.round((root.rowHeight - root.buttonSize) / 2)
        width: root.buttonSize
        height: root.buttonSize

        readonly property color mark: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, buttonMouseArea.containsMouse ? 1 : 185 / 255)

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: buttonMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
            border.width: 1.2
            border.color: button.mark
            antialiasing: true
        }
        Rectangle {
            anchors.centerIn: parent
            width: root.buttonSize / 2
            height: 1.5
            color: button.mark
            antialiasing: true
        }
        Rectangle {
            anchors.centerIn: parent
            visible: button.plus
            width: 1.5
            height: root.buttonSize / 2
            color: button.mark
            antialiasing: true
        }

        MouseArea {
            id: buttonMouseArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onPressed: {
                root.takeKeys()
                button.stepped()
            }
        }
    }

    implicitWidth: buttonSize + buttonGap + trackWidth + buttonGap + buttonSize
    implicitHeight: number.y + number.height
    opacity: enabled ? 1 : 0.4

    // the wheel anywhere over it
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: wheel => {
            root.wheel(wheel.angleDelta.y)
            wheel.accepted = true
        }
    }

    StepButton {
        plus: false
        onStepped: root.pick(root.value - 1)
    }

    // the ruler: a tick a step, taller every 5; no line under them, no numbers on them
    Item {
        id: ruler

        x: root.buttonSize + root.buttonGap
        width: root.trackWidth
        height: root.rowHeight

        Repeater {
            model: Math.floor(root.steps / root.tickEvery) + 1

            Rectangle {
                required property int index

                readonly property int tall: index % 5 === 0 ? root.tallTickHeight : root.tickHeight

                x: Math.round(root.trackWidth * index * root.tickEvery / root.steps)
                y: root.base - tall
                width: 1
                height: tall
                color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, index * root.tickEvery <= root.at ? 1 : 70 / 255)
            }
        }

        // the grip, on the tick of the number
        Rectangle {
            x: Math.round(root.trackWidth * root.at / root.steps - root.gripWidth / 2 + 0.5)
            y: root.base - 13
            width: root.gripWidth
            height: root.gripHeight
            color: root.ink
        }

        // a press anywhere on the ruler's row takes the grip there; it follows while held
        MouseArea {
            x: -root.buttonGap / 2
            width: parent.width + root.buttonGap
            height: parent.height
            cursorShape: Qt.ArrowCursor
            // not taken away by a page that scrolls
            preventStealing: true

            function follow(mouseX: real) : void {
                const along = Math.max(0, Math.min(1, (mouseX + x) / Math.max(1, root.trackWidth)))
                root.pick(root.from + Math.round(along * root.steps))
            }

            onPressed: mouse => {
                root.takeKeys()
                follow(mouse.x)
            }
            onPositionChanged: mouse => {
                if (pressed) {
                    follow(mouse.x)
                }
            }
        }
    }

    StepButton {
        x: ruler.x + ruler.width + root.buttonGap
        plus: true
        onStepped: root.pick(root.value + 1)
    }

    // The number, live, centred under the ruler. A click: type one, Enter takes it (brought
    // into the range), Esc or a click elsewhere leaves it as it was.
    Item {
        id: number

        property bool editing: false

        function edit() : void {
            input.text = String(root.value)
            number.editing = true
            input.forceActiveFocus()
            input.selectAll()
        }

        function done(apply: bool) : void {
            if (!number.editing) {
                return
            }
            number.editing = false
            input.focus = false
            const typed = parseInt(input.text)
            if (apply && !isNaN(typed)) {
                root.pick(typed)
            }
        }

        x: Math.round(ruler.x + ruler.width / 2 - width / 2)
        y: root.base + 3
        width: Math.max(sizeLabel.implicitWidth + Kirigami.Units.largeSpacing, Kirigami.Units.gridUnit * 1.4)
        height: numberLabel.implicitHeight + 2

        // shown while a number is typed
        Rectangle {
            anchors.fill: parent
            visible: number.editing
            radius: 2
            color: "#282828"
            border.width: 1
            border.color: "#787878"
        }

        // as wide as the widest number
        Label {
            id: sizeLabel

            visible: false
            text: root.textOf(root.to)
            font: numberLabel.font
        }

        Label {
            id: numberLabel

            anchors.centerIn: parent
            visible: !number.editing
            text: root.textOf(root.value)
            color: "#ffffff"
            font.pixelSize: 11
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.typed
            cursorShape: Qt.ArrowCursor
            onClicked: number.edit()
        }

        TextInput {
            id: input

            anchors.fill: parent
            visible: number.editing
            enabled: number.editing
            horizontalAlignment: TextInput.AlignHCenter
            verticalAlignment: TextInput.AlignVCenter
            color: "#ffffff"
            selectionColor: "#505050"
            selectedTextColor: "#ffffff"
            font: numberLabel.font
            maximumLength: 2
            inputMethodHints: Qt.ImhDigitsOnly
            validator: IntValidator {
                bottom: 0
                top: 99
            }
            // Enter and Esc are for the number while it is typed, not for the window's shortcuts
            Keys.onShortcutOverride: event => {
                event.accepted = event.key === Qt.Key_Escape || event.key === Qt.Key_Return || event.key === Qt.Key_Enter
            }
            // also Enter with a number outside the range: it is brought into it
            Keys.onReturnPressed: number.done(true)
            Keys.onEnterPressed: number.done(true)
            Keys.onEscapePressed: number.done(false)
            onActiveFocusChanged: {
                if (!activeFocus) {
                    number.done(false)
                }
            }

            // the pointer stays an arrow; a click puts the text cursor as usual
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                cursorShape: Qt.ArrowCursor
            }
        }
    }

    // while a number is typed: a click anywhere else in the window leaves it as it was
    // (and still does what it would have done)
    MouseArea {
        parent: Overlay.overlay
        anchors.fill: parent
        visible: number.editing
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => {
            const inNumber = number.mapFromItem(this, mouse.x, mouse.y)
            if (!number.contains(inNumber)) {
                number.done(false)
            }
            mouse.accepted = false
        }
    }
}
