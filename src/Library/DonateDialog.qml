/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.kde.kirigami as Kirigami


// The window of the library's "Donate" button: "Donate" (the donation link) and, once there is
// a Patreon link, "Patreon" next to it with what it gives. The links open in the system's
// browser, only when clicked (see Links.qml).
Dialog {
    id: root

    readonly property bool patreonShown: Links.patreon !== ""
    readonly property int buttonHeight: Kirigami.Units.gridUnit * 2

    // the header's Donate button, which the window is tucked into when minimised
    property Item minimiseTo

    // where it was left (it is moved by its top bar); not kept over a restart, so the first
    // time it opens in the middle of the app's window
    property bool placed: false
    property real leftX: 0
    property real leftY: 0
    property bool minimised: false
    // minimising: how far it is tucked into that button (0: shown as it is, 1: all the way in),
    // and the button's middle as seen from the window's own corner. The window is only ever
    // shrunk towards that point; its place (x and y) is never touched by it.
    property real tuck: 0
    property real tuckX: 0
    property real tuckY: 0
    // this opening or closing goes by way of the button (else it only fades, as dialogs do)
    property bool viaButton: false
    readonly property int tuckTime: 250

    property Scale tuckScale: Scale {
        origin.x: root.tuckX
        origin.y: root.tuckY
        xScale: 1 - root.tuck * 0.96
        yScale: 1 - root.tuck * 0.96
    }

    Component.onCompleted: contentItem.parent.transform = [tuckScale]

    onOpened: viaButton = false
    onClosed: {
        viaButton = false
        tuck = 0
    }

    enter: Transition {
        NumberAnimation {
            property: "opacity"
            from: 0
            to: 1
            duration: root.viaButton ? root.tuckTime : Kirigami.Units.longDuration
            easing.type: root.viaButton ? Easing.OutCubic : Easing.InOutQuad
        }
        NumberAnimation {
            target: root
            property: "tuck"
            from: root.viaButton ? 1 : 0
            to: 0
            duration: root.viaButton ? root.tuckTime : 0
            easing.type: Easing.OutCubic
        }
    }

    exit: Transition {
        NumberAnimation {
            property: "opacity"
            from: 1
            to: 0
            duration: root.viaButton ? root.tuckTime : Kirigami.Units.longDuration
            easing.type: root.viaButton ? Easing.InCubic : Easing.InOutQuad
        }
        NumberAnimation {
            target: root
            property: "tuck"
            from: 0
            to: root.viaButton ? 1 : 0
            duration: root.viaButton ? root.tuckTime : 0
            easing.type: Easing.InOutCubic
        }
    }

    function middle() : point {
        return Qt.point(Math.round((parent.width - width) / 2), Math.round((parent.height - height) / 2))
    }

    // (it stays reachable: never further out of the app's window than its top bar allows)
    function moveTo(toX: real, toY: real) : void {
        x = Math.round(Math.max(Math.min(0, parent.width - width), Math.min(Math.max(0, parent.width - width), toX)))
        y = Math.round(Math.max(0, Math.min(Math.max(0, parent.height - height), toY)))
        leftX = x
        leftY = y
        placed = true
    }

    // where the header's Donate button is right now, from the window's corner
    function aim() : void {
        if (minimiseTo) {
            const at = minimiseTo.mapToItem(parent, minimiseTo.width / 2, minimiseTo.height / 2)
            tuckX = at.x - x
            tuckY = at.y - y
        } else {
            tuckX = width / 2
            tuckY = height / 2
        }
    }

    // the header's Donate button: opens it, or brings it back out of the button
    function bringUp() : void {
        if (visible) {
            return
        }
        if (!placed) {
            const at = middle()
            leftX = at.x
            leftY = at.y
        }
        x = leftX
        y = leftY
        viaButton = minimised
        minimised = false
        if (viaButton) {
            aim()
            tuck = 1
        }
        open()
    }

    function minimise() : void {
        if (!opened) {
            return
        }
        if (!placed) {
            leftX = x
            leftY = y
        }
        aim()
        viaButton = true
        minimised = true
        close()
    }

    parent: Overlay.overlay
    // (the style puts dialogs in the middle and holds them there; this one is placed by x and y)
    anchors.centerIn: undefined
    width: 746
    height: 421
    modal: true
    title: "Donate"
    standardButtons: Dialog.Close

    // its top bar: the title, minimise and close; dragged, it moves the window
    header: Item {
        implicitHeight: headerRow.implicitHeight + Kirigami.Units.smallSpacing * 2

        MouseArea {
            property point start
            property point startAt

            anchors.fill: parent
            preventStealing: true
            onPressed: mouse => {
                start = mapToItem(root.parent, mouse.x, mouse.y)
                startAt = Qt.point(root.x, root.y)
            }
            onPositionChanged: mouse => {
                if (pressed && root.opened) {
                    const now = mapToItem(root.parent, mouse.x, mouse.y)
                    root.moveTo(startAt.x + now.x - start.x, startAt.y + now.y - start.y)
                }
            }
        }

        RowLayout {
            id: headerRow

            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.smallSpacing
            anchors.topMargin: Kirigami.Units.smallSpacing
            anchors.bottomMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Heading {
                text: root.title
                level: 2
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            ToolButton {
                // (a plain line: the theme's own minimise icon is an arrow down)
                text: "−"
                font.bold: true
                Accessible.name: "Minimise"
                onClicked: root.minimise()

                ToolTip.text: "Minimise"
                ToolTip.visible: hovered
                ToolTip.delay: Kirigami.Units.toolTipDelay
            }

            ToolButton {
                icon.name: "window-close"
                Accessible.name: "Close"
                onClicked: root.close()

                ToolTip.text: "Close"
                ToolTip.visible: hovered
                ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }
    }

    contentItem: GridLayout {
        columns: root.patreonShown ? 2 : 1
        columnSpacing: Kirigami.Units.largeSpacing
        rowSpacing: Kirigami.Units.smallSpacing

        Button {
            id: donateButton

            text: "Donate"
            onClicked: Links.open(Links.donation)
            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
            // (as tall as the Patreon button, which has to fit Patreon's logo with its clear space)
            Layout.preferredHeight: root.buttonHeight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
        }

        // Patreon's own horizontal lockup (logo and wordmark in one file, with its clear space in
        // it), unchanged: never stretched, recoloured or put next to a "Patreon" of our own. The
        // brand kit has it in black only, so the button is light whatever the theme is.
        Button {
            id: patreonButton

            visible: root.patreonShown
            onClicked: Links.open(Links.patreon)
            Accessible.name: "Patreon"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
            Layout.preferredHeight: root.buttonHeight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop

            background: Rectangle {
                radius: 3
                color: patreonButton.down ? "#d9d9d9" : (patreonButton.hovered ? "#f0f0f0" : "#ffffff")
                border.width: patreonButton.hovered || patreonButton.visualFocus ? 2 : 1
                border.color: patreonButton.hovered || patreonButton.visualFocus
                              ? Kirigami.Theme.highlightColor : Qt.rgba(0, 0, 0, 0.35)
            }

            contentItem: Item {
                Image {
                    anchors.centerIn: parent
                    height: Math.min(parent.height, parent.width * 227.1 / 749.3)
                    width: height * 749.3 / 227.1
                    source: Qt.resolvedUrl("icons/patreon-lockup-horizontal-black.svg")
                    sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                    sourceSize.height: Math.round(height * Screen.devicePixelRatio)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
            }
        }

        Item {
            visible: root.patreonShown
            Layout.preferredWidth: 1
            Layout.preferredHeight: 1
        }

        Label {
            text: "$5 a month: early access to new versions and beta builds of future apps."
            visible: root.patreonShown
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            opacity: 0.8
            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
            Layout.fillWidth: true
        }

        // (what is left of a taller window is under them)
        Item {
            Layout.columnSpan: root.patreonShown ? 2 : 1
            Layout.fillHeight: true
        }
    }
}
