/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

// Why files of a folder are not shown: "29 files skipped: 28 hidden (name starts with a dot),
// 1 has no video ending.", then per reason up to 5 of the names. Only explains.
Item {
    id: root

    // the line at the top
    property string summary
    // [{title, names, more}]
    property var groups: []
    // on a dark panel of its own (over tiles), or as it is (on the empty page)
    property bool framed: false

    implicitHeight: content.implicitHeight + (framed ? Kirigami.Units.largeSpacing * 2 : 0)

    Rectangle {
        anchors.fill: parent
        visible: root.framed
        radius: Kirigami.Units.cornerRadius
        color: Qt.rgba(0, 0, 0, 0.82)
        border.color: Qt.rgba(1, 1, 1, 0.12)
    }

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.framed ? Kirigami.Units.largeSpacing : 0
        spacing: Kirigami.Units.smallSpacing

        Label {
            Layout.fillWidth: true
            text: root.summary
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
        }

        Repeater {
            model: root.groups

            ColumnLayout {
                id: group

                required property var modelData

                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                spacing: 0

                Label {
                    Layout.fillWidth: true
                    text: group.modelData.title
                    opacity: 0.8
                    textFormat: Text.PlainText
                }

                Repeater {
                    model: group.modelData.names

                    Label {
                        required property string modelData

                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.gridUnit
                        text: modelData
                        opacity: 0.65
                        elide: Text.ElideMiddle
                        textFormat: Text.PlainText
                    }
                }

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.gridUnit
                    visible: group.modelData.more > 0
                    text: "and %1 more".arg(group.modelData.more)
                    opacity: 0.65
                    textFormat: Text.PlainText
                }
            }
        }
    }
}
