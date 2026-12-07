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

import org.kde.haruna.settings

// "Save as preset": the seasons of the show with the episodes that belong in each, by overall
// episode number (Season 12 = 213-229), to look over and correct before the pack is made.
// The numbers are filled in from TVmaze's list of the show's seasons where it has one, else
// from the episode files that are in the library.
Dialog {
    id: root

    // the show as a pack is made of it (see LibraryView.presetOf)
    property var show: null
    // [ { number, folder, range ("213-229" or ""), source } ]
    property var rows: []
    // rows the user typed in are not filled in again
    property var typed: ({})
    property bool lookingUp: false
    // what PresetEquip.seasonRanges found: kept for the seasons whose files carry another season's number
    property var ranges: []

    // the pack is to be made of show, its seasons now with first and last
    signal saveRequested(show: var)

    // presetName: what the preset was called the last time, the show's name if it is the first
    function openFor(show: var, ranges: var, presetName: string) : void {
        root.show = show
        root.ranges = ranges
        colorBox.currentIndex = show.labelColor === "black" ? 1 : 0
        nameField.text = presetName !== "" ? presetName : show.name
        root.typed = {}
        root.rows = show.seasons.filter(season => season.number >= 0).map(season => {
            const known = ranges.find(range => range.number === season.number)
            const has = known && known.first > 0
            return {
                number: season.number,
                folder: season.folder,
                range: has ? "%1-%2".arg(known.first).arg(known.last) : "",
                source: has ? "from your files" : "",
            }
        })
        root.lookingUp = true
        PresetStore.fetchSeasonCounts(show.name)
        root.open()
    }

    // "213-229", "213 – 229", "213 229" or "213" -> [213, 229]; [0, 0] if it is not that
    function parse(text: string) : var {
        const match = /^\s*(\d{1,5})(?:\s*[-–—\s]\s*(\d{1,5}))?\s*$/.exec(text)
        if (!match) {
            return [0, 0]
        }
        const first = parseInt(match[1])
        const last = match[2] !== undefined ? parseInt(match[2]) : first
        return first > 0 && last >= first ? [first, last] : [0, 0]
    }

    modal: true
    anchors.centerIn: parent
    width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 32)
    height: Math.min(parent.height - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 32)
    title: root.show ? "Save as preset – %1".arg(root.show.name) : ""

    onAccepted: {
        const show = Object.assign({}, root.show)
        show.presetName = nameField.text.trim()
        show.labelColor = colorBox.currentIndex === 1 ? "black" : "gold"
        show.seasons = root.show.seasons.map(season => {
            const row = root.rows.find(row => row.number === season.number)
            const range = row && season.number >= 0 ? root.parse(row.range) : [0, 0]
            const known = root.ranges.find(known => known.number === season.number)
            const named = known && known.namedSeason !== undefined && season.number >= 0
                        ? {namedSeason: known.namedSeason, namedFirst: known.namedFirst, namedLast: known.namedLast} : {}
            return Object.assign({}, season, {first: range[0], last: range[1]}, named)
        })
        root.saveRequested(show)
    }

    Connections {
        target: PresetStore
        enabled: root.visible

        // TVmaze's seasons, one after the other from episode 1: taken where the user typed nothing
        function onSeasonCountsReady(showName: string, counts: var) : void {
            if (!root.show || showName !== root.show.name) {
                return
            }
            root.lookingUp = false
            let last = 0
            const found = {}
            for (let number = 1; ; number++) {
                const season = counts.find(count => count.number === number)
                if (!season) {
                    break
                }
                found[number] = "%1-%2".arg(last + 1).arg(last + season.count)
                last += season.count
            }
            root.rows = root.rows.map(row => {
                if (found[row.number] === undefined || root.typed[row.number]) {
                    return row
                }
                return Object.assign({}, row, {range: found[row.number], source: "from TVmaze"})
            })
        }
    }

    footer: DialogButtonBox {
        Button {
            text: "Save preset"
            DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
        }
        Button {
            text: "Cancel"
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
        }
    }

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        // what the preset is called: shown with the creator's name wherever the preset is
        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true

            Label {
                text: "Preset name"
            }

            TextField {
                id: nameField

                maximumLength: 120
                placeholderText: root.show ? root.show.name : ""
                Layout.fillWidth: true
            }

            Label {
                text: LibrarySettings.presetCreator.trim() !== "" ? "by %1".arg(LibrarySettings.presetCreator.trim()) : ""
                textFormat: Text.PlainText
                opacity: 0.7
            }
        }

        // the colour of the labels on the folder tabs ("SE 01"): gold for dark folders, black for the others
        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.fillWidth: true

            Label {
                text: "Label colour"
            }

            ComboBox {
                id: colorBox

                model: ["Antique gold", "Elegant black"]
            }

            Item {
                Layout.fillWidth: true
            }
        }

        Label {
            text: "The preset keeps each season's folder name, its picture and which episodes belong in it, counted through the whole show "
                  + "(for example 213-229). Check the numbers and correct them where needed; a season left empty gets no episodes."
                  + (root.lookingUp ? "\nLooking the seasons up on TVmaze…" : "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Label {
            visible: root.rows.length === 0
            text: "This show has no season folders, so the preset will only hold its pictures."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            opacity: 0.7
            Layout.fillWidth: true
        }

        ListView {
            id: list

            clip: true
            model: root.rows
            spacing: 2
            Layout.fillWidth: true
            Layout.fillHeight: true

            ScrollBar.vertical: ScrollBar {}

            delegate: RowLayout {
                id: seasonRow

                required property var modelData
                required property int index

                width: list.width - Kirigami.Units.gridUnit
                spacing: Kirigami.Units.largeSpacing

                Label {
                    text: seasonRow.modelData.folder
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Label {
                    text: seasonRow.modelData.source
                    opacity: 0.55
                    font: Kirigami.Theme.smallFont
                }

                Label {
                    text: "episodes"
                    opacity: 0.7
                }

                TextField {
                    text: seasonRow.modelData.range
                    placeholderText: "first-last"
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                    // red while it is not "first-last"
                    color: text.trim() === "" || root.parse(text)[0] > 0 ? Kirigami.Theme.textColor : "#e06c5a"
                    onTextEdited: {
                        const typed = Object.assign({}, root.typed)
                        typed[seasonRow.modelData.number] = true
                        root.typed = typed
                        // kept without the list being built again (the field keeps its cursor)
                        root.rows[seasonRow.index].range = text
                        root.rows[seasonRow.index].source = ""
                    }
                }
            }
        }
    }
}
