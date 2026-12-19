/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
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
    // what is under the name, when it is not a number of episodes ("4 movies")
    property string countText: ""
    // what is playing on the TV is in this folder: it has an outline in the accent colour
    property bool playing: false

    // 0 to 1: the light behind the tile under the mouse. It comes quickly, and is gone at once when
    // the mouse leaves: never two of them at a time.
    property real hoverLight: 0
    // how it looks: the soft glow, or a thin white outline (chosen per kind of page)
    property bool hoverOutline: false
    readonly property real glowLight: hoverOutline ? 0 : hoverLight
    // (the mouse is over it: what its page needs is read ahead, see LibraryView)
    readonly property alias underMouse: mouseArea.containsMouse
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
    // how far the light behind the tile may go up (to the names of the row above, or the top of the page)
    property real roomAbove: Kirigami.Units.largeSpacing

    // written on the folder's tab ("No. 3"), nothing when empty
    property string tabLabel: ""
    // "gold" or "black": the colour of the label on a custom icon (see TabLabel)
    property string tabLabelColor: "gold"
    // where the tab of the custom icon is, as fractions of the picture (see folderTab in library.cpp)
    property var tab: ({})

    property int tileWidth: Kirigami.Units.gridUnit * 11
    // room for the name and the count under the folder: may be wider than the folder where
    // there is space beside it; a longer name goes on to a second line, and is cut short
    // with "…" if two lines are not enough
    property real textWidth: tileWidth
    // the name is on two lines
    readonly property bool nameWraps: label.lineCount > 1
    // room kept for a second line of the name also when this one has only one, so that the
    // counts of folders next to each other stay on one line
    property bool twoNameLines: false
    readonly property bool hasIcon: root.icon !== "" && iconImage.status !== Image.Error

    // double-click, like the other tiles; a single click does nothing
    signal activated()
    signal contextMenuRequested()

    // The tile can be dragged sideways (a lone season tile, see LibraryView). The tile itself
    // does not move: whoever uses it follows dragMoved, dx and dy are how far the pointer went.
    property bool draggable: false
    readonly property bool dragging: mouseArea.dragging
    signal dragStarted()
    signal dragMoved(dx: real, dy: real)
    signal dragEnded()

    width: tileWidth
    height: picture.height + Tuning.values.seasonTitleGap + label.height + countLabel.height

    Item {
        id: picture

        width: root.tileWidth
        height: root.tileWidth

        // A custom icon sits directly on the backdrop, nothing behind it. So that it stands out
        // from whatever is there: a very faint dark halo and a soft shadow, both in the icon's own shape.
        Glow {
            anchors.fill: artwork
            source: artwork
            visible: root.hasIcon
            color: Qt.rgba(0, 0, 0, 0.45)
            radius: 8
            samples: 17
            spread: 0.1
            transparentBorder: true
        }

        DropShadow {
            anchors.fill: artwork
            source: artwork
            visible: root.hasIcon
            color: Qt.rgba(0, 0, 0, 0.6)
            radius: 14
            samples: 29
            verticalOffset: 4
            transparentBorder: true
        }

        // Under the mouse: a soft white light behind the icon or folder, in its own shape (not a
        // box). What is playing has a soft outline in the accent colour around it.
        // (no further down than the name)
        TileGlow {
            anchors.fill: artwork
            source: artwork
            roomAbove: root.roomAbove + artwork.anchors.margins
            roomBelow: artwork.anchors.margins + Tuning.values.seasonTitleGap + 2
            shown: root.glowLight
        }

        TileGlow {
            anchors.fill: artwork
            source: artwork
            roomAbove: root.roomAbove + artwork.anchors.margins
            roomBelow: artwork.anchors.margins + Tuning.values.seasonTitleGap + 2
            color: Qt.rgba(0.35, 0.82, 0.82, 0.45)
            radius: 16
            spread: 0.3
            shown: root.playing ? 1 : 0
        }

        // what is shown: the custom icon or the drawn folder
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

            // the label on the tab of the custom icon; drawn over the picture, the file is untouched
            TabLabel {
                // the picture as it is painted, it keeps its proportions inside the tile
                readonly property real pictureX: (iconImage.width - iconImage.paintedWidth) / 2
                readonly property real pictureY: (iconImage.height - iconImage.paintedHeight) / 2
                // icons made like the user's own (400 x 410, tab at the top left), until the tab is known
                readonly property var at: root.tab.width > 0
                                          ? root.tab
                                          : {x: 0.035, y: 0.054, width: 0.395, height: 0.156, stripWidth: 0.925, lightText: true}

                visible: root.hasIcon && root.tabLabel !== "" && iconImage.status === Image.Ready
                text: root.tabLabel
                tone: root.tabLabelColor
                x: pictureX + at.x * iconImage.paintedWidth
                y: pictureY + at.y * iconImage.paintedHeight
                tabWidth: at.width * iconImage.paintedWidth
                roomWidth: at.stripWidth * iconImage.paintedWidth
                height: at.height * iconImage.paintedHeight
            }

            // own folder design, in Gallery Dark greys, with the season's name on it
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

                    // back of the folder with its tab; Gallery Dark "tab active background"
                    ShapePath {
                        fillColor: "#2d2d2d"
                        strokeColor: "transparent"
                        strokeWidth: 0
                        PathSvg { path: "M4 6 Q4 2 8 2 H34 Q37 2 39 5 L42 10 H92 Q96 10 96 14 V72 Q96 76 92 76 H8 Q4 76 4 72 Z" }
                    }

                    // front of the folder; Gallery Dark "menu highlight"
                    ShapePath {
                        fillColor: "#3a3a3a"
                        strokeColor: "transparent"
                        strokeWidth: 0
                        PathSvg { path: "M4 22 Q4 18 8 18 H92 Q96 18 96 22 V72 Q96 76 92 76 H8 Q4 76 4 72 Z" }
                    }
                }

                // the same label on the drawn folder's tab and the strip of its back under it
                TabLabel {
                    visible: root.tabLabel !== ""
                    text: root.tabLabel
                    x: drawnFolder.width * 0.04
                    y: drawnFolder.width * 0.02
                    tabWidth: drawnFolder.width * 0.36
                    roomWidth: drawnFolder.width * 0.92
                    height: drawnFolder.width * 0.16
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

        // (the other look of it: a thin white outline around the icon or folder, in its own shape)
        HoverOutline {
            anchors.fill: artwork
            source: artwork
            shown: root.hoverOutline ? root.hoverLight : 0
        }
    }

    Label {
        id: label

        anchors.top: picture.bottom
        anchors.topMargin: Tuning.values.seasonTitleGap
        // a name on two lines: the second line starts under the first letter of the first,
        // and the two together are in the middle
        x: (root.tileWidth - width) / 2 + (lineCount > 1 ? Math.max(0, Math.round((width - contentWidth) / 2)) : 0)
        width: root.textWidth
        height: Math.max(implicitHeight, root.twoNameLines ? labelMetrics.height + labelMetrics.lineSpacing : 0)
        font.pointSize: Tuning.values.gridTitleSize
        text: root.name
        textFormat: Text.PlainText
        // only what is playing has its name in the accent colour
        color: root.playing ? "#5ad2d2" : Kirigami.Theme.textColor
        font.bold: true
        horizontalAlignment: lineCount > 1 ? Text.AlignLeft : Text.AlignHCenter
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight

        FontMetrics {
            id: labelMetrics

            font: label.font
        }
    }

    Label {
        id: countLabel

        anchors.top: label.bottom
        x: (root.tileWidth - width) / 2
        width: root.textWidth
        elide: Text.ElideRight
        text: root.countText !== ""
              ? root.countText
              : KI18n.i18ncp("@info number of episodes in a season", "%1 episode", "%1 episodes", root.episodeCount)
        opacity: 0.6
        font: Kirigami.Theme.smallFont
        horizontalAlignment: Text.AlignHCenter
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton

        property bool dragging: false
        // where the press was, in window coordinates: the tile moves under the pointer
        property real pressX: 0
        property real pressY: 0

        // a page that scrolls would take the drag for itself as soon as it goes up or down
        preventStealing: root.draggable

        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
        onPressed: function(mouse) {
            const at = mapToItem(null, mouse.x, mouse.y)
            pressX = at.x
            pressY = at.y
        }
        onPositionChanged: function(mouse) {
            if (!root.draggable || !(mouse.buttons & Qt.LeftButton)) {
                return
            }
            const at = mapToItem(null, mouse.x, mouse.y)
            const dx = at.x - pressX
            const dy = at.y - pressY
            if (!dragging) {
                if (Math.hypot(dx, dy) < Kirigami.Units.gridUnit) {
                    return
                }
                dragging = true
                root.dragStarted()
            }
            root.dragMoved(dx, dy)
        }
        onReleased: {
            if (dragging) {
                dragging = false
                root.dragEnded()
            }
        }
        onCanceled: {
            if (dragging) {
                dragging = false
                root.dragEnded()
            }
        }
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
                root.contextMenuRequested()
            }
        }
        onDoubleClicked: function(mouse) {
            if (mouse.button === Qt.LeftButton) {
                root.activated()
            }
        }
    }
}
