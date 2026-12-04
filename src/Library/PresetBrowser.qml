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

import org.kde.haruna.settings

// Community presets: the packs listed by the source set in Settings (a GitHub repository),
// each with a preview of its pictures and "Get" to download and add it.
Dialog {
    id: root

    // the library (Library.categories): only packs for its shows are listed, unless all are asked for
    required property var categories

    property var packs: []
    property string error: ""
    property bool loading: false
    // url of a pack's file -> what became of "Get": "…", "Added" or what went wrong
    property var results: ({})

    readonly property string source: LibrarySettings.presetSource.trim()
    readonly property var shownPacks: showAllBox.checked ? root.packs : root.packs.filter(pack => pack.inLibrary)

    function reload() : void {
        root.packs = []
        root.error = ""
        root.results = {}
        if (root.source === "") {
            root.loading = false
            return
        }
        root.loading = true
        PresetStore.fetchIndex(root.source, root.categories)
    }

    modal: true
    anchors.centerIn: parent
    width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 46)
    height: Math.min(parent.height - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 36)
    title: "Browse Presets"
    standardButtons: Dialog.Close

    onOpened: root.reload()

    Connections {
        target: PresetStore
        enabled: root.visible

        function onIndexReady(packs: var, error: string) : void {
            root.loading = false
            root.packs = packs
            root.error = error
        }

        function onGetFinished(fileUrl: string, ok: bool, message: string) : void {
            const results = Object.assign({}, root.results)
            results[fileUrl] = message
            root.results = results
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.largeSpacing

        // no address set: how to add one
        Label {
            visible: root.source === ""
            text: "No source for community presets is set yet.\n\n"
                  + "A source is a GitHub repository that lists preset packs. To add one, open Settings → General → Interface "
                  + "and put the repository's address into \"Community presets\", for example https://github.com/name/repository. "
                  + "Then open this page again.\n\n"
                  + "Presets you were sent as a .zip file don't need a source: add them with \"Add preset\" on the library's first page, "
                  + "or drop the file on the window."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Layout.fillHeight: true
            verticalAlignment: Text.AlignTop
        }

        RowLayout {
            visible: root.source !== ""
            Layout.fillWidth: true

            Label {
                text: root.loading ? "Reading the list…"
                      : root.error !== "" ? ""
                      : showAllBox.checked ? "%1 presets".arg(root.packs.length)
                      : "%1 presets for shows in your library (of %2)".arg(root.shownPacks.length).arg(root.packs.length)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                opacity: 0.8
                Layout.fillWidth: true
            }

            CheckBox {
                id: showAllBox

                text: "Show all"
            }

            Button {
                text: "Reload"
                enabled: !root.loading
                onClicked: root.reload()
            }
        }

        Label {
            visible: root.source !== "" && root.error !== ""
            text: "The list of presets could not be read.\n%1\n\nSource: %2".arg(root.error).arg(root.source)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Label {
            visible: root.source !== "" && root.error === "" && !root.loading && root.shownPacks.length === 0
            text: root.packs.length === 0 ? "This source lists no presets."
                                          : "None of its presets is for a show in your library. Tick \"Show all\" to see them."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        ListView {
            id: list

            visible: root.source !== ""
            clip: true
            spacing: Kirigami.Units.largeSpacing
            model: root.shownPacks
            Layout.fillWidth: true
            Layout.fillHeight: true

            ScrollBar.vertical: ScrollBar {}

            delegate: Rectangle {
                id: packItem

                required property var modelData

                readonly property string result: root.results[modelData.file] ?? ""
                readonly property bool added: modelData.added || result === "Added"

                width: list.width - Kirigami.Units.gridUnit
                height: packRow.implicitHeight + Kirigami.Units.largeSpacing * 2
                radius: Kirigami.Units.cornerRadius
                color: Qt.rgba(1, 1, 1, 0.05)

                RowLayout {
                    id: packRow

                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.largeSpacing

                    ColumnLayout {
                        spacing: Kirigami.Units.smallSpacing
                        Layout.fillWidth: true

                        Label {
                            text: packItem.modelData.title
                            textFormat: Text.PlainText
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Label {
                            text: "for %1  ·  %2  ·  v%3%4"
                                  .arg(packItem.modelData.show)
                                  .arg(packItem.modelData.date !== "" ? packItem.modelData.date : "no date")
                                  .arg(packItem.modelData.version)
                                  .arg(packItem.modelData.inLibrary ? "" : "  ·  not in your library")
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            opacity: 0.7
                            Layout.fillWidth: true
                        }

                        // a preview of its pictures
                        Row {
                            spacing: Kirigami.Units.smallSpacing

                            Repeater {
                                model: packItem.modelData.previews

                                Image {
                                    required property string modelData

                                    width: Kirigami.Units.gridUnit * 4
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
                            visible: packItem.result !== "" && packItem.result !== "…" && packItem.result !== "Added"
                            text: packItem.result
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: "#e0b65a"
                            Layout.fillWidth: true
                        }
                    }

                    TipButton {
                        link: packItem.modelData.tip
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Button {
                        text: packItem.added ? "Added" : packItem.result === "…" ? "Getting…" : "Get"
                        enabled: !packItem.added && packItem.result !== "…"
                        Layout.alignment: Qt.AlignVCenter
                        onClicked: {
                            const results = Object.assign({}, root.results)
                            results[packItem.modelData.file] = "…"
                            root.results = results
                            PresetStore.get(packItem.modelData.file)
                        }
                    }
                }
            }
        }
    }
}
