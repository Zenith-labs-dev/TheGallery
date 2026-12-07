/*
 * SPDX-FileCopyrightText: 2023 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.haruna

Menu {
    id: root

    required property MpvVideo m_mpv

    property TracksModel model: m_mpv.audioTracksModel
    // false: clicking the track that is playing keeps it, instead of turning the audio off
    property bool canTurnOff: true

    // a track was clicked
    signal chosen()

    enabled: model.rowCount > 0

    contentItem: ListView {
        property bool hasCheckables: false
        property bool hasIcons: false

        model: root.model
        implicitWidth: contentItem.children.reduce((maxWidth, child) => Math.max(maxWidth, child.implicitWidth), 0)
        implicitHeight: Math.max(1, contentItem.childrenRect.height)
        spacing: 0
        clip: true
        delegate: MenuItem {
            id: delegate

            required property int trackId
            required property string displayText
            required property string language
            required property string title
            required property string codec

            checkable: true
            checked: delegate.trackId === root.m_mpv.audioId
            text: delegate.displayText
            onTriggered: {
                if (delegate.trackId === root.m_mpv.audioId) {
                    if (root.canTurnOff) {
                        root.m_mpv.audioId = -1
                    }
                } else {
                    root.m_mpv.audioId = delegate.trackId
                }
                // clicking a checkable item flips its tick: the tick follows the track that is playing again
                delegate.checked = Qt.binding(() => delegate.trackId === root.m_mpv.audioId)
                root.chosen()
            }
        }
    }
}
