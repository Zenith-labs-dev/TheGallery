/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma Singleton

import QtQuick

import org.kde.kirigami as Kirigami

// The spacings and sizes of the library and the play bar, and the layout choices that are
// saved: shows per row (per category), episodes per row, the season folders of a show.
//
// Use: Tuning.values.<key>
QtObject {
    id: root

    readonly property var values: ({
        // library home
        homeTileSize: Kirigami.Units.gridUnit * 20,
        homeTileGap: Kirigami.Units.gridUnit * 2,
        homeTopOffset: 0,
        gearSize: Kirigami.Units.iconSizes.smallMedium,
        // category and season grids
        gridGapX: Kirigami.Units.largeSpacing,
        gridGapY: Kirigami.Units.largeSpacing,
        gridTitleSize: Kirigami.Theme.defaultFont.pointSize,
        gridTitleGap: Kirigami.Units.smallSpacing,
        gridSideMargin: Kirigami.Units.largeSpacing,
        // episode page
        episodeThumbSize: 256,
        episodeGap: Kirigami.Units.largeSpacing,
        episodeTextSize: Kirigami.Theme.defaultFont.pointSize,
        seasonGap: Kirigami.Units.largeSpacing,
        // play bar
        barExtraHeight: 0,
        barButtonSize: 20,
        barButtonGap: Kirigami.Units.smallSpacing,
        seekThickness: 6,
        barSidePadding: Kirigami.Units.largeSpacing,
        speedBoxWidth: Kirigami.Units.gridUnit * 3,
        // header
        backButtonSize: Kirigami.Units.iconSizes.smallMedium,
        backButtonPadding: 6,
    })

    // The category open in the library ("" on the library home), set by LibraryView.
    property string category: ""

    // Not a slider, and kept per category: how many shows per row in the grids of the open
    // category (4 to 12), the posters scale to fill the width. 9 unless chosen otherwise; a
    // saved 0 is the "Auto" choice that existed for a while, it counts as 9 too.
    // 8 for a category of movies; set by LibraryView
    property int defaultShowsPerRow: 9
    readonly property int showsPerRow: {
        if (root.category === "") {
            return 0
        }
        const saved = root.overrides["showsPerRow." + root.category] ?? 0
        return saved >= 4 && saved <= 12 ? saved : root.defaultShowsPerRow
    }

    // The mouse wheel over a "Shows per row" box: down is one more, up one less, from 4 to 12
    // without wrapping around. Takes the wheel's angleDelta.y; a notch is 120, the smaller
    // steps of a touchpad are added up to notches.
    property int wheelRest: 0
    function wheelShowsPerRow(angleDeltaY: int) : void {
        if (root.category === "" || angleDeltaY === 0) {
            return
        }
        root.wheelRest += angleDeltaY
        const notches = root.wheelRest > 0 ? Math.floor(root.wheelRest / 120) : Math.ceil(root.wheelRest / 120)
        if (notches === 0) {
            return
        }
        root.wheelRest -= notches * 120
        const next = Math.max(4, Math.min(12, root.showsPerRow - notches))
        if (next !== root.showsPerRow) {
            root.setShowsPerRow(next)
        }
    }

    // One setting for all episode pages: how many episode thumbnails per row (3 to 12), they
    // scale to fill the width. 0 until a number is picked: thumbnails of the size set above,
    // as many per row as fit.
    readonly property int episodesPerRow: {
        const saved = root.overrides.episodesPerRow ?? 0
        return saved >= 3 && saved <= 12 ? saved : 0
    }

    // How large the season folders on a show's page are: a step from 1 to 12, see
    // seasonFolderShare. 4 until another is picked: five folders fill the width between the
    // curtains where these normally are.
    // The season folders are 4 or 5 in a row, and each of the two layouts has its own size.
    // Both are kept per show (see LibraryView.seasonLayout), saved here under
    // "seasonLayout:<the show's folder>" as { columns, size4, size5 }; a show that was
    // never set has 5 in a row at step 4.
    readonly property int seasonFolderSteps: 12
    readonly property int seasonFolderDefault: 4
    function record(key: string) : var {
        const saved = root.overrides[key]
        return saved && typeof saved === "object" ? saved : {}
    }
    // (only this key changes in the saved file, like set())
    function setRecord(key: string, value: var) : void {
        const values = {}
        values[key] = value
        root.overrides = store.saveValues(values)
    }
    // The size of a step as a share of the largest size (five folders across with the
    // curtains pulled all the way back): three steps smaller than the default, eight bigger.
    function seasonFolderShare(step: int) : real {
        return step <= 4 ? 0.74 - (4 - step) * 0.10 : 0.74 + (step - 4) * 0.0325
    }

    function setShowsPerRow(count: int) : void {
        if (root.category !== "") {
            root.set("showsPerRow." + root.category, count)
        }
    }

    // what was saved: key -> value
    property var overrides: store.loadOverrides()

    // Only this value changes in the saved file: everything else in it stays as it is there,
    // also what another window of the app saved since this one read it. (The whole of what
    // this window had in memory used to be written, so a window that was open for longer put
    // back the old "Shows per row" of every category whenever anything was changed in it.)
    function set(key: string, value: real) : void {
        const values = {}
        values[key] = value
        root.overrides = store.saveValues(values)
    }

    property TuningStore store: TuningStore {
        // saved by another window of the app: this one shows the same
        onOverridesChanged: {
            const saved = root.store.loadOverrides()
            if (JSON.stringify(saved) !== JSON.stringify(root.overrides)) {
                root.overrides = saved
            }
        }
    }
}
