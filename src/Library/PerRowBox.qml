/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami

// How many tiles per row a grid has ("Shows per row", "Episodes per row"): its name and a
// small ruler slider with the number under it, right = more per row (smaller tiles).
Row {
    id: root

    required property string text
    // the number in use
    required property int value
    property int from: 4
    property int to: 12

    // without the name in front, where the bar is short of room
    property bool compact: false

    // another number was picked: with the slider, its buttons or the wheel
    signal chosen(int count)

    // as in Muon: the name, then the − ring
    spacing: 10

    Label {
        visible: !root.compact
        // level with the ruler, the number is below it
        y: slider.y + (slider.rowHeight - height) / 2
        text: root.text
        color: "#c8c8c8"
        font.pointSize: 9
    }

    RulerSlider {
        id: slider

        anchors.verticalCenter: parent.verticalCenter
        value: root.value
        from: root.from
        to: root.to
        onChosen: count => root.chosen(count)
    }
}
