/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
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

    // double-click, like opening a folder in a file manager; a single click does nothing
    signal activated()
    signal contextMenuRequested()

    width: posterWidth
    height: posterFrame.height + Tuning.values.gridTitleGap + label.height

    // The poster in its frame: slightly rounded corners, a thin border (white and thicker
    // under the mouse) and a soft shadow, so it stands out from the backdrop.
    Kirigami.ShadowedImage {
        id: posterFrame

        width: root.posterWidth
        height: Math.round(root.posterWidth * 1.5)
        radius: 6
        // neutral placeholder: the name on a dark tile, shown until the poster is loaded
        color: "#121212"
        border.width: mouseArea.containsMouse ? 3 : 1
        border.color: mouseArea.containsMouse ? "#ffffff" : "#3c3c3c"
        shadow.size: 14
        shadow.yOffset: 3
        shadow.color: Qt.rgba(0, 0, 0, 0.7)
        source: root.poster
        sourceSize.width: root.posterWidth * 2
        sourceSize.height: root.posterWidth * 3
        asynchronous: true
        fillMode: Image.PreserveAspectCrop

        Label {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            visible: posterFrame.status !== Image.Ready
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
    }

    Label {
        id: label

        anchors.top: posterFrame.bottom
        anchors.topMargin: Tuning.values.gridTitleGap
        width: root.posterWidth
        height: implicitHeight
        font.pointSize: Tuning.values.gridTitleSize
        text: root.name
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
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
