/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls

// "Tip the creator": shown next to a preset whose pack has a tip link. A click opens the
// link in the web browser; nothing is opened in any other way, and only https:// addresses
// are (PresetStore.safeTip). No link, no button. Tipping unlocks nothing: there is nothing locked.
Button {
    id: root

    // the pack's tip link
    property string link: ""
    readonly property string safeLink: PresetStore.safeTip(root.link)

    visible: root.safeLink !== ""
    text: "♥ Tip the creator"
    onClicked: PresetStore.openTip(root.safeLink)

    ToolTip.text: "Opens %1 in your web browser".arg(root.safeLink)
    ToolTip.visible: hovered
    ToolTip.delay: 500
}
