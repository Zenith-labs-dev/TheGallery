/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Effects

// Where the things on the library's top bar are, and dragging them along it.
//
// The bar is a row of slots, all the way across it, each half as wide as a small button: two
// of them side by side (with the gap between them) are as wide as a small button, four as a
// wide one. Every "block" of the bar (a button, the page's name, ...) is in slots of its own:
// a small button in two, a wide button in four, anything else in as many as it needs of
// whole small-button widths (the page's name in whole wide-button widths), in the middle of
// them. The page's name can also be in the very middle of the bar ("C"): its own middle on
// the bar's, however long it is, and what is in its way keeps clear of it on its own side. A block dropped in the left half of the bar is
// counted from the left edge, one in the right half from the right edge (so that those stay
// against it, whatever the width of the window). The same spot on every page; where a block
// is longer on a page than the room it has (a long name), those after it move along.
//
// A block's BarDragArea calls begin(), move() and end(). While it is dragged a picture of it
// (lifted a little: a shadow, a touch brighter) follows the pointer, and goes to the slot
// under it: what is in its way slides aside there and then (back again when it is moved on),
// and two thin white bars stand either side of where it goes. Let go, it glides into it.
// Where its side has no room for it even so, it goes to the nearest empty slot instead.
//
// It lies over the row, and takes no mouse events.
Item {
    id: root

    // the row whose children are placed (a plain Item: they are put where they go here)
    required property Item row
    // the blocks in their default order, each: { key: string, items: [Item], geom: [Item],
    // wide: bool, text: Item, passing: bool } (geom: the items that count for where the block
    // is; without it, all of them. wide: in whole wide slots. text: an item that is made as
    // wide as the slots, its text in the middle of them. passing: shown only now and then,
    // as while the library is scanned. shrinks: a wide button that can be just its icon.
    // centres: it can be put in the middle of the bar.) The block "spacer" (no items) is
    // where the ones at the left end and the ones at the right end met in the order of older
    // versions. The text item of a block can be on two lines: it has oneLineWidth, twoLines
    // ({ at: where the line breaks, -1: nowhere; width }) and splitAt (set here).
    required property var blocks
    // the size of a slot (half a small button), and the gap between two of them
    required property real cell
    required property real gap
    // how tall the marks of where a dragged block goes are (as the buttons are), and how wide
    required property real slotHeight
    property real markWidth: 2
    // how much larger the bar is drawn than at first (the distances of a drag grow with it)
    property real zoom: 1
    // nothing can be dragged (a press that moves is just a press: a click where it is let go on
    // the button), and a try at it shows why, near the pointer, at most every few seconds
    property bool locked: false
    property real lastHint: 0
    // How long something on the bar takes to slide to a new spot (the others moving aside, and
    // the dragged one into its slot when let go), eased in and out, with no overshoot: as in
    // Muon (its bar icons: 336 ms, t² (3 − 2t), which is this curve).
    readonly property int slideTime: 336
    readonly property var slideCurve: [1 / 3, 0, 2 / 3, 1, 1, 1]
    // where the blocks were saved ("": as the slots or the order below, or as they are by default)
    property string saved: ""
    // the slots of the version before, twice as wide ("": none), taken over while nothing is saved
    property string older: ""
    // the order of an older version of the bar ("": none), taken over while nothing is saved
    property string legacy: ""
    // blocks that had another key in an older order: { old: new }
    property var renamed: ({})

    readonly property real pitch: cell + gap
    readonly property var defaultOrder: blocks.map(block => block.key)

    // [{ key, side: "L" | "R" | "C", cell }], in the order they are placed in (from the left
    // edge for "L", from the right edge for "R"; at the same slot, in this order; "C": in the
    // middle of the bar)
    property var spots: []
    readonly property string spotsText: root.textOf(root.spots)
    // nothing was saved, by this version or an older one
    readonly property bool isDefault: root.saved === "" && root.older === "" && root.legacy === ""
    // (an order, not spots yet: each block is put at the slot it takes at the first layout)
    property bool fixPending: false

    // the key of the block that is dragged, "" when none is
    property string dragKey: ""
    readonly property bool dragging: dragKey !== ""
    // the others slide to their new spots (only when one was dropped, not for a new page)
    property bool sliding: false

    // (where in the picture it was taken hold of, and where the pointer is, in the row)
    property real grabX: 0
    property real pointerX: 0
    // where the picture of the dragged button is, and: let go, on its way into its spot
    property real ghostX: 0
    property bool landing: false
    readonly property Item dragSpot: root.dragging ? (root.block(root.dragKey).geom ?? root.block(root.dragKey).items)[0] : null
    property var startSpots: []
    // where everything was when the drag began, and the spots it would leave if let go now
    property var startPlaced: ({})
    property bool ready: false

    // where every block that is shown is now: { key: { side, start, cells, x, width } }
    property var placed: ({})
    // the bar has no room for all that is on it with the words of its buttons: those that can
    // be just their icon are (the blocks with shrinks: true)
    property bool crowded: false
    // the page's name is on two lines, to make room (before any button is just its icon)
    property bool wrapped: false
    // while dragging: where it would drop into ({ side, cell, x, width }, null where nowhere)
    property var target: null
    // How far past the middle of the next slot (in slots) the dragged block has to be before
    // where it goes changes, either way: near a boundary nothing flickers, and a small wobble
    // of the hand changes nothing.
    readonly property real deadZone: 0.25
    // (the slot it was last put at, as aimed for: side ("" none yet, "C" the middle) and start)
    property string aimSide: ""
    property int aimStart: 0
    // When something on the bar moves out of the way of the dragged block: once the dragged
    // block's middle has gone this far across it (a fraction of ITS width, from the side it
    // came from: 0.5, its middle). Smaller: earlier; larger: later. The same for the middle of
    // the bar where the page's name is put: it goes there once this much of it is over that
    // spot, and the others cross over to the other half once their middle is past the name's.
    readonly property real swapTrigger: 0.5
    // ... and it only goes back once the dragged block's middle is back past that point by this
    // many pixels (so that nothing flickers right on it)
    readonly property real swapDeadZone: Math.round(6 * root.zoom)
    // where the dragged block is with each of the others of its side as they were: "B" past
    // it (nearer that side's edge than it), "A" not; base: as it was when it came to that side;
    // back: the point its middle has to go back past for it to be as it was again
    property var passed: ({})
    // (where its middle was at the last move: -1 none yet)
    property real lastCentre: -1

    // a block was dropped at a new spot: to be saved
    signal changed(string spots)

    function block(key: string) : var {
        return root.blocks.find(entry => entry.key === key)
    }

    function textOf(spots: var) : string {
        return spots.map(spot => "%1:%2%3".arg(spot.key).arg(spot.side).arg(spot.cell)).join(",")
    }

    // An order (of keys, with "spacer" in it) as spots: what is before the spacer from the left
    // edge, what is after it from the right edge, each right after the one before it.
    function fromOrder(keys: var) : var {
        const at = keys.indexOf("spacer")
        const left = at < 0 ? keys : keys.slice(0, at)
        const right = at < 0 ? [] : keys.slice(at + 1)
        return left.map(key => ({ key: key, side: "L", cell: 0 }))
                   .concat(right.slice().reverse().map(key => ({ key: key, side: "R", cell: 0 })))
    }

    // An order saved by an older version as the keys of today. Kept as far as it goes: what
    // is no block any more is left out, and a block it does not have comes right after the
    // one it follows in the default order.
    function parseOrder(text: string) : var {
        const keys = []
        for (const part of text.split(",")) {
            const key = root.renamed[part.trim()] ?? part.trim()
            if (root.defaultOrder.includes(key) && !keys.includes(key)) {
                keys.push(key)
            }
        }
        if (keys.length === 0) {
            return root.defaultOrder
        }
        root.defaultOrder.forEach((key, index) => {
            if (!keys.includes(key)) {
                keys.splice(index === 0 ? 0 : keys.indexOf(root.defaultOrder[index - 1]) + 1, 0, key)
            }
        })
        return keys
    }

    // The saved spots ("key:L3,..."; times: for the wider slots of the version before, how
    // many of today's each one is). A block it does not have goes where it is by default:
    // right next to the one before it in the default order, if that is on the same side.
    function parseSpots(text: string, times: int) : var {
        const spots = []
        for (const part of text.split(",")) {
            const match = /^(.+):([LRC])(\d+)$/.exec(part.trim())
            if (match === null) {
                continue
            }
            const key = root.renamed[match[1]] ?? match[1]
            if (key !== "spacer" && root.defaultOrder.includes(key) && !spots.some(spot => spot.key === key)) {
                spots.push({ key: key, side: match[2], cell: Number(match[3]) * times })
            }
        }
        if (spots.length === 0) {
            return root.fromOrder(root.defaultOrder)
        }
        const byDefault = root.fromOrder(root.defaultOrder)
        root.defaultOrder.forEach((key, index) => {
            if (key === "spacer" || spots.some(spot => spot.key === key)) {
                return
            }
            const side = byDefault.find(spot => spot.key === key).side
            const before = spots.findIndex(spot => spot.key === root.defaultOrder[index - 1] && spot.side === side)
            const spot = { key: key, side: side, cell: before < 0 ? 0 : spots[before].cell }
            if (before < 0) {
                // (the first of its side: at its edge)
                if (side === "L") {
                    spots.unshift(spot)
                } else {
                    spots.push(spot)
                }
            } else {
                // (from the right edge the one before it is the next one in the list)
                spots.splice(side === "L" ? before + 1 : before, 0, spot)
            }
        })
        return spots
    }

    function load() : void {
        if (root.saved !== "") {
            root.spots = root.parseSpots(root.saved, 1)
        } else if (root.older !== "") {
            // (each of those slots is two of these: everything stays where it was)
            root.spots = root.parseSpots(root.older, 2)
        } else {
            root.spots = root.fromOrder(root.parseOrder(root.legacy))
            root.fixPending = true
        }
        root.relayout()
    }

    // The spots of an order (every block of a side at its edge, each right after the one
    // before it) as fixed slots: each block that is shown at the slot it is in now, and one
    // that is not shown on this page at the slot of the next one that is (just before it), so
    // that on the other pages they come in the same order as they did.
    function fixedSpots(spots: var, placed: var) : var {
        const result = spots.map(spot => ({ key: spot.key, side: spot.side, cell: spot.cell }))
        for (const side of ["L", "R"]) {
            let upcoming = 0
            for (const key in placed) {
                if (placed[key].side === side) {
                    upcoming = Math.max(upcoming, placed[key].start + placed[key].cells)
                }
            }
            for (let i = result.length - 1; i >= 0; --i) {
                if (result[i].side !== side) {
                    continue
                }
                const spot = placed[result[i].key]
                if (spot !== undefined) {
                    upcoming = spot.start
                }
                result[i].cell = upcoming
            }
        }
        return result
    }

    // the items of a block that are shown and have a width, and how wide they are side by side
    // (wrap: its text on two lines, where it can be)
    function shownItems(entry: var, wrap: bool) : var {
        return entry.items.filter(item => item.visible && root.naturalWidth(entry, item, wrap) > 0)
    }

    function naturalWidth(entry: var, item: Item, wrap: bool) : real {
        if (item !== entry.text) {
            return item.width
        }
        if (item.twoLines === undefined) {
            return item.implicitWidth
        }
        return Math.ceil(wrap && item.twoLines.at > 0 ? item.twoLines.width : item.oneLineWidth)
    }

    function contentWidth(entry: var, wrap: bool) : real {
        const items = root.shownItems(entry, wrap)
        return items.reduce((total, item) => total + root.naturalWidth(entry, item, wrap), 0) + Math.max(0, items.length - 1) * root.gap
    }

    // how many slots a block takes (0: it is not shown): whole small-button widths (two
    // slots each), the page's name whole wide-button widths (four); full: a button that can be
    // just its icon with its word
    function cellsOf(entry: var, wrap: bool, full: bool) : int {
        const width = root.contentWidth(entry, wrap)
        if (width <= 0) {
            return 0
        }
        if (full && entry.shrinks) {
            return 4
        }
        // (a little slack: a small button is exactly one of these, a wide one two)
        const small = (width + root.gap) / (root.pitch * 2) - 0.01
        return entry.wide ? 4 * Math.max(1, Math.ceil(small / 2)) : 2 * Math.max(1, Math.ceil(small))
    }

    // where the slots of a side start, from its edge
    function slotX(side: string, start: int, cells: int) : real {
        return side === "L" ? start * root.pitch : root.row.width - (start + cells) * root.pitch + root.gap
    }

    // Where every block that is shown goes: { placed: { key: spot }, fits: bool }. Each in
    // their order at its spot, or right after the one before it where that one is longer;
    // where those from the left edge would run into those at the right edge, into the page's
    // name in the middle (or past the bar), they go back into empty slots before them (towards
    // their own edge), in the same order. fits: false where even that is not room enough.
    // (steady: without the ones shown only for a while; full: the buttons that can be just
    // their icon counted with their word; wrap: the page's name on two lines)
    // (uncentred: the name that is to be in the middle is with those from the left edge
    // instead, as near the middle as they leave room for: where the bar has no room for them
    // beside it, so that nothing is ever over it)
    function placements(steady: bool, full: bool, wrap: bool, uncentred: bool) : var {
        const placed = {}
        const width = root.row.width
        const runs = { L: [], R: [] }
        let centre = null
        let spots = root.spots
        if (uncentred) {
            spots = spots.filter(spot => spot.side !== "C")
            for (const spot of root.spots.filter(spot => spot.side === "C")) {
                const entry = root.block(spot.key)
                const span = root.cellsOf(entry, wrap, full) * root.pitch - root.gap
                const cell = Math.max(0, Math.floor((Math.round((width - span) / 2) + 0.01) / root.pitch))
                const at = spots.findIndex(other => other.side === "L" && other.cell > cell)
                spots.splice(at < 0 ? spots.length : at, 0, { key: spot.key, side: "L", cell: cell })
            }
        }
        for (const side of ["R", "L", "C"]) {
            let next = 0
            for (const spot of spots) {
                const entry = root.block(spot.key)
                if (spot.side !== side || entry === undefined || (steady && entry.passing)) {
                    continue
                }
                const cells = root.cellsOf(entry, wrap, full)
                if (cells === 0) {
                    continue
                }
                if (side === "C") {
                    // (in the very middle, as wide as its text: what is beside it keeps clear of
                    // it in its own slots)
                    const span = Math.ceil(root.contentWidth(entry, wrap))
                    centre = { key: spot.key, start: 0, cells: cells, x: Math.round((width - span) / 2), width: span }
                    continue
                }
                const start = Math.max(spot.cell, next)
                next = start + cells
                runs[side].push({ key: spot.key, start: start, cells: cells })
            }
        }
        // back towards their own edge, each no further than cap (the first slot they may not reach)
        function clamp(run, cap) {
            for (let i = run.length - 1; i >= 0; --i) {
                run[i].start = Math.min(run[i].start, cap - run[i].cells)
                cap = run[i].start
            }
            return run.length === 0 || run[0].start >= 0
        }
        const forward = { L: runs.L.map(run => run.start), R: runs.R.map(run => run.start) }
        let fits = true
        if (centre !== null) {
            // (from the right edge: as far as the name's right end)
            fits = clamp(runs.R, Math.floor((width - centre.x - centre.width) / root.pitch + 0.01))
        }
        let rightStart = width + root.gap
        for (const run of runs.R) {
            rightStart = Math.min(rightStart, root.slotX("R", run.start, run.cells))
        }
        // (the slots from the left edge that end before those, and before the name)
        const leftLimit = centre === null ? rightStart : Math.min(rightStart, centre.x)
        const fitsR = fits
        fits = clamp(runs.L, Math.floor((leftLimit + 0.01) / root.pitch)) && fits
        if (!fits && fitsR && runs.R.length > 0) {
            // (still no room: those from the right edge close up against it, in their order,
            // and those from the left edge go back as far as that)
            let next = 0
            for (const run of runs.R) {
                run.start = next
                next += run.cells
            }
            rightStart = width + root.gap
            for (const run of runs.R) {
                rightStart = Math.min(rightStart, root.slotX("R", run.start, run.cells))
            }
            runs.L.forEach((run, i) => run.start = forward.L[i])
            fits = clamp(runs.L, Math.floor(((centre === null ? rightStart : Math.min(rightStart, centre.x)) + 0.01) / root.pitch))
        }
        if (!fits && centre !== null) {
            return root.placements(steady, full, wrap, true)
        }
        let push = 0
        if (!fits) {
            // (no room for both ends: as they were, and those at the right move along)
            runs.L.forEach((run, i) => run.start = forward.L[i])
            runs.R.forEach((run, i) => run.start = forward.R[i])
            const last = runs.L[runs.L.length - 1]
            if (last !== undefined) {
                let start = width + root.gap
                for (const run of runs.R) {
                    start = Math.min(start, root.slotX("R", run.start, run.cells))
                }
                push = Math.max(0, (last.start + last.cells) * root.pitch - start)
            }
        }
        for (const side of ["L", "R"]) {
            for (const run of runs[side]) {
                placed[run.key] = { side: side, start: run.start, cells: run.cells,
                                    x: root.slotX(side, run.start, run.cells) + (side === "R" ? push : 0),
                                    width: run.cells * root.pitch - root.gap }
            }
        }
        if (centre !== null) {
            placed[centre.key] = { side: "C", start: 0, cells: centre.cells, x: centre.x, width: centre.width }
        }
        return { placed: placed, fits: fits }
    }

    // Puts every block that is shown in its slots.
    function relayout() : void {
        if (root.row === null || root.cell <= 0) {
            return
        }
        if (root.fixPending && root.row.width > 0) {
            root.fixPending = false
            root.spots = root.fixedSpots(root.spots, root.placements(true, false, false, false).placed)
        }
        // Where there is no room for all of it: first the page's name on two lines (the same
        // size), and only where that is not room enough either, the buttons that can be just
        // their icon are.
        const canWrap = root.blocks.some(entry => entry.text && entry.text.visible && entry.text.twoLines !== undefined
                                                  && entry.text.twoLines.at > 0)
        let wrap = false
        let crowded = false
        if (!root.placements(true, true, false, false).fits) {
            wrap = canWrap
            crowded = !(canWrap && root.placements(true, true, true, false).fits)
        }
        root.wrapped = wrap
        root.crowded = crowded
        for (const entry of root.blocks) {
            if (entry.text && entry.text.twoLines !== undefined) {
                entry.text.splitAt = wrap ? entry.text.twoLines.at : -1
            }
        }
        const placed = root.placements(false, false, wrap, false).placed
        for (const key in placed) {
            const entry = root.block(key)
            const spot = placed[key]
            if (entry.text) {
                entry.text.width = spot.width
            }
            const items = root.shownItems(entry, wrap)
            let x = spot.x + Math.round((spot.width - root.contentWidth(entry, wrap)) / 2)
            for (const item of entry.items) {
                item.y = Math.round((root.row.height - item.height) / 2)
                if (items.includes(item)) {
                    item.x = item === entry.text ? spot.x : x
                    x += (item === entry.text ? spot.width : item.width) + root.gap
                } else {
                    item.x = x
                }
            }
        }
        root.placed = placed
    }

    // everything that is shown is inside the bar
    function fits() : bool {
        for (const key in root.placed) {
            const spot = root.placed[key]
            if (spot.x < -0.5 || spot.x + spot.width > root.row.width + 0.5) {
                return false
            }
        }
        return true
    }

    // the slots of a side that have room for a block of so many cells, and are empty
    // (but for the dragged block itself)
    function emptySlots(cells: int, placed: var) : var {
        const found = []
        // The left half is the left edge's, the right half the right edge's: the small slots
        // from the left edge go as far as the middle, those from the right edge start after
        // them (where the two meet, the gap is a little wider: up to one more slot).
        const seam = Math.floor((root.row.width / 2 - root.cell / 2) / root.pitch) * root.pitch + root.cell
        const taken = Object.keys(placed).filter(key => key !== root.dragKey).map(key => placed[key])
        for (const side of ["L", "R"]) {
            for (let start = 0; ; ++start) {
                const x = root.slotX(side, start, cells)
                const width = cells * root.pitch - root.gap
                if (x < -0.5 || x + width > root.row.width + 0.5) {
                    break
                }
                if (side === "L" ? x + width > seam + 0.5 : x < seam + root.gap - 0.5) {
                    continue
                }
                if (!taken.some(spot => x < spot.x + spot.width - 0.5 && x + width > spot.x + 0.5)) {
                    found.push({ side: side, cell: start, x: x, width: width })
                }
            }
        }
        return found
    }

    // A drag was tried of what is locked (x: the pointer, in the row): why nothing moves, near
    // the pointer, for a moment (at most every few seconds).
    function lockedHint(x: real, text: string) : void {
        const now = Date.now()
        if (now - root.lastHint < 4000) {
            return
        }
        root.lastHint = now
        lockHint.text = text
        lockHint.x = Math.max(0, Math.min(root.width - lockHint.implicitWidth, x - lockHint.implicitWidth / 2))
        lockHint.y = root.height
        lockHint.open()
        lockHintTimer.restart()
    }

    ToolTip {
        id: lockHint
    }

    Timer {
        id: lockHintTimer

        interval: 2000
        onTriggered: lockHint.close()
    }

    function begin(key: string, grabX: real) : void {
        if (root.locked || root.dragging || root.block(key) === undefined || root.placed[key] === undefined) {
            return
        }
        land.stop()
        root.startSpots = root.spots.slice()
        root.grabX = grabX
        root.landing = false
        root.dragKey = key
        root.ghostX = root.dragSpot.x
        root.startPlaced = root.placed
        root.target = null
        root.aimSide = ""
        root.lastCentre = -1
        root.passed = {}
    }

    // The spots with the dragged block put into a slot (as when it was dropped there in 188):
    // before the others of that side at the same spot or further along.
    function withSpot(target: var) : var {
        const spots = root.startSpots.filter(spot => spot.key !== root.dragKey)
        let at = target.side === "C" ? 0 : spots.findIndex(spot => spot.side === target.side && spot.cell >= target.cell)
        if (at < 0) {
            const last = spots.map(spot => spot.side).lastIndexOf(target.side)
            at = last < 0 ? (target.side === "L" ? 0 : spots.length) : last + 1
        }
        spots.splice(at, 0, { key: root.dragKey, side: target.side, cell: target.cell })
        return spots
    }

    // The dragged block at the slot at its side's start (cells from its edge), as near to it as
    // the others let it: those of its side that its middle has not gone across (see
    // swapTrigger) stay where they are, and it stays clear of them; those it has gone across
    // move out of its way, into the room it left, each in its order. Never past the other
    // side's blocks or the name in the middle (those are never moved). null: no room.
    function madeRoom(side: string, start: int, cells: int) : var {
        const width = root.row.width
        const placed = root.startPlaced
        // (how far that side's blocks may go: the first slot of theirs they may not reach)
        let cap = Infinity
        for (const key in placed) {
            const spot = placed[key]
            if (key === root.dragKey || spot.side === side) {
                continue
            }
            cap = Math.min(cap, side === "L" ? Math.floor((spot.x + 0.01) / root.pitch)
                                             : Math.floor((width - spot.x - spot.width) / root.pitch + 0.01))
        }
        const others = Object.keys(placed).filter(key => key !== root.dragKey && placed[key].side === side)
                             .map(key => ({ key: key, start: placed[key].start, cells: placed[key].cells,
                                            gone: root.passed[key].rel !== root.passed[key].base,
                                            before: root.passed[key].rel === "B" }))
        // (between those that stay)
        let low = 0
        let high = cap
        let goneBefore = 0
        let goneAfter = 0
        for (const other of others) {
            if (other.gone) {
                if (other.before) {
                    goneBefore += other.cells
                } else {
                    goneAfter += other.cells
                }
            } else if (other.before) {
                low = Math.max(low, other.start + other.cells)
            } else {
                high = Math.min(high, other.start)
            }
        }
        if (low + goneBefore + cells + goneAfter > high) {
            return null
        }
        const starts = {}
        const origin = placed[root.dragKey]
        if (origin.side === side) {
            // (from this side: those it has gone across move over by the room it left, into it,
            // once; and it stays clear of them where they are then)
            for (const other of others.filter(other => other.gone)) {
                starts[other.key] = other.start + (other.before ? -origin.cells : origin.cells)
                if (other.before) {
                    low = Math.max(low, starts[other.key] + other.cells)
                } else {
                    high = Math.min(high, starts[other.key])
                }
            }
            if (low + cells > high) {
                return null
            }
            start = Math.max(low, Math.min(start, high - cells))
        } else {
            // (from the other side or the middle: those it has gone across move out of its way,
            // as far as they have to)
            start = Math.max(low + goneBefore, Math.min(start, high - goneAfter - cells))
            let limit = start
            for (const other of others.filter(other => other.gone && other.before).sort((a, b) => b.start - a.start)) {
                limit = starts[other.key] = Math.min(other.start, limit - other.cells)
            }
            limit = start + cells
            for (const other of others.filter(other => other.gone && !other.before).sort((a, b) => a.start - b.start)) {
                starts[other.key] = Math.max(other.start, limit)
                limit = starts[other.key] + other.cells
            }
        }
        // (the blocks shown here at the slots they are in now; those not shown on this page
        // keep theirs, among them by their slot)
        starts[root.dragKey] = start
        const spots = root.startSpots.filter(spot => spot.key !== root.dragKey)
                                      .map(spot => ({ key: spot.key, side: spot.side,
                                                      cell: spot.side === side && placed[spot.key] !== undefined
                                                            ? (starts[spot.key] ?? placed[spot.key].start) : spot.cell }))
        spots.push({ key: root.dragKey, side: side, cell: start })
        const order = spots.map((spot, index) => ({ spot: spot, index: index, own: spot.key === root.dragKey }))
        const sideOf = order.filter(entry => entry.spot.side === side)
                            .sort((a, b) => a.spot.cell - b.spot.cell || (a.own ? -1 : b.own ? 1 : a.index - b.index))
        const rest = order.filter(entry => entry.spot.side !== side).map(entry => entry.spot)
        const sorted = sideOf.map(entry => entry.spot)
        return { spots: side === "L" ? sorted.concat(rest) : rest.concat(sorted), start: start }
    }

    // Where the dragged block (its middle at mid, from the edge of the side) is with each of the
    // others of that side, from where it was (fresh: it has just come to that side, from: its
    // middle then, or -1 where that is now).
    function updatePassed(side: string, mid: real, fresh: bool, from: real) : void {
        const width = root.row.width
        const placed = root.startPlaced
        const passed = fresh ? {} : Object.assign({}, root.passed)
        for (const key in placed) {
            const spot = placed[key]
            if (key === root.dragKey || spot.side !== side) {
                continue
            }
            // (its ends, from the edge of the side)
            const near = side === "L" ? spot.x : width - spot.x - spot.width
            const far = near + spot.width
            let state = passed[key]
            if (state === undefined) {
                const was = from < 0 ? mid : from
                const rel = was > (near + far) / 2 ? "B" : "A"
                state = { rel: rel, base: rel, back: 0 }
            } else {
                state = Object.assign({}, state)
            }
            if (state.rel === state.base) {
                // (gone across it: as far as swapTrigger of it, from the side it came from)
                const point = state.base === "A" ? near + root.swapTrigger * spot.width
                                                 : far - root.swapTrigger * spot.width
                if (state.base === "A" ? mid > point : mid < point) {
                    state.rel = state.base === "A" ? "B" : "A"
                    state.back = state.base === "A" ? point - root.swapDeadZone : point + root.swapDeadZone
                }
            } else if (state.base === "A" ? mid < state.back : mid > state.back) {
                state.rel = state.base
            }
            passed[key] = state
        }
        root.passed = passed
    }

    // the spots shown while dragging (the others slide aside, and back)
    function preview(spots: var) : void {
        if (root.textOf(spots) === root.spotsText) {
            return
        }
        root.sliding = true
        slideEnd.restart()
        root.spots = spots
        root.relayout()
    }

    // the pointer, in the row's coordinates
    function move(x: real) : void {
        if (!root.dragging || root.landing) {
            return
        }
        root.pointerX = x
        root.ghostX = Math.max(0, Math.min(root.row.width - root.dragSpot.width, x - root.grabX))
        // the slots it is in: as far from the picture as the slots are from the button now
        const own = root.placed[root.dragKey]
        const centre = root.ghostX - (root.dragSpot.x - own.x) + own.width / 2
        // The page's name over the middle of the bar: in the very middle (whatever is there
        // keeps clear of it), once swapTrigger of it is over that spot; and back out once less
        // is, by swapDeadZone.
        const width = root.row.width
        const reach = (1 - root.swapTrigger) * own.width + (root.aimSide === "C" ? root.swapDeadZone : 0)
        if (root.block(root.dragKey).centres && Math.abs(centre - width / 2) <= reach) {
            root.lastCentre = centre
            if (root.aimSide !== "C") {
                root.aimSide = "C"
                root.passed = {}
                root.target = { side: "C", cell: 0, x: Math.round((width - own.width) / 2), width: own.width }
                root.preview(root.withSpot(root.target))
            }
            return
        }
        // The slot under it, on the side of the bar it is on (each side up to the middle; it
        // goes over to the other side once its middle is past the middle of the bar, which is
        // the middle of the name there, and back once it is back past it by swapDeadZone).
        const seam = Math.floor((width / 2 - root.cell / 2) / root.pitch) * root.pitch + root.cell
        // (it stays on its own side until its middle goes over the middle of the bar: where the
        // bar is full, a side's blocks can be past it)
        const over = root.swapDeadZone
        const origin = root.startPlaced[root.dragKey]
        const before = root.aimSide !== "" ? root.aimSide
                     : origin.side !== "C" ? origin.side : (centre < width / 2 ? "L" : "R")
        const was = root.lastCentre < 0 ? centre : root.lastCentre
        root.lastCentre = centre
        let side = before
        if (before === "L" && was <= width / 2 + over && centre > width / 2 + over) {
            side = "R"
        } else if (before === "R" && was >= width / 2 - over && centre < width / 2 - over) {
            side = "L"
        } else if (before === "C") {
            side = centre < width / 2 ? "L" : "R"
        }
        // (where it is, in slots from its edge, and its middle from that edge)
        const exact = side === "L" ? (centre - own.width / 2) / root.pitch
                                   : (width + root.gap - centre + own.width / 2) / root.pitch - own.cells
        const mid = side === "L" ? centre : width - centre
        const fresh = side !== root.aimSide
        // (from where it was, where it starts on that side)
        const from = root.aimSide === "" && origin.side === side
                     ? (side === "L" ? origin.x + origin.width / 2 : width - origin.x - origin.width / 2) : -1
        root.updatePassed(side, mid, fresh, from)
        let start = Math.round(exact)
        if (!fresh && Math.abs(exact - root.aimStart) < 0.5 + root.deadZone) {
            // (not clearly past the middle of the next slot: where it was)
            start = root.aimStart
        }
        if (side === "L") {
            start = Math.max(0, Math.min(start, Math.floor((seam + root.gap + 0.5) / root.pitch) - own.cells))
        } else {
            start = Math.max(0, Math.min(start, Math.floor((width - seam + 0.5) / root.pitch) - own.cells))
        }
        root.aimSide = side
        root.aimStart = start
        const room = root.madeRoom(side, start, own.cells)
        let spots = room === null ? null : room.spots
        if (room !== null) {
            start = room.start
        }
        let target = null
        if (spots !== null) {
            target = { side: side, cell: start, x: root.slotX(side, start, own.cells), width: own.width }
        } else {
            // (no room on that side: the empty slot nearest to it, as before)
            for (const slot of root.emptySlots(own.cells, root.startPlaced)) {
                if (target === null || Math.abs(slot.x + slot.width / 2 - centre) < Math.abs(target.x + target.width / 2 - centre)) {
                    target = slot
                }
            }
            spots = target === null ? root.startSpots : root.withSpot(target)
        }
        root.target = target
        root.preview(spots)
    }

    function end() : void {
        if (!root.dragging || root.landing) {
            return
        }
        if (root.target === null) {
            root.cancel()
            return
        }
        // (the others are already where they go: as shown while it was dragged)
        root.relayout()
        // it glides into its spot, then it is the button again
        root.landing = true
        land.to = root.dragSpot.x
        land.restart()
    }

    function cancel() : void {
        if (!root.dragging) {
            return
        }
        land.stop()
        root.landing = false
        root.sliding = true
        slideEnd.restart()
        root.spots = root.startSpots
        root.relayout()
        root.dragKey = ""
        root.target = null
    }

    function reset() : void {
        root.sliding = true
        slideEnd.restart()
        root.spots = root.fromOrder(root.defaultOrder)
        root.fixPending = true
        root.relayout()
        root.changed("")
    }

    function later() : void {
        if (root.ready) {
            Qt.callLater(root.relayout)
        }
    }

    onSavedChanged: {
        if (root.ready && !root.dragging) {
            root.load()
        }
    }
    onCellChanged: later()
    onGapChanged: later()

    Connections {
        target: root.row

        function onWidthChanged() {
            root.later()
        }
        function onHeightChanged() {
            root.later()
        }
    }

    Component.onCompleted: {
        // every item of the bar can slide to a new spot, and is placed again when it changes
        for (const entry of root.blocks) {
            for (const item of entry.items) {
                const slide = slideComponent.createObject(root, { item: item })
                item.transform = [slide]
                watchComponent.createObject(root, { target: item })
            }
        }
        root.ready = true
        root.load()
    }

    Component {
        id: watchComponent

        Connections {
            function onVisibleChanged() {
                root.later()
            }
            function onWidthChanged() {
                root.later()
            }
            function onImplicitWidthChanged() {
                root.later()
            }
            function onHeightChanged() {
                root.later()
            }
        }
    }

    NumberAnimation {
        id: land

        target: root
        property: "ghostX"
        duration: root.slideTime
        easing.type: Easing.BezierSpline
        easing.bezierCurve: root.slideCurve
        onFinished: {
            if (!root.fits()) {
                // no room for it there: back to where it came from
                root.spots = root.startSpots
                root.relayout()
            }
            const moved = root.spotsText !== root.textOf(root.startSpots)
            root.landing = false
            root.dragKey = ""
            root.target = null
            if (moved) {
                root.changed(root.spotsText)
            }
        }
    }

    Timer {
        id: slideEnd

        interval: root.slideTime + 100
        onTriggered: root.sliding = false
    }

    // an item's way to its new spot: it is put there at once, and shown where it was, then
    // moved over
    Component {
        id: slideComponent

        Translate {
            id: slide

            property Item item
            property real last: 0
            readonly property Connections watch: Connections {
                target: slide.item

                function onXChanged() {
                    const now = slide.item.x
                    if (root.sliding && slide.item.visible && slide.item.width > 0) {
                        glide.stop()
                        slide.x += slide.last - now
                        glide.start()
                    }
                    slide.last = now
                }
            }
            readonly property NumberAnimation glide: NumberAnimation {
                id: glide

                target: slide
                property: "x"
                to: 0
                duration: root.slideTime
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.slideCurve
            }

            Component.onCompleted: slide.last = slide.item.x
        }
    }

    // (The lift's effect, drawn once at the start, next to nothing of it to see: without it the
    // first drag after the app starts waits a moment for the effect to be made ready, and the
    // button stays behind the pointer.)
    Rectangle {
        id: warmUp

        width: 4
        height: 4
        color: "#000000"
        visible: false
    }

    MultiEffect {
        width: 4
        height: 4
        opacity: 0.01
        source: warmUp
        brightness: 0.08
        shadowEnabled: true
        shadowColor: "#000000"
        shadowOpacity: 0.8
        shadowBlur: 0.7
        shadowVerticalOffset: 3
        autoPaddingEnabled: true
    }

    // The button itself (with its outline, which may reach past it) under the pointer, lifted;
    // it stays on the bar.
    Item {
        id: ghost

        readonly property Item spot: root.dragSpot
        // (room around the button for its outline)
        readonly property real rim: 6

        visible: spot !== null
        x: root.ghostX
        y: spot ? spot.y : 0
        width: spot ? spot.width : 0
        height: spot ? spot.height : 0
        scale: spot !== null && !root.landing ? 1.04 : 1

        Behavior on scale {
            NumberAnimation { duration: 100; easing.type: Easing.OutCubic }
        }

        ShaderEffectSource {
            id: picture

            x: -ghost.rim
            y: -ghost.rim
            width: ghost.width + ghost.rim * 2
            height: ghost.height + ghost.rim * 2
            sourceItem: ghost.spot
            sourceRect: Qt.rect(-ghost.rim, -ghost.rim, width, height)
            hideSource: ghost.spot !== null
            visible: false
        }

        MultiEffect {
            anchors.fill: picture
            source: picture
            brightness: 0.08
            shadowEnabled: true
            shadowColor: "#000000"
            shadowOpacity: root.landing ? 0 : 0.8
            shadowBlur: 0.7
            shadowVerticalOffset: 3
            autoPaddingEnabled: true
        }
    }

    // While a block is dragged: two thin white bars, one hugging each side of its picture,
    // moving with it exactly (where it goes is shown by the others moving aside). (None of it
    // is there otherwise.)
    readonly property bool marked: root.dragging && !root.landing

    Repeater {
        model: 2

        Rectangle {
            required property int index
            // (the picture's sides, as large as it is drawn)
            readonly property real side: ghost.x + ghost.width / 2 + (index === 0 ? -1 : 1) * ghost.width * ghost.scale / 2
            readonly property real at: index === 0 ? side - root.gap / 2 : side + root.gap / 2

            visible: root.marked
            // (at the ends of the bar: just inside it)
            x: Math.max(0, Math.min(root.width - width, Math.round(at - width / 2)))
            y: Math.round((root.height - height) / 2)
            width: root.markWidth
            height: root.slotHeight
            radius: width / 2
            color: "#ffffff"
        }
    }
}
