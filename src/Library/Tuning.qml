/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma Singleton

import QtQuick

import org.kde.kirigami as Kirigami

// The spacings and sizes that can be tried out in the (temporary) tuning panel.
//
// Every value has its original (what the interface used before the panel existed). What is
// used is, in this order: the value changed in the panel, the value locked in at the last
// build (tuning-defaults.json), the original. Without changes nothing looks different.
//
// Use: Tuning.values.<key>
QtObject {
    id: root

    // key, section, label, the words at the two ends of the slider, range, step, original
    readonly property var definitions: [
        {key: "homeTileSize", section: "home", label: "Category tile size", low: "Smaller", high: "Bigger",
         min: 180, max: 600, step: 10, original: Kirigami.Units.gridUnit * 20},
        {key: "homeTileGap", section: "home", label: "Gap between tiles", low: "Tighter", high: "Looser",
         min: 0, max: 160, step: 4, original: Kirigami.Units.gridUnit * 2},
        {key: "homeTopOffset", section: "home", label: "Distance from top", low: "Higher", high: "Lower",
         min: -240, max: 240, step: 8, original: 0},
        {key: "gearSize", section: "home", label: "Gear icon size", low: "Smaller", high: "Bigger",
         min: 12, max: 48, step: 2, original: Kirigami.Units.iconSizes.smallMedium},

        {key: "gridGapX", section: "grid", label: "Gap between posters (across)", low: "Tighter", high: "Looser",
         min: 0, max: 60, step: 2, original: Kirigami.Units.largeSpacing},
        {key: "gridGapY", section: "grid", label: "Gap between posters (down)", low: "Tighter", high: "Looser",
         min: 0, max: 60, step: 2, original: Kirigami.Units.largeSpacing},
        {key: "gridTitleSize", section: "grid", label: "Title text size", low: "Smaller", high: "Bigger",
         min: 6, max: 20, step: 0.5, original: Kirigami.Theme.defaultFont.pointSize},
        {key: "gridTitleGap", section: "grid", label: "Space between poster and title", low: "Tighter", high: "Looser",
         min: 0, max: 30, step: 1, original: Kirigami.Units.smallSpacing},
        {key: "gridSideMargin", section: "grid", label: "Side margins", low: "Narrower", high: "Wider",
         min: 0, max: 200, step: 4, original: Kirigami.Units.largeSpacing},

        {key: "episodeThumbSize", section: "episodes", label: "Thumbnail size", low: "Smaller", high: "Bigger",
         min: 160, max: 480, step: 8, original: 256},
        {key: "episodeGap", section: "episodes", label: "Gap between thumbnails", low: "Tighter", high: "Looser",
         min: 0, max: 60, step: 2, original: Kirigami.Units.largeSpacing},
        {key: "episodeTextSize", section: "episodes", label: "Episode name text size", low: "Smaller", high: "Bigger",
         min: 6, max: 20, step: 0.5, original: Kirigami.Theme.defaultFont.pointSize},
        {key: "seasonGap", section: "episodes", label: "Gap between seasons", low: "Tighter", high: "Looser",
         min: 0, max: 80, step: 2, original: Kirigami.Units.largeSpacing},

        {key: "barExtraHeight", section: "bar", label: "Bar height", low: "Shorter", high: "Taller",
         min: -8, max: 40, step: 2, original: 0},
        {key: "barButtonSize", section: "bar", label: "Button size", low: "Smaller", high: "Bigger",
         min: 12, max: 40, step: 1, original: 20},
        {key: "barButtonGap", section: "bar", label: "Gap between buttons", low: "Tighter", high: "Looser",
         min: 0, max: 30, step: 1, original: Kirigami.Units.smallSpacing},
        {key: "seekThickness", section: "bar", label: "Seek bar thickness", low: "Thinner", high: "Thicker",
         min: 2, max: 16, step: 1, original: 6},
        {key: "barSidePadding", section: "bar", label: "Side padding", low: "Narrower", high: "Wider",
         min: 0, max: 80, step: 2, original: Kirigami.Units.largeSpacing},
        {key: "speedBoxWidth", section: "bar", label: "Speed box width", low: "Narrower", high: "Wider",
         min: 30, max: 120, step: 2, original: Kirigami.Units.gridUnit * 3},

        {key: "backButtonSize", section: "header", label: "Back button size", low: "Smaller", high: "Bigger",
         min: 12, max: 40, step: 1, original: Kirigami.Units.iconSizes.smallMedium},
        {key: "backButtonPadding", section: "header", label: "Back button padding", low: "Tighter", high: "Looser",
         min: 0, max: 24, step: 1, original: 6},
    ]

    readonly property var sections: [
        {key: "home", title: "Library home"},
        {key: "grid", title: "Category and season grids"},
        {key: "episodes", title: "Episode page"},
        {key: "bar", title: "Play bar"},
        {key: "header", title: "Header"},
    ]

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
        const saved = root.overrides["showsPerRow." + root.category] ?? root.locked["showsPerRow." + root.category] ?? 0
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
        const saved = root.overrides.episodesPerRow ?? root.locked.episodesPerRow ?? 0
        return saved >= 3 && saved <= 12 ? saved : 0
    }

    function setShowsPerRow(count: int) : void {
        if (root.category !== "") {
            root.set("showsPerRow." + root.category, count)
        }
    }

    // key -> value changed in the panel / locked in at the last build
    property var overrides: store.loadOverrides()
    readonly property var locked: store.lockedDefaults()

    // key -> the value in use
    readonly property var values: {
        const result = {}
        for (const definition of root.definitions) {
            result[definition.key] = root.overrides[definition.key] ?? root.locked[definition.key] ?? definition.original
        }
        return result
    }

    // true when the value of key was changed in the panel or locked in; used for the few
    // things whose original is "whatever the style does"
    function isSet(key: string) : bool {
        return root.overrides[key] !== undefined || root.locked[key] !== undefined
    }

    function set(key: string, value: real) : void {
        const changed = Object.assign({}, root.overrides)
        changed[key] = value
        root.overrides = changed
        store.saveOverrides(changed)
    }

    // back to what the section looked like before anything was changed in the panel
    function resetSection(section: string) : void {
        const changed = Object.assign({}, root.overrides)
        for (const definition of root.definitions) {
            if (definition.section === section) {
                delete changed[definition.key]
            }
        }
        if (section === "episodes") {
            delete changed.episodesPerRow
        }
        if (section === "grid") {
            // "Shows per row" of every category
            for (const key of Object.keys(changed)) {
                if (key.startsWith("showsPerRow.")) {
                    delete changed[key]
                }
            }
        }
        root.overrides = changed
        store.saveOverrides(changed)
    }

    // The values in use become the defaults in the code (src/Library/tuning-defaults.json).
    // Returns the file written, empty if that was not possible.
    function lockIn() : string {
        const all = Object.assign({}, root.locked, root.overrides)
        return store.lockIn(all)
    }

    property TuningStore store: TuningStore {}
}
