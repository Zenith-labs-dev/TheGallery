/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

import org.kde.haruna.settings

// "Preview": every picture of a preset, large: the show's first, then its season folders in
// order, each with its name and with the label on its tab as it is drawn in the library.
// Only a look at it: nothing is switched on or changed.
Dialog {
    id: root

    property var pictures: []
    property string labelColor: "gold"
    // labels are on the tabs in the library (the "SE 01" look, not "Plain")
    readonly property bool labelled: LibrarySettings.seasonTabLabels

    function openFor(pack: var) : void {
        const gallery = PresetStore.gallery(pack.id)
        root.pictures = gallery.pictures
        root.labelColor = gallery.labelColor
        root.title = "%1  ·  v%2".arg(pack.name).arg(pack.version)
        root.open()
    }

    // the pictures of the example preset (it is no added pack): as openFor
    function openExample(pack: var) : void {
        root.pictures = pack.pictures
        root.labelColor = "gold"
        root.title = "%1  ·  Example".arg(pack.name)
        root.open()
    }

    // what the library writes on the tab of a season's folder (see LibraryView.tabLabelOf)
    function tabLabelOf(picture: var) : string {
        if (!picture.folder) {
            return ""
        }
        if (picture.number < 0) {
            return picture.name
        }
        const digits = LibrarySettings.seasonTabLabelTwoDigits ? String(picture.number).padStart(2, "0") : String(picture.number)
        const style = LibrarySettings.seasonTabLabelStyle
        return (style === "short" ? "S %1" : style === "se" ? "SE %1" : "No. %1").arg(digits)
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent ? parent.width - Kirigami.Units.gridUnit * 2 : implicitWidth, Kirigami.Units.gridUnit * 62)
    height: parent ? parent.height - Kirigami.Units.gridUnit * 2 : implicitHeight
    modal: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    enter: Transition {}
    exit: Transition {}
    onClosed: root.pictures = []

    contentItem: ScrollView {
        id: scroll

        contentWidth: availableWidth
        clip: true

        Flow {
            id: flow

            // as many as fit, each large enough to see what is on it
            readonly property int perRow: Math.max(1, Math.floor((scroll.availableWidth + spacing) / (Kirigami.Units.gridUnit * 13 + spacing)))
            readonly property real cell: Math.floor((scroll.availableWidth - spacing * (perRow - 1)) / perRow)

            width: scroll.availableWidth
            spacing: Kirigami.Units.largeSpacing

            Repeater {
                model: root.pictures

                Column {
                    id: cell

                    required property var modelData

                    width: flow.cell
                    spacing: Kirigami.Units.smallSpacing

                    Item {
                        width: cell.width
                        height: cell.width

                        Image {
                            id: picture

                            anchors.fill: parent
                            source: cell.modelData.url
                            sourceSize.width: width * Screen.devicePixelRatio
                            sourceSize.height: height * Screen.devicePixelRatio
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                            mipmap: true
                        }

                        // the label on the folder's tab, as on its tile in the library (SeasonTile)
                        TabLabel {
                            readonly property real pictureX: (picture.width - picture.paintedWidth) / 2
                            readonly property real pictureY: (picture.height - picture.paintedHeight) / 2
                            readonly property var at: cell.modelData.tab && cell.modelData.tab.width > 0
                                                      ? cell.modelData.tab
                                                      : {x: 0.035, y: 0.054, width: 0.395, height: 0.156, stripWidth: 0.925, lightText: true}

                            visible: root.labelled && cell.modelData.folder && picture.status === Image.Ready
                            text: root.tabLabelOf(cell.modelData)
                            tone: root.labelColor
                            x: pictureX + at.x * picture.paintedWidth
                            y: pictureY + at.y * picture.paintedHeight
                            tabWidth: at.width * picture.paintedWidth
                            roomWidth: at.stripWidth * picture.paintedWidth
                            height: at.height * picture.paintedHeight
                        }
                    }

                    Label {
                        width: cell.width
                        text: cell.modelData.name
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        color: "#e1e1e1"
                    }
                }
            }
        }
    }
}
