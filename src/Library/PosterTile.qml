/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

// A poster with the title's name under it
Item {
    id: root

    required property string name
    // url of the poster image, empty if there is none (yet)
    required property string poster

    property int posterWidth: Kirigami.Units.gridUnit * 9
    // A movie's file: how far it was watched is then shown as a thin line along the bottom of
    // the poster (nothing if it was never started, full once watched). Empty for shows.
    property string progressPath: ""
    property real progress: progressPath !== "" ? WatchHistory.progress(progressPath) : 0
    // the movie that is playing on the TV right now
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
    // (that light is also behind the tiles next to this one)
    z: hoverLight > 0 || playing ? -1 : 0

    Connections {
        target: WatchHistory
        enabled: root.progressPath !== ""
        function onChanged() {
            root.progress = WatchHistory.progress(root.progressPath)
        }
    }

    // double-click, like opening a folder in a file manager; a single click does nothing
    signal activated()
    signal contextMenuRequested()

    width: posterWidth
    height: posterFrame.height + Tuning.values.gridTitleGap + label.height

    PosterHalo {
        anchors.fill: posterFrame
        cornerRadius: posterFrame.radius
        roomAbove: root.roomAbove
        // (up to the letters of the name, they start a few pixels under the top of their line)
        roomBelow: Tuning.values.gridTitleGap + 4
        shown: root.glowLight
    }

    TileGlow {
        anchors.fill: posterFrame
        cornerRadius: posterFrame.radius
        roomAbove: root.roomAbove
        roomBelow: Tuning.values.gridTitleGap + 2
        color: Qt.rgba(0.35, 0.82, 0.82, 0.42)
        shown: root.playing ? 1 : 0
    }

    // The poster in its frame: slightly rounded corners, a thin border (a soft outline on it
    // on what is playing) and a soft shadow, so it stands out from the backdrop.
    Kirigami.ShadowedImage {
        id: posterFrame

        width: root.posterWidth
        height: Math.round(root.posterWidth * 1.5)
        radius: 6
        // neutral placeholder: the name on a dark tile, shown until the poster is loaded
        color: "#121212"
        border.width: 1
        border.color: "#3c3c3c"
        shadow.size: 14
        shadow.yOffset: 3
        // (it makes way for the light behind the tile)
        shadow.color: Qt.rgba(0, 0, 0, root.playing ? 0 : 0.7 * (1 - root.glowLight))
        source: root.poster
        sourceSize.width: root.posterWidth * 2
        sourceSize.height: root.posterWidth * 3
        asynchronous: true
        fillMode: Image.PreserveAspectCrop

        PlayingOutline {
            anchors.fill: parent
            cornerRadius: posterFrame.radius
            visible: root.playing
        }

        Label {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            visible: posterFrame.status !== Image.Ready
            z: 1
            text: root.name
            textFormat: Text.PlainText
            color: "#c8c8c8"
            font.bold: true
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
            elide: Text.ElideRight
        }

        // as on the episode thumbnails, scaled to the poster
        Rectangle {
            readonly property real sizeFactor: root.posterWidth / 256

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Math.max(4, Math.round(7 * sizeFactor))
            anchors.rightMargin: Math.max(4, Math.round(7 * sizeFactor))
            anchors.bottomMargin: Math.max(4, Math.round(6 * sizeFactor))
            height: Math.max(3, Math.round(4 * sizeFactor))
            radius: height / 2
            z: 2
            visible: root.progress > 0
            color: Qt.rgba(0, 0, 0, 0.6)

            Rectangle {
                width: Math.max(parent.height, Math.round(parent.width * root.progress))
                height: parent.height
                radius: parent.radius
                color: "#5ad2d2"
            }
        }
    }

    Label {
        id: label

        anchors.top: posterFrame.bottom
        anchors.topMargin: Tuning.values.gridTitleGap
        // a name on two lines: the second line starts under the first letter of the first,
        // and the two together are in the middle
        x: lineCount > 1 ? Math.max(0, Math.round((width - contentWidth) / 2)) : 0
        width: root.posterWidth
        height: implicitHeight
        font.pointSize: Tuning.values.gridTitleSize
        text: root.name
        textFormat: Text.PlainText
        horizontalAlignment: lineCount > 1 ? Text.AlignLeft : Text.AlignHCenter
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }

    HoverOutline {
        anchors.fill: posterFrame
        cornerRadius: posterFrame.radius
        shown: root.hoverOutline ? root.hoverLight : 0
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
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
