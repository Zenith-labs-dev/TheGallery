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

// "Get more", from its button in the top bar of a category: a search for a movie or a show on
// Blu-ray, and a link to browse what there is. Every address is made by Shop and only opened
// by a click.
Dialog {
    id: root

    // the category it was opened from: its name, and whether it holds movies
    property string category: ""
    property bool movies: false

    readonly property string searchAddress: Shop.findOnBluRay(searchField.text, root.movies)
    readonly property string browseAddress: Shop.browse(root.category, root.movies)

    // titles for what is typed: [{ title, year }], empty when there are none (or no connection)
    property var suggestions: []
    // the one the arrow keys are on, -1: none
    property int marked: -1

    signal moviesInRequested()

    // opens just under the button it was asked from, kept inside the window
    function openFor(category: string, movies: bool, button: Item) : void {
        const corner = button.mapToItem(root.parent, button.width, button.height)
        root.underX = corner.x
        root.underY = corner.y
        root.category = category
        root.movies = movies
        searchField.text = ""
        root.suggestions = []
        root.marked = -1
        root.open()
        searchField.forceActiveFocus()
    }

    function search() : void {
        if (root.marked >= 0 && root.marked < root.suggestions.length) {
            root.pick(root.suggestions[root.marked])
        } else if (searchField.text.trim() !== "") {
            Shop.open(root.searchAddress)
        }
    }

    function labelOf(suggestion: var) : string {
        return suggestion.year !== "" ? "%1 (%2)".arg(suggestion.title).arg(suggestion.year) : suggestion.title
    }

    // exactly that title and year
    function addressOf(suggestion: var) : string {
        return Shop.findOnBluRay((suggestion.title + " " + suggestion.year).trim(), root.movies)
    }

    function pick(suggestion: var) : void {
        const address = root.addressOf(suggestion)
        searchField.text = root.labelOf(suggestion)
        root.suggestions = []
        root.marked = -1
        suggestTimer.stop()
        Shop.open(address)
    }

    // (asked in the background, a moment after the last key)
    TitleSuggest {
        id: suggester

        onReady: (text, movies, titles) => {
            // an answer for what is still in the box
            if (root.opened && movies === root.movies && text === searchField.text.trim() && searchField.activeFocus) {
                root.suggestions = titles
                root.marked = -1
            }
        }
    }

    Timer {
        id: suggestTimer

        interval: 300
        onTriggered: suggester.suggest(searchField.text.trim(), root.movies)
    }

    // the bottom right corner of the button it opens under, in the window
    property real underX: 0
    property real underY: 0

    parent: Overlay.overlay
    // (the style puts a dialog in the middle of the window: not this one)
    anchors.centerIn: null
    // its right edge under the button's, kept inside the window
    x: Math.round(Math.max(Kirigami.Units.largeSpacing,
                           Math.min(underX - width, (parent ? parent.width : 0) - width - Kirigami.Units.largeSpacing)))
    y: Math.round(underY + Kirigami.Units.smallSpacing)
    width: Math.min(parent ? parent.width - Kirigami.Units.gridUnit * 2 : implicitWidth, Kirigami.Units.gridUnit * 28)
    modal: true
    title: "Get more"
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    // there at once
    enter: Transition {}
    exit: Transition {}
    onClosed: {
        suggestTimer.stop()
        root.suggestions = []
    }

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true

            TextField {
                id: searchField

                placeholderText: root.movies ? "Search for a movie" : "Search for a show"
                Layout.fillWidth: true
                onAccepted: root.search()
                onTextEdited: {
                    root.marked = -1
                    if (text.trim().length >= 2) {
                        suggestTimer.restart()
                    } else {
                        suggestTimer.stop()
                        root.suggestions = []
                    }
                }
                Keys.onDownPressed: {
                    if (root.suggestions.length > 0) {
                        root.marked = (root.marked + 1) % root.suggestions.length
                    }
                }
                Keys.onUpPressed: {
                    if (root.suggestions.length > 0) {
                        root.marked = root.marked <= 0 ? root.suggestions.length - 1 : root.marked - 1
                    }
                }
                Keys.onEscapePressed: event => {
                    // the list first, the panel with the next Esc
                    if (suggestionList.visible) {
                        root.suggestions = []
                        root.marked = -1
                    } else {
                        event.accepted = false
                    }
                }

                // the titles for what is typed, under the box
                Popup {
                    id: suggestionList

                    y: searchField.height + 2
                    width: searchField.width
                    padding: 1
                    visible: root.suggestions.length > 0 && root.opened
                    closePolicy: Popup.NoAutoClose
                    focus: false
                    enter: Transition {}
                    exit: Transition {}

                    background: Rectangle {
                        color: "#161616"
                        border.width: 1
                        border.color: "#3c3c3c"
                        radius: 3
                    }

                    contentItem: Column {
                        Repeater {
                            model: root.suggestions

                            Rectangle {
                                id: row

                                required property var modelData
                                required property int index

                                width: suggestionList.availableWidth
                                height: rowLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
                                color: row.index === root.marked || rowMouse.containsMouse ? "#2f4a4a" : "transparent"

                                Label {
                                    id: rowLabel

                                    anchors.verticalCenter: parent.verticalCenter
                                    x: Kirigami.Units.smallSpacing * 2
                                    width: parent.width - x * 2
                                    text: root.labelOf(row.modelData)
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                }

                                MouseArea {
                                    id: rowMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.pick(row.modelData)

                                    ToolTip.text: "Opens an Amazon search in the web browser:\n%1".arg(root.addressOf(row.modelData))
                                    ToolTip.visible: containsMouse
                                    ToolTip.delay: Kirigami.Units.toolTipDelay
                                }
                            }
                        }
                    }
                }
            }

            Button {
                text: "Search"
                icon.name: "search"
                enabled: searchField.text.trim() !== ""
                onClicked: root.search()

                ToolTip.text: "Opens an Amazon search in the web browser:\n%1".arg(root.searchAddress)
                ToolTip.visible: hovered && enabled
                ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }

        Button {
            text: "Browse %1".arg(Shop.browseWords(root.category, root.movies))
            icon.name: "internet-services"
            flat: true
            onClicked: Shop.open(root.browseAddress)

            ToolTip.text: "Opens an Amazon search in the web browser:\n%1".arg(root.browseAddress)
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        // the drive that reads the discs: the same search as in "Getting your shows & movies in"
        Button {
            text: "Get a Blu-ray drive"
            icon.name: "media-optical"
            flat: true
            onClicked: Shop.open(Shop.bluRayDrive)

            ToolTip.text: "Opens an Amazon search in the web browser:\n%1".arg(Shop.bluRayDrive)
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        Button {
            id: moviesInButton

            // (the first "&" is before its keyboard letter, the style shows the second as it is)
            text: "G&etting your shows & movies in"
            // (the style counts that one twice in its width, which would push the icon out of line)
            Layout.preferredWidth: implicitWidth - ampersand.advanceWidth

            TextMetrics {
                id: ampersand

                font: moviesInButton.font
                text: "&"
            }

            icon.name: "help-about"
            flat: true
            onClicked: {
                root.close()
                root.moviesInRequested()
            }
        }

        // (only with a tag are these links an Associate's)
        Label {
            visible: Shop.tag !== ""
            text: Shop.disclosure
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            opacity: 0.6
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
}
