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

    width: tileWidth
    height: picture.height + Kirigami.Units.largeSpacing + label.height

    Item {
        id: picture

        width: root.tileWidth
        // icons are roughly square, the poster collage is poster shaped
        height: root.hasIcon ? root.tileWidth : Math.round(root.tileWidth * 1.5)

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

        // On hover: a soft white glow around the icon's own outline (it follows the picture's
        // transparency, not its rectangle). Fades in and out, nothing when not hovered.
        Glow {
            anchors.fill: iconImage
            source: iconImage
            visible: root.hasIcon && opacity > 0
            opacity: mouseArea.containsMouse ? 1 : 0
            color: Qt.rgba(1, 1, 1, 0.85)
            radius: 14
            samples: 29
            spread: 0.15
            transparentBorder: true
            cached: true

            Behavior on opacity {
                NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.InOutQuad }
            }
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

                // the collage (a folder without its own icon) glows around its own shape too
                layer.enabled: mouseArea.containsMouse
                layer.effect: Glow {
                    color: Qt.rgba(1, 1, 1, 0.85)
                    radius: 14
                    samples: 29
                    spread: 0.15
                    transparentBorder: true
                }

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
