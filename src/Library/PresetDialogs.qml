/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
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

import org.kde.haruna.settings

// The windows of the icon presets: saving a show as a pack (with the creator's name asked
// the first time), and adding a pack: it is checked and what it covers is listed first.
Item {
    id: root

    // the library (Library.categories), to say which folders a pack covers
    required property var categories

    // show = { name, aliases, showIcon, seasons: [ { number, name, icon } ] }
    function save(show: var) : void {
        if (LibrarySettings.presetCreator.trim() === "") {
            creatorDialog.show = show
            creatorField.text = ""
            creatorDialog.open()
            return
        }
        // the creator's name and tip link go into the pack, and travel with it
        const result = PresetStore.exportPreset(show, LibrarySettings.presetCreator, LibrarySettings.presetTipLink)
        if (result.ok) {
            messageDialog.say("Preset saved",
                              "\"%1\" (version %2) was saved with %3 pictures, the episodes of %4 seasons and both looks, Labelled and Plain%5:\n\n%6\n\nShare that file; others add it with \"Add preset\". It was also added here, so the show can use it."
                              .arg(PresetStore.credit(show.presetName ?? "", show.name, LibrarySettings.presetCreator.trim())).arg(result.version)
                              .arg(result.count).arg(result.ranges)
                              .arg(PresetStore.safeTip(LibrarySettings.presetTipLink) !== "" ? ", and your tip link" : "")
                              .arg(result.file))
        } else {
            messageDialog.say("The preset was not saved", result.error)
        }
    }

    function pickFile() : void {
        fileDialog.open()
    }

    // a .zip that was picked or dropped on the window
    function check(file: url) : void {
        const result = PresetStore.inspect(file, root.categories)
        if (!result.ok) {
            messageDialog.say("This preset can't be added", result.error)
            return
        }
        checkDialog.pack = result
        checkDialog.open()
    }

    FileDialog {
        id: fileDialog

        title: "Add Icon Preset"
        nameFilters: ["Icon presets (*.zip)"]
        currentFolder: StandardPaths.writableLocation(StandardPaths.HomeLocation)
        onAccepted: root.check(selectedFile)
    }

    // asked once, then kept in the settings
    Dialog {
        id: creatorDialog

        property var show: null

        modal: true
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 26)
        title: "Who made this preset?"
        standardButtons: Dialog.Ok | Dialog.Cancel

        onOpened: creatorField.forceActiveFocus()
        onAccepted: {
            const name = creatorField.text.trim()
            if (name === "") {
                return
            }
            LibrarySettings.presetCreator = name
            LibrarySettings.save()
            root.save(creatorDialog.show)
        }

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.largeSpacing

            Label {
                text: "The name to put into your presets as their creator. It is asked once and remembered; you can change it in Settings."
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }

            TextField {
                id: creatorField

                placeholderText: "Your name or nickname"
                maximumLength: 60
                Layout.fillWidth: true
                onAccepted: {
                    if (text.trim() !== "") {
                        creatorDialog.accept()
                    }
                }
            }
        }
    }

    Dialog {
        id: messageDialog

        function say(title: string, text: string) : void {
            messageDialog.title = title
            messageLabel.text = text
            messageDialog.open()
        }

        modal: true
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 30)
        standardButtons: Dialog.Ok

        contentItem: Label {
            id: messageLabel

            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }
    }

    // what the pack is and which folders it covers, before it is added
    Dialog {
        id: checkDialog

        // what PresetStore.inspect returned
        property var pack: null

        modal: true
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 34)
        height: Math.min(parent.height - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 30)
        title: checkDialog.pack ? "Add preset for %1".arg(checkDialog.pack.show) : ""

        onAccepted: {
            const show = checkDialog.pack.show
            const matched = checkDialog.pack.shows.length > 0
            const result = PresetStore.add(checkDialog.pack.token)
            if (result.ok) {
                messageDialog.say("Preset added",
                                  matched ? "The preset for %1 was added. Open the show's page and switch \"Preset\" on to use it.".arg(show)
                                          : "The preset for %1 was added. It will be offered on the show's page once a show with that name is in your library.".arg(show))
            } else {
                messageDialog.say("The preset was not added", result.error)
            }
        }
        onRejected: {
            if (checkDialog.pack) {
                PresetStore.discard(checkDialog.pack.token)
            }
        }

        footer: DialogButtonBox {
            Button {
                text: "Add preset"
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
            Button {
                text: "Cancel"
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            }
        }

        ScrollView {
            id: checkScroll

            anchors.fill: parent
            clip: true
            contentWidth: availableWidth

            ColumnLayout {
                width: checkScroll.availableWidth
                spacing: Kirigami.Units.smallSpacing

                // what it is called and who made it, with a button to tip them if the pack has a link
                RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    Layout.fillWidth: true

                    Label {
                        text: checkDialog.pack ? checkDialog.pack.title : ""
                        textFormat: Text.PlainText
                        font.bold: true
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }

                    TipButton {
                        link: checkDialog.pack ? checkDialog.pack.tip : ""
                    }
                }

                Label {
                    readonly property var pack: checkDialog.pack

                    text: pack ? "Version %1%2. %3 pictures.%4%5"
                                 .arg(pack.version)
                                 .arg(pack.date !== "" ? " of " + pack.date : "")
                                 .arg(pack.count)
                                 .arg((pack.looks ? " Two looks: Labelled and Plain." : "")
                                      + (pack.perRow > 0 ? " Opens with %1 season folders per row.".arg(pack.perRow) : ""))
                                 .arg(pack.known ? "\nThis preset was added before; adding it again changes nothing." : "")
                               : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    opacity: 0.8
                    Layout.fillWidth: true
                }

                Label {
                    visible: checkDialog.pack !== null && checkDialog.pack.shows.length === 0
                    text: checkDialog.pack
                          ? "No show in your library is called \"%1\", so it covers none of your folders right now. You can add it anyway."
                            .arg(checkDialog.pack.show)
                          : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.largeSpacing
                }

                Repeater {
                    model: checkDialog.pack ? checkDialog.pack.shows : []

                    ColumnLayout {
                        id: showItem

                        required property var modelData

                        spacing: 2
                        Layout.fillWidth: true
                        Layout.topMargin: Kirigami.Units.largeSpacing

                        Label {
                            text: "%1  (in %2)".arg(showItem.modelData.name).arg(showItem.modelData.category)
                            textFormat: Text.PlainText
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Label {
                            readonly property int folders: showItem.modelData.covered.length + showItem.modelData.bare.length

                            text: "Covers %1 of %2 season folders%3."
                                  .arg(showItem.modelData.covered.length).arg(folders)
                                  .arg(showItem.modelData.showIcon ? ", and the show's own picture" : "")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }

                        Repeater {
                            model: showItem.modelData.covered

                            Label {
                                required property var modelData

                                text: "    %1   →   your folder \"%2\"".arg(modelData.icon).arg(modelData.folder)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                opacity: 0.85
                                Layout.fillWidth: true
                            }
                        }

                        Label {
                            visible: showItem.modelData.bare.length > 0
                            text: "No picture in the preset for: %1".arg(showItem.modelData.bare.join(", "))
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: "#e0b65a"
                            Layout.fillWidth: true
                        }

                        Label {
                            visible: showItem.modelData.unused.length > 0
                            text: "In the preset, but you have no such folder: %1".arg(showItem.modelData.unused.join(", "))
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            opacity: 0.7
                            Layout.fillWidth: true
                        }
                    }
                }

                Label {
                    text: "Adding only copies the preset into Haruna. Nothing changes until you switch it on for the show, and your own folder icons and files are never touched."
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    opacity: 0.7
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.largeSpacing
                }
            }
        }
    }
}
