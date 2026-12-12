/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick

// The calm outline in the accent colour on the picture of what is playing: see-through, and
// soft at both of its edges. Lies on the picture, inside its edge.
Item {
    id: root

    property real cornerRadius: 6

    Repeater {
        // how strong it is, pixel by pixel from the picture's edge inwards
        model: [0.36, 0.5, 0.5, 0.38, 0.22, 0.1]

        Rectangle {
            required property int index
            required property real modelData

            anchors.fill: parent
            anchors.margins: index
            radius: Math.max(0, root.cornerRadius - index)
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(0.353, 0.824, 0.824, modelData)
        }
    }
}
