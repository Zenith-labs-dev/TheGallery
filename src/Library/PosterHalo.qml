/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick

// The light behind the poster under the mouse: a narrow soft halo that follows the poster's
// edge all around, as strong at the top and the bottom as at the sides. (Posters are close
// together: the wide light behind the other tiles, TileGlow, would only show in the gaps.)
// Put it under the poster, with the poster's place and size; it takes no room itself.
Item {
    id: root

    property real cornerRadius: 6
    property color color: Qt.rgba(1, 1, 1, 0.58)
    // how far it reaches, and how far it may go up and down at most (there are names there)
    property real reach: 8
    property real roomAbove: reach
    property real roomBelow: reach
    // 0: not there (nothing is drawn then), 1: all of it
    property real shown: 0

    ShaderEffect {
        readonly property color color: root.color
        readonly property size area: Qt.size(width, height)
        readonly property real reach: root.reach
        readonly property real reachAbove: Math.max(0, Math.min(root.reach, root.roomAbove))
        readonly property real reachBelow: Math.max(0, Math.min(root.reach, root.roomBelow))
        readonly property real cornerRadius: root.cornerRadius

        anchors.fill: parent
        anchors.margins: -root.reach
        visible: root.shown > 0
        opacity: root.shown
        fragmentShader: "qrc:/shader/posterhalo.frag.qsb"
    }
}
