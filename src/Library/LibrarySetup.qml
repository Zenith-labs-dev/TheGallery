/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

// "Pick where your shows and movies are": shown when no library is set up yet, and for
// "Change drive…". First the drive or folder is picked, then its folders are listed with a
// guess of what each is (ticked when its name says so); nothing becomes a category before it
// was seen here. The drive is only listed, nothing on it is changed.
Rectangle {
    id: root

    // no library yet: there is nothing to go back to
    readonly property bool firstRun: !Libraries.hasLibrary
    // "pick": choose the drive, "busy": it is being looked at, "sort": its folders
    property string stage: "pick"
    property string pickedRoot: ""
    property string errorText: ""
    property var drives: []
    // (counts up with every change of a row)
    property int revision: 0
    readonly property int tickedCount: {
        root.revision
        let count = 0
        for (let i = 0; i < rowsModel.count; i++) {
            count += rowsModel.get(i).use ? 1 : 0
        }
        return count
    }

    signal finished()

    function start() : void {
        root.stage = "pick"
        root.errorText = ""
        root.drives = Libraries.drives()
    }

    function look(path: string) : void {
        if (path.trim() === "") {
            return
        }
        root.errorText = ""
        root.pickedRoot = path.trim()
        root.stage = "busy"
        Libraries.inspect(root.pickedRoot)
    }

    function setRow(index: int, key: string, value: var) : void {
        rowsModel.setProperty(index, key, value)
        root.revision++
    }

    function done() : void {
        const folders = []
        for (let i = 0; i < rowsModel.count; i++) {
            const row = rowsModel.get(i)
            if (row.use) {
                folders.push({path: row.path, name: row.name.trim() !== "" ? row.name.trim() : row.folder, movies: row.kind === "movies"})
            }
        }
        if (folders.length === 0) {
            return
        }
        Libraries.setUp(root.pickedRoot, libraryNameField.text, folders)
        root.finished()
    }

    color: Kirigami.Theme.backgroundColor
    onVisibleChanged: {
        if (visible) {
            root.start()
        }
    }

    // (nothing under it gets mouse events)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
    }

    ListModel {
        id: rowsModel
    }

    Connections {
        target: Libraries
        function onInspected(result) {
            if (root.stage !== "busy" || result.root !== root.pickedRoot.replace(/\/+$/, "") && result.root !== root.pickedRoot) {
                return
            }
            if (result.error) {
                root.errorText = result.error
                root.stage = "pick"
                return
            }
            rowsModel.clear()
            for (const row of result.rows) {
                rowsModel.append({
                    path: row.path,
                    folder: row.own ? "this folder itself" : row.folder,
                    name: row.name,
                    use: row.use,
                    kind: row.kind,
                    note: row.note,
                    hasVideos: row.hasVideos,
                })
            }
            root.revision++
            root.pickedRoot = result.root
            libraryNameField.text = result.name
            root.stage = "sort"
        }
    }

    // the drives that are plugged in, kept up to date while the page is open
    Timer {
        interval: 2000
        repeat: true
        running: root.visible && root.stage === "pick"
        onTriggered: root.drives = Libraries.drives()
    }

    // ---- 1: pick the drive or folder ----
    ColumnLayout {
        visible: root.stage !== "sort"
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 34)
        spacing: Kirigami.Units.largeSpacing

        Kirigami.Icon {
            source: "folder-videos"
            implicitWidth: Kirigami.Units.iconSizes.huge
            implicitHeight: Kirigami.Units.iconSizes.huge
            Layout.alignment: Qt.AlignHCenter
        }

        Kirigami.Heading {
            text: root.firstRun ? "Welcome to The Gallery" : "Change drive"
            level: 1
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }

        Label {
            text: "Pick where your shows and movies are"
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.25
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }

        Label {
            text: "A drive or a folder. The Gallery only reads it: nothing on it is ever changed, moved or deleted."
            wrapMode: Text.WordWrap
            opacity: 0.7
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
            Layout.bottomMargin: Kirigami.Units.largeSpacing
        }

        Repeater {
            model: root.drives

            Button {
                id: driveButton

                required property var modelData

                text: "%1    %2".arg(modelData.name).arg(modelData.known ? "(set up already)" : modelData.path)
                icon.name: "drive-removable-media"
                enabled: root.stage === "pick"
                Layout.fillWidth: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 2.4
                onClicked: root.look(modelData.path)
            }
        }

        Label {
            visible: root.drives.length === 0
            text: "No drive is plugged in right now."
            opacity: 0.6
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }

        Button {
            text: "Choose a folder…"
            icon.name: "folder-open"
            enabled: root.stage === "pick"
            Layout.fillWidth: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 2.4
            onClicked: pickDialog.open()
        }

        RowLayout {
            Layout.fillWidth: true

            TextField {
                id: pathField

                placeholderText: "or type a folder's path, e.g. /media/me/My Drive"
                enabled: root.stage === "pick"
                Layout.fillWidth: true
                onAccepted: root.look(text)
            }

            Button {
                text: "Open"
                enabled: root.stage === "pick" && pathField.text.trim() !== ""
                onClicked: root.look(pathField.text)
            }
        }

        Label {
            visible: root.errorText !== ""
            text: root.errorText
            color: Kirigami.Theme.negativeTextColor
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }

        RowLayout {
            visible: root.stage === "busy"
            Layout.alignment: Qt.AlignHCenter

            BusyIndicator {
                running: root.stage === "busy"
                implicitWidth: Kirigami.Units.gridUnit * 2
                implicitHeight: Kirigami.Units.gridUnit * 2
            }

            Label {
                text: "Looking at the folders of %1…".arg(root.pickedRoot)
                elide: Text.ElideMiddle
                Layout.maximumWidth: Kirigami.Units.gridUnit * 26
            }
        }

        Button {
            visible: !root.firstRun
            text: "Cancel"
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Kirigami.Units.largeSpacing
            onClicked: root.finished()
        }
    }

    // ---- 2: its folders, with the guess ----
    ColumnLayout {
        visible: root.stage === "sort"
        anchors.fill: parent
        anchors.margins: Kirigami.Units.gridUnit * 2
        anchors.leftMargin: Math.max(Kirigami.Units.gridUnit * 2, (parent.width - Kirigami.Units.gridUnit * 52) / 2)
        anchors.rightMargin: anchors.leftMargin
        spacing: Kirigami.Units.largeSpacing

        Kirigami.Heading {
            text: "What is on this drive?"
            level: 1
        }

        Label {
            text: "Every ticked folder becomes a card on the home screen, in this order. The Gallery ticked the ones it is sure about from their names; check the rest yourself. Names can be changed, the folders on the drive stay as they are."
            wrapMode: Text.WordWrap
            opacity: 0.7
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true

            Label {
                text: "Name of this library:"
            }

            TextField {
                id: libraryNameField

                Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            }

            Label {
                text: root.pickedRoot
                opacity: 0.6
                elide: Text.ElideMiddle
                Layout.fillWidth: true
            }
        }

        Label {
            visible: rowsModel.count === 0
            text: "There are no folders with videos here."
            opacity: 0.7
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true

            ListView {
                id: rowsView

                model: rowsModel
                spacing: Kirigami.Units.smallSpacing
                boundsBehavior: Flickable.StopAtBounds

                delegate: RowLayout {
                    id: rowItem

                    required property int index
                    required property string path
                    required property string folder
                    required property string name
                    required property bool use
                    required property string kind
                    required property string note
                    required property bool hasVideos

                    width: rowsView.width - Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.largeSpacing

                    CheckBox {
                        checked: rowItem.use
                        onToggled: root.setRow(rowItem.index, "use", checked)

                        ToolTip.text: "Show this folder in the library"
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    TextField {
                        text: rowItem.name
                        enabled: rowItem.use
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                        onTextEdited: root.setRow(rowItem.index, "name", text)

                        ToolTip.text: "The name on its card"
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    ComboBox {
                        model: ["Shows", "Movies", "Skip"]
                        currentIndex: !rowItem.use ? 2 : (rowItem.kind === "movies" ? 1 : 0)
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 7
                        onActivated: index => {
                            if (index === 2) {
                                root.setRow(rowItem.index, "use", false)
                            } else {
                                root.setRow(rowItem.index, "kind", index === 1 ? "movies" : "shows")
                                root.setRow(rowItem.index, "use", true)
                            }
                        }
                    }

                    ToolButton {
                        icon.name: "arrow-up"
                        enabled: rowItem.index > 0
                        onClicked: rowsModel.move(rowItem.index, rowItem.index - 1, 1)

                        ToolTip.text: "Earlier on the home screen"
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    ToolButton {
                        icon.name: "arrow-down"
                        enabled: rowItem.index < rowsModel.count - 1
                        onClicked: rowsModel.move(rowItem.index, rowItem.index + 1, 1)

                        ToolTip.text: "Later on the home screen"
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    Label {
                        text: "%1  ·  %2".arg(rowItem.folder).arg(rowItem.note)
                        textFormat: Text.PlainText
                        opacity: rowItem.use ? 0.85 : 0.55
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true

            Button {
                text: "Back"
                icon.name: "go-previous"
                onClicked: root.start()
            }

            Button {
                visible: !root.firstRun
                text: "Cancel"
                onClicked: root.finished()
            }

            Item {
                Layout.fillWidth: true
            }

            Label {
                text: root.tickedCount === 0 ? "Tick at least one folder"
                                             : (root.tickedCount === 1 ? "1 folder" : "%1 folders".arg(root.tickedCount))
                opacity: 0.7
            }

            Button {
                text: "Done"
                icon.name: "dialog-ok"
                highlighted: true
                enabled: root.tickedCount > 0
                onClicked: root.done()
            }
        }
    }

    FolderDialog {
        id: pickDialog

        title: "Pick where your shows and movies are"
        onAccepted: root.look(Libraries.pathOf(selectedFolder))
    }
}
