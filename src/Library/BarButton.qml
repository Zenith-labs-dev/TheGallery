/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls

import org.kde.kirigami as Kirigami
import org.kde.qqc2desktopstyle.private as StylePrivate

// A button of the library's top bar with its icon and word in the middle of it, however wide
// it is made (the style puts them at its left). The style still draws all the rest of it,
// as on every other button: the frame under the mouse, the plate when it is pressed.
ToolButton {
    id: control

    // the size of the icon: as the style draws it where 0
    property real iconSize: 0

    // (what the style draws for the keyboard's focus is 3 smaller all round: as large as the button)
    readonly property int focusInset: control.visualFocus && !control.hovered && !control.down ? -3 : 0
    topInset: focusInset
    bottomInset: focusInset
    leftInset: focusInset
    rightInset: focusInset

    background: StylePrivate.StyleItem {
        control: control
        elementType: "toolbutton"
        sunken: control.down
        on: control.checkable && control.checked
        hover: control.hovered
        hasFocus: control.visualFocus || (!control.flat && control.pressed) || control.highlighted
        flat: control.flat
        font: control.font
        // (nothing of its own on it: the icon and the word are below)
        text: ""
    }

    contentItem: Item {
        Row {
            anchors.centerIn: parent
            // (the gap the style leaves between them, 2 at the usual size)
            spacing: Math.round(control.iconSize / 12)

            Kirigami.Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: control.icon.name !== ""
                source: control.icon.name
                width: control.iconSize
                height: control.iconSize
                // (lit under the mouse, as the style does it)
                active: control.hovered
                // (at its very size, as the style draws it, not the nearest of the usual sizes)
                roundToIconSize: false
                enabled: control.enabled
            }

            Label {
                anchors.verticalCenter: parent.verticalCenter
                visible: control.display !== AbstractButton.IconOnly
                // its keyboard letter underlined, as the style shows it
                text: {
                    // ("&&" is a plain "&", one "&" is before the letter)
                    const marked = control.Kirigami.MnemonicData.mnemonicLabel.replace(/&&/g, "\u0002").replace(/&/g, "\u0001")
                    const escaped = marked.replace(/</g, "&lt;").replace(/>/g, "&gt;")
                    return escaped.replace(/\u0001([^\u0001])/, "<u>$1</u>").replace(/\u0001/g, "").replace(/\u0002/g, "&amp;")
                }
                textFormat: Text.StyledText
                font: control.font
                color: control.enabled ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
            }
        }
    }
}
