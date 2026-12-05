/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

// "Elegance": the home of all the icon presets. Every pack that was added, as tiles grouped
// by show (the newest version first), with its switch, its show, a tip for its creator and
// "Share". The packs live as .zip files in ~/Haruna Presets (PresetStore.exportFolder): what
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
    readonly property int packCount: groups.reduce((sum, group) => sum + group.packs.length, 0)

    // the gold of the folder tab labels (TabLabel): only on the preset tiles
    readonly property color gold: "#E0B65A"
    // the header: a soft near-black on a parchment band
    readonly property color ink: "#1C1C1C"
    readonly property color parchment: "#E9E2D3"

    signal showRequested(categoryPath: string, showPath: string)
    signal addRequested()
    signal browseRequested()

    // reads the folder (new packs in it are added) and lists everything again
    function reload() : void {
        root.problems = PresetStore.syncFolder().problems
        root.groups = PresetStore.overview(root.categories)
    }

    // The font of the header comes with the app (fonts/, SIL Open Font License). Should it not
    // load, a serif of the system takes its place.
    FontLoader {
        id: serifFont

        source: Qt.resolvedUrl("fonts/CormorantGaramond-Italic.ttf")
    }

    readonly property string fallbackSerif: {
        const have = Qt.fontFamilies()
        for (const family of ["Linux Libertine O", "EB Garamond", "Libre Baskerville", "Noto Serif", "DejaVu Serif"]) {
            if (have.includes(family)) {
                return family
            }
        }
        return "serif"
    }
    // the motto: Cormorant Garamond Italic
    readonly property string serif: serifFont.status === FontLoader.Ready ? serifFont.font.family : fallbackSerif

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

        // The header: a hairline rule with a small diamond, and under it the motto in a fine
        // italic. Quiet and dark: the page behind it is dark, so it sits on a calm parchment
        // band instead of the text being made lighter.
        Rectangle {
            implicitHeight: headerColumn.implicitHeight + Kirigami.Units.gridUnit * 2.5
            radius: Kirigami.Units.cornerRadius
            color: root.parchment
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.gridUnit
            Layout.bottomMargin: Kirigami.Units.largeSpacing

            Column {
                id: headerColumn

                anchors.centerIn: parent
                width: parent.width - Kirigami.Units.gridUnit * 2
                spacing: Kirigami.Units.largeSpacing

                Item {
                    id: rule

                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width * 0.6, Kirigami.Units.gridUnit * 14)
                    height: 9
                    opacity: 0.35

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: diamond.left
                        anchors.rightMargin: 5
                        height: 1
                        color: root.ink
                    }

                    Rectangle {
                        id: diamond

                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        rotation: 45
                        antialiasing: true
                        color: root.ink
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: diamond.right
                        anchors.leftMargin: 5
                        anchors.right: parent.right
                        height: 1
                        color: root.ink
                    }
                }

                Text {
                    width: parent.width
                    text: "Elegance is a virtue"
                    color: root.ink
                    opacity: 0.85
                    font.family: root.serif
                    font.italic: true
                    font.pixelSize: Math.max(15, Math.min(20, parent.width / 20))
                    font.letterSpacing: 1.2
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    renderType: Text.QtRendering
                }
            }
        }

        // the folder the presets live in, and the ways to get more
        Flow {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true

            Button {
                text: "Open folder"
                icon.name: "folder-open"
                onClicked: PresetStore.openFolder()

                ToolTip.text: "Opens %1 in the file manager. A preset .zip put there shows up here.".arg(PresetStore.exportFolder)
                ToolTip.visible: hovered
                ToolTip.delay: 500
            }

            Button {
                text: "Add preset…"
                icon.name: "document-import"
                onClicked: root.addRequested()
            }

            Button {
                text: "Browse presets"
                icon.name: "get-hot-new-stuff"
                onClicked: root.browseRequested()
            }

            Button {
                text: "Reload"
                icon.name: "view-refresh"
                onClicked: root.reload()
            }

            Label {
                height: parent.children[0].height
                verticalAlignment: Text.AlignVCenter
                text: root.packCount === 1 ? "1 preset" : "%1 presets".arg(root.packCount)
                opacity: 0.7
            }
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
            text: "No presets yet. Save one from a show's page with \"Save as preset\", add a .zip with \"Add preset…\", "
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

                                    Button {
                                        text: "Open show"
                                        visible: group.modelData.inLibrary
                                        onClicked: root.showRequested(group.modelData.categoryPath, group.modelData.showPath)
                                    }

                                    Button {
                                        text: "Share"
                                        enabled: tile.modelData.file !== ""
                                        onClicked: PresetStore.share(tile.modelData.id)

                                        ToolTip.text: tile.modelData.file !== ""
                                                      ? "Opens the folder with %1 selected, to send it".arg(tile.modelData.file.split("/").pop())
                                                      : "Its .zip is not in the presets folder"
                                        ToolTip.visible: hovered
                                        ToolTip.delay: 500
                                    }
                                }

                                TipButton {
                                    link: tile.modelData.tip
                                    Layout.alignment: Qt.AlignRight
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
            text: "Share"
            enabled: tileMenu.pack !== null && tileMenu.pack.file !== ""
            onTriggered: PresetStore.share(tileMenu.pack.id)
        }

        MenuItem {
            text: "Open folder"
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
                      : "It is removed from Haruna. A show that uses this preset goes back to how it was."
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
