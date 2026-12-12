/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick

// The other look of the tile under the mouse (instead of the glow): a crisp, thin white
// outline, the same all around. Without a source it is a box with rounded corners (posters,
// episodes, cards) along the edge of what it is put on; with one it follows the source's own
// shape on the outside of it (a folder icon). It takes no room itself.
Item {
    id: root

    // the picture whose shape it follows; none: a box
    property Item source: null
    property real cornerRadius: 6
    property real thickness: 2
    property color color: "#ffffff"
    // 0: not there (nothing is drawn then), 1: all of it
    property real shown: 0

    Rectangle {
        anchors.fill: parent
        visible: root.source === null && root.shown > 0
        opacity: root.shown
        radius: root.cornerRadius
        color: "transparent"
        border.width: root.thickness
        border.color: root.color
        antialiasing: true
    }

    // (the source with room around it, for the outline outside its edge)
    ShaderEffectSource {
        id: shape

        readonly property real room: root.thickness + 2

        visible: false
        sourceItem: root.source
        hideSource: false
        live: root.shown > 0
        sourceRect: root.source ? Qt.rect(-room, -room, root.source.width + room * 2, root.source.height + room * 2) : Qt.rect(0, 0, 0, 0)
    }

    ShaderEffect {
        readonly property var source: shape
        readonly property color color: Qt.rgba(root.color.r, root.color.g, root.color.b, 1)
        readonly property size texel: Qt.size(1 / Math.max(1, width), 1 / Math.max(1, height))
        readonly property real thickness: root.thickness

        anchors.fill: parent
        anchors.margins: -shape.room
        visible: root.source !== null && root.shown > 0
        opacity: root.shown
        fragmentShader: "qrc:/shader/shapeoutline.frag.qsb"
    }
}
