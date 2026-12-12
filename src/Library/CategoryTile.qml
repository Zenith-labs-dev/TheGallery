/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Qt5Compat.GraphicalEffects

import org.kde.kirigami as Kirigami

// A big folder tile with the category's name under it.
// Shows the folder's own custom icon, or a 2x2 collage of posters when it has none.
Item {
    id: root

    required property string name
    // url of the folder's custom icon, empty if it has none
    required property string icon
    // urls of up to 4 posters of titles in the category, for the collage
    required property var posterUrls

    property int tileWidth: Kirigami.Units.gridUnit * 18
    readonly property int gap: 4
    readonly property bool hasIcon: root.icon !== "" && iconImage.status !== Image.Error

    // double-click, like opening a folder in a file manager; a single click does nothing
    signal activated()

    // 0 to 1: the light behind the tile under the mouse. It comes quickly, and is gone at once when
    // the mouse leaves: never two of them at a time.
    property real hoverLight: 0
    // how it looks: the soft glow, or a thin white outline (chosen per kind of page)
    property bool hoverOutline: false
    readonly property real glowLight: hoverOutline ? 0 : hoverLight
    Connections {
        target: mouseArea
        function onContainsMouseChanged() {
            hoverFade.stop()
            root.hoverLight = 0
            if (mouseArea.containsMouse) {
                hoverFade.start()
            }
        }
    }
    NumberAnimation {
        id: hoverFade

        target: root
        property: "hoverLight"
        to: 1
        duration: 60
        easing.type: Easing.OutQuad
    }

    width: tileWidth
    height: picture.height + Kirigami.Units.largeSpacing + label.height

    Item {
        id: picture

        width: root.tileWidth
        // icons are roughly square, the poster collage is poster shaped
        height: root.hasIcon ? root.tileWidth : Math.round(root.tileWidth * 1.5)

        // under the mouse: a soft white light behind the icon (in its own shape) or the collage
        TileGlow {
            readonly property bool ofIcon: root.hasIcon

            anchors.fill: parent
            anchors.margins: ofIcon ? Kirigami.Units.largeSpacing : 0
            source: ofIcon ? iconImage : collageShape
            roomBelow: Kirigami.Units.largeSpacing
            shown: root.glowLight
        }

        Rectangle {
            id: collageShape

            anchors.fill: parent
            anchors.margins: 1
            radius: Kirigami.Units.cornerRadius
            color: "#000000"
            visible: false
        }

        // the folder's own icon: whole picture, original shape, never stretched or cropped
        Image {
            id: iconImage

            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            visible: root.hasIcon
            source: root.icon
            // decoded at the size it is shown (times the screen's scale), so it stays crisp
            sourceSize.width: width * Screen.devicePixelRatio
            sourceSize.height: height * Screen.devicePixelRatio
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            mipmap: true
        }

        // a soft shadow under the icon, in the icon's own shape, so it stands out from the backdrop
        DropShadow {
            anchors.fill: iconImage
            source: iconImage
            visible: root.hasIcon
            z: -1
            verticalOffset: 4
            radius: 14
            samples: 29
            color: Qt.rgba(0, 0, 0, 0.75)
            transparentBorder: true
            cached: true
        }

        Loader {
            anchors.fill: parent
            active: !root.hasIcon
            sourceComponent: Rectangle {
                id: collage

                radius: Kirigami.Units.cornerRadius
                color: "#0f0f0f"
                border.width: 1
                border.color: "#3c3c3c"

                Grid {
                    anchors.fill: parent
                    anchors.margins: root.gap
                    columns: 2
                    spacing: root.gap

                    Repeater {
                        model: 4

                        Rectangle {
                            id: cell

                            required property int index

                            width: (parent.width - root.gap) / 2
                            height: (parent.height - root.gap) / 2
                            // empty cells (category with fewer than 4 posters) stay neutral dark
                            color: "#121212"

                            Image {
                                anchors.fill: parent
                                source: cell.index < root.posterUrls.length ? root.posterUrls[cell.index] : ""
                                sourceSize.width: root.tileWidth
                                sourceSize.height: Math.round(root.tileWidth * 1.5)
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                clip: true
                            }
                        }
                    }
                }
            }
        }

        // (the other look of it: a thin white outline, around the icon in its own shape or around the collage)
        HoverOutline {
            anchors.fill: root.hasIcon ? iconImage : parent
            source: root.hasIcon ? iconImage : null
            cornerRadius: Kirigami.Units.cornerRadius
            shown: root.hoverOutline ? root.hoverLight : 0
        }
    }

    Label {
        id: label

        anchors.top: picture.bottom
        anchors.topMargin: Kirigami.Units.largeSpacing
        width: root.tileWidth
        text: root.name
        textFormat: Text.PlainText
        font.bold: true
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.5
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        onDoubleClicked: root.activated()
    }
}
