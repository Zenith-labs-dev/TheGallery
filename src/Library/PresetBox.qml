/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

// Icon presets on a show's page, on the library's bar: once a preset was added for the show,
// a switch for it (and which one, if there are several), and "Save as preset" to make a pack
// of the pictures the show uses now. Made to go with the controls next to it (TabLabelBox).
Row {
    id: root

    // the show: its folder and its name
    required property string path
    required property string name
    // where the bar is short of room: without names; all in one small menu; that menu as just an arrow
    property bool compact: false
    property bool collapsed: false
    property bool tiny: false

    // how large it is drawn: 1 as it was made, larger with a taller top bar
    property real zoom: 1

    signal saveRequested()
    // the show is to be equipped with the preset that is picked: its episodes copied into its season folders
    signal equipRequested(packId: string, packLabel: string)

    // the preset that is picked lists the episodes of its seasons
    readonly property bool canEquip: hasPresets && PresetStore.revision >= 0
                                     && PresetStore.seasonsOf(state.pack).some(season => season.first > 0)

    function equip() : void {
        const picked = root.picked
        root.equipRequested(root.state.pack, picked ? picked.label : "")
    }

    readonly property color ink: "#e6e6e6"
    // { packs, pack, on } (see PresetStore)
    readonly property var state: {
        return root.path === "" || PresetStore.revision < 0 ? {packs: [], pack: "", on: false} : PresetStore.stateFor(root.path, root.name)
    }
    readonly property bool hasPresets: state.packs.length > 0
    // the preset that is picked: { id, label, title ("Name — by Creator"), ... }, null without one
    readonly property var picked: state.packs.find(pack => pack.id === state.pack) ?? null
    readonly property bool on: state.on

    spacing: Math.round((root.compact ? 7 : 10) * root.zoom)
    height: Math.round(24 * root.zoom)

    Label {
        visible: root.hasPresets && !root.collapsed && !(root.compact && root.state.packs.length > 1)
        anchors.verticalCenter: parent.verticalCenter
        text: "Preset"
        color: "#c8c8c8"
        font.pointSize: 9 * root.zoom
    }

    // on: the show and its seasons use the preset's pictures; off: what they showed before
    Item {
        visible: root.hasPresets && !root.collapsed
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round(30 * root.zoom)
        height: Math.round(16 * root.zoom)

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: switchMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
            border.width: 1.2 * root.zoom
            border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.on ? 1 : 120 / 255)
            antialiasing: true
        }

        Rectangle {
            x: root.on ? parent.width - width - Math.round(3 * root.zoom) : Math.round(3 * root.zoom)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(10 * root.zoom)
            height: width
            radius: width / 2
            color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.on ? 1 : 120 / 255)
            antialiasing: true

            Behavior on x {
                NumberAnimation { duration: 90 }
            }
        }

        MouseArea {
            id: switchMouseArea

            anchors.fill: parent
            anchors.margins: -Math.round(4 * root.zoom)
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: PresetStore.setOn(root.path, root.name, !root.on)
        }
    }

    // the preset's name and who made it (with several presets, the picker says it)
    Label {
        id: creditLabel

        visible: root.picked !== null && !root.collapsed && root.state.packs.length === 1
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, (root.compact ? 186 : 340) * root.zoom)
        text: root.picked ? root.picked.title : ""
        textFormat: Text.PlainText
        color: root.ink
        font.pixelSize: Math.round(11 * root.zoom)
        elide: Text.ElideRight

        HoverHandler {
            id: creditHover
        }

        ToolTip.text: root.picked ? root.picked.label : ""
        ToolTip.visible: creditHover.hovered && creditLabel.truncated
        ToolTip.delay: 500
    }

    // several presets for the show: the one picked, a click lists them
    Rectangle {
        id: picker

        readonly property var picked: root.picked

        visible: root.state.packs.length > 1 && !root.collapsed
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(pickedLabel.implicitWidth, (root.compact ? 112 : 280) * root.zoom) + Math.round(22 * root.zoom)
        height: Math.round(18 * root.zoom)
        color: pickerMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
        border.width: Math.round(1 * root.zoom)
        border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 185 / 255)

        Label {
            id: pickedLabel

            x: Math.round(6 * root.zoom)
            width: parent.width - Math.round(22 * root.zoom)
            anchors.verticalCenter: parent.verticalCenter
            text: picker.picked ? picker.picked.label : ""
            textFormat: Text.PlainText
            color: root.ink
            font.pixelSize: Math.round(11 * root.zoom)
            elide: Text.ElideRight
        }

        Label {
            anchors.right: parent.right
            anchors.rightMargin: Math.round(5 * root.zoom)
            anchors.verticalCenter: parent.verticalCenter
            text: "▾"
            color: root.ink
            font.pixelSize: Math.round(11 * root.zoom)
        }

        MouseArea {
            id: pickerMouseArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: pickerMenu.popup(picker, 0, picker.height)
        }

        Menu {
            id: pickerMenu

            Repeater {
                model: root.state.packs

                MenuItem {
                    required property var modelData

                    text: modelData.label
                    checkable: true
                    checked: modelData.id === root.state.pack
                    onTriggered: PresetStore.choose(root.path, modelData.id)
                }
            }
        }
    }

    // copies episode files into the season folders of the preset (a list is shown first)
    Rectangle {
        visible: root.canEquip && !root.collapsed
        anchors.verticalCenter: parent.verticalCenter
        width: equipLabel.implicitWidth + Math.round(16 * root.zoom)
        height: Math.round(18 * root.zoom)
        color: equipMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
        border.width: Math.round(1 * root.zoom)
        border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 185 / 255)

        Label {
            id: equipLabel

            anchors.centerIn: parent
            text: "Equip"
            color: root.ink
            font.pixelSize: Math.round(11 * root.zoom)
        }

        MouseArea {
            id: equipMouseArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: root.equip()
        }
    }

    // a pack of the pictures the show and its seasons use now, saved to ~/Gallery Presets
    Rectangle {
        visible: !root.collapsed
        anchors.verticalCenter: parent.verticalCenter
        width: saveLabel.implicitWidth + Math.round(16 * root.zoom)
        height: Math.round(18 * root.zoom)
        color: saveMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
        border.width: Math.round(1 * root.zoom)
        border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 185 / 255)

        Label {
            id: saveLabel

            anchors.centerIn: parent
            text: root.compact && root.hasPresets ? "Save" : "Save as preset"
            color: root.ink
            font.pixelSize: Math.round(11 * root.zoom)
        }

        MouseArea {
            id: saveMouseArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: root.saveRequested()
        }
    }

    // a narrow window: the same in one small menu
    Rectangle {
        id: menuBox

        visible: root.collapsed
        anchors.verticalCenter: parent.verticalCenter
        width: root.tiny ? Math.round(20 * root.zoom) : menuLabel.implicitWidth + Math.round(16 * root.zoom)
        height: Math.round(18 * root.zoom)
        color: root.on ? root.ink
                       : menuMouseArea.containsMouse ? Qt.rgba(1, 1, 1, 30 / 255) : "transparent"
        border.width: Math.round(1 * root.zoom)
        border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 185 / 255)

        Label {
            id: menuLabel

            anchors.centerIn: parent
            text: root.tiny ? "▾" : "Preset ▾"
            color: root.on ? "#141414" : root.ink
            font.pixelSize: Math.round(11 * root.zoom)
        }

        MouseArea {
            id: menuMouseArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: collapsedMenu.popup(menuBox, 0, menuBox.height)
        }

        Menu {
            id: collapsedMenu

            MenuItem {
                text: "Use preset"
                visible: root.hasPresets
                height: visible ? implicitHeight : 0
                checkable: true
                checked: root.on
                onTriggered: PresetStore.setOn(root.path, root.name, !root.on)
            }

            Repeater {
                model: root.state.packs.length > 1 ? root.state.packs : []

                MenuItem {
                    required property var modelData

                    text: modelData.label
                    checkable: true
                    checked: modelData.id === root.state.pack
                    onTriggered: PresetStore.choose(root.path, modelData.id)
                }
            }

            MenuItem {
                text: root.picked ? root.picked.title : ""
                visible: root.picked !== null && root.state.packs.length === 1
                height: visible ? implicitHeight : 0
                enabled: false
            }

            MenuItem {
                text: "Equip…"
                visible: root.canEquip
                height: visible ? implicitHeight : 0
                onTriggered: root.equip()
            }

            MenuItem {
                text: "Save as preset…"
                onTriggered: root.saveRequested()
            }
        }
    }
}
