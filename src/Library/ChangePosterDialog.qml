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

import org.kde.ki18n
import org.kde.kirigami as Kirigami

// Pick the poster of a title: an online match, a frame from the show, or back to automatic
Dialog {
    id: root

    required property PosterStore posters

    // { path, name, firstVideo, category }
    property var item: null
    property var candidates: []
    property var frames: []
    property bool searching: false
    property bool loadingFrames: false
    property bool searched: false

    function openFor(title: var) : void {
        root.item = title
        root.candidates = []
        root.searched = false
        ownImageError.visible = false
        root.frames = []
        root.loadingFrames = false
        queryField.text = root.posters.cleanName(title.name)
        root.open()
        root.search()
    }

    function search() : void {
        if (queryField.text.trim() === "") {
            return
        }
        root.searching = true
        root.posters.searchCandidates(root.item.path, queryField.text.trim(), root.item.category)
    }

    modal: true
    anchors.centerIn: parent
    width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 52)
    height: Math.min(parent.height - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 40)
    title: root.item
           ? KI18n.i18nc("@title:window %1 is the name of a show", "Change Poster – %1", root.item.name)
           : ""

    Connections {
        target: root.posters
        // comes several times: the first choices at once, more as the other sources answer
        function onCandidatesReady(path, candidates, finished) {
            if (root.item && path === root.item.path) {
                root.candidates = candidates
                root.searching = !finished
                root.searched = finished
            }
        }
        function onFramesReady(path, frames) {
            if (root.item && path === root.item.path) {
                root.frames = frames
                root.loadingFrames = false
            }
        }
    }

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true

            TextField {
                id: queryField

                placeholderText: KI18n.i18nc("@info:placeholder", "Name to search for")
                Layout.fillWidth: true
                onAccepted: root.search()
            }

            Button {
                text: KI18n.i18nc("@action:button", "Search")
                icon.name: "search"
                enabled: !root.searching
                onClicked: root.search()
            }
        }

        ScrollView {
            id: scrollView

            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Column {
                width: scrollView.availableWidth
                spacing: Kirigami.Units.largeSpacing

                Row {
                    spacing: Kirigami.Units.largeSpacing

                    Kirigami.Heading {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.candidates.length > 0
                              ? KI18n.i18ncp("@title %1 is the number of posters to choose from",
                                             "Online posters (%1)", "Online posters (%1)", root.candidates.length)
                              : KI18n.i18nc("@title", "Online posters")
                        level: 4
                    }

                    // more are still being looked up; the ones found so far can already be picked
                    BusyIndicator {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Kirigami.Units.iconSizes.smallMedium
                        height: width
                        visible: root.searching
                        running: visible
                    }
                }

                Label {
                    visible: !root.searching && root.searched && root.candidates.length === 0
                    text: KI18n.i18nc("@info", "Nothing found. Try a different name (check the spelling) and search again.")
                }

                Flow {
                    width: parent.width
                    spacing: Kirigami.Units.largeSpacing

                    Repeater {
                        model: root.candidates

                        Column {
                            id: candidate

                            required property var modelData

                            width: Kirigami.Units.gridUnit * 8
                            spacing: Kirigami.Units.smallSpacing

                            Rectangle {
                                width: parent.width
                                height: Math.round(width * 1.45)
                                color: "#121212"
                                border.width: candidateMouse.containsMouse ? 3 : 0
                                border.color: "#ffffff"

                                Image {
                                    anchors.fill: parent
                                    anchors.margins: parent.border.width
                                    source: candidate.modelData.thumb
                                    asynchronous: true
                                    fillMode: Image.PreserveAspectCrop
                                    clip: true
                                }

                                MouseArea {
                                    id: candidateMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        root.posters.choosePoster(root.item.path, candidate.modelData)
                                        root.close()
                                    }
                                }
                            }

                            Label {
                                width: parent.width
                                text: candidate.modelData.year !== ""
                                      ? "%1 (%2)".arg(candidate.modelData.name).arg(candidate.modelData.year)
                                      : candidate.modelData.name
                                textFormat: Text.PlainText
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }

                            Label {
                                width: parent.width
                                text: candidate.modelData.source
                                opacity: 0.6
                                horizontalAlignment: Text.AlignHCenter
                                font: Kirigami.Theme.smallFont
                            }
                        }
                    }
                }

                // more choices from TMDB need a (free) key, which is kept in the app's settings
                Column {
                    width: parent.width
                    spacing: Kirigami.Units.smallSpacing
                    visible: !root.posters.hasTmdbKey

                    Label {
                        width: parent.width
                        wrapMode: Text.Wrap
                        opacity: 0.7
                        text: KI18n.i18nc("@info", "TMDB usually has many more posters per show. To include them, paste a free TMDB API key here (themoviedb.org → Settings → API).")
                    }

                    RowLayout {
                        width: Math.min(parent.width, Kirigami.Units.gridUnit * 34)

                        TextField {
                            id: tmdbKeyField

                            placeholderText: KI18n.i18nc("@info:placeholder", "TMDB API key or read access token")
                            Layout.fillWidth: true
                            onAccepted: saveTmdbKeyButton.clicked()
                        }

                        Button {
                            id: saveTmdbKeyButton

                            text: KI18n.i18nc("@action:button", "Save key")
                            enabled: tmdbKeyField.text.trim() !== ""
                            onClicked: {
                                root.posters.setTmdbKey(tmdbKeyField.text)
                                tmdbKeyField.text = ""
                                root.search()
                            }
                        }
                    }
                }

                Kirigami.Heading {
                    text: KI18n.i18nc("@title", "My own image")
                    level: 4
                    topPadding: Kirigami.Units.largeSpacing
                }

                Button {
                    text: KI18n.i18nc("@action:button", "Use my own image…")
                    icon.name: "document-open"
                    onClicked: ownImageDialog.open()
                }

                Label {
                    id: ownImageError

                    visible: false
                    text: KI18n.i18nc("@info", "That file could not be used as a picture.")
                }

                Kirigami.Heading {
                    text: KI18n.i18nc("@title", "A frame from the show")
                    level: 4
                    topPadding: Kirigami.Units.largeSpacing
                }

                Button {
                    text: KI18n.i18nc("@action:button", "Use a frame from the show")
                    icon.name: "video-x-generic"
                    visible: root.frames.length === 0
                    enabled: !root.loadingFrames
                    onClicked: {
                        root.loadingFrames = true
                        root.posters.requestFrames(root.item.path, root.item.firstVideo)
                    }
                }

                BusyIndicator {
                    visible: root.loadingFrames
                    running: visible
                }

                Flow {
                    width: parent.width
                    spacing: Kirigami.Units.largeSpacing

                    Repeater {
                        model: root.frames

                        Rectangle {
                            id: frame

                            required property string modelData

                            width: Kirigami.Units.gridUnit * 14
                            height: Math.round(width * 9 / 16)
                            color: "#121212"
                            border.width: frameMouse.containsMouse ? 3 : 0
                            border.color: "#ffffff"

                            Image {
                                anchors.fill: parent
                                anchors.margins: parent.border.width
                                source: frame.modelData
                                sourceSize.width: 480
                                asynchronous: true
                                cache: false
                                fillMode: Image.PreserveAspectCrop
                                clip: true
                            }

                            MouseArea {
                                id: frameMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.posters.chooseFrame(root.item.path, frame.modelData)
                                    root.close()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // the picked image is copied into the app's data folder, the original is left alone
    FileDialog {
        id: ownImageDialog

        title: KI18n.i18nc("@title:window", "Choose a Poster Image")
        fileMode: FileDialog.OpenFile
        nameFilters: [KI18n.i18nc("@item file type filter", "Pictures (*.jpg *.jpeg *.png *.webp *.bmp *.gif)")]
        onAccepted: {
            if (root.posters.chooseOwnImage(root.item.path, selectedFile)) {
                ownImageError.visible = false
                root.close()
            } else {
                ownImageError.visible = true
            }
        }
    }

    footer: DialogButtonBox {
        Button {
            text: KI18n.i18nc("@action:button forget the chosen poster and look it up again", "Reset")
            icon.name: "edit-undo"
            DialogButtonBox.buttonRole: DialogButtonBox.ResetRole
            onClicked: {
                root.posters.resetPoster(root.item.path, root.item.name, root.item.category)
                root.close()
            }
        }

        Button {
            text: KI18n.i18nc("@action:button", "Close")
            icon.name: "dialog-close"
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            onClicked: root.close()
        }
    }
}
