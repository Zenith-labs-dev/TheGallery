/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Dialogs

import org.kde.ki18n
import org.kde.kirigami as Kirigami

import org.kde.haruna
import org.kde.haruna.library
import org.kde.haruna.settings
import org.kde.haruna.utilities

SettingsBasePage {
    id: root

    GridLayout {
        id: content

        columns: 2

        Label {
            text: KI18n.i18nc("@label:spinbox", "Maximum recent files")
            Layout.alignment: Qt.AlignRight
        }

        RowLayout {
            SpinBox {
                id: maxRecentFiles

                from: 0
                to: 100
                value: GeneralSettings.maxRecentFiles
                onValueModified: {
                    GeneralSettings.maxRecentFiles = maxRecentFiles.value
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                toolTipText: KI18n.i18nc("@info:tooltip", "The number of recent files to display. Enter 0 (zero) to disable.<br>" +
                            "Every opened file is stored.<br>Bold entries are files opened from the open file/url " +
                            "actions and from external apps (command line, file manager, drag and drop etc.).")
                toolTipWidth: 450

                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            }
        }

        Item { Layout.preferredWidth: 1 }

        RowLayout {
            CheckBox {
                text: KI18n.i18nc("@option:check", "Allow only one instance")
                checked: GeneralSettings.useSingleInstance
                onClicked: {
                    GeneralSettings.useSingleInstance = checked
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                toolTipText: KI18n.i18nc("@info:tooltip", "Trying to open another The Gallery instance will do nothing.<br>"+
                                   "Trying to open another file with The Gallery will open the file in the running instance.")

                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            }
        }

        Item { Layout.preferredWidth: 1 }

        RowLayout {
            CheckBox {
                text: KI18n.i18nc("@option:check", "Add file to playlist")
                checked: GeneralSettings.appendVideoToSingleInstance
                enabled: GeneralSettings.useSingleInstance
                onClicked: {
                    GeneralSettings.appendVideoToSingleInstance = checked
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                toolTipText: KI18n.i18nc("@info:tooltip", "File will be added to the end of the playlist.")

                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            }
        }

        Item { Layout.preferredWidth: 1 }

        CheckBox {
            text: KI18n.i18nc("@option:check", "Play new file")
            checked: GeneralSettings.playNewFileInSingleInstance
            enabled: GeneralSettings.useSingleInstance && GeneralSettings.appendVideoToSingleInstance
            onClicked: {
                GeneralSettings.playNewFileInSingleInstance = checked
                GeneralSettings.save()
            }
        }


        Kirigami.ListSectionHeader {
            text: "Library"
            Layout.columnSpan: 2
            Layout.fillWidth: true
        }

        // The drive (or folder) the library is on and its folders: the categories on the home
        // screen. Everything here only changes what Haruna shows, never the drive.
        ColumnLayout {
            id: librarySection

            Layout.columnSpan: 2
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.gridUnit
            Layout.rightMargin: Kirigami.Units.gridUnit
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            Layout.maximumWidth: Kirigami.Units.gridUnit * 27
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                Layout.fillWidth: true

                ComboBox {
                    visible: Libraries.libraries.length > 1
                    model: Libraries.libraries
                    textRole: "name"
                    valueRole: "id"
                    currentIndex: Libraries.libraries.findIndex(entry => entry.current)
                    onActivated: index => Libraries.switchTo(Libraries.libraries[index].id)

                    ToolTip.text: "Switch to another library"
                    ToolTip.visible: hovered && !popup.visible
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                Label {
                    visible: !Libraries.hasLibrary
                    text: "No library set up yet"
                    font.weight: Font.DemiBold
                }

                // what the library is called here: saved with Enter, or when clicking elsewhere
                TextField {
                    visible: Libraries.hasLibrary
                    text: Libraries.currentName
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 11
                    onEditingFinished: {
                        if (text.trim() === "") {
                            text = Libraries.currentName
                        } else if (text.trim() !== Libraries.currentName) {
                            Libraries.renameLibrary(Libraries.currentId, text)
                        }
                    }

                    ToolTip.text: "The name of this library in The Gallery. The drive itself keeps its name."
                    ToolTip.visible: hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                Label {
                    text: !Libraries.hasLibrary ? "" : (Libraries.connected ? Libraries.currentRoot : "not connected  ·  %1".arg(Libraries.currentRoot))
                    textFormat: Text.PlainText
                    color: Libraries.hasLibrary && !Libraries.connected ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                    opacity: Libraries.connected ? 0.6 : 1
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Button {
                    text: "Change drive…"
                    icon.name: "drive-removable-media"
                    onClicked: Libraries.requestSetup()

                    ToolTip.text: "Set up another drive or folder as a library. This one is remembered: you can switch back any time."
                    ToolTip.visible: hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                Button {
                    text: "Add folder…"
                    icon.name: "folder-add"
                    enabled: Libraries.hasLibrary
                    onClicked: libraryFolderDialog.open()

                    ToolTip.text: "Add one more folder to this library as a category"
                    ToolTip.visible: hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                Button {
                    text: "Forget this library"
                    visible: Libraries.libraries.length > 1
                    onClicked: Libraries.forget(Libraries.currentId)

                    ToolTip.text: "Takes this library off the list. Nothing on its drive is touched, and its posters and watch history are kept."
                    ToolTip.visible: hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }
            }

            // why a folder could not be added
            Label {
                visible: Libraries.problem !== ""
                text: Libraries.problem
                textFormat: Text.PlainText
                color: Kirigami.Theme.negativeTextColor
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }

            // the categories, in the order of their cards
            Repeater {
                model: Libraries.folders

                RowLayout {
                    id: libraryFolder

                    required property var modelData
                    required property int index

                    ToolButton {
                        icon.name: "arrow-up"
                        enabled: libraryFolder.index > 0
                        onClicked: Libraries.moveFolder(libraryFolder.modelData.path, -1)

                        ToolTip.text: "Earlier on the home screen"
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    ToolButton {
                        icon.name: "arrow-down"
                        enabled: libraryFolder.index < Libraries.folders.length - 1
                        onClicked: Libraries.moveFolder(libraryFolder.modelData.path, 1)

                        ToolTip.text: "Later on the home screen"
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    // the name on the card: saved with Enter, or when clicking elsewhere
                    TextField {
                        text: libraryFolder.modelData.name
                        // (a little narrower than it was: the row has one more button now)
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                        onEditingFinished: {
                            if (text.trim() === "") {
                                text = libraryFolder.modelData.name
                            } else if (text.trim() !== libraryFolder.modelData.name) {
                                Libraries.renameFolder(libraryFolder.modelData.path, text)
                            }
                        }

                        ToolTip.text: "The name on its card. The folder on the drive keeps its name:\n%1".arg(libraryFolder.modelData.path)
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    // What the folder holds. Changing it makes the whole category be read anew, so
                    // it is asked first, and the mouse wheel does not turn it (the page is
                    // scrolled with the wheel, over these rows).
                    ComboBox {
                        id: kindBox

                        function reset() : void {
                            currentIndex = Qt.binding(() => libraryFolder.modelData.movies ? 1 : 0)
                        }

                        model: ["Shows", "Movies"]
                        currentIndex: libraryFolder.modelData.movies ? 1 : 0
                        wheelEnabled: false
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                        onActivated: index => {
                            const movies = index === 1
                            if (movies === libraryFolder.modelData.movies) {
                                return
                            }
                            // shown as it is until the answer
                            kindBox.reset()
                            kindDialog.ask(libraryFolder.modelData.path, libraryFolder.modelData.name, movies)
                        }
                    }

                    // its card on the library's first page: shown or hidden (it stays in the library)
                    ToolButton {
                        readonly property bool last: !libraryFolder.modelData.hidden
                                                     && Libraries.folders.filter(folder => !folder.hidden).length <= 1

                        icon.name: libraryFolder.modelData.hidden ? "view-hidden" : "view-visible"
                        opacity: libraryFolder.modelData.hidden ? 0.5 : 1
                        enabled: !last
                        onClicked: Libraries.setFolderHidden(libraryFolder.modelData.path, !libraryFolder.modelData.hidden)

                        HoverHandler {
                            id: hideHover
                        }

                        ToolTip.text: last ? "The last card can't be hidden"
                                           : libraryFolder.modelData.hidden ? "Hidden from the home screen. Click to show its card again."
                                                                            : "Shown on the home screen. Click to hide its card; it stays in the library."
                        ToolTip.visible: hideHover.hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    ToolButton {
                        icon.name: "list-add"
                        checkable: true
                        checked: libraryFolder.modelData.getMore
                        onToggled: Libraries.setFolderGetMore(libraryFolder.modelData.path, checked)

                        ToolTip.text: checked ? "The “Get more” button is shown in the top bar of this category. Click to leave it out."
                                              : "No “Get more” button in this category. Click to show it."
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }

                    Label {
                        visible: !libraryFolder.modelData.found
                        text: "not found"
                        color: Kirigami.Theme.negativeTextColor
                    }

                    Button {
                        text: "Remove"
                        onClicked: Libraries.removeFolder(libraryFolder.modelData.path)

                        ToolTip.text: "Takes it out of the library only. Nothing on the drive is deleted."
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
            }

            FolderDialog {
                id: libraryFolderDialog

                title: "Add a folder to the library"
                onAccepted: Libraries.addFolder(selectedFolder, "settings")
            }

            FolderKindDialog {
                asker: "settings"
            }
        }

        Kirigami.ListSectionHeader {
            text: KI18n.i18nc("@title", "Interface")
            Layout.columnSpan: 2
            Layout.fillWidth: true
        }

        Label {
            text: "Library backdrop"
            Layout.alignment: Qt.AlignRight
        }

        // what is behind the library's posters and folders; applies right away
        ComboBox {
            textRole: "text"
            valueRole: "value"
            model: [
                {text: "Plain", value: "plain"},
                {text: "Movie theater", value: "theater"},
                {text: "Starfield", value: "starfield"},
                {text: "Film strip", value: "filmstrip"},
                {text: "Living room", value: "livingroom"},
            ]
            Component.onCompleted: currentIndex = Math.max(0, indexOfValue(LibrarySettings.backdrop))
            onActivated: function(index) {
                LibrarySettings.backdrop = model[index].value
                LibrarySettings.save()
            }
        }

        Item { Layout.preferredWidth: 1 }

        // With a second display connected, videos play on it full screen in a window of their
        // own and the library stays on the main monitor. Applies right away.
        RowLayout {
            CheckBox {
                text: "Play on the TV (second display):"
                checked: LibrarySettings.playOnSecondScreen
                onClicked: {
                    LibrarySettings.playOnSecondScreen = checked
                    LibrarySettings.save()
                }

                ToolTip.text: "When a second display is connected, videos play there and the library stays on the main monitor. With one display everything is in one window."
                ToolTip.visible: hovered
                ToolTip.delay: Kirigami.Units.toolTipDelay
            }

            // which display is the TV: remembered
            ComboBox {
                id: tvScreenBox

                readonly property var names: {
                    const found = []
                    for (let i = 0; i < Application.screens.length; i++) {
                        const screen = Application.screens[i]
                        found.push({text: "%1 (%2 × %3)".arg(screen.name).arg(screen.width).arg(screen.height), value: screen.name})
                    }
                    return found
                }

                function pick() : void {
                    currentIndex = indexOfValue(LibrarySettings.secondScreenName)
                }

                enabled: LibrarySettings.playOnSecondScreen && Application.screens.length > 1
                textRole: "text"
                valueRole: "value"
                model: names
                displayText: Application.screens.length > 1 ? currentText : "No second display connected"
                onModelChanged: pick()
                Component.onCompleted: pick()
                onActivated: function(index) {
                    LibrarySettings.secondScreenName = names[index].value
                    LibrarySettings.save()
                }

                Connections {
                    target: LibrarySettings
                    function onSecondScreenNameChanged() {
                        tvScreenBox.pick()
                    }
                }
            }
        }

        Item { Layout.preferredWidth: 1 }

        // the season on the tab of each season folder of a show, and how it is written;
        // both apply right away
        RowLayout {
            CheckBox {
                id: tabLabelsCheckBox

                text: "Season number on the folder tabs"
                checked: LibrarySettings.seasonTabLabels
                onClicked: {
                    LibrarySettings.seasonTabLabels = checked
                    LibrarySettings.save()
                }
            }

            ComboBox {
                textRole: "text"
                valueRole: "value"
                enabled: LibrarySettings.seasonTabLabels
                // short, so that it fits next to the switch
                Layout.preferredWidth: Kirigami.Units.gridUnit * 4.5
                model: [
                    {text: "No. 1", value: "number"},
                    {text: "S 1", value: "short"},
                    {text: "SE 1", value: "se"},
                ]
                id: tabLabelStyleBox

                Component.onCompleted: currentIndex = Math.max(0, indexOfValue(LibrarySettings.seasonTabLabelStyle))
                onActivated: function(index) {
                    LibrarySettings.seasonTabLabelStyle = model[index].value
                    LibrarySettings.save()
                }
            }

            // the same are on the library's bar: what is changed there shows here too
            Connections {
                target: LibrarySettings
                function onSeasonTabLabelTwoDigitsChanged() {
                    tabLabelDigitsCheckBox.checked = LibrarySettings.seasonTabLabelTwoDigits
                }
                function onSeasonTabLabelsChanged() {
                    tabLabelsCheckBox.checked = LibrarySettings.seasonTabLabels
                }
                function onSeasonTabLabelStyleChanged() {
                    tabLabelStyleBox.currentIndex = Math.max(0, tabLabelStyleBox.indexOfValue(LibrarySettings.seasonTabLabelStyle))
                }
            }
        }

        Item { Layout.preferredWidth: 1 }

        // a leading zero below 10
        CheckBox {
            id: tabLabelDigitsCheckBox

            text: "Two digits on the folder tabs (No. 01, S 01)"
            checked: LibrarySettings.seasonTabLabelTwoDigits
            enabled: LibrarySettings.seasonTabLabels
            onClicked: {
                LibrarySettings.seasonTabLabelTwoDigits = checked
                LibrarySettings.save()
            }
        }

        Item { Layout.preferredWidth: 1 }

        // the movies' genre folders with a usual name and no icon of their own: the app's pictures
        CheckBox {
            text: "Built-in genre icons"
            checked: LibrarySettings.builtInGenreIcons
            onClicked: {
                LibrarySettings.builtInGenreIcons = checked
                LibrarySettings.save()
            }

            ToolTip.text: "Movies genre folders named Action, Animated, Classic, Comedy, Drama, Horror or Science Fiction show the app's own picture, unless the folder has an icon of its own"
            ToolTip.visible: hovered
            ToolTip.delay: 700
        }

        // icon presets: the name put into the packs made with "Save as preset"
        Label {
            text: "Preset creator name"
            Layout.alignment: Qt.AlignRight
        }

        TextField {
            text: LibrarySettings.presetCreator
            placeholderText: "Asked when you first save a preset"
            maximumLength: 60
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            onEditingFinished: {
                LibrarySettings.presetCreator = text.trim()
                LibrarySettings.save()
            }
        }

        // the "Donate" button of the library's top bar opens this; empty: the address built in
        Label {
            text: "Donation link"
            Layout.alignment: Qt.AlignRight
        }

        TextField {
            id: donationLinkField

            readonly property bool fine: text.trim() === "" || Links.safe(text) !== ""

            text: LibrarySettings.donationLink
            placeholderText: "https://… (optional)"
            maximumLength: 500
            // red while it cannot be made an https:// address: such a link is never opened
            color: fine ? Kirigami.Theme.textColor : "#e06c5a"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            onEditingFinished: {
                // (https:// is put in front when it was left out)
                text = Links.complete(text)
                LibrarySettings.donationLink = text
                LibrarySettings.save()
            }

            ToolTip.text: fine ? "Where the “Donate” button of the library goes. Empty: the address built into the app."
                               : "Not a web address that can be opened (https:// only)"
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        // the "Patreon" button of the Donate window opens this; empty: the address built in,
        // and no such button while there is none
        Label {
            text: "Patreon link"
            Layout.alignment: Qt.AlignRight
        }

        TextField {
            readonly property bool fine: text.trim() === "" || Links.safe(text) !== ""

            text: LibrarySettings.patreonLink
            placeholderText: "https://… (optional)"
            maximumLength: 500
            // red while it cannot be made an https:// address: such a link is never opened
            color: fine ? Kirigami.Theme.textColor : "#e06c5a"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            onEditingFinished: {
                // (https:// is put in front when it was left out)
                text = Links.complete(text)
                LibrarySettings.patreonLink = text
                LibrarySettings.save()
            }

            ToolTip.text: fine ? "Where the “Patreon” button of the Donate window goes. Empty: no Patreon button."
                               : "Not a web address that can be opened (https:// only)"
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        // the buttons of the library's top bar can be dragged along it: this puts them back
        Item {
            Layout.preferredWidth: 1
            Layout.preferredHeight: 1
        }

        Button {
            text: "Reset top bar layout"
            icon.name: "edit-reset"
            // (something was dragged: on the first page, or in one of the sections)
            enabled: LibrarySettings.topBarFineSlots !== "" || LibrarySettings.topBarSlots !== "" || LibrarySettings.topBarOrder !== ""
                     || Libraries.folders.some(folder => {
                            const layout = Tuning.record("topBar:" + String(folder.path).replace(/\/+$/, ""))
                            return !!(layout.slots || layout.older || layout.order)
                        })
            // (the library does it, as its own menu does: its bar is on screen)
            onClicked: Tuning.barResetRequested()

            ToolTip.text: "Puts the buttons of the library's top bar back in their usual order. To move one: press and hold it, then drag it along the bar."
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        // added to every link to Amazon ("Buy on Blu-ray", "Get a Blu-ray drive"); none when empty
        Label {
            text: "Amazon Associates tag"
            Layout.alignment: Qt.AlignRight
        }

        TextField {
            text: LibrarySettings.amazonTag
            placeholderText: "yourname-20 (optional)"
            maximumLength: 60
            // (a tag is letters, digits and dashes)
            validator: RegularExpressionValidator { regularExpression: /[A-Za-z0-9-]*/ }
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            onEditingFinished: {
                LibrarySettings.amazonTag = text.trim()
                LibrarySettings.save()
            }

            ToolTip.text: "Your Amazon Associates tag. It is added to the Amazon links in the app; without one they work the same, untagged."
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        // optional: with a key, posters also come from TMDB
        Label {
            text: "TMDB API key"
            Layout.alignment: Qt.AlignRight | Qt.AlignTop
            Layout.topMargin: Kirigami.Units.smallSpacing
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            spacing: Kirigami.Units.smallSpacing

            TextField {
                text: LibrarySettings.tmdbApiKey
                placeholderText: "optional"
                Layout.preferredWidth: Kirigami.Units.gridUnit * 16
                onEditingFinished: {
                    if (text.trim() !== LibrarySettings.tmdbApiKey) {
                        LibrarySettings.tmdbApiKey = text.trim()
                        LibrarySettings.save()
                    }
                }
            }

            Label {
                text: "Optional. TMDB (The Movie Database) has sharp posters for nearly every movie and show. With a key, new movie posters come from TMDB first, and \u201cChange poster\u2026\u201d offers TMDB\u2019s posters too. Without one, posters come from the free sources as now. The key is free and stays on this computer."
                wrapMode: Text.Wrap
                opacity: 0.7
                Layout.fillWidth: true
            }

            // (opened only when clicked)
            Button {
                text: "How to get a free key\u2026"
                icon.name: "internet-services"
                onClicked: Qt.openUrlExternally("https://www.themoviedb.org/settings/api")

                ToolTip.text: "Opens themoviedb.org in your browser: make a free account, then Settings \u2192 API. Paste the \u201cAPI key\u201d (or the \u201cAPI Read Access Token\u201d) here."
                ToolTip.visible: hovered
                ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }

        Label {
            text: "Removed items"
            Layout.alignment: Qt.AlignRight | Qt.AlignTop
        }

        // what was taken out of the library with "Remove from library" (the files are still
        // on the drive); "Restore" brings it back
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Label {
                visible: HiddenStore.items.length === 0
                text: "Nothing was removed from the library."
                opacity: 0.6
            }

            Repeater {
                model: HiddenStore.items

                RowLayout {
                    id: removedItem

                    required property var modelData

                    Layout.fillWidth: true

                    Button {
                        text: "Restore"
                        onClicked: HiddenStore.restore(removedItem.modelData.path)
                    }

                    Label {
                        text: removedItem.modelData.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        Layout.maximumWidth: Kirigami.Units.gridUnit * 20
                    }

                    Label {
                        text: removedItem.modelData.where !== ""
                              ? "%1 in %2".arg(removedItem.modelData.kind).arg(removedItem.modelData.where)
                              : removedItem.modelData.kind
                        textFormat: Text.PlainText
                        opacity: 0.6
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }
        }

        Label {
            text: KI18n.i18nc("@label:spinbox", "Footer style")
            Layout.alignment: Qt.AlignRight
        }

        ComboBox {
            textRole: "text"
            valueRole: "value"
            model: ListModel {
                id: footerStyleModel
            }
            Component.onCompleted: {
                const defaultStyle = {
                    text: KI18n.i18nc("@item:listbox the footer style", "Default"),
                    value: "default"
                }
                footerStyleModel.append(defaultStyle)

                const floatingStyle = {
                    text: KI18n.i18nc("@item:listbox the footer style", "Floating"),
                    value: "floating"
                }
                footerStyleModel.append(floatingStyle)

                currentIndex = indexOfValue(GeneralSettings.footerStyle)
            }
            onActivated: function(index) {
                GeneralSettings.footerStyle = model.get(index).value
                GeneralSettings.save()
            }
        }

        Label {
            text: KI18n.i18nc("@label:listbox", "Show floating footer on")
            Layout.alignment: Qt.AlignRight
        }

        RowLayout {
            ComboBox {
                textRole: "text"
                valueRole: "value"
                enabled: GeneralSettings.footerStyle === "floating"
                model: ListModel {
                    id: floatingFooterTriggerModel
                }

                Component.onCompleted: {
                    const everyMovement = {
                        text: KI18n.i18nc("@item:listbox how to trigger the floating footer", "Every mouse movement"),
                        value: "EveryMouseMovement"
                    }
                    floatingFooterTriggerModel.append(everyMovement)

                    const bottomMovement = {
                        text: KI18n.i18nc("@item:listbox how to trigger the floating footer", "Bottom mouse movement"),
                        value: "BottomMouseMovement"
                    }
                    floatingFooterTriggerModel.append(bottomMovement)

                    currentIndex = indexOfValue(GeneralSettings.floatingFooterTrigger)
                }
                onActivated: function(index) {
                    GeneralSettings.floatingFooterTrigger = model.get(index).value
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                toolTipText: KI18n.i18nc("@info:tooltip",
                                   "What action shows the footer.<br>" +
                                   "<strong>Every mouse movement</strong> — every mouse movement over the video area<br>" +
                                   "<strong>Bottom mouse movement</strong> — mouse movement on the bottom of the video area")
            }

        }

        Label {
            text: KI18n.i18nc("@label:spinbox", "Preview thumbnail")
            Layout.alignment: Qt.AlignRight
        }

        CheckBox {
            text: KI18n.i18nc("@option:check", "Show preview thumbnail")
            checked: GeneralSettings.showPreviewThumbnail
            onClicked: {
                GeneralSettings.showPreviewThumbnail = checked
                GeneralSettings.save()
            }

            ToolTip.text: KI18n.i18nc("@info:tooltip", "Shows a preview while hovering the seek/progress bar.")
            ToolTip.visible: hovered
            ToolTip.delay: 700
        }

        Item { Layout.preferredWidth: 1 }

        RowLayout {
            CheckBox {
                text: KI18n.i18nc("@option:check", "Use accurate preview")
                checked: GeneralSettings.accuratePreviewThumbnail
                enabled: GeneralSettings.showPreviewThumbnail
                onClicked: {
                    GeneralSettings.accuratePreviewThumbnail = checked
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                toolTipText: KI18n.i18nc("@info:tooltip", "Generating an accurate preview is slow")
                icon.color: Kirigami.Theme.negativeTextColor

                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            }
        }

        Label {
            text: KI18n.i18nc("@label:spinbox", "Thumbnail width")
            Layout.alignment: Qt.AlignRight
        }

        SpinBox {
            id: previewThumbnailWidth

            from: 100
            to: 10000
            value: GeneralSettings.previewThumbnailWidth
            enabled: GeneralSettings.showPreviewThumbnail
            onValueModified: {
                GeneralSettings.previewThumbnailWidth = previewThumbnailWidth.value
                GeneralSettings.save()
            }
        }

        Label {
            text: KI18n.i18nc("@label", "Window")
            Layout.alignment: Qt.AlignRight
        }

        RowLayout {
            CheckBox {
                text: KI18n.i18nc("@option:check", "Resize to fit video")
                checked: GeneralSettings.resizeWindowToVideo
                enabled: !SystemUtils.isPlatformWayland()
                onClicked: {
                    GeneralSettings.resizeWindowToVideo = checked
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                toolTipText: SystemUtils.isPlatformWayland()
                             ? KI18n.i18nc("@info:tooltip","Not supported on Wayland.")
                             : KI18n.i18nc("@info:tooltip", "The window is resized according to the video resolution.<br>" +
                                     "The maximum size is not constrained, this is left to the operating system.")

                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            }
        }

        Item { Layout.preferredWidth: 1 }
        RowLayout {
            CheckBox {
                text: KI18n.i18nc("@option:check", "Start in fullscreen mode")
                checked: GeneralSettings.fullscreenOnStartUp
                onClicked: {
                    GeneralSettings.fullscreenOnStartUp = checked
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                toolTipText: KI18n.i18nc("@info:tooltip", "Enter fullscreen mode when the application starts.<br>" +
                                   "This takes precedence over Resize to fit video, and Remember window size and position settings.")

                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            }
        }

        Item { Layout.preferredWidth: 1 }

        RowLayout {
            CheckBox {
                text: KI18n.i18nc("@option:check", "Remember window size and position")
                checked: GeneralSettings.rememberWindowGeometry
                enabled: !GeneralSettings.resizeWindowToVideo
                onClicked: {
                    GeneralSettings.rememberWindowGeometry = checked
                    GeneralSettings.save()
                }
            }

            ToolTipButton {
                readonly property
                string waylandMessage: SystemUtils.isPlatformWayland()
                                       ? KI18n.i18nc("@info:tooltip extra wayland info for the “Remember window size and position” setting",
                                               "<b>Restoring position is not supported on Wayland.</b><br><br>")
                                       : ""
                toolTipText: KI18n.i18nc("@info:tooltip", "Changes to the window’s size and position "
                            +"are saved and used for newly opened windows.<br><br>"
                            +"%1The “Resize to fit video” setting takes precedence.", waylandMessage)
                icon.color: SystemUtils.isPlatformWayland() ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor

                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
            }
        }

        Item { Layout.preferredWidth: 1 }

        CheckBox {
            text: KI18n.i18nc("@option:check", "Show menubar")
            checked: GeneralSettings.showMenuBar
            onClicked: {
                GeneralSettings.showMenuBar = checked
                GeneralSettings.save()
            }
        }

        Item { Layout.preferredWidth: 1 }

        CheckBox {
            text: KI18n.i18nc("@option:check", "Show toolbar")
            checked: GeneralSettings.showHeader
            onClicked: {
                GeneralSettings.showHeader = checked
                GeneralSettings.save()
            }
        }

        Item { Layout.preferredWidth: 1 }

        RowLayout {
            CheckBox {
                text: KI18n.i18nc("@option:check", "Show explanatory tooltips")
                checked: GeneralSettings.showExplanatoryToolTips
                onClicked: {
                    GeneralSettings.showExplanatoryToolTips = checked
                    GeneralSettings.save()
                }
            }
            ToolTipButton {
                toolTipText: KI18n.i18nc("@info:tooltip",
                                         "Only affects tooltips that explain how something works or what it does.<br><br>"+
                                         "Tooltips that show extra information will not be disabled " +
                                         "(e.g. the seekbar tooltip showing the time at the mouse position, " +
                                         "tooltips for truncated text).")
            }
        }

        Item { Layout.preferredWidth: 1 }

        CheckBox {
            text: KI18n.i18nc("@option:check", "Show chapter markers")
            checked: GeneralSettings.showChapterMarkers
            onClicked: {
                GeneralSettings.showChapterMarkers = checked
                GeneralSettings.save()
            }
        }

        Item { Layout.preferredWidth: 1 }

        CheckBox {
            text: KI18n.i18nc("@option:check", "Show progress on taskbar icon")
            checked: GeneralSettings.showTaskbarProgress
            onClicked: {
                GeneralSettings.showTaskbarProgress = checked
                GeneralSettings.save()
            }
        }

        Label {
            text: KI18n.i18nc("@label:listbox", "Color scheme")
            Layout.alignment: Qt.AlignRight
        }

        ComboBox {
            id: colorThemeSwitcher

            textRole: "display"
            model: HarunaApp.colorSchemesModel
            delegate: ItemDelegate {
                id: delegate

                required property var model

                Kirigami.Theme.colorSet: Kirigami.Theme.View
                width: parent.width
                highlighted: delegate.model.display === GeneralSettings.colorScheme
                contentItem: RowLayout {
                    Kirigami.Icon {
                        source: delegate.model.decoration
                        Layout.preferredHeight: Kirigami.Units.iconSizes.small
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    }
                    Label {
                        text: delegate.model.display
                        color: delegate.highlighted ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                        Layout.fillWidth: true
                    }
                }
            }

            onActivated: function(index) {
                GeneralSettings.colorScheme = colorThemeSwitcher.textAt(index)
                GeneralSettings.save()
            }

            Component.onCompleted: {
                currentIndex = find(GeneralSettings.colorScheme)
                if (currentIndex === -1) {
                    currentIndex = find("Default")
                }
            }
        }

        Label {
            text: KI18n.i18nc("@label:listbox", "GUI style")
            Layout.alignment: Qt.AlignRight
        }

        ComboBox {
            id: guiStyleComboBox

            textRole: "text"
            valueRole: "value"
            model: ListModel {
                id: stylesModel
            }

            onActivated: function(index) {
                GeneralSettings.guiStyle = model.get(index).value
                HarunaApp.setGuiStyle(GeneralSettings.guiStyle)
                // some themes can cause a crash
                // the timer prevents saving the crashing theme,
                // which would cause the app to crash on startup
                saveGuiStyleTimer.start()
            }

            Timer {
                id: saveGuiStyleTimer

                interval: 1000
                running: false
                repeat: false
                onTriggered: GeneralSettings.save()
            }

            Component.onCompleted: {
                const defaultStyle = {
                    text: KI18n.i18nc("@item:listbox default GUI style", "Default"),
                    value: "Default"
                }
                stylesModel.append(defaultStyle)


                // populate the model with the available styles
                const styles = HarunaApp.availableGuiStyles()
                for (let i = 0; i < styles.length; ++i) {
                    const style = {
                        text: styles[i],
                        value: styles[i]
                    }
                    stylesModel.append(style)
                }

                // set the saved style as the current item in the combo box
                currentIndex = indexOfValue(GeneralSettings.guiStyle)
            }
        }

        Item {
            Layout.preferredWidth: Kirigami.Units.gridUnit
            Layout.preferredHeight: Kirigami.Units.gridUnit
        }
    }

    // "Shows" or "Movies" for a category: asked before it is changed. Cancel is the default.
    Dialog {
        id: kindDialog

        property string path: ""
        property string name: ""
        property bool movies: false

        function ask(path: string, name: string, movies: bool) : void {
            kindDialog.path = path
            kindDialog.name = name
            kindDialog.movies = movies
            kindDialog.open()
        }

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 26)
        modal: true
        closePolicy: Popup.CloseOnEscape
        title: kindDialog.movies ? "Change “%1” to Movies?".arg(kindDialog.name) : "Change “%1” to Shows?".arg(kindDialog.name)
        onOpened: kindCancel.forceActiveFocus()

        contentItem: Label {
            text: kindDialog.movies
                  ? "Every video file in “%1” is then treated as a movie of its own: its card and pages change, and a poster is looked up for each file. For a folder of shows that takes very long.\n\nYou can change it back here at any time. Nothing on the drive changes."
                    .arg(kindDialog.name)
                  : "The folders in “%1” are then treated as shows with seasons and episodes: its card and pages change.\n\nYou can change it back here at any time. Nothing on the drive changes."
                    .arg(kindDialog.name)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }

        footer: RowLayout {
            spacing: Kirigami.Units.largeSpacing

            Item {
                Layout.fillWidth: true
            }

            Button {
                id: kindCancel

                text: "Cancel"
                onClicked: kindDialog.close()
                Layout.bottomMargin: Kirigami.Units.largeSpacing
            }

            Button {
                text: kindDialog.movies ? "Change to Movies" : "Change to Shows"
                onClicked: {
                    kindDialog.close()
                    Libraries.setFolderMovies(kindDialog.path, kindDialog.movies)
                }
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
            }
        }
    }
}
