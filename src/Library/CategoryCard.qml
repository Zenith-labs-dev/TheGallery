/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Qt5Compat.GraphicalEffects

import org.kde.kirigami as Kirigami

// A category on the library's home screen as a wide card: a tilted mosaic of the category's
// posters, darkened, with the category's name and its number of shows on it.
// (CategoryTile.qml is the earlier look, with the folder's own icon.)
Item {
    id: root

    required property string name
    // "12 shows", "231 movies"
    required property string countText
    // urls of posters of the category's shows, always in the same order
    required property var posterUrls

    property int cardWidth: Kirigami.Units.gridUnit * 28
    // a card that is not a category ("Elegance"): its name and a fine line around it in this colour
    property color accent: "transparent"
    readonly property bool accented: accent.a > 0
    readonly property int cornerRadius: Math.round(cardWidth * 0.028)

    // double-click, like opening a folder in a file manager; a single click does nothing
    signal activated()

    width: cardWidth
    height: Math.round(cardWidth * 9 / 16)

    // On hover: a soft white glow around the card's rounded shape. Fades in and out.
    RectangularGlow {
        anchors.fill: card
        visible: opacity > 0
        opacity: mouseArea.containsMouse ? 1 : 0
        glowRadius: 14
        spread: 0.15
        color: Qt.rgba(1, 1, 1, 0.85)
        cornerRadius: root.cornerRadius + glowRadius

        Behavior on opacity {
            NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.InOutQuad }
        }
    }

    // the card's body and its soft shadow, as around the posters
    Kirigami.ShadowedRectangle {
        id: card

        anchors.fill: parent
        radius: root.cornerRadius
        color: "#0f0f0f"
        shadow.size: 18
        shadow.yOffset: 4
        shadow.color: Qt.rgba(0, 0, 0, 0.7)
    }

    Rectangle {
        id: cardShape

        anchors.fill: card
        radius: root.cornerRadius
        visible: false
    }

    // everything on the card, cut to its rounded shape
    Item {
        id: content

        anchors.fill: card
        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: cardShape
        }

        // Posters in rows that overlap a little, the whole thing tilted. Bigger than the card,
        // so its edges are never seen. With few posters they come round again; each row starts
        // further along the list, so the same poster is not above itself.
        Item {
            id: mosaic

            readonly property int columns: 7
            readonly property int rows: 3
            readonly property real posterWidth: root.cardWidth * 0.24
            readonly property real posterHeight: posterWidth * 1.5
            readonly property real stepX: posterWidth * 0.92
            readonly property real stepY: posterHeight * 0.94

            anchors.centerIn: parent
            width: stepX * columns
            height: stepY * rows
            rotation: -12
            visible: root.posterUrls.length > 0

            Repeater {
                model: mosaic.columns * mosaic.rows

                Rectangle {
                    id: cell

                    required property int index
                    readonly property int row: Math.floor(index / mosaic.columns)
                    readonly property int column: index % mosaic.columns
                    readonly property int count: root.posterUrls.length
                    readonly property int which: count > 0
                        ? (column + row * Math.max(1, Math.ceil(count / mosaic.rows))) % count
                        : 0

                    // odd rows are shifted half a poster
                    x: column * mosaic.stepX - (row % 2 === 1 ? mosaic.stepX / 2 : 0)
                    y: row * mosaic.stepY
                    // later ones lie over the earlier ones
                    z: index
                    width: mosaic.posterWidth
                    height: mosaic.posterHeight
                    color: "#121212"
                    border.width: 1
                    border.color: "#0a0a0a"

                    Image {
                        anchors.fill: parent
                        anchors.margins: 1
                        source: cell.count > 0 ? root.posterUrls[cell.which] : ""
                        sourceSize.width: 240
                        sourceSize.height: 360
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        clip: true
                    }
                }
            }
        }

        // darkened, more towards the bottom where the name is
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.45) }
                GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.6) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.93) }
            }
        }

        Label {
            id: countLabel

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Math.round(root.height * 0.09)
            text: root.countText
            color: "#c8c8c8"
            font.pixelSize: Math.max(10, Math.round(root.height * 0.065))
            horizontalAlignment: Text.AlignHCenter
        }

        Label {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: countLabel.top
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            text: root.name
            textFormat: Text.PlainText
            color: root.accented ? root.accent : "#ffffff"
            font.pixelSize: Math.max(14, Math.round(root.height * 0.17))
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }

    // the thin border of the posters' frames
    Rectangle {
        anchors.fill: card
        radius: root.cornerRadius
        color: "transparent"
        border.width: 1
        border.color: "#3c3c3c"
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        onDoubleClicked: root.activated()
    }

    Rectangle {
        anchors.fill: card
        visible: root.accented
        radius: root.cornerRadius
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.75)
    }
}
