/*
 * SPDX-FileCopyrightText: 2023 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.ki18n

import org.kde.haruna

// The subtitle tracks of the file: "Off" and the English tracks up front, every other
// language in a "More…" sub menu, so that files with dozens of tracks keep a short list.
Menu {
    id: root

    required property MpvVideo m_mpv
    required property bool isPrimarySubtitleMenu

    property TracksModel model: m_mpv.subtitleTracksModel

    // { trackId, text }: "Off" and the English tracks / the tracks in any other language
    property var mainTracks: []
    property var moreTracks: []
    readonly property int currentId: root.isPrimarySubtitleMenu ? root.m_mpv.subtitleId : root.m_mpv.secondarySubtitleId
    // the track used by the other (primary/secondary) subtitle can't be chosen here
    readonly property int otherId: root.isPrimarySubtitleMenu ? root.m_mpv.secondarySubtitleId : root.m_mpv.subtitleId
    // a track from "More…" is on
    readonly property bool moreIsCurrent: root.moreTracks.some(track => track.trackId === root.currentId)

    // a track was clicked
    signal chosen()

    function rebuild() : void {
        const main = []
        const more = []
        for (let row = 0; row < root.model.rowCount; row++) {
            const index = root.model.index(row, 0)
            const track = {
                trackId: root.model.data(index, TracksModel.IdRole),
                text: root.model.data(index, TracksModel.TextRole),
            }
            const language = root.model.data(index, TracksModel.LanguageNameRole)
            // row 0 is "Off"
            if (track.trackId === 0 || language === "English") {
                main.push(track)
            } else {
                more.push(track)
            }
        }
        root.mainTracks = main
        root.moreTracks = more
        root.fillMenus()
    }

    // The menu items, made here one after the other so that they are in the order of the tracks:
    // "Off" and the English tracks in this menu, above "More…", the rest in "More…".
    property var createdItems: []

    function fillMenus() : void {
        for (const item of root.createdItems) {
            root.removeItem(item)
            moreMenu.removeItem(item)
            item.destroy()
        }
        const created = []
        for (let i = 0; i < root.mainTracks.length; i++) {
            const item = trackItemComponent.createObject(root, {modelData: root.mainTracks[i]})
            root.insertItem(i, item)
            created.push(item)
        }
        for (const track of root.moreTracks) {
            const item = trackItemComponent.createObject(moreMenu, {modelData: track})
            moreMenu.addItem(item)
            created.push(item)
        }
        root.createdItems = created
        root.arrangeMoreItem()
    }

    function choose(trackId: int) : void {
        if (root.isPrimarySubtitleMenu) {
            // "Off" (id 0), or the current track again, turns the subtitles off
            root.m_mpv.subtitleId = trackId === root.m_mpv.subtitleId || trackId === 0 ? -1 : trackId
        } else {
            root.m_mpv.secondarySubtitleId = trackId === root.m_mpv.secondarySubtitleId ? -1 : trackId
        }
        root.chosen()
    }

    // "More…" comes last, below "Off" and the English tracks, and its item is ticked when one
    // of its tracks is on
    function arrangeMoreItem() : void {
        for (let i = 0; i < root.count; i++) {
            if (root.menuAt(i) === moreMenu) {
                if (i !== root.count - 1) {
                    root.moveItem(i, root.count - 1)
                }
                const item = root.itemAt(root.count - 1)
                item.checkable = true
                item.checked = Qt.binding(() => root.moreIsCurrent)
                return
            }
        }
    }

    enabled: model.rowCount > 1

    Component.onCompleted: {
        root.rebuild()
        root.arrangeMoreItem()
    }
    onAboutToShow: root.arrangeMoreItem()

    Connections {
        target: root.model
        function onRowCountChanged() {
            root.rebuild()
        }
        function onModelReset() {
            root.rebuild()
        }
    }

    component TrackItem: MenuItem {
        id: trackItem

        required property var modelData

        enabled: modelData.trackId !== root.otherId || modelData.trackId === 0
        checkable: true
        checked: modelData.trackId === root.currentId
        text: modelData.text
        onTriggered: {
            root.choose(modelData.trackId)
            // clicking a checkable item flips its tick: the tick follows the current track again
            trackItem.checked = Qt.binding(() => trackItem.modelData.trackId === root.currentId)
        }
    }

    Component {
        id: trackItemComponent

        TrackItem {}
    }

    Menu {
        id: moreMenu

        title: KI18n.i18nc("@title:menu the subtitle tracks that are not English", "More…")
        enabled: root.moreTracks.length > 0
    }
}
