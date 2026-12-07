/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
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

    // What a preset looks like, for a Presets page that has none yet: a made-up show with
    // pictures that come with the app. It is only ever shown: it is no pack, nothing of it is
    // saved anywhere, and it is gone as soon as there is a real preset.
    readonly property var exampleGroups: {
        const picture = name => Qt.resolvedUrl("icons/example-preset/" + name).toString()
        const tab = {x: 0.035, y: 0.054, width: 0.395, height: 0.156, stripWidth: 0.925, lightText: true}
        const pictures = [{name: "Show icon", url: picture("show.png"), number: -1, folder: false}]
        for (let number = 1; number <= 3; ++number) {
            pictures.push({name: "Season %1".arg(number), url: picture("season-%1.png".arg(number)), number: number, folder: true, tab: tab})
        }
        return [{
            show: "The Example Show", inLibrary: false, showPath: "", showName: "", category: "", categoryPath: "",
            packs: [{
                example: true, id: "", title: "The Example Show", name: "The Example Show", creator: "The Gallery", version: 1, date: "",
                previews: pictures.map(entry => entry.url), pictures: pictures, file: "", on: false, perRow: 0
            }]
        }]
    }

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

        Flow {
            spacing: Kirigami.Units.smallSpacing
            Layout.fillWidth: true

            Label {
                id: gotZipLabel

                width: Math.min(implicitWidth, parent.width)
                text: "Got a preset .zip? Put it in your Presets folder, and it shows up here."
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                opacity: 0.6
            }

            // "Import preset…": picks a .zip and puts it there; quiet, as the line it stands by
            Label {
                id: importLink

                text: "Import preset…"
                textFormat: Text.PlainText
                opacity: importHover.hovered || activeFocus ? 1 : 0.75
                font.underline: true
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: "Import preset"
                Accessible.onPressAction: importDialog.open()
                Keys.onReturnPressed: importDialog.open()
                Keys.onSpacePressed: importDialog.open()

                HoverHandler {
                    id: importHover

                    cursorShape: Qt.PointingHandCursor
                }

                TapHandler {
                    onTapped: importDialog.open()
                }

                ToolTip.text: "Pick a preset .zip someone sent you: it is added to your Presets folder"
                ToolTip.visible: importHover.hovered
                ToolTip.delay: 500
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

        Repeater {
            // (no preset yet: the example)
            model: root.packCount === 0 ? root.exampleGroups : root.groups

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
                        text: group.modelData.packs[0].example === true ? "an example"
                              : group.modelData.inLibrary ? "in your library  ·  %1".arg(group.modelData.category) : "not in your library"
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
                            // the example preset: only to look at
                            readonly property bool example: modelData.example === true
                            // Preview, Open show and Export are all the same size: as wide as the longest
                            // of their words needs (measured as text: a button's own width also counts
                            // room for its shortcut letter, which differs from button to button)
                            readonly property real buttonWidth: Math.ceil(longestLabel.advanceWidth) + Math.round(Kirigami.Units.smallSpacing * 3.5)
                            readonly property real buttonHeight: Math.ceil(Math.max(previewButton.implicitHeight, openShowButton.implicitHeight,
                                                                                    exportButton.implicitHeight))

                            TextMetrics {
                                id: longestLabel

                                font: previewButton.font
                                text: "Open show"
                            }

                            width: Math.min(Kirigami.Units.gridUnit * 20, group.width)
                            height: tileColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
                            radius: Kirigami.Units.cornerRadius
                            color: Qt.rgba(0, 0, 0, 0.55)
                            border.width: 1
                            border.color: Qt.rgba(root.gold.r, root.gold.g, root.gold.b, tile.modelData.on ? 0.9 : 0.35)

                            // right-click: the same as the buttons, and "Delete preset"
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.RightButton
                                enabled: !tile.example
                                onClicked: {
                                    tileMenu.group = group.modelData
                                    tileMenu.pack = tile.modelData
                                    tileMenu.popup()
                                }
                            }

                            // "Example", in the corner
                            Rectangle {
                                visible: tile.example
                                z: 1
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: Kirigami.Units.smallSpacing
                                width: exampleTag.implicitWidth + Kirigami.Units.largeSpacing * 2
                                height: exampleTag.implicitHeight + Kirigami.Units.smallSpacing
                                radius: height / 2
                                color: Qt.rgba(0, 0, 0, 0.75)
                                border.width: 1
                                border.color: Qt.rgba(root.gold.r, root.gold.g, root.gold.b, 0.7)

                                Label {
                                    id: exampleTag

                                    anchors.centerIn: parent
                                    text: "Example"
                                    textFormat: Text.PlainText
                                    color: root.gold
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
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
                                          .arg(group.modelData.inLibrary || tile.example ? "" : " (not in your library)")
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

                                        ToolTip.text: tile.example ? "This is only an example"
                                                      : group.modelData.inLibrary ? "%1 uses this preset".arg(group.modelData.showName)
                                                                                  : "The show is not in your library"
                                        ToolTip.visible: hovered
                                        ToolTip.delay: 500
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                    }

                                    // every picture of it, large; changes nothing
                                    Button {
                                        id: previewButton

                                        text: "Preview"
                                        Layout.preferredWidth: tile.buttonWidth
                                        Layout.preferredHeight: tile.buttonHeight
                                        onClicked: tile.example ? previewDialog.openExample(tile.modelData) : previewDialog.openFor(tile.modelData)

                                        ToolTip.text: "Look at all the pictures of this preset"
                                        ToolTip.visible: hovered
                                        ToolTip.delay: 500
                                    }

                                    // to the show's page; greyed out when the show is not in the library
                                    Button {
                                        id: openShowButton

                                        text: "Open show"
                                        Layout.preferredWidth: tile.buttonWidth
                                        Layout.preferredHeight: tile.buttonHeight
                                        enabled: group.modelData.inLibrary
                                        onClicked: root.showRequested(group.modelData.categoryPath, group.modelData.showPath)

                                        // (a greyed out button does not notice the mouse itself)
                                        HoverHandler {
                                            id: openShowHover
                                        }

                                        ToolTip.text: tile.example ? "This is only an example" : "Not in your library"
                                        ToolTip.visible: !enabled && openShowHover.hovered
                                        ToolTip.delay: 500
                                    }

                                    // as "Export preset" of the right-click menu
                                    Button {
                                        id: exportButton

                                        text: "Export"
                                        Layout.preferredWidth: tile.buttonWidth
                                        Layout.preferredHeight: tile.buttonHeight
                                        // (greyed out on the example: there is nothing to save)
                                        enabled: !tile.example
                                        onClicked: root.exportPack(tile.modelData.id)

                                        // (a greyed out button does not notice the mouse itself)
                                        HoverHandler {
                                            id: exportHover
                                        }

                                        ToolTip.text: tile.example ? "This is only an example" : (PresetStore.shareFolderShown !== "" ? "Save this preset to %1".arg(PresetStore.shareFolderShown) : "Save this preset as a .zip to share")
                                        ToolTip.visible: exportHover.hovered
                                        ToolTip.delay: 500
                                    }
                                }

                            }
                        }
                    }
                }
            }
        }

        // under the example
        Label {
            visible: root.packCount === 0
            text: "Presets give a show its own icon and season folder art. Got a preset .zip? Import it to get started."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            opacity: 0.8
            Layout.fillWidth: true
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

        MenuItem {
            text: "Export preset"
            onTriggered: root.exportPack(tileMenu.pack.id)
        }

        MenuItem {
            text: "Change export folder…"
            onTriggered: root.askExportFolder("", "")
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
                        errorDialog.title = "The preset was not deleted"
                        errorDialog.text = result.error
                        errorDialog.open()
                    }
                }
            }
        }
    }

    // ---- "Export preset": a .zip to send to someone, saved to a folder the user chose once ----
    // the preset that is exported as soon as the folder is chosen, "" when only the folder is changed
    property string exportWaiting: ""

    function exportPack(packId: string, replace = false) : void {
        const state = PresetStore.shareFolderState()
        if (!state.usable) {
            root.askExportFolder(packId, state.reason)
            return
        }
        // one that is in the export folder already is not saved again: the window says so
        const there = replace ? {state: "none"} : PresetStore.shareState(packId)
        if (there.state === "same" || there.state === "changed" || there.state === "folder") {
            savedDialog.packId = packId
            savedDialog.mode = there.state
            savedDialog.file = there.file
            savedDialog.opens = there.opens
            savedDialog.open()
            return
        }
        const result = PresetStore.shareTo(packId, replace)
        if (result.ok) {
            savedDialog.packId = packId
            savedDialog.mode = "saved"
            savedDialog.file = result.file
            savedDialog.opens = result.opens
            savedDialog.open()
        } else if (result.ask === true) {
            root.askExportFolder(packId, "")
        } else {
            errorDialog.title = "The preset was not exported"
            errorDialog.text = result.error
            errorDialog.open()
        }
    }

    function askExportFolder(packId: string, reason: string) : void {
        root.exportWaiting = packId
        exportFolderAsk.reason = reason
        exportFolderAsk.open()
    }

    function exportFolderPicked(folder: url) : void {
        const waiting = root.exportWaiting
        root.exportWaiting = ""
        const result = PresetStore.setShareFolder(folder)
        if (!result.ok) {
            errorDialog.title = "The export folder was not changed"
            errorDialog.text = result.error
            errorDialog.open()
            return
        }
        if (waiting !== "") {
            root.exportPack(waiting)
        } else {
            errorDialog.title = "Export folder changed"
            errorDialog.text = "Presets are now exported to %1".arg(result.shown)
            errorDialog.open()
        }
    }

    // said before the system's folder window opens: what is asked, and why (again)
    Dialog {
        id: exportFolderAsk

        // why a folder chosen before can't be used, "" otherwise
        property string reason: ""

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 28)
        modal: true
        title: "Export folder"

        contentItem: Label {
            text: (exportFolderAsk.reason !== "" ? exportFolderAsk.reason + "\n\n" : "")
                  + "Choose where exported presets are saved. A good place is a new folder called \"Preset Exports\" in Documents: you can make it in the folder window."
                  + (exportFolderAsk.reason === "" && PresetStore.shareFolderShown !== ""
                     ? "\n\nNow: %1".arg(PresetStore.shareFolderShown) : "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }

        footer: RowLayout {
            spacing: Kirigami.Units.largeSpacing

            Item {
                Layout.fillWidth: true
            }

            Button {
                text: "Choose folder…"
                icon.name: "folder-open"
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    exportFolderAsk.close()
                    exportFolderDialog.open()
                }
            }

            Button {
                text: "Cancel"
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    root.exportWaiting = ""
                    exportFolderAsk.close()
                }
            }
        }
    }

    FolderDialog {
        id: exportFolderDialog

        title: "Choose where exported presets are saved"
        currentFolder: StandardPaths.writableLocation(StandardPaths.DocumentsLocation)
        // (as for "Import preset…": the dev build is not an installed app, so the app's own window there)
        options: PresetStore.systemPickerGivesFiles ? 0 : FolderDialog.DontUseNativeDialog
        onAccepted: root.exportFolderPicked(exportFolderDialog.selectedFolder)
        onRejected: root.exportWaiting = ""
    }

    // What an export came to. mode "saved": it was saved just now. "same": it is in the
    // export folder already, nothing was saved. "changed": one of that name is there, but the
    // preset is not what it was then; "Export" puts this one in its place, after asking.
    // "folder": the .zip is gone but the folder it was unpacked into is there; the same.
    Dialog {
        id: savedDialog

        property string packId: ""
        property string mode: "saved"
        property string file: ""
        // the same file by the path the app reaches it by
        property string opens: ""

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 30)
        modal: true
        // (no big title: what happened is said as a line of the message itself)
        title: ""
        topPadding: Kirigami.Units.largeSpacing
        readonly property string heading: mode === "saved" ? "Preset exported" : (mode === "same" ? "Already exported" : (mode === "changed" ? "Preset changed" : "Export again"))

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                Layout.fillWidth: true

                // a green tick when something was saved, a grey "i" in a ring when nothing was
                Kirigami.Icon {
                    visible: savedDialog.mode === "saved"
                    source: "checkmark"
                    isMask: true
                    color: "#4caf6a"
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: Kirigami.Units.iconSizes.small
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    visible: savedDialog.mode !== "saved"
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: Kirigami.Units.iconSizes.small
                    radius: width / 2
                    color: "transparent"
                    border.width: 1
                    border.color: "#9a9a9a"
                    Layout.alignment: Qt.AlignVCenter

                    Label {
                        anchors.centerIn: parent
                        text: "i"
                        color: "#9a9a9a"
                        font.pixelSize: Math.round(parent.height * 0.72)
                        font.bold: true
                    }
                }

                Label {
                    text: savedDialog.heading
                    textFormat: Text.PlainText
                    font.weight: Font.Medium
                    Layout.fillWidth: true
                }

                // (the cross the big title had at its right)
                ToolButton {
                    icon.name: "window-close-symbolic"
                    flat: true
                    implicitWidth: Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing
                    implicitHeight: implicitWidth
                    onClicked: savedDialog.close()
                }
            }

            Label {
                text: savedDialog.mode === "saved" ? "Saved to %1".arg(savedDialog.file)
                    : savedDialog.mode === "same" ? "Already exported to %1".arg(savedDialog.file)
                    : savedDialog.mode === "changed" ? "This preset has changed since it was exported to %1".arg(savedDialog.file)
                    : "The exported .zip is gone, but its folder is still there: %1".arg(savedDialog.file)
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                Layout.fillWidth: true
            }
        }

        footer: RowLayout {
            spacing: Kirigami.Units.largeSpacing

            Item {
                Layout.fillWidth: true
            }

            Button {
                id: exportAgainButton

                visible: savedDialog.mode !== "saved"
                text: "Export"
                enabled: savedDialog.mode === "changed" || savedDialog.mode === "folder"
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    savedDialog.close()
                    replaceDialog.packId = savedDialog.packId
                    replaceDialog.file = savedDialog.file
                    replaceDialog.open()
                }

                // (a disabled button takes no hover of its own)
                HoverHandler {
                    id: exportAgainHover
                }
                ToolTip.text: "Already exported"
                ToolTip.visible: exportAgainHover.hovered && !exportAgainButton.enabled
                ToolTip.delay: 300
            }

            Button {
                visible: savedDialog.mode !== "saved"
                text: "Show in folder"
                icon.name: "folder-open"
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: PresetStore.showInFolder(savedDialog.file, savedDialog.opens)
            }

            Button {
                visible: savedDialog.mode === "saved"
                text: "Open folder"
                icon.name: "folder-open"
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: PresetStore.openFolderOf(savedDialog.opens)
            }

            Button {
                text: "Close"
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: savedDialog.close()
            }
        }
    }

    Dialog {
        id: replaceDialog

        property string packId: ""
        property string file: ""

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 28)
        modal: true
        closePolicy: Popup.CloseOnEscape
        title: "Replace the old export?"

        onOpened: replaceCancelButton.forceActiveFocus()

        contentItem: Label {
            text: "The old export (%1, as a .zip and as a folder) is deleted for good, and this preset is saved in its place.".arg(replaceDialog.file.split("/").pop().replace(/\.zip$/, ""))
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }

        footer: RowLayout {
            spacing: Kirigami.Units.largeSpacing

            Item {
                Layout.fillWidth: true
            }

            Button {
                id: replaceCancelButton

                text: "Cancel"
                focus: true
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: replaceDialog.close()
                Keys.onReturnPressed: replaceDialog.close()
                Keys.onEnterPressed: replaceDialog.close()
            }

            Button {
                text: "Replace"
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    replaceDialog.close()
                    root.exportPack(replaceDialog.packId, true)
                }
            }
        }
    }

    // ---- "Import preset…": a .zip that was sent, checked and put into the Presets folder ----
    function importPicked(file: url) : void {
        const check = PresetStore.importCheck(file)
        if (!check.ok) {
            errorDialog.title = "This is not a preset"
            errorDialog.text = check.error
            errorDialog.open()
            return
        }
        if (check.known) {
            errorDialog.title = "Already in your presets"
            errorDialog.text = "%1 is already here.".arg(check.title)
            errorDialog.open()
            return
        }
        if (check.same.length > 0) {
            sameDialog.check = check
            sameDialog.open()
            return
        }
        root.importAdd(check.token, false)
    }

    function importAdd(token: string, replace: bool) : void {
        const result = PresetStore.importAdd(token, replace)
        if (!result.ok) {
            errorDialog.title = "The preset was not added"
            errorDialog.text = result.error
            errorDialog.open()
        }
        // (it is in the list now)
        root.reload()
    }

    FileDialog {
        id: importDialog

        title: "Import Preset"
        fileMode: FileDialog.OpenFile
        nameFilters: ["Preset (*.zip)"]
        currentFolder: StandardPaths.writableLocation(StandardPaths.DownloadLocation)
        // (the dev build is not an installed app, and the system's picker hands such an app
        // no file: there the app's own file window is used)
        options: PresetStore.systemPickerGivesFiles ? 0 : FileDialog.DontUseNativeDialog
        onAccepted: {
            if (String(importDialog.selectedFile) === "") {
                errorDialog.title = "The preset was not added"
                errorDialog.text = "The file window did not hand over a file. Put the .zip into your Presets folder instead: it shows up here."
                errorDialog.open()
                return
            }
            root.importPicked(importDialog.selectedFile)
        }
    }

    // a preset of that name is there: the user says which it is to be
    Dialog {
        id: sameDialog

        // what PresetStore.importCheck returned
        property var check: null

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 30)
        modal: true
        closePolicy: Popup.CloseOnEscape
        title: "A preset with this name is already here"

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.largeSpacing

            Label {
                text: sameDialog.check ? "Importing: %1\nAlready here: %2".arg(sameDialog.check.title)
                                                                         .arg(sameDialog.check.same.map(pack => pack.title).join(", ")) : ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }

            Label {
                text: "Replace: the one that is here goes to the Trash (so you can get it back), and a show that used it goes back to how it was. Keep both: the new one is added next to it."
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
                text: "Replace"
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    sameDialog.close()
                    root.importAdd(sameDialog.check.token, true)
                }
            }

            Button {
                text: "Keep both"
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    sameDialog.close()
                    root.importAdd(sameDialog.check.token, false)
                }
            }

            Button {
                text: "Cancel"
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: sameDialog.close()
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
