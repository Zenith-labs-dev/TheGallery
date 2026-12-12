/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import Qt5Compat.GraphicalEffects

// Soft light behind a tile's picture, as if it spilled out around its edges: white under the
// mouse, in the accent colour where something is playing. Put it under the picture, with the
// picture's place and size; it reaches past that by itself and takes no room.
Item {
    id: root

    // the light comes from this item's own shape (a folder's icon), else from a rounded box
    property Item source: box
    property real cornerRadius: 6

    property color color: Qt.rgba(1, 1, 1, 0.7)
    // how far the light reaches
    property int radius: 22
    property real spread: 0
    // How far it may go up and down: it is faded out by there, so that it doesn't end up on
    // the names under the picture and under the row above, or at the top of the page.
    property real roomAbove: radius
    property real roomBelow: radius

    // 0: not there (nothing is drawn then), 1: all of it
    property real shown: 0

    opacity: shown

    // (a little smaller than the picture, so that nothing of it shows at the edge)
    Rectangle {
        id: box

        anchors.fill: parent
        anchors.margins: 1
        radius: root.cornerRadius
        color: "#000000"
        visible: false
    }

    Loader {
        anchors.fill: parent
        anchors.margins: -root.radius
        active: root.shown > 0
        sourceComponent: Item {
            id: area

            // where the light is let through: from nothing to all of it and back, as shares of the height
            Rectangle {
                id: fade

                // (The less room there is, the further inside the picture's height it starts to fade.
                // Two pixels at least from nothing to all: two steps at one place are no gradient.)
                function inside(room: real) : real {
                    return 2 + root.radius * (1 - 2 * Math.max(0, Math.min(root.radius, room)) / root.radius)
                }
                function share(y: real) : real {
                    return Math.max(0, Math.min(1, y / Math.max(1, area.height)))
                }

                anchors.fill: parent
                visible: false
                gradient: Gradient {
                    GradientStop { position: fade.share(root.radius - Math.min(root.radius, root.roomAbove)); color: "transparent" }
                    GradientStop { position: fade.share(root.radius + fade.inside(root.roomAbove)); color: "#000000" }
                    GradientStop { position: fade.share(area.height - root.radius - fade.inside(root.roomBelow)); color: "#000000" }
                    GradientStop { position: fade.share(area.height - root.radius + Math.min(root.radius, root.roomBelow)); color: "transparent" }
                }
            }

            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: fade
                }

                Glow {
                    anchors.fill: parent
                    anchors.margins: root.radius
                    source: root.source
                    color: root.color
                    radius: root.radius
                    samples: root.radius * 2 + 1
                    spread: root.spread
                    transparentBorder: true
                }
            }
        }
    }
}
