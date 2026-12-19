/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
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
        // (from a picture to the text under it: tucked close under it, never touching)
        gridTitleGap: Math.max(1, Kirigami.Units.smallSpacing - 3),
        // (under a season folder the text starts a little inside the room its picture keeps
        // clear all around, largeSpacing: still that much less this under what is drawn)
        seasonTitleGap: Math.max(1, Kirigami.Units.smallSpacing - 3) - 4,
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
    // The pages inside it that have a "per row" and row spacing of the posters of their own: the
    // genres of the movies ("<category>//genres"), their collections ("<category>//collections");
    // "" for the category's own. Set by LibraryView.
    property string page: ""
    readonly property string showsKey: page !== "" ? page : category

    // Not a slider, and kept per category: how many shows per row in the grids of the open
    // category (4 to 12), the posters scale to fill the width. 9 unless chosen otherwise; a
    // saved 0 is the "Auto" choice that existed for a while, it counts as 9 too.
    // 8 for a category of movies; set by LibraryView
    property int defaultShowsPerRow: 8
    readonly property int showsPerRow: {
        if (root.category === "") {
            return 0
        }
        const saved = root.overrides["showsPerRow." + root.showsKey] ?? 0
        return saved >= 4 && saved <= 12 ? saved : root.defaultShowsPerRow
    }

    // One setting for the episode pages of a category: how many episode thumbnails per row (3 to 12), they
    // scale to fill the width. 5 until another number is picked.
    readonly property int episodesPerRow: {
        // (what was picked when it was one for all of them, until another is picked there)
        const saved = root.overrides["episodesPerRow." + root.category] ?? root.overrides.episodesPerRow ?? 0
        return saved >= 3 && saved <= 12 ? saved : 5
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
    // "Reset top bar layout" in the settings: the library puts every page's bar back
    signal barResetRequested()

    function record(key: string) : var {
        const saved = root.overrides[key]
        return saved && typeof saved === "object" ? saved : {}
    }
    // (only this key changes in the saved file, like set())
    function setRecord(key: string, value: var) : void {
        const values = {}
        values[key] = value
        root.setRecords(values)
    }
    function setRecords(values: var) : void {
        root.overrides = store.saveValues(values)
    }
    // The size of a step as a share of the largest size (five folders across with the
    // curtains pulled all the way back): three steps smaller than the default, eight bigger.
    function seasonFolderShare(step: int) : real {
        return step <= 4 ? 0.74 - (4 - step) * 0.10 : 0.74 + (step - 4) * 0.0325
    }

    // "Row spacing": how far the rows of a grid are from each other, 12 notches from rows
    // touching to roomy. The 8th is the spacing a grid has by itself, and what every
    // grid has until another is picked. Kept as the size next to it is: per category for the
    // posters ("rowSpacing.<category>"), and for its pages of episodes ("episodesRowSpacing.<category>"),
    // per show for its season folders (in its seasonLayout record, as rows4 / rows5).
    // What is saved is a step from -2 to 9 with 5 for the usual spacing: the slider had 9
    // notches at first (1 to 9), the tighter ones came later as 0, -1 and -2, so what was
    // saved before still means the same. The slider shows the step + rowSpacingShift.
    readonly property int rowSpacingTightest: -2
    readonly property int rowSpacingRoomiest: 9
    readonly property int rowSpacingDefault: 5
    readonly property int rowSpacingShift: 1 - rowSpacingTightest
    function rowSpacingStep(saved: var) : int {
        return saved >= root.rowSpacingTightest && saved <= root.rowSpacingRoomiest ? saved : root.rowSpacingDefault
    }
    readonly property int showsRowSpacing: root.category === "" ? root.rowSpacingDefault
                                                               : root.rowSpacingStep(root.overrides["rowSpacing." + root.showsKey])
    // (pages of episodes start two steps roomier than the other grids)
    readonly property int episodesRowSpacingDefault: 8
    readonly property int episodesRowSpacing: {
        const saved = root.overrides["episodesRowSpacing." + root.category] ?? root.overrides.episodesRowSpacing
        return saved >= root.rowSpacingTightest && saved <= root.rowSpacingRoomiest ? saved : root.episodesRowSpacingDefault
    }
    // The gap between rows at a step, from the gap the grid has by itself. slack: how much
    // of a tile's top is empty for sure, so that the tightest step can put the next row that
    // much into it: right under the text of the row above, and never over it. more: how
    // much below that is empty too in the pictures that are shown now (only the tightest
    // step uses it: there what is drawn of a tile starts where the text above ends).
    function rowGap(step: int, usual: real, slack = 0, more = 0) : real {
        const tight = Math.min(usual, 2)
        if (step <= -2) {
            return -Math.floor(slack + more)
        }
        if (step < 1) {
            return Math.round(tight - (tight + slack) * (1 - step) / 2)
        }
        if (step < root.rowSpacingDefault) {
            return Math.round(tight + (usual - tight) * (step - 1) / (root.rowSpacingDefault - 1))
        }
        return Math.round(usual + (step - root.rowSpacingDefault) * Math.max(usual * 0.5, 8))
    }
    function setShowsRowSpacing(step: int) : void {
        if (root.category !== "") {
            root.set("rowSpacing." + root.showsKey, step)
        }
    }

    function setShowsPerRow(count: int) : void {
        if (root.category !== "") {
            root.set("showsPerRow." + root.showsKey, count)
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
