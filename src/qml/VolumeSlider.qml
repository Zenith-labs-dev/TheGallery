/*
 * SPDX-FileCopyrightText: 2023 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami
import org.kde.haruna
import org.kde.haruna.settings

// Volume from 0 to the maximum (200%, like VLC), with a mark at 100%
Slider {
    id: root

    required property MpvItem m_mpv

    readonly property real normalPosition: root.to > 0 ? Math.min(1, 100 / root.to) : 1
    readonly property int trackHeight: 4

    from: 0
    to: root.m_mpv.volumeMax
    value: root.m_mpv.volume
    implicitWidth: 120
    implicitHeight: 24
    wheelEnabled: true
    stepSize: AudioSettings.volumeStep
    leftPadding: 0
    rightPadding: 0
    hoverEnabled: true

    handle: Rectangle {
        x: root.visualPosition * (root.availableWidth - width)
        y: (root.availableHeight - height) / 2
        width: 12
        height: 12
        radius: 6
        color: "#ffffff"
        visible: root.hovered || root.pressed
    }

    background: Item {
        scale: root.mirrored ? -1 : 1

        // Gallery Dark: "seek bar" as the empty track
        Rectangle {
            id: track

            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: root.trackHeight
            radius: height / 2
            color: "#323232"

            // up to 100%: Gallery Dark "buttons active"
            Rectangle {
                width: Math.min(root.position, root.normalPosition) * parent.width
                height: parent.height
                radius: parent.radius
                color: "#e1e1e1"
            }

            // the boost above 100%: Gallery Dark "album line"
            Rectangle {
                x: root.normalPosition * parent.width
                width: Math.max(0, root.position - root.normalPosition) * parent.width
                height: parent.height
                color: "#f5f05a"
            }
        }

        // the 100% point
        Rectangle {
            x: Math.round(root.normalPosition * parent.width) - 1
            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: root.trackHeight + 8
            color: "#787878"
            visible: root.to > 100
        }
    }

    onPressedChanged: {
        root.m_mpv.volume = value.toFixed(0)
    }

    onValueChanged: {
        if (!root.m_mpv.isReady) {
            return
        }

        root.m_mpv.volume = value.toFixed(0)
    }

    ToolTip {
        parent: root.handle
        visible: root.pressed || root.hovered
        delay: root.pressed ? 0 : Kirigami.Units.toolTipDelay
        text: "%1%".arg(Math.round(root.value))
    }
}
