/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

// "Presets" (once named "Elegance"): the home of all the icon presets. Every pack that was added, as tiles grouped
// by show (the newest version first), with its switch and a look at all its pictures.
// The packs live as .zip files in ~/Gallery Presets (PresetStore.exportFolder): what
// is put into that folder is added when this page opens.
ScrollView {
    id: root

    // the library (Library.categories)
    required property var categories
    // how much of each side the backdrop's curtains cover
    property real sideMargin: 0

    // [ { show, inLibrary, showPath, showName, category, categoryPath, packs: [ ... ] } ], see PresetStore.overview
    property var groups: []
    // packs in the folder that could not be added: [ { file, error } ]
    property var problems: []

    // to the show's page in the library
    signal showRequested(categoryPath: string, showPath: string)
    readonly property int packCount: groups.reduce((sum, group) => sum + group.packs.length, 0)

    // the gold of the folder tab labels (TabLabel): only on the preset tiles
    readonly property color gold: "#E0B65A"


    // reads the folder (new packs in it are added) and lists everything again
    function reload() : void {
        root.problems = PresetStore.syncFolder().problems
        root.groups = PresetStore.overview(root.categories)
    }

    // the names of the shows over their presets: a serif of the system
    readonly property string fallbackSerif: {
        const have = Qt.fontFamilies()
        for (const family of ["Linux Libertine O", "EB Garamond", "Libre Baskerville", "Noto Serif", "DejaVu Serif"]) {
            if (have.includes(family)) {
                return family
            }
        }
        return "serif"
    }

    contentWidth: availableWidth
    onVisibleChanged: {
        if (visible) {
            root.reload()
        }
    }

    Connections {
        target: PresetStore
        enabled: root.visible

        function onChanged() : void {
            root.groups = PresetStore.overview(root.categories)
        }
    }

    ColumnLayout {
        x: root.sideMargin + Kirigami.Units.gridUnit
        width: root.availableWidth - (root.sideMargin + Kirigami.Units.gridUnit) * 2
        spacing: Kirigami.Units.largeSpacing

        // the folder the presets live in: what is put there shows up here
        Flow {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true
            // (as the grids of the other pages start)
            Layout.topMargin: Kirigami.Units.largeSpacing

            Button {
                text: "Open Presets folder"
                icon.name: "folder-open"
                onClicked: PresetStore.openFolder()

                ToolTip.text: "Opens %1 in the file manager. A preset .zip put there shows up here.".arg(PresetStore.exportFolder)
                ToolTip.visible: hovered
                ToolTip.delay: 500
            }

            Button {
                text: "Reload"
                icon.name: "view-refresh"
                onClicked: root.reload()

                ToolTip.text: "Looks into the Presets folder again"
                ToolTip.visible: hovered
                ToolTip.delay: 500
            }

            Label {
                height: parent.children[0].height
                verticalAlignment: Text.AlignVCenter
                text: root.packCount === 1 ? "1 preset" : "%1 presets".arg(root.packCount)
                opacity: 0.7
            }
        }

        Label {
            text: "Got a preset .zip? Put it in your Presets folder, and it shows up here."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            opacity: 0.6
            Layout.fillWidth: true
        }

        Label {
            visible: root.problems.length > 0
            text: "Not presets, left alone:\n" + root.problems.map(problem => "%1: %2".arg(problem.file).arg(problem.error)).join("\n")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            opacity: 0.75
            Layout.fillWidth: true
        }

        Label {
            visible: root.packCount === 0
            text: "No presets yet. Save one from a show's page with \"Save as preset\", "
                  + "or put preset .zip files into %1.".arg(PresetStore.exportFolder)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            opacity: 0.8
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.gridUnit
        }

        Repeater {
            model: root.groups

            Column {
                id: group

                required property var modelData

                spacing: Kirigami.Units.largeSpacing
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.largeSpacing

                // the show, and whether it is in the library
                RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    width: group.width

                    Text {
                        text: group.modelData.show
                        textFormat: Text.PlainText
                        font.family: root.fallbackSerif
                        font.pixelSize: 22
                        color: "#e6e6e6"
                    }

                    Label {
                        text: group.modelData.inLibrary ? "in your library  ·  %1".arg(group.modelData.category) : "not in your library"
                        textFormat: Text.PlainText
                        opacity: group.modelData.inLibrary ? 0.7 : 0.5
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignBaseline
                    }
                }

                Flow {
                    spacing: Kirigami.Units.largeSpacing
                    width: group.width

                    Repeater {
                        model: group.modelData.packs

                        Rectangle {
                            id: tile

                            required property var modelData

                            width: Math.min(Kirigami.Units.gridUnit * 19, group.width)
                            height: tileColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
                            radius: Kirigami.Units.cornerRadius
                            color: Qt.rgba(0, 0, 0, 0.55)
                            border.width: 1
                            border.color: Qt.rgba(root.gold.r, root.gold.g, root.gold.b, tile.modelData.on ? 0.9 : 0.35)

                            // right-click: the same as the buttons, and "Delete preset"
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.RightButton
                                onClicked: {
                                    tileMenu.group = group.modelData
                                    tileMenu.pack = tile.modelData
                                    tileMenu.popup()
                                }
                            }

                            ColumnLayout {
                                id: tileColumn

                                anchors.fill: parent
                                anchors.margins: Kirigami.Units.largeSpacing
                                spacing: Kirigami.Units.smallSpacing

                                // a look at it: the show's picture and its first seasons
                                Row {
                                    spacing: Kirigami.Units.smallSpacing
                                    Layout.fillWidth: true

                                    Repeater {
                                        model: tile.modelData.previews

                                        Image {
                                            required property string modelData

                                            width: Math.floor((tile.width - Kirigami.Units.largeSpacing * 2 - Kirigami.Units.smallSpacing * 4) / 5)
                                            height: width
                                            source: modelData
                                            sourceSize.width: width * 2
                                            sourceSize.height: height * 2
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                        }
                                    }
                                }

                                Label {
                                    text: tile.modelData.name
                                    textFormat: Text.PlainText
                                    font.bold: true
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                    Layout.topMargin: Kirigami.Units.smallSpacing
                                }

                                Label {
                                    text: "by %1  ·  v%2%3".arg(tile.modelData.creator !== "" ? tile.modelData.creator : "unknown")
                                          .arg(tile.modelData.version)
                                          .arg(tile.modelData.date !== "" ? "  ·  " + tile.modelData.date : "")
                                    textFormat: Text.PlainText
                                    color: root.gold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Label {
                                    text: "for %1%2%3".arg(group.modelData.show)
                                          .arg(group.modelData.inLibrary ? "" : " (not in your library)")
                                          .arg(tile.modelData.perRow > 0 ? "  ·  %1 per row".arg(tile.modelData.perRow) : "")
                                    textFormat: Text.PlainText
                                    opacity: 0.7
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    spacing: Kirigami.Units.smallSpacing
                                    Layout.fillWidth: true
                                    Layout.topMargin: Kirigami.Units.smallSpacing

                                    // the show uses this preset
                                    Switch {
                                        // (no word next to it where the tile is narrow)
                                        text: tile.width < Kirigami.Units.gridUnit * 17 ? "" : checked ? "On" : "Off"
                                        checked: tile.modelData.on
                                        enabled: group.modelData.inLibrary
                                        onToggled: PresetStore.use(group.modelData.showPath, tile.modelData.id, checked)

                                        ToolTip.text: group.modelData.inLibrary ? "%1 uses this preset".arg(group.modelData.showName)
                                                                                : "The show is not in your library"
                                        ToolTip.visible: hovered
                                        ToolTip.delay: 500
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                    }

                                    // to the show's page; greyed out when the show is not in the library
                                    Button {
                                        text: "Open show"
                                        enabled: group.modelData.inLibrary
                                        onClicked: root.showRequested(group.modelData.categoryPath, group.modelData.showPath)

                                        // (a greyed out button does not notice the mouse itself)
                                        HoverHandler {
                                            id: openShowHover
                                        }

                                        ToolTip.text: "Not in your library"
                                        ToolTip.visible: !enabled && openShowHover.hovered
                                        ToolTip.delay: 500
                                    }

                                    // every picture of it, large; changes nothing
                                    Button {
                                        text: "Preview"
                                        onClicked: previewDialog.openFor(tile.modelData)

                                        ToolTip.text: "Look at all the pictures of this preset"
                                        ToolTip.visible: hovered
                                        ToolTip.delay: 500
                                    }
                                }

                            }
                        }
                    }
                }
            }
        }

        Item {
            implicitHeight: Kirigami.Units.gridUnit
        }
    }

    PresetPreview {
        id: previewDialog
    }

    Menu {
        id: tileMenu

        property var group: null
        property var pack: null

        MenuItem {
            text: tileMenu.pack && tileMenu.pack.on ? "Switch off" : "Switch on"
            enabled: tileMenu.group !== null && tileMenu.group.inLibrary
            onTriggered: PresetStore.use(tileMenu.group.showPath, tileMenu.pack.id, !tileMenu.pack.on)
        }

        MenuItem {
            text: "Open show"
            enabled: tileMenu.group !== null && tileMenu.group.inLibrary
            onTriggered: root.showRequested(tileMenu.group.categoryPath, tileMenu.group.showPath)
        }

        MenuItem {
            text: "Preview"
            onTriggered: previewDialog.openFor(tileMenu.pack)
        }

        MenuItem {
            text: "Open Presets folder"
            onTriggered: PresetStore.openFolder()
        }

        MenuSeparator {}

        MenuItem {
            text: "Delete preset…"
            onTriggered: {
                deleteDialog.pack = tileMenu.pack
                deleteDialog.open()
            }
        }
    }

    // "Are you sure?": Cancel is the default, also on Esc; only "Delete" deletes
    Dialog {
        id: deleteDialog

        property var pack: null

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 26)
        modal: true
        closePolicy: Popup.CloseOnEscape
        title: "Are you sure?"

        onOpened: cancelButton.forceActiveFocus()

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.largeSpacing

            Label {
                text: deleteDialog.pack ? "Delete %1 v%2?".arg(deleteDialog.pack.name).arg(deleteDialog.pack.version) : ""
                textFormat: Text.PlainText
                font.bold: true
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }

            Label {
                text: deleteDialog.pack && deleteDialog.pack.file !== ""
                      ? "Its file %1 is moved to the Trash, so you can get it back. A show that uses this preset goes back to how it was."
                        .arg(deleteDialog.pack.file.split("/").pop())
                      : "It is removed from The Gallery. A show that uses this preset goes back to how it was."
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                opacity: 0.8
                Layout.fillWidth: true
            }
        }

        footer: RowLayout {
            spacing: Kirigami.Units.largeSpacing

            Item {
                Layout.fillWidth: true
            }

            Button {
                id: cancelButton

                text: "Cancel"
                focus: true
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: deleteDialog.close()
                Keys.onReturnPressed: deleteDialog.close()
                Keys.onEnterPressed: deleteDialog.close()
            }

            Button {
                text: "Delete"
                icon.name: "edit-delete"
                // (never the default: it has to be clicked)
                focusPolicy: Qt.NoFocus
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    const result = PresetStore.remove(deleteDialog.pack.id)
                    deleteDialog.close()
                    if (!result.ok) {
                        errorDialog.text = result.error
                        errorDialog.open()
                    }
                }
            }
        }
    }

    Dialog {
        id: errorDialog

        property alias text: errorLabel.text

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 26)
        modal: true
        title: "The preset was not deleted"
        standardButtons: Dialog.Ok

        contentItem: Label {
            id: errorLabel

            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }
    }
}
