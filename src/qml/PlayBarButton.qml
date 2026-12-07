/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

import org.kde.kirigami as Kirigami

// A flat button of the play bar. The icons are drawn here (on a 24x24 grid) instead of
// coming from the icon theme, so they all have the same style whatever theme is installed.
Item {
    id: root

    // play, pause, stop, previous, next, fullscreen, restore, volume, muted
    required property string kind
    property string toolTipText: ""
    property int iconSize: 20

    // Gallery Dark: "buttons active", "buttons over" and "buttons off"
    readonly property color iconColor: !root.enabled ? "#373737" : mouseArea.containsMouse ? "#ffffff" : "#e1e1e1"

    readonly property var filledPaths: ({
        "play": "M8 5 L19 12 L8 19 Z",
        "pause": "M7 5 H10.5 V19 H7 Z M13.5 5 H17 V19 H13.5 Z",
        "stop": "M6.5 6.5 H17.5 V17.5 H6.5 Z",
        "previous": "M6 5 H8.5 V19 H6 Z M19 5 L9.5 12 L19 19 Z",
        "next": "M15.5 5 H18 V19 H15.5 Z M5 5 L14.5 12 L5 19 Z",
        "fullscreen": "M4 4 H10 V6 H6 V10 H4 Z M14 4 H20 V10 H18 V6 H14 Z M4 14 H6 V18 H10 V20 H4 Z M18 14 H20 V20 H14 V18 H18 Z",
        "restore": "M8 4 H10 V10 H4 V8 H8 Z M14 4 H16 V8 H20 V10 H14 Z M4 14 H10 V20 H8 V16 H4 Z M14 14 H20 V16 H16 V20 H14 Z",
        "volume": "M3.5 9.5 H7 L11.5 5.5 V18.5 L7 14.5 H3.5 Z",
        "muted": "M3.5 9.5 H7 L11.5 5.5 V18.5 L7 14.5 H3.5 Z",
    })
    readonly property var strokedPaths: ({
        "volume": "M14.2 9.2 A4 4 0 0 1 14.2 14.8 M16.6 6.6 A7.6 7.6 0 0 1 16.6 17.4",
        "muted": "M14.8 9.5 L19.8 14.5 M19.8 9.5 L14.8 14.5",
    })

    signal clicked()

    implicitWidth: iconSize + Kirigami.Units.largeSpacing * 2
    implicitHeight: iconSize + Kirigami.Units.largeSpacing * 2

    // Gallery Dark: "menu highlight"
    Rectangle {
        anchors.fill: parent
        radius: Kirigami.Units.cornerRadius
        color: "#282828"
        visible: root.enabled && mouseArea.containsMouse
        opacity: mouseArea.pressed ? 1.0 : 0.7
    }

    Item {
        anchors.centerIn: parent
        width: root.iconSize
        height: root.iconSize

        Shape {
            width: 24
            height: 24
            scale: root.iconSize / 24
            transformOrigin: Item.TopLeft
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: root.iconColor
                strokeColor: "transparent"
                strokeWidth: 0

                PathSvg { path: root.filledPaths[root.kind] ?? "" }
            }

            ShapePath {
                fillColor: "transparent"
                strokeColor: root.strokedPaths[root.kind] ? root.iconColor : "transparent"
                strokeWidth: 1.8
                capStyle: ShapePath.RoundCap

                PathSvg { path: root.strokedPaths[root.kind] ?? "" }
            }
        }
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked()
    }

    ToolTip.text: root.toolTipText
    ToolTip.visible: root.toolTipText !== "" && mouseArea.containsMouse
    ToolTip.delay: Kirigami.Units.toolTipDelay
}
