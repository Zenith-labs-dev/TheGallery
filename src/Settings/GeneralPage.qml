/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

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
                toolTipText: KI18n.i18nc("@info:tooltip", "Trying to open another Haruna instance will do nothing.<br>"+
                                   "Trying to open another file with Haruna will open the file in the running instance.")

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

        // only these shows have labels on the tabs of their season folders
        Label {
            text: "Tab labels on"
            Layout.alignment: Qt.AlignRight
        }

        TextField {
            text: LibrarySettings.seasonTabLabelShows.join(", ")
            placeholderText: "Show names, separated by commas"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            onEditingFinished: {
                LibrarySettings.seasonTabLabelShows = text.split(",").map(name => name.trim()).filter(name => name !== "")
                LibrarySettings.save()
            }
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

        // put into the packs made here: shown as a "Tip the creator" button wherever the preset is
        Label {
            text: "Tip link"
            Layout.alignment: Qt.AlignRight
        }

        TextField {
            id: tipLinkField

            text: LibrarySettings.presetTipLink
            placeholderText: "https://ko-fi.com/yourname (optional)"
            maximumLength: 500
            // red while it is not an https:// address: such a link is not put into a preset
            color: text.trim() === "" || PresetStore.safeTip(text) !== "" ? Kirigami.Theme.textColor : "#e06c5a"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            onEditingFinished: {
                LibrarySettings.presetTipLink = text.trim()
                LibrarySettings.save()
            }

            ToolTip.text: "Has to start with https://"
            ToolTip.visible: hovered && text.trim() !== "" && PresetStore.safeTip(text) === ""
        }

        // where "Browse presets" reads its list of packs from
        Label {
            text: "Community presets"
            Layout.alignment: Qt.AlignRight
        }

        TextField {
            text: LibrarySettings.presetSource
            placeholderText: "https://github.com/name/repository"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            onEditingFinished: {
                LibrarySettings.presetSource = text.trim()
                LibrarySettings.save()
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
}
