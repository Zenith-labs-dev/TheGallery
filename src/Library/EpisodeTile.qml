/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

// An episode: its thumbnail (the file manager's, with the film strip) and its name under it
Item {
    id: root

    required property string name
    required property string path
    required property int number
    required property EpisodeThumbnails thumbnails

    // the episode that is playing on the TV right now
    property bool playing: false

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
    // how far the light behind the tile may go up (to the names of the row above, or the top of the page)
    property real roomAbove: Kirigami.Units.largeSpacing
    // (that light is also behind the tiles next to this one)
    z: hoverLight > 0 || playing ? -1 : 0
    property string thumbnail: ""
    // how much of the episode was watched: 0 never started, 1 to the end
    property real progress: WatchHistory.progress(root.path)
    // thumbnails are 256 pixels wide, shown at that size they are sharp
    property int thumbnailWidth: 256
    // the frame and the progress line grow and shrink with the thumbnail
    readonly property real sizeFactor: thumbnailWidth / 256

    // double-click, like the other tiles; a single click does nothing
    signal activated()
    signal contextMenuRequested()

    // taller or shorter than what is in it: more or less room to the row below
    property real extraBelow: 0

    width: thumbnailWidth
    // from the thumbnail to the name under it, as under the posters and the season folders
    readonly property real titleGap: Tuning.values.gridTitleGap

    // (always room for two lines of the name, so that rows line up)
    height: frame.height + titleGap + fontMetrics.lineSpacing * 2 + extraBelow

    Component.onCompleted: root.thumbnail = root.thumbnails.request(root.path)

    // follows what is played: up to date as soon as the page shows again
    Connections {
        target: WatchHistory
        function onChanged() {
            root.progress = WatchHistory.progress(root.path)
        }
    }

    Connections {
        target: root.thumbnails
        function onReady(path, url) {
            if (path === root.path) {
                root.thumbnail = url
            }
        }
    }

    TileGlow {
        anchors.fill: frame
        cornerRadius: frame.radius
        roomAbove: root.roomAbove
        roomBelow: root.titleGap + 2
        shown: root.glowLight
    }

    TileGlow {
        anchors.fill: frame
        cornerRadius: frame.radius
        roomAbove: root.roomAbove
        roomBelow: root.titleGap + 2
        color: Qt.rgba(0.35, 0.82, 0.82, 0.42)
        shown: root.playing ? 1 : 0
    }

    // The thumbnail in its frame (dark until it is ready): slightly rounded corners, a thin
    // border (a soft outline on it on the playing episode) and a soft shadow.
    Kirigami.ShadowedImage {
        id: frame

        width: root.thumbnailWidth
        height: Math.round(root.thumbnailWidth * 9 / 16)
        radius: Math.round(6 * root.sizeFactor)
        color: "#121212"
        border.width: 1
        border.color: "#3c3c3c"
        shadow.size: 12
        shadow.yOffset: 3
        // (it makes way for the light behind the tile)
        shadow.color: Qt.rgba(0, 0, 0, root.playing ? 0 : 0.7 * (1 - root.glowLight))
        source: root.thumbnail
        asynchronous: true
        fillMode: Image.PreserveAspectFit

        PlayingOutline {
            anchors.fill: parent
            cornerRadius: frame.radius
            visible: root.playing
        }

        // How far the episode was watched: a thin line along the bottom, inside the frame.
        // Nothing for an episode that was never started.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Math.round(7 * root.sizeFactor)
            anchors.rightMargin: Math.round(7 * root.sizeFactor)
            anchors.bottomMargin: Math.round(6 * root.sizeFactor)
            height: Math.max(2, Math.round(4 * root.sizeFactor))
            radius: height / 2
            visible: root.progress > 0
            // faint dark track
            color: Qt.rgba(0, 0, 0, 0.6)

            // Gallery Dark's accent; a just started episode still shows a sliver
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

        anchors.top: frame.bottom
        anchors.topMargin: root.titleGap
        // a name on two lines: the second line starts under the first letter of the first,
        // and the two together are in the middle
        x: lineCount > 1 ? Math.max(0, Math.round((width - contentWidth) / 2)) : 0
        width: root.thumbnailWidth
        // (as high as its lines: held to the room kept for it, a second line that is a
        // fraction of a pixel too high would be left out)
        font.pointSize: Tuning.values.episodeTextSize
        // a name that starts with its own episode number ("01. Title", "01 - Title", "E01 Title",
        // "Ep 1 Title", "Episode 1 - Title", "S01E01 Title") is shown as it is; the others get
        // their place in the row in front: "3. Title". A number that is part of the title is
        // not one: "100 Newbies vs ...", "7 Days", or 4 digits such as a year ("2027 - ...").
        text: /^\s*(?:\d{1,3}(?:\.| - )|(?:e|ep|episode)\s*\d|s\d{1,2}\s*e\d)/i.test(root.name)
              ? root.name : "%1. %2".arg(root.number).arg(root.name)
        color: root.playing ? "#5ad2d2" : Kirigami.Theme.textColor
        textFormat: Text.PlainText
        horizontalAlignment: lineCount > 1 ? Text.AlignLeft : Text.AlignHCenter
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight

        FontMetrics {
            id: fontMetrics

            font: label.font
        }
    }

    HoverOutline {
        anchors.fill: frame
        cornerRadius: frame.radius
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
