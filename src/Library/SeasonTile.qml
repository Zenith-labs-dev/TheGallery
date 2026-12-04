/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects

import org.kde.ki18n
import org.kde.kirigami as Kirigami

// A season of a show as a folder: the folder's own custom icon if it has one,
// otherwise a drawn folder with the season's name on it.
Item {
    id: root

    required property string name
    // url of the folder's custom icon, empty if it has none
    required property string icon
    required property int episodeCount
    // the season with the episode to continue with
    property bool current: false

    property int tileWidth: Kirigami.Units.gridUnit * 11
    readonly property bool hasIcon: root.icon !== "" && iconImage.status !== Image.Error

    // double-click, like the other tiles; a single click does nothing
    signal activated()

    width: tileWidth
    height: picture.height + Tuning.values.gridTitleGap + label.height + countLabel.height

    Item {
        id: picture

        width: root.tileWidth
        height: root.tileWidth

        // what is shown, and what glows on hover: the custom icon or the drawn folder
        Item {
            id: artwork

            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing

            Image {
                id: iconImage

                anchors.fill: parent
                visible: root.hasIcon
                source: root.icon
                sourceSize.width: width * Screen.devicePixelRatio
                sourceSize.height: height * Screen.devicePixelRatio
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
            }

            // own folder design, in Muon Dark greys, with the season's name on it
            Item {
                id: drawnFolder

                anchors.centerIn: parent
                width: parent.width
                height: Math.round(parent.width * 0.78)
                visible: !root.hasIcon

                Shape {
                    width: 100
                    height: 78
                    scale: drawnFolder.width / 100
                    transformOrigin: Item.TopLeft
                    preferredRendererType: Shape.CurveRenderer

                    // back of the folder with its tab; Muon Dark "tab active background"
                    ShapePath {
                        fillColor: "#2d2d2d"
                        strokeColor: "transparent"
                        strokeWidth: 0
                        PathSvg { path: "M4 6 Q4 2 8 2 H34 Q37 2 39 5 L42 10 H92 Q96 10 96 14 V72 Q96 76 92 76 H8 Q4 76 4 72 Z" }
                    }

                    // front of the folder; Muon Dark "menu highlight"
                    ShapePath {
                        fillColor: "#3a3a3a"
                        strokeColor: "transparent"
                        strokeWidth: 0
                        PathSvg { path: "M4 22 Q4 18 8 18 H92 Q96 18 96 22 V72 Q96 76 92 76 H8 Q4 76 4 72 Z" }
                    }
                }

                Label {
                    x: drawnFolder.width * 0.08
                    y: drawnFolder.height * 0.26
                    width: drawnFolder.width * 0.84
                    height: drawnFolder.height * 0.68
                    text: root.name
                    textFormat: Text.PlainText
                    color: "#ffffff"
                    font.bold: true
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.4
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }
        }

        // on hover: a soft white glow around the outline of the icon or folder (not a box)
        Glow {
            anchors.fill: artwork
            source: artwork
            visible: opacity > 0
            opacity: mouseArea.containsMouse ? 1 : 0
            color: Qt.rgba(1, 1, 1, 0.85)
            radius: 14
            samples: 29
            spread: 0.15
            transparentBorder: true

            Behavior on opacity {
                NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.InOutQuad }
            }
        }
    }

    Label {
        id: label

        anchors.top: picture.bottom
        anchors.topMargin: Tuning.values.gridTitleGap
        width: root.tileWidth
        font.pointSize: Tuning.values.gridTitleSize
        text: root.name
        textFormat: Text.PlainText
        // the season to continue with is marked in Muon's accent colour
        color: root.current ? "#5ad2d2" : Kirigami.Theme.textColor
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
    }

    Label {
        id: countLabel

        anchors.top: label.bottom
        width: root.tileWidth
        text: KI18n.i18ncp("@info number of episodes in a season", "%1 episode", "%1 episodes", root.episodeCount)
        opacity: 0.6
        font: Kirigami.Theme.smallFont
        horizontalAlignment: Text.AlignHCenter
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        onDoubleClicked: root.activated()
    }
}
