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

// "Equip": copies the episode files of a folder into the season folders a preset describes.
// First the whole list is shown: every file, where it will go, what is there already and what
// can't be placed, with the total size and the free space. "Copy" then asks once more, with
// exactly the files that will be copied and where to: nothing is copied before that is answered.
// The copying itself is PresetEquip's: it only creates season folders and copies videos into
// them, the originals are only read.
Dialog {
    id: root

    // the folders of the library: only a show folder inside one of them can be the target
    required property var libraryFolders

    property string showName: ""
    property string packId: ""
    property string packLabel: ""
    // the preset's [ { number, folder, first, last } ]
    property var seasons: []
    // what PresetEquip.plan returned, null before "Check"
    property var plan: null
    // what the copying ended with, null before
    property var outcome: null
    property int doneFiles: 0
    property int totalFiles: 0
    property real doneBytes: 0
    property real totalBytes: 0
    property string currentFile: ""

    // the copying ended and something was copied into the show folder
    signal copied(target: string)

    function openFor(showName: string, showPath: string, packId: string, packLabel: string) : void {
        root.showName = showName
        root.packId = packId
        root.packLabel = packLabel
        root.seasons = PresetStore.seasonsOf(packId)
        root.plan = null
        root.outcome = null
        targetField.text = showPath
        scopeBox.currentIndex = 0
        root.open()
    }

    function check() : void {
        root.outcome = null
        const onlySeason = scopeBox.currentIndex > 0 ? root.seasons[scopeBox.currentIndex - 1].number : -1
        root.plan = PresetEquip.plan(sourceField.text.trim(), targetField.text.trim(), root.seasons, onlySeason, root.libraryFolders)
    }

    // the files of the plan that will be copied, and the ones that are left out because a file
    // of that name is there already (nothing is ever written over)
    readonly property var toCopy: plan !== null && plan.ok ? plan.items.filter(item => item.status === "copy") : []
    readonly property var toSkip: plan !== null && plan.ok ? plan.items.filter(item => item.status === "present" || item.status === "conflict") : []

    function startCopying() : void {
        root.doneFiles = 0
        root.totalFiles = root.plan.copyCount
        root.doneBytes = 0
        root.totalBytes = root.plan.copyBytes
        root.currentFile = ""
        PresetEquip.copy(root.plan, targetField.text.trim(), root.libraryFolders)
    }

    readonly property bool canCopy: plan !== null && plan.ok && plan.copyCount > 0 && plan.enoughSpace && plan.writable
                                    && !PresetEquip.copying && outcome === null

    modal: true
    closePolicy: PresetEquip.copying ? Popup.NoAutoClose : Popup.CloseOnEscape
    anchors.centerIn: parent
    width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 50)
    height: Math.min(parent.height - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 38)
    title: "Equip – %1".arg(root.showName)

    Connections {
        target: PresetEquip
        enabled: root.visible

        function onProgress(doneFiles: int, totalFiles: int, doneBytes: real, totalBytes: real, currentFile: string) : void {
            root.doneFiles = doneFiles
            root.totalFiles = totalFiles
            root.doneBytes = doneBytes
            root.totalBytes = totalBytes
            root.currentFile = currentFile
        }

        function onFinished(result: var) : void {
            root.outcome = result
            if (result.copied > 0) {
                root.copied(targetField.text.trim())
            }
        }
    }

    FolderDialog {
        id: sourceDialog

        title: "Folder With the Episode Files"
        currentFolder: StandardPaths.writableLocation(StandardPaths.HomeLocation)
        onAccepted: {
            sourceField.text = new URL(selectedFolder).pathname ? decodeURIComponent(new URL(selectedFolder).pathname) : ""
            root.plan = null
        }
    }

    FolderDialog {
        id: targetDialog

        title: "Show Folder in Your Library"
        onAccepted: {
            targetField.text = decodeURIComponent(new URL(selectedFolder).pathname)
            root.plan = null
        }
    }

    // Asked before every copying: exactly which files, into which folders, and how much it is.
    Dialog {
        id: confirmDialog

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 44)
        height: Math.min(parent.height - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 30)
        title: "Copy these files?"

        footer: RowLayout {
            spacing: Kirigami.Units.largeSpacing

            Item {
                Layout.fillWidth: true
            }

            Button {
                text: "Copy"
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: {
                    confirmDialog.close()
                    root.startCopying()
                }
            }

            Button {
                text: "Cancel"
                focus: true
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                onClicked: confirmDialog.close()
            }
        }

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing

            Label {
                text: {
                    const lines = ["%1, %2 in total, will be copied into:".arg(root.toCopy.length === 1 ? "1 file" : "%1 files".arg(root.toCopy.length))
                                                                          .arg(root.plan && root.plan.ok ? root.plan.copyText : ""),
                                   targetField.text.trim()]
                    if (root.plan && root.plan.ok && root.plan.newFolders.length > 0) {
                        lines.push("Folders that will be created there: %1".arg(root.plan.newFolders.join(", ")))
                    }
                    return lines.join("\n")
                }
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }

            ListView {
                id: confirmList

                clip: true
                // (the files to copy, then the ones that are skipped)
                model: root.toCopy.concat(root.toSkip)
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: Kirigami.Units.smallSpacing

                ScrollBar.vertical: ScrollBar {}

                delegate: RowLayout {
                    id: confirmRow

                    required property var modelData

                    readonly property bool skipped: modelData.status !== "copy"

                    width: confirmList.width - Kirigami.Units.gridUnit
                    spacing: Kirigami.Units.largeSpacing
                    opacity: skipped ? 0.6 : 1

                    Label {
                        text: confirmRow.modelData.name
                        textFormat: Text.PlainText
                        elide: Text.ElideMiddle
                        Layout.fillWidth: true
                        Layout.preferredWidth: 12
                    }

                    Label {
                        text: confirmRow.skipped ? "Skipped: a file of this name is already in " + confirmRow.modelData.folder
                                                 : "→  " + confirmRow.modelData.folder
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: confirmRow.skipped ? "#e0b65a" : Kirigami.Theme.textColor
                        Layout.fillWidth: true
                        Layout.preferredWidth: 10
                    }
                }
            }

            Label {
                text: (root.toSkip.length > 0 ? "%1 skipped, because a file of that name is already there. ".arg(root.toSkip.length === 1 ? "1 file is" : "%1 files are".arg(root.toSkip.length)) : "")
                      + "Files are only copied: nothing is moved, renamed, deleted or written over, and the originals stay where they are."
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                opacity: 0.7
                Layout.fillWidth: true
            }
        }
    }

    footer: RowLayout {
        spacing: Kirigami.Units.largeSpacing

        Item {
            Layout.fillWidth: true
        }

        Button {
            text: "Copy…"
            visible: !PresetEquip.copying && root.outcome === null
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            enabled: root.canCopy
            // (asks first, see confirmDialog)
            onClicked: confirmDialog.open()
        }

        Button {
            text: "Cancel copying"
            visible: PresetEquip.copying
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            onClicked: PresetEquip.cancel()
        }

        Button {
            text: "Close"
            enabled: !PresetEquip.copying
            onClicked: root.close()
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.largeSpacing
        }
    }

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.smallSpacing

        GridLayout {
            columns: 3
            columnSpacing: Kirigami.Units.largeSpacing
            enabled: !PresetEquip.copying && root.outcome === null
            Layout.fillWidth: true

            Label {
                text: "Preset"
                Layout.alignment: Qt.AlignRight
            }
            Label {
                text: root.packLabel
                textFormat: Text.PlainText
                elide: Text.ElideRight
                Layout.fillWidth: true
                Layout.columnSpan: 2
            }

            Label {
                text: "Episodes from"
                Layout.alignment: Qt.AlignRight
            }
            TextField {
                id: sourceField

                placeholderText: "The folder that holds the episode files, e.g. ~/Videos/Bleach"
                Layout.fillWidth: true
                onTextEdited: root.plan = null
                onAccepted: root.check()
            }
            Button {
                text: "Browse…"
                onClicked: sourceDialog.open()
            }

            Label {
                text: "Into show folder"
                Layout.alignment: Qt.AlignRight
            }
            TextField {
                id: targetField

                Layout.fillWidth: true
                onTextEdited: root.plan = null
                onAccepted: root.check()
            }
            Button {
                text: "Browse…"
                onClicked: targetDialog.open()
            }

            Label {
                text: "Apply to"
                Layout.alignment: Qt.AlignRight
            }
            ComboBox {
                id: scopeBox

                model: ["Whole show"].concat(root.seasons.map(season => season.first > 0
                                                                        ? "%1  (episodes %2-%3)".arg(season.folder).arg(season.first).arg(season.last)
                                                                        : season.namedSeason >= 0
                                                                          ? "%1  (S%2 episodes %3-%4)".arg(season.folder).arg(season.namedSeason).arg(season.namedFirst).arg(season.namedLast)
                                                                          : season.folder))
                Layout.preferredWidth: Kirigami.Units.gridUnit * 18
                onActivated: root.plan = null
            }
            Button {
                text: "Check"
                enabled: sourceField.text.trim() !== "" && targetField.text.trim() !== ""
                onClicked: root.check()
            }
        }

        // what will happen, before anything does
        Label {
            visible: root.plan === null
            text: "Pick the folder with the episode files and press \"Check\". You get the full list of what would be copied where; "
                  + "nothing is copied until you press \"Copy\". Files are only ever copied: the originals stay where they are."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            opacity: 0.7
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.largeSpacing
        }

        Label {
            visible: root.plan !== null && !root.plan.ok
            text: root.plan && !root.plan.ok ? root.plan.error : ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: "#e06c5a"
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.largeSpacing
        }

        Label {
            readonly property var plan: root.plan

            visible: plan !== null && plan.ok
            text: {
                if (!plan || !plan.ok) {
                    return ""
                }
                const lines = []
                lines.push("%1 to copy (%2)  ·  %3 already there  ·  %4 can't be placed%5"
                           .arg(plan.copyCount === 1 ? "1 file" : "%1 files".arg(plan.copyCount)).arg(plan.copyText)
                           .arg(plan.presentCount).arg(plan.unplacedCount)
                           .arg(plan.otherSeasonCount > 0 ? "  ·  %1 for other seasons left out".arg(plan.otherSeasonCount) : ""))
                lines.push("Free space on the target: %1 – %2".arg(plan.freeText).arg(plan.enoughSpace ? "enough" : "NOT enough, nothing can be copied"))
                if (plan.newFolders.length > 0) {
                    lines.push("Folders that will be created: %1".arg(plan.newFolders.join(", ")))
                }
                if (!plan.writable) {
                    lines.push(plan.readOnlyFolders.length > 0
                               ? "Read-only: The Gallery can't write into %1, so nothing can be copied here.".arg(plan.readOnlyFolders.join(", "))
                               : "Read-only: The Gallery can't write to this folder, so nothing can be copied here.")
                }
                return lines.join("\n")
            }
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: plan && plan.ok && (!plan.enoughSpace || !plan.writable) ? "#e06c5a" : Kirigami.Theme.textColor
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.largeSpacing
        }

        ListView {
            id: list

            visible: root.plan !== null && root.plan.ok
            clip: true
            model: root.plan && root.plan.ok ? root.plan.items : []
            Layout.fillWidth: true
            Layout.fillHeight: true

            ScrollBar.vertical: ScrollBar {}

            delegate: RowLayout {
                id: fileRow

                required property var modelData

                readonly property color ink: modelData.status === "copy" ? Kirigami.Theme.textColor
                                             : modelData.status === "present" ? "#8a8a8a" : "#e0b65a"

                width: list.width - Kirigami.Units.gridUnit
                spacing: Kirigami.Units.largeSpacing

                Label {
                    text: fileRow.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: fileRow.ink
                    Layout.fillWidth: true
                    Layout.preferredWidth: 10
                }

                Label {
                    text: fileRow.modelData.status === "unplaced" ? "✕" : "→  " + fileRow.modelData.folder
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: fileRow.ink
                    Layout.fillWidth: true
                    Layout.preferredWidth: 6
                }

                Label {
                    text: fileRow.modelData.status === "copy"
                          ? (fileRow.modelData.note !== "" ? "Copy · " + fileRow.modelData.note.toLowerCase() : "Copy")
                          : fileRow.modelData.note
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: fileRow.ink
                    Layout.fillWidth: true
                    Layout.preferredWidth: 8
                }
            }
        }

        Item {
            visible: !list.visible
            Layout.fillHeight: true
        }

        // while copying, and what it ended with
        ProgressBar {
            visible: PresetEquip.copying
            from: 0
            to: Math.max(1, root.totalBytes)
            value: root.doneBytes
            Layout.fillWidth: true
        }

        Label {
            visible: PresetEquip.copying
            text: "Copying file %1 of %2: %3".arg(Math.min(root.totalFiles, root.doneFiles + 1)).arg(root.totalFiles).arg(root.currentFile)
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            Layout.fillWidth: true
        }

        Label {
            visible: root.outcome !== null
            text: {
                const result = root.outcome
                if (!result) {
                    return ""
                }
                const lines = []
                if (result.nothing) {
                    // (read-only, or not enough room: it was not started)
                    for (const problem of result.problems ?? []) {
                        lines.push(problem)
                    }
                    return lines.join("\n")
                }
                // skipped: the ones the list showed as already there, and any that turned up since
                const skippedNames = root.toSkip.map(item => item.name).concat(result.skippedNames ?? [])
                lines.push("%1Copied %2 of %3 (%4)  ·  Skipped %5  ·  Failed %6"
                           .arg(result.cancelled ? "Cancelled.  " : "").arg(result.copied).arg(result.total ?? 0).arg(result.bytesText ?? "")
                           .arg(skippedNames.length).arg(result.failed ?? 0))
                if (skippedNames.length > 0) {
                    lines.push("Skipped, already there: %1%2".arg(skippedNames.slice(0, 6).join(", "))
                                                             .arg(skippedNames.length > 6 ? " and %1 more".arg(skippedNames.length - 6) : ""))
                }
                for (const problem of result.problems ?? []) {
                    lines.push(problem)
                }
                lines.push("The original files were not changed. Log: %1".arg(result.log ?? ""))
                return lines.join("\n")
            }
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: root.outcome && (root.outcome.failed > 0 || root.outcome.nothing) ? "#e0b65a" : Kirigami.Theme.textColor
            Layout.fillWidth: true
        }
    }
}
