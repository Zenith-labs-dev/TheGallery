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
// against it, whatever the width of the window). Every section of the library has its own
// layout (see own), the same on all of its pages, and so has the home page; only the page's name
// and the arrows beside it are in one place for all the sections (see common). Where a block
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
    // centres: it can be put in the middle of the bar. beside: until it is put elsewhere
    // it is right after that block, at the same end.) The block "spacer" (no items) is
    // where the ones at the left end and the ones at the right end met in the order of older
    // versions. The text item of a block can be on two lines: it has oneLineWidth, twoLines
    // ({ at: where the line breaks, -1: nowhere; width }) and splitAt (set here). besideRoom: what is
    // to be kept free for things at its two sides together (they are part of it), besideHeight:
    // how high those are.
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
    // The layout of what is open: { key: the section ("": the home page), slots: where the blocks
    // were saved ("": as in the next two, or as they are by default), older: the slots of an older
    // version, twice as wide, order: the order of one older still, inside: the slots from which on
    // a button is between an arrow and the name ("L14:R14"; "": as common has it) }
    property var own: ({ key: "" })
    // The layout ({ slots, older, order }) the place of the name and the arrows is worked out
    // with, for all the sections: the one they were last dragged in. What is dragged in a section
    // after that does not change it, so the arrows stay.
    property var common: ({})
    property string ownKey: ""
    property string ownText: ""
    property string commonText: ""
    property var commonSpots: []
    property var commonBounds: ({ L: 0, R: 0 })
    // (the spots that are tried out now, instead of the ones of the page)
    property var trial: null
    // (the bar is so short of room that each block has no more slots than it needs)
    property bool tight: false
    // The blocks at the right end that are one gap from the one beside them, where one of the two
    // does not fill its slots (in the middle of them else): { key: "<" from the one at its left,
    // ">" at its right }. Saved after the slot ("findMore:R0<"). Dragged up against a block, those
    // of snugKeys are put so; a bit away from it they are in the middle of their slots again.
    property var hugs: ({})
    property var startHugs: ({})
    property var snugKeys: []
    // Where those at the right end have no room outside of the arrow in whole slots, they are one
    // gap apart from the edge on, by their own widths (see packedRight). What they still lack then
    // gives takes from one of them: { key, most: so many pixels } (given: how much it is now).
    property var gives: null
    property real given: 0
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
    // (own.byDefault: what it has is the layout such a page starts with)
    readonly property bool isDefault: root.own.byDefault === true || (!root.own.slots && !root.own.older && !root.own.order)
    // (an order as spots: each block at the slot it takes at the first layout; by the order)
    property var measuredOrders: ({})
    property bool measurePending: false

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
    readonly property Item dragSpot: {
        if (!root.dragging) {
            return null
        }
        const items = root.block(root.dragKey).geom ?? root.block(root.dragKey).items
        return items.find(item => item.visible) ?? items[0]
    }
    property var startSpots: []
    // (what was dragged belongs to this section; and its own spots, where it showed others: see adopt)
    property string startKey: ""
    property var startOwn: ({ spots: [], bounds: { L: 0, R: 0 } })
    // where everything was when the drag began, and the spots it would leave if let go now
    property var startPlaced: ({})
    property bool ready: false

    // where every block that is shown is now: { key: { side, start, cells, x, width } }
    property var placed: ({})
    // how far they are drawn from the middle of their slots (see closeUp)
    property var closer: ({})
    // the bar has no room for all that is on it with the words of its buttons: those that can
    // be just their icon are (the blocks with shrinks: true)
    property bool crowded: false
    // the page's name is on two lines, to make room (before any button is just its icon)
    property bool wrapped: false
    // how much smaller the page's name is made to fit (1: not; a name with shrinks: true, see findFit)
    property real textFit: 1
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

    // a block was dropped at a new spot: to be saved for that section (all "": back to the default)
    signal changed(string key, string spots, string inside)
    // the name or the arrows were put elsewhere, for all sections: to be saved as common
    signal commonMoved(string spots)

    // ---- the arrows beside the page's name ----
    // (besideRoom, besideHeight, lettersHalf and arrowGap of the name's text item.) Where they
    // are is the same on all the pages that have them (see pages). They can be
    // dragged out from the name, both as far (see arrowBar). Buttons can then be between an
    // arrow and the name: a block is there where its slot is from bounds on. The distance is
    // kept as near to the one they were put at as the page has room for.
    // (saved as "distance:L7:R12", the distance in a bar of the normal height; "": beside it)
    property string arrowsSaved: ""
    signal arrowsMoved(string text)
    property real arrowDistance: 0
    property var bounds: ({ L: 0, R: 0 })
    // (as they were put; where not all of the pages have room with those, others: see shareArrows)
    property var wantedBounds: ({ L: 0, R: 0 })
    property var foundBounds: ({ L: 0, R: 0 })
    // Where the name (with the arrows) is on all the pages that have them: { side, start, cells, x,
    // width, spread }, null where the bar has no room for it. The buttons of a section never move
    // it: where they would need that room, they make way (see placedAround).
    property var anchor: null
    // (they are shown elsewhere than in their own spots for that)
    property bool adjusted: false
    // how far out they are on this page (in pixels), and are shown (on their way there, or dragged)
    property real spread: 0
    property real shownSpread: 0
    readonly property Item nameItem: root.blocks.find(entry => entry.centres)?.text ?? null
    readonly property bool arrowsOn: nameItem !== null && nameItem.visible && (nameItem.besideRoom ?? 0) > 0
    property bool arrowsDragged: false
    readonly property bool arrowsGliding: spreadGlide.running
    // (while they are dragged: as far out as they would be let go now)
    property real liveSpread: 0
    // (as it all was when a drag began)
    property real startSpread: 0
    property var startBounds: ({ L: 0, R: 0 })
    // (a button that is dragged: between an arrow and the name)
    property bool aimInner: false
    // (the arrows that are dragged: which blocks of the sides they have gone across)
    property var arrowPassed: ({})
    property real arrowGrab: 0
    property int arrowWay: 1
    property real arrowMost: 0
    // (the room between an arrow and a button: an arrow fits in the place of a small button)
    readonly property real arrowClear: Math.max(1, Math.min(root.gap, Math.floor((root.cell * 2 + root.gap * 3 - (root.nameItem?.besideHeight ?? 0)) / 2)))

    // They are in the same place on every page that has them: as far from the middle of the name's
    // block as the widest of those pages' names needs, with the same room for them all, and a name
    // that has no room between them is made smaller. Worked out for all the pages together: where
    // the bar of one of them has no room for that, they are nearer on all of them.
    // (those pages: [{ key, half: from the middle of its name to the end of its letters, text: how
    // wide it is laid out, both in full size, widths: { block's key: how wide it is there, 0: not
    // there }, for the blocks that are not the same on all of them }], and the one that is shown)
    property var pages: []
    property string page: ""
    // a page is being turned: they stay as they are until it is
    property bool hold: false
    // (the page whose bar is worked out just now: null the one that is shown)
    property var sim: null
    // from the middle of the name to an arrow that is not dragged out, how wide the name's block
    // is with them, and how far out they are (the distance wanted, where all pages have room)
    property real arrowBase: 0
    property real nameSpan: 0
    property real sharedSpread: 0
    // Where the name is not in the middle (it was put elsewhere, or the bar of one of the pages has
    // no room for it there: nameOut), the first slot from which all the pages have room for it
    // (-1: none), and whether the buttons that can be just their icon have to be for that.
    property real nameCell: -1
    property bool nameOut: false
    property bool iconsOnly: false
    // (what that was worked out for)
    property string sharedFor: ""
    property string sharedSize: ""
    property bool held: false

    onPagesChanged: later()
    onPageChanged: later()
    onHoldChanged: {
        if (!root.hold && root.held) {
            root.held = false
            root.later()
        }
    }

    function shareArrows() : void {
        if (!root.arrowsOn) {
            root.sharedFor = ""
            root.nameCell = -1
            root.nameOut = root.iconsOnly = false
            root.anchor = null
            return
        }
        if (root.dragging || root.arrowsDragged) {
            return
        }
        const name = root.nameItem
        const entry = root.blocks.find(entry => entry.centres)
        const pages = root.pages.length > 0 ? root.pages : [{ key: root.page, half: name.lettersHalf, text: name.fullWidth, widths: {} }]
        const others = root.blocks.filter(other => other !== entry && !other.passing && pages[0].widths[other.key] === undefined)
                                  .map(other => other.shrinks ? other.items.some(item => item.visible) : root.contentWidth(other, false))
        const size = [root.row.width, root.zoom, root.cell, root.gap, name.besideRoom].join()
        const what = JSON.stringify([size, root.textOf(root.commonSpots), root.commonBounds, root.arrowDistance, pages, others])
        if (what === root.sharedFor) {
            return
        }
        if (root.hold && root.sharedFor !== "" && root.sharedSize === size) {
            root.held = true
            return
        }
        root.sharedFor = what
        root.sharedSize = size
        root.nameCell = -1
        root.nameOut = root.iconsOnly = false
        root.anchor = null
        root.trial = root.commonSpots

        const widest = Math.ceil(Math.max(...pages.map(page => page.half)))
        const laidOut = Math.ceil(Math.max(...pages.map(page => page.text)) / 2)
        const setHalf = half => {
            root.arrowBase = half + name.arrowGap
            root.nameSpan = 2 * ((half === widest ? Math.max(widest, laidOut) : half) + name.arrowGap + name.besideHeight)
        }
        const centred = root.commonSpots.some(spot => spot.key === entry.key && spot.side === "C")
        const wanted = Math.round(root.arrowDistance * root.zoom)
        const onAll = check => {
            const result = pages.every(page => {
                root.sim = page
                return check()
            })
            root.sim = null
            return result
        }
        // how far out they are to be on all of the pages, as near to what is wanted as they all have
        // room for: { spread, bounds }, or null. With the buttons inside of them that were put
        // there, or where that can't be with more or fewer (they stay in their order).
        const common = () => {
            if (onAll(() => root.roomAt(wanted, root.commonBounds))) {
                return { spread: wanted, bounds: root.commonBounds }
            }
            const own = {}
            const others = {}
            for (const side of ["L", "R"]) {
                const cells = root.commonSpots.filter(spot => spot.side === side).map(spot => spot.cell)
                own[side] = [range(side, root.commonBounds[side])]
                others[side] = () => [Math.max(-1, ...cells) + 1].concat(cells).filter((bound, index, all) => all.indexOf(bound) === index)
                                                                 .map(bound => range(side, bound))
            }
            return nearest(own.L, own.R) ?? nearest(own.L.concat(others.L()), own.R.concat(others.R()))
        }
        const nearest = (lefts, rights) => {
            let best = null
            for (const left of lefts) {
                for (const right of rights) {
                    const least = Math.max(left.least, right.least)
                    const most = Math.min(left.most, right.most)
                    if (least > most) {
                        continue
                    }
                    const spread = Math.max(least, Math.min(most, wanted))
                    if (best === null || Math.abs(spread - wanted) < Math.abs(best.spread - wanted)) {
                        best = { spread: spread, bounds: { L: left.bound, R: right.bound } }
                    }
                }
            }
            return best
        }
        const range = (side, bound) => {
            let least = 0
            let most = Infinity
            onAll(() => {
                const own = root.spreadRange(side, bound)
                least = Math.max(least, own.least)
                most = Math.min(most, own.most)
                return least <= most
            })
            return { bound: bound, least: least, most: most }
        }
        // whether there is room on all of the pages, with that much from the middle of the name to
        // the ends of its letters; out: not in the middle of the bar, icons: those buttons that can
        // be just their icon are
        let found = null
        const fitsAt = (half, out, icons) => {
            setHalf(half)
            found = null
            root.iconsOnly = icons
            if (centred && !out && wanted > 0) {
                found = common()
                return found !== null
            }
            const cells = []
            const fits = onAll(() => {
                const result = root.placements(true, true, false, out)
                cells.push(result.placed[entry.key].start)
                return result.fits && (!centred || out || result.placed[entry.key].side === "C")
            })
            root.nameCell = fits && (out || !centred) ? Math.max(...cells) : -1
            root.nameOut = fits && out
            if (root.nameCell >= 0 && !onAll(() => {
                const result = root.placements(true, true, false, out)
                return result.fits && result.placed[entry.key].start === root.nameCell
            })) {
                // (not all of them have room for it there: where it is in the one with the least)
                root.nameCell = Math.min(...cells)
            }
            return fits
        }
        // (in the middle, the names a little smaller if need be; or else beside it; or else they are
        // made as small as they have to be)
        const small = Math.ceil(widest * root.leastFit)
        const smallest = Math.ceil(widest * root.smallestFit)
        const ways = [[small, false, false], [widest, centred, false], [widest, centred, true],
                      [smallest, false, false], [smallest, centred, true]]
        const way = ways.find(([least, out, icons]) => {
            if (fitsAt(widest, out, icons)) {
                return true
            }
            if (least === widest || !fitsAt(least, out, icons)) {
                return false
            }
            let low = least
            let high = widest
            while (high - low > 1) {
                const middle = Math.floor((low + high) / 2)
                root.nameCell = -1
                root.nameOut = false
                if (fitsAt(middle, out, icons)) {
                    low = middle
                } else {
                    high = middle
                }
            }
            root.nameCell = -1
            root.nameOut = false
            return fitsAt(low, out, icons)
        })
        if (way === undefined) {
            // (no room at all: each page as well as it can)
            setHalf(widest)
            found = null
            root.iconsOnly = false
        }
        root.foundBounds = found !== null ? found.bounds : root.commonBounds
        if (found !== null) {
            root.sharedSpread = found.spread
        } else if (wanted > 0 && (!centred || root.nameOut)) {
            // (the name is not in the middle: nothing is moved for them)
            let most = wanted
            onAll(() => {
                const placed = root.placements(true, true, false, false).placed
                most = Math.min(most, root.freeSpread(placed, placed[entry.key], false))
                return true
            })
            root.sharedSpread = most
        } else {
            root.sharedSpread = wanted
        }
        root.trial = null
        if (way !== undefined) {
            // (where the name is then, and with it the arrows: there on every page)
            const cells = root.cellsOf(entry, false, true)
            const side = centred && !root.nameOut ? "C" : root.nameOut ? "L" : root.commonSpots.find(spot => spot.key === entry.key).side
            const span = side === "C" ? Math.ceil(root.nameSpan) : cells * root.pitch - root.gap
            root.anchor = { side: side, start: side === "C" ? 0 : root.nameCell, cells: cells, width: span, spread: root.sharedSpread,
                            x: side === "C" ? Math.round((root.row.width - span) / 2) : root.slotX(side, root.nameCell, cells) }
        }
    }

    // whether the arrows can be that far out on a page, with the buttons from those slots on inside
    // of them, and those outside moved towards the edges as far as there is room
    function roomAt(spread: real, bounds: var) : bool {
        const m = root.arrowMeasures({ x: Math.round((root.row.width - root.nameSpan) / 2), width: root.nameSpan }, false)
        return spread <= m.most && root.arrangedAt(spread, root.arrowSides(root.sideRuns(), bounds, false), m, true) !== null
    }

    // the blocks of the two sides, and how many slots they take (without those shown for a while)
    function sideRuns() : var {
        const runs = { L: [], R: [] }
        for (const spot of (root.trial ?? root.spots).filter(spot => spot.side !== "C")) {
            const entry = root.block(spot.key)
            const cells = entry === undefined || entry.passing ? 0 : root.cellsOf(entry, false, true)
            if (cells > 0) {
                runs[spot.side].push({ key: spot.key, cells: cells, cell: spot.cell })
            }
        }
        return runs
    }

    // how far out the arrows can be on a page (in the middle of the bar), for the buttons of a side
    // and with those from that slot on inside of them: { least, most }; those outside of them moved
    // towards the edge as far as there is room
    function spreadRange(side: string, bound: int) : var {
        const m = root.arrowMeasures({ x: Math.round((root.row.width - root.nameSpan) / 2), width: root.nameSpan }, false)
        const sides = root.arrowSides(root.sideRuns(), { L: bound, R: bound }, false)
        const only = which => {
            const result = { L: { outer: [], inner: [] }, R: { outer: [], inner: [] } }
            result[side][which] = sides[side][which]
            return result
        }
        // (the further out, the less room for those outside of them, and the more for the others)
        const outer = only("outer")
        const inner = only("inner")
        const first = (from, to, is) => {
            while (from < to) {
                const middle = Math.floor((from + to) / 2)
                if (is(middle)) {
                    to = middle
                } else {
                    from = middle + 1
                }
            }
            return from
        }
        return { least: first(0, m.most + 1, s => root.arrangedAt(s, inner, m, true) !== null),
                 most: first(0, m.most + 1, s => root.arrangedAt(s, outer, m, true) === null) - 1 }
    }

    // the blocks of the sides (with how many slots they take), outside and inside of the arrows
    // (see arrangedAt)
    function arrowSides(runs: var, bounds: var, wrap: bool) : var {
        const sides = {}
        for (const side of ["L", "R"]) {
            sides[side] = { outer: [], inner: [] }
            let next = 0
            for (const run of runs[side]) {
                const inner = run.cell >= bounds[side]
                const start = inner ? run.cell : Math.max(run.cell, next)
                const entry = root.block(run.key)
                next = inner ? next : start + run.cells
                sides[side][inner ? "inner" : "outer"].push({ key: run.key, start: start, cells: run.cells, free: inner,
                                                              // (a button that can be just its icon: as it is counted)
                                                              width: entry.shrinks ? run.cells * root.pitch - root.gap : root.contentWidth(entry, wrap) })
            }
        }
        return sides
    }

    function arrowsText() : string {
        return root.arrowDistance > 0 ? "%1:L%2:R%3".arg(root.arrowDistance.toFixed(3)).arg(root.commonBounds.L).arg(root.commonBounds.R) : ""
    }

    function insideText() : string {
        return root.arrowDistance > 0 ? "L%1:R%2".arg(root.wantedBounds.L).arg(root.wantedBounds.R) : ""
    }

    function loadArrows() : void {
        const match = /^(\d+(?:\.\d+)?):L(\d+):R(\d+)$/.exec(root.arrowsSaved)
        root.arrowDistance = match === null ? 0 : Number(match[1])
        root.commonBounds = match === null ? { L: 0, R: 0 } : { L: Number(match[2]), R: Number(match[3]) }
    }

    // the distance wanted now, in pixels (a button that is dragged does not move them)
    function wantedSpread() : real {
        if (!root.arrowsOn || (root.dragging && root.block(root.dragKey).centres)) {
            return 0
        }
        return root.sim !== null ? 0 : root.arrowsDragged ? root.liveSpread : root.dragging ? root.startSpread : root.sharedSpread
    }

    // The measures around the name whose block is at spot: the middle (c), from there to the
    // arrow in its first place (base), its size, half the name (core), and how far out the
    // arrows can be in the bar (most).
    function arrowMeasures(spot: var, wrap: bool) : var {
        const name = root.nameItem
        const c = spot.x + spot.width / 2
        const base = root.arrowBase
        const core = Math.min(base - name.arrowGap, root.sim !== null ? root.sim.text / 2
                              : (root.naturalWidth(root.blocks.find(entry => entry.centres), name, wrap) - name.besideRoom) / 2)
        return { c: c, base: base, size: name.besideHeight, core: core,
                 most: Math.max(0, Math.floor(Math.min(c, root.row.width - c) - base - name.besideHeight)) }
    }

    // With the arrows s out: the slots of the blocks outside and inside of them, { key: start },
    // or null where they have no room. sides: { L: { outer: [], inner: [] }, R: ... }, each from
    // the edge of its side on: { key, start, cells, width, free }. Those that are not free stay
    // where they are (loose: those too move as far as they have to, in their order).
    function arrangedAt(s: real, sides: var, m: var, loose: bool) : var {
        const starts = {}
        const near = m.base + s
        const far = near + m.size
        for (const side of ["L", "R"]) {
            const edge = side === "L" ? m.c : root.row.width - m.c
            const pad = run => (run.cells * root.pitch - root.gap - run.width) / 2
            // (the last slot at which a block is no nearer to the middle than that)
            const lastAt = (run, distance) => Math.floor((edge - pad(run) - run.width - distance) / root.pitch + 0.001)
            let cap = Infinity
            for (const run of sides[side].outer.slice().reverse()) {
                const most = Math.min(cap - run.cells, lastAt(run, far + root.arrowClear))
                if (most < 0 || (run.start > most && !run.free && !loose)) {
                    return null
                }
                cap = starts[run.key] = Math.min(run.start, most)
            }
            const inner = sides[side].inner
            const firstAt = run => Math.max(0, Math.ceil((edge - pad(run) - near + root.arrowClear) / root.pitch - 0.001))
            let next = 0
            for (const run of inner) {
                starts[run.key] = Math.max(run.start, next, firstAt(run))
                next = starts[run.key] + run.cells
            }
            cap = Infinity
            for (const run of inner.slice().reverse()) {
                cap = starts[run.key] = Math.min(starts[run.key], cap - run.cells, lastAt(run, m.core + root.gap))
                if (cap < firstAt(run) || (cap !== run.start && !run.free && !loose)) {
                    return null
                }
            }
        }
        return starts
    }

    // ... as near to the wanted distance as they have room: { spread, starts }, or null
    function arrangedNear(wanted: real, sides: var, m: var) : var {
        const from = Math.max(0, Math.min(m.most, Math.round(wanted)))
        for (const loose of [false, true]) {
            for (let off = 0; off <= m.most; ++off) {
                for (const s of off === 0 ? [from] : [from - off, from + off]) {
                    const starts = s < 0 || s > m.most ? null : root.arrangedAt(s, sides, m, loose)
                    if (starts !== null) {
                        return { spread: s, starts: starts }
                    }
                }
            }
        }
        return null
    }

    // where nothing is between the arrows and the name: how far out they can be at most, clear
    // of all the blocks as they are placed
    function freeSpread(placed: var, spot: var, wrap: bool) : real {
        const m = root.arrowMeasures(spot, wrap)
        let most = m.most
        for (const key in placed) {
            const entry = root.block(key)
            if (entry.centres) {
                continue
            }
            const half = root.contentWidth(entry, wrap) / 2
            const middle = placed[key].x + placed[key].width / 2
            most = Math.min(most, Math.abs(middle - m.c) - half - root.arrowClear - m.size - m.base)
        }
        return Math.max(0, Math.floor(most))
    }

    // the slots from which on a block is inside of the arrows (at that distance), for the blocks
    // of this page as they are in spots; inner: { key: true } those that are
    function boundsFor(spots: var, inner: var, spread: real, m: var) : var {
        const result = {}
        for (const side of ["L", "R"]) {
            const edge = side === "L" ? m.c : root.row.width - m.c
            let bound = Math.max(0, Math.ceil((edge - m.base - spread - m.size / 2) / root.pitch))
            const own = spots.filter(spot => spot.side === side && root.startPlaced[spot.key] !== undefined)
            for (const spot of own.filter(spot => !inner[spot.key])) {
                bound = Math.max(bound, spot.cell + 1)
            }
            for (const spot of own.filter(spot => inner[spot.key])) {
                bound = Math.min(bound, spot.cell)
            }
            result[side] = bound
        }
        return result
    }

    function setSpread(to: real) : void {
        root.spread = to
        if (root.arrowsDragged || (spreadGlide.running && spreadGlide.to === to)) {
            return
        }
        spreadGlide.stop()
        if (root.sliding && Math.abs(root.shownSpread - to) >= 1) {
            spreadGlide.to = to
            spreadGlide.start()
        } else {
            root.shownSpread = to
        }
    }

    NumberAnimation {
        id: spreadGlide

        target: root
        property: "shownSpread"
        duration: root.slideTime
        easing.type: Easing.BezierSpline
        easing.bezierCurve: root.slideCurve
    }

    // which of the blocks shown are between the arrows and the name, as it is now: { key: true }
    function innerNow(placed: var, m: var, spread: real) : var {
        const inner = {}
        for (const key in placed) {
            const middle = placed[key].x + placed[key].width / 2
            if (placed[key].side !== "C" && Math.abs(middle - m.c) < m.base + spread + m.size / 2) {
                inner[key] = true
            }
        }
        return inner
    }

    // What a BarDragArea over an arrow drags (its key: "left" or "right"): as with the buttons,
    // but the arrow goes out from the name or back to it, and the other one as far. What it goes
    // across (its middle past a button's middle), and what the other goes across on its side,
    // slides to its other side there and then, and back when it is moved back; where they were
    // before all the time they are dragged, and nothing is saved until it is let go.
    readonly property QtObject arrowBar: QtObject {
        readonly property Item row: root.row
        readonly property real zoom: root.zoom
        readonly property bool locked: root.locked
        readonly property bool dragging: root.dragging || root.arrowsDragged

        function lockedHint(x: real, text: string) : void {
            root.lockedHint(x, text)
        }

        function begin(key: string, grabX: real) : void {
            const name = root.blocks.find(entry => entry.centres)
            const spot = root.placed[name.key]
            if (root.locked || dragging || !root.arrowsOn || spot === undefined) {
                return
            }
            spreadGlide.stop()
            root.adopt()
            root.startSpots = root.spots.slice()
            root.startBounds = root.bounds
            root.startPlaced = root.placed
            root.startSpread = root.spread
            root.liveSpread = root.spread
            root.arrowPassed = {}
            const m = root.arrowMeasures(spot, root.wrapped)
            // (where the name is not in the middle of the bar nothing is moved for them: as far
            // as they have room)
            root.arrowMost = spot.side === "C" ? m.most : root.freeSpread(root.placed, spot, root.wrapped)
            root.arrowWay = key === "left" ? -1 : 1
            root.arrowGrab = (key === "left" ? m.c - m.base - root.spread - m.size : m.c + m.base + root.spread) + grabX
            root.arrowsDragged = true
        }

        function move(x: real) : void {
            if (!root.arrowsDragged) {
                return
            }
            const spread = Math.max(0, Math.min(root.arrowMost, root.startSpread + (x - root.arrowGrab) * root.arrowWay))
            root.shownSpread = spread
            const name = root.blocks.find(entry => entry.centres)
            const spot = root.startPlaced[name.key]
            if (spot.side !== "C") {
                root.liveSpread = Math.round(spread)
                return
            }
            const m = root.arrowMeasures(spot, root.wrapped)
            const before = root.innerNow(root.startPlaced, m, root.startSpread)
            const at = m.base + spread + m.size / 2
            const blocks = []
            const passed = {}
            for (const key in root.startPlaced) {
                const own = root.startPlaced[key]
                if (own.side === "C") {
                    continue
                }
                // (gone across it, and only back once it is back past that point by swapDeadZone)
                const middle = Math.abs(own.x + own.width / 2 - m.c)
                const was = root.arrowPassed[key] === true
                passed[key] = before[key] ? at < middle + (was ? root.swapDeadZone : 0)
                                          : at > middle - (was ? root.swapDeadZone : 0)
                blocks.push({ key: key, side: own.side, middle: middle, start: own.start, cells: own.cells,
                              width: root.contentWidth(root.block(key), root.wrapped), free: passed[key] })
            }
            root.arrowPassed = passed
            if (Math.abs(spread - root.startSpread) < root.pitch && blocks.every(run => !run.free)
                && Object.keys(root.startPlaced).some(key => root.startPlaced[key].packed === true)) {
                // (closer to each other than whole slots, up to the arrow: a small move is none)
                root.liveSpread = root.startSpread
                root.preview(root.startSpots, root.startBounds)
                return
            }
            blocks.sort((a, b) => a.start - b.start)
            let inner = {}
            let found = null
            // (Where there is no room right there they go as far out as there is, or in: what the
            // arrow goes across on that way counts too, on either side.)
            for (let again = true; again;) {
                again = false
                inner = {}
                for (const run of blocks.filter(run => run.free !== (before[run.key] === true))) {
                    inner[run.key] = true
                }
                const of = (side, inside) => blocks.filter(run => run.side === side && (inner[run.key] === true) === inside)
                found = root.arrangedNear(spread, { L: { outer: of("L", false), inner: of("L", true) },
                                                    R: { outer: of("R", false), inner: of("R", true) } }, m)
                if (found !== null) {
                    const there = m.base + found.spread + m.size / 2
                    for (const run of blocks.filter(run => !run.free && (before[run.key] ? there < run.middle : there > run.middle))) {
                        run.free = again = true
                    }
                }
            }
            if (found === null) {
                root.liveSpread = root.startSpread
                root.preview(root.startSpots, root.startBounds)
                return
            }
            root.liveSpread = found.spread
            // (only what moves gets another slot; but where the slots as they were saved are not
            // in the order they are shown in, all of that side the ones they are in)
            let spots = root.startSpots.map(spot => ({ key: spot.key, side: spot.side, cell: spot.cell }))
            for (const side of ["L", "R"]) {
                const own = spots.filter(spot => spot.side === side && root.startPlaced[spot.key] !== undefined)
                for (const spot of own) {
                    if (found.starts[spot.key] !== root.startPlaced[spot.key].start) {
                        spot.cell = found.starts[spot.key]
                    }
                }
                const outermost = Math.min(...own.filter(spot => inner[spot.key]).map(spot => spot.cell))
                if (own.some(spot => !inner[spot.key] && spot.cell >= outermost)) {
                    own.forEach(spot => spot.cell = found.starts[spot.key])
                }
            }
            const bySide = side => spots.map((spot, index) => ({ spot: spot, index: index })).filter(entry => entry.spot.side === side)
                                        .sort((a, b) => a.spot.cell - b.spot.cell || a.index - b.index).map(entry => entry.spot)
            spots = bySide("C").concat(bySide("L"), bySide("R"))
            if (spots.every(spot => root.startSpots.find(other => other.key === spot.key).cell === spot.cell)) {
                spots = root.startSpots
            }
            root.preview(spots, root.boundsFor(spots, inner, found.spread, m))
        }

        function end() : void {
            if (!root.arrowsDragged) {
                return
            }
            const spots = root.textOf(root.startSpots)
            if (root.liveSpread !== root.startSpread || root.spotsText !== spots) {
                root.arrowDistance = root.liveSpread / root.zoom
                root.wantedBounds = root.commonBounds = root.bounds
                root.commonSpots = root.spots
            } else {
                root.spots = root.startOwn.spots
                root.bounds = root.startOwn.bounds
            }
            const moved = root.commonSpots === root.spots
            // (they glide to where they go, if that is not where they were let go)
            root.sliding = true
            slideEnd.restart()
            root.arrowsDragged = false
            root.relayout()
            if (moved) {
                // (the other sections keep theirs)
                root.save(root.startKey, root.savedText(root.spots), root.insideText(), true, root.arrowsText())
            }
        }

        function cancel() : void {
            if (!root.arrowsDragged) {
                return
            }
            root.sliding = true
            slideEnd.restart()
            root.arrowsDragged = false
            root.spots = root.startOwn.spots
            root.bounds = root.startOwn.bounds
            root.relayout()
        }
    }

    // back beside the name
    function resetArrows() : void {
        root.sliding = true
        slideEnd.restart()
        root.arrowDistance = 0
        root.arrowsMoved("")
        // (where they are until they are moved: arrowsSaved is that now)
        root.loadArrows()
        root.load()
        root.relayout()
    }

    function block(key: string) : var {
        return root.blocks.find(entry => entry.key === key)
    }

    function textOf(spots: var) : string {
        return spots.map(spot => "%1:%2%3".arg(spot.key).arg(spot.side).arg(spot.cell)).join(",")
    }

    // ... with the hugs, as it is saved
    function savedText(spots: var) : string {
        return spots.map(spot => "%1:%2%3%4".arg(spot.key).arg(spot.side).arg(spot.cell)
                                            .arg(spot.side === "R" ? root.hugs[spot.key] ?? "" : "")).join(",")
    }

    function hugsOf(text: string) : var {
        const found = {}
        for (const part of text.split(",")) {
            const match = /^(.+):R\d+([<>])$/.exec(part.trim())
            if (match !== null) {
                found[match[1]] = match[2]
            }
        }
        return found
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
            const match = /^(.+):([LRC])(\d+)[<>]?$/.exec(part.trim())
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
            const beside = root.block(key).beside
            const side = (beside && spots.find(spot => spot.key === beside && spot.side !== "C") || byDefault.find(spot => spot.key === key)).side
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

    // the spots of a layout ({ slots, older, order })
    function spotsOf(layout: var) : var {
        if (layout.slots) {
            return root.parseSpots(layout.slots, 1)
        }
        // (each of those slots is two of these: everything stays where it was)
        return layout.older ? root.parseSpots(layout.older, 2) : root.measured(layout.order ?? "")
    }

    // ... of an order ("": the default one), measured once: the same on every page after that
    function measured(order: string) : var {
        if (root.measuredOrders[order] === undefined) {
            const spots = root.fromOrder(root.parseOrder(order))
            if (root.row === null || root.row.width <= 0 || root.cell <= 0) {
                root.measurePending = true
                return spots
            }
            root.trial = spots
            root.measuredOrders[order] = root.fixedSpots(spots, root.placements(true, false, false, false).placed)
            root.trial = null
        }
        return root.measuredOrders[order]
    }

    // the spots with the page's name where it is in all the sections
    function withName(spots: var) : var {
        const key = root.blocks.find(entry => entry.centres)?.key ?? ""
        const there = root.commonSpots.find(spot => spot.key === key)
        const own = spots.find(spot => spot.key === key)
        if (there === undefined || (own !== undefined && own.side === there.side && own.cell === there.cell)) {
            return spots
        }
        const result = spots.filter(spot => spot.key !== key)
        let at = there.side === "C" ? 0 : result.findIndex(spot => spot.side === there.side && spot.cell >= there.cell)
        if (at < 0) {
            const last = result.map(spot => spot.side).lastIndexOf(there.side)
            at = last < 0 ? (there.side === "L" ? 0 : result.length) : last + 1
        }
        result.splice(at, 0, there)
        return result
    }

    function loadCommon() : void {
        root.commonText = JSON.stringify(root.common)
        root.commonSpots = root.spotsOf(root.common)
        root.loadArrows()
    }

    function load() : void {
        root.ownKey = root.own.key
        root.ownText = JSON.stringify(root.own)
        root.hugs = root.hugsOf(root.own.slots ?? "")
        const spots = root.spotsOf(root.own)
        root.spots = root.own.key !== "" ? root.withName(spots) : spots
        const inside = /^L(\d+):R(\d+)$/.exec(root.own.inside ?? "")
        root.wantedBounds = inside === null ? root.commonBounds : { L: Number(inside[1]), R: Number(inside[2]) }
        root.bounds = root.wantedBounds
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
        return entry.items.filter(item => (item.visible || entry.kept === true) && root.naturalWidth(entry, item, wrap) > 0)
    }

    function naturalWidth(entry: var, item: Item, wrap: bool) : real {
        if (item !== entry.text) {
            // (one that can be made narrower: as wide as it is else)
            return item.naturalWidth ?? item.width
        }
        if (item.twoLines === undefined) {
            return item.implicitWidth
        }
        // (with what is beside it: the arrows to the other sections)
        const beside = item.besideRoom ?? 0
        if (item.shrinks && root.textFit < 1) {
            // (a little more than that: a smaller font is not exactly as much narrower)
            return Math.ceil(item.fullWidth * root.textFit * 1.01) + 2 + beside
        }
        if (item.shrinks) {
            return Math.ceil(item.fullWidth) + beside
        }
        return Math.ceil(wrap && item.twoLines.at > 0 ? item.twoLines.width : item.oneLineWidth) + beside
    }

    function contentWidth(entry: var, wrap: bool) : real {
        if (entry.centres && root.arrowsOn) {
            return root.nameSpan
        }
        if (root.sim !== null && root.sim.widths[entry.key] !== undefined) {
            return root.sim.widths[entry.key]
        }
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
            return root.iconsOnly ? 2 : 4
        }
        if (root.tight && !(entry.centres && root.arrowsOn)) {
            return Math.max(1, Math.ceil((width + root.gap) / root.pitch - 0.01))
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
    // With the arrows on the page the name stays at its anchor, whatever the others do.
    function placements(steady: bool, full: bool, wrap: bool, uncentred: bool) : var {
        const result = root.placedFreely(steady, full, wrap, uncentred)
        if (uncentred || !root.arrowsOn || root.anchor === null || root.trial !== null || root.arrowsDragged
            || (root.dragging && root.block(root.dragKey).centres)) {
            return result
        }
        const spot = result.placed[root.blocks.find(entry => entry.centres).key]
        if (spot === undefined || (spot.side === root.anchor.side && Math.abs(spot.x - root.anchor.x) < 1
                                   && (result.spread ?? Math.min(root.anchor.spread, root.freeSpread(result.placed, spot, wrap))) === root.anchor.spread)) {
            return result
        }
        return root.placedAround(steady, full, wrap) ?? (full ? Object.assign(result, { fits: false }) : root.placedOver(steady, wrap))
    }

    // The others around the name and the arrows at their anchor, for a section whose own spots
    // would need that room: pushed towards their edge; where that is not room enough, across the
    // arrow; and (not with full, where the buttons can still be made smaller) the ones nearest to
    // the name to the other end of the bar. Nothing of that is saved. null: no room.
    function placedAround(steady: bool, full: bool, wrap: bool) : var {
        return root.placedWith(steady, full, wrap, false) ?? root.placedWith(steady, full, wrap, true)
    }

    // No room even so: the name and the arrows stay, those from the left edge as far as they fit
    // there, and the rest one after the other from the arrow at the right on, past the end of the bar.
    function placedOver(steady: bool, wrap: bool) : var {
        const anchor = root.anchor
        const m = root.arrowMeasures(anchor, wrap)
        const shown = side => root.spots.map((spot, index) => ({ key: spot.key, side: spot.side, cell: spot.cell, index: index, entry: root.block(spot.key) }))
            .filter(run => run.side === side && run.entry !== undefined && !run.entry.centres && !(steady && run.entry.passing)
                           && root.cellsOf(run.entry, wrap, false) > 0)
            .sort((a, b) => a.cell - b.cell || a.index - b.index)
        const placed = {}
        const rest = []
        let x = 0
        for (const run of shown("L")) {
            const width = root.contentWidth(run.entry, wrap)
            const cells = Math.ceil((width + root.gap) / root.pitch - 0.01)
            if (rest.length > 0 || x + width > m.c - m.base - anchor.spread - m.size - root.arrowClear) {
                rest.push(run)
                continue
            }
            placed[run.key] = { side: "L", start: Math.round(x / root.pitch), cells: cells, x: x, width: width }
            x += width + root.gap
        }
        x = Math.round(m.c + m.base + anchor.spread + m.size + root.arrowClear)
        for (const run of rest.concat(shown("R").reverse())) {
            const width = root.contentWidth(run.entry, wrap)
            placed[run.key] = { side: "R", start: Math.max(0, Math.round((root.row.width - x - width) / root.pitch)),
                                cells: Math.ceil((width + root.gap) / root.pitch - 0.01), x: x, width: width }
            x += width + root.gap
        }
        placed[root.blocks.find(entry => entry.centres).key] = { side: anchor.side, start: anchor.start, cells: anchor.cells, x: anchor.x, width: anchor.width }
        return { placed: placed, fits: x - root.gap <= root.row.width, spread: anchor.spread, around: true }
    }

    // The blocks at the right end (keys: from the edge on) one gap apart by their own widths, as far
    // as reach from the edge: { key: { x, width } }, or null where that is not room enough.
    function packedRight(keys: var, reach: real, wrap: bool) : var {
        const widths = keys.map(key => root.contentWidth(root.block(key), wrap))
        const lack = Math.max(0, Math.ceil(widths.reduce((total, width) => total + width + root.gap, -root.gap) - reach))
        const giver = root.gives !== null ? keys.indexOf(root.gives.key) : -1
        if (lack > (giver < 0 ? 0 : root.gives.most)) {
            return null
        }
        const found = {}
        let end = root.row.width
        keys.forEach((key, index) => {
            const width = widths[index] - (index === giver ? lack : 0)
            found[key] = { x: end - width, width: width }
            end -= width + root.gap
        })
        return found
    }

    // (tight: each with no more slots than it needs, not in whole small-button widths)
    function placedWith(steady: bool, full: bool, wrap: bool, tight: bool) : var {
        const anchor = root.anchor
        const m = root.arrowMeasures(anchor, wrap)
        const lists = { L: [], R: [] }
        for (const spot of root.spots) {
            const entry = root.block(spot.key)
            const cells = entry === undefined || entry.centres || (steady && entry.passing) ? 0
                        : !tight ? root.cellsOf(entry, wrap, full)
                        : Math.min(root.cellsOf(entry, wrap, full), Math.ceil((root.contentWidth(entry, wrap) + root.gap) / root.pitch - 0.01))
            if (cells === 0) {
                continue
            }
            // (a name that is not in the middle can have those of either end at both its sides)
            const span = cells * root.pitch - root.gap
            const x = root.slotX(spot.side, spot.cell, cells)
            const over = anchor.side !== "C" && (spot.side === "L" ? x + span / 2 > m.c : x + span / 2 < m.c)
            const side = over ? (spot.side === "L" ? "R" : "L") : spot.side
            const cell = !over ? spot.cell : Math.max(0, Math.round((side === "L" ? x : root.row.width - x - span) / root.pitch))
            lists[side].push({ key: spot.key, cells: cells, cell: cell, index: lists.L.length + lists.R.length })
        }
        // (at the same slot in their order: sort does not keep that by itself)
        const inOrder = (a, b) => a.cell - b.cell || a.index - b.index
        let packed = {}
        const fit = (side, blocks) => {
            if (side === "R") {
                packed = {}
            }
            // (each right after the one before it where that is longer, so that an arrow can be
            // between any two of them)
            const sorted = blocks.slice().sort(inOrder)
            const own = anchor.side === "C" && anchor.spread > 0 ? sorted.filter(run => run.cell < root.bounds[side]).length : sorted.length
            let next = 0
            const list = sorted.map(run => {
                const cell = Math.max(run.cell, next)
                next = cell + run.cells
                return { key: run.key, cells: run.cells, cell: cell }
            })
            // (how many of them are outside of the arrow: as it is, or as near to that as there is room)
            for (let off = 0; off <= list.length; ++off) {
                for (const outside of off === 0 ? [own] : [own - off, own + off]) {
                    if (outside < 0 || outside > list.length || (anchor.spread <= 0 && outside < list.length)) {
                        continue
                    }
                    const bound = outside < list.length ? list[outside].cell : next
                    const runs = { L: [], R: [] }
                    runs[side] = list
                    const starts = root.arrangedAt(anchor.spread, root.arrowSides(runs, { L: bound, R: bound }, wrap), m, true)
                    if (starts !== null) {
                        return starts
                    }
                }
                if (off === 0 && side === "R" && anchor.side === "C" && root.snugKeys.length > 0) {
                    // (no room for them in whole slots: closer, before one has to go across the arrow;
                    // what is shown only for a while does that first)
                    const reach = root.row.width - m.c - m.base - anchor.spread - m.size - root.arrowClear
                    const passing = run => root.block(run.key).passing === true
                    for (const all of list.some(passing) && anchor.spread > 0 ? [true, false] : [true]) {
                        const outer = list.filter((run, index) => index < own && (all || !passing(run)))
                        const found = root.packedRight(outer.map(run => run.key), reach, wrap)
                        if (found === null) {
                            continue
                        }
                        const runs = { L: [], R: list.filter(run => !outer.includes(run)) }
                        const starts = root.arrangedAt(anchor.spread, root.arrowSides(runs, { L: 0, R: 0 }, wrap), m, true)
                        if (starts !== null) {
                            outer.forEach(run => starts[run.key] = run.cell)
                            packed = found
                            return starts
                        }
                    }
                }
            }
            return null
        }
        let left = fit("L", lists.L)
        let right = fit("R", lists.R)
        if (left === null || right === null) {
            if (full) {
                return null
            }
            // (as few as possible to the other end, those nearest to the name first)
            const near = lists.L.map(run => ({ run: run, side: "L" })).concat(lists.R.map(run => ({ run: run, side: "R" })))
                                .sort((a, b) => b.run.cell - a.run.cell || b.run.index - a.run.index)
            const tryMoving = (count, from, moved) => {
                if (count === 0) {
                    const now = { L: lists.L.slice(), R: lists.R.slice() }
                    for (const entry of moved) {
                        const other = entry.side === "L" ? "R" : "L"
                        now[entry.side] = now[entry.side].filter(run => run !== entry.run)
                        now[other].push(Object.assign({}, entry.run, { cell: Math.max(0, ...now[other].map(run => run.cell + run.cells)) }))
                    }
                    left = fit("L", now.L)
                    right = left === null ? null : fit("R", now.R)
                    if (right === null) {
                        return false
                    }
                    lists.L = now.L
                    lists.R = now.R
                    return true
                }
                for (let i = from; i <= near.length - count; ++i) {
                    if (tryMoving(count - 1, i + 1, moved.concat([near[i]]))) {
                        return true
                    }
                }
                return false
            }
            let found = false
            for (let count = 1; count <= Math.min(3, near.length) && !found; ++count) {
                found = tryMoving(count, 0, [])
            }
            if (!found) {
                return null
            }
        }
        const placed = {}
        for (const side of ["L", "R"]) {
            const starts = side === "L" ? left : right
            for (const run of lists[side]) {
                placed[run.key] = { side: side, start: starts[run.key], cells: run.cells, x: root.slotX(side, starts[run.key], run.cells),
                                    width: run.cells * root.pitch - root.gap }
                if (side === "R" && packed[run.key] !== undefined) {
                    Object.assign(placed[run.key], packed[run.key], { packed: true })
                }
            }
        }
        placed[root.blocks.find(entry => entry.centres).key] = { side: anchor.side, start: anchor.start, cells: anchor.cells, x: anchor.x, width: anchor.width }
        return { placed: placed, fits: true, spread: anchor.spread, around: true }
    }

    function placedFreely(steady: bool, full: bool, wrap: bool, uncentred: bool) : var {
        const shared = root.arrowsOn && !root.dragging
        if (shared && root.nameOut) {
            uncentred = true
        }
        const placed = {}
        const width = root.row.width
        const runs = { L: [], R: [] }
        let centre = null
        const all = root.trial ?? root.spots
        let spots = all
        if (uncentred) {
            spots = spots.filter(spot => spot.side !== "C")
            for (const spot of all.filter(spot => spot.side === "C")) {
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
                const start = Math.max(spot.cell, next, shared && entry.centres ? root.nameCell : 0)
                next = start + cells
                runs[side].push({ key: spot.key, start: start, cells: cells, cell: spot.cell })
            }
        }
        // (the arrows are out from the name: the others make way for them where they are)
        const wanted = centre !== null ? root.wantedSpread() : 0
        if (wanted > 0) {
            const sides = root.arrowSides(runs, root.bounds, wrap)
            const m = root.arrowMeasures(centre, wrap)
            const there = root.arrangedAt(wanted, sides, m, true)
            const found = there !== null ? { spread: wanted, starts: there } : root.arrangedNear(wanted, sides, m)
            if (found !== null) {
                for (const side of ["L", "R"]) {
                    for (const run of sides[side].outer.concat(sides[side].inner)) {
                        const start = found.starts[run.key]
                        placed[run.key] = { side: side, start: start, cells: run.cells, x: root.slotX(side, start, run.cells),
                                            width: run.cells * root.pitch - root.gap }
                    }
                }
                placed[centre.key] = { side: "C", start: 0, cells: centre.cells, x: centre.x, width: centre.width }
                return { placed: placed, fits: true, spread: found.spread }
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
        // (a name that can be made smaller to fit, see findFit, or that has arrows beside it, may
        // go over the empty rest of the slots of the button next to it, up to the gap from the
        // button itself)
        function spare(run) {
            const entry = run.length > 0 ? root.block(run[run.length - 1].key) : undefined
            const name = centre !== null ? root.block(centre.key).text : undefined
            if (!name || entry === undefined || entry.shrinks || root.hugs[entry.key] !== undefined || (name.shrinks !== true && !(name.besideRoom > 0))) {
                return 0
            }
            return Math.max(0, Math.floor((run[run.length - 1].cells * root.pitch - root.gap - root.contentWidth(entry, wrap)) / 2))
        }
        const forward = { L: runs.L.map(run => run.start), R: runs.R.map(run => run.start) }
        let fits = true
        if (centre !== null) {
            // (from the right edge: as far as the name's right end)
            fits = clamp(runs.R, Math.floor((width - centre.x - centre.width + spare(runs.R)) / root.pitch + 0.01))
        }
        let rightStart = width + root.gap
        for (const run of runs.R) {
            rightStart = Math.min(rightStart, root.slotX("R", run.start, run.cells))
        }
        // (the slots from the left edge that end before those, and before the name)
        const leftLimit = centre === null ? rightStart : Math.min(rightStart, centre.x + spare(runs.L))
        const fitsR = fits
        fits = clamp(runs.L, Math.floor((leftLimit + 0.01) / root.pitch)) && fits
        if (shared && root.nameCell >= 0 && runs.L.some(run => root.block(run.key).centres && run.start < root.nameCell)) {
            // (the name is to stay where it is: those at the right make room for it first)
            fits = false
        }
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
            fits = clamp(runs.L, Math.floor(((centre === null ? rightStart : Math.min(rightStart, centre.x + spare(runs.L))) + 0.01) / root.pitch))
        }
        if (!fits && centre !== null) {
            return root.placedFreely(steady, full, wrap, true)
        }
        let push = 0
        if (!fits) {
            // (no room for both ends: as they were, and those at the right move along)
            // (tight: with no slots left empty before them)
            for (const run of root.tight ? [runs.L, runs.R] : []) {
                run.reduce((next, one) => (one.start = next) + one.cells, 0)
            }
            if (!root.tight) {
                runs.L.forEach((run, i) => run.start = forward.L[i])
                runs.R.forEach((run, i) => run.start = forward.R[i])
            }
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

    // How much smaller a name that can be (shrinks) is made, so that it fits: 1 where it does in
    // its full size, else the largest at which it does, still in the middle if that is its place
    // (with the words of the buttons; never much smaller than names are in a bar of the normal
    // height: what has no room even then, as below).
    readonly property real leastFit: Math.ceil(200 * Math.max(0.35, Math.min(1, 0.8 / root.zoom))) / 200
    // (between the arrows, where there is no other way)
    readonly property real smallestFit: 0.5 / root.zoom
    function findFit() : real {
        if (root.arrowsOn) {
            // (between the arrows, which stay where they are)
            const name = root.nameItem
            const own = root.pages.find(page => page.key === root.page)
            const half = own?.half ?? name.lettersHalf / (name.fit ?? 1)
            let room = root.arrowBase - name.arrowGap
            if (own === undefined && !root.spots.some(spot => spot.side !== "C" && spot.cell >= root.bounds[spot.side]
                                                              && root.block(spot.key) !== undefined && root.contentWidth(root.block(spot.key), false) > 0)) {
                // (a name that is none of those pages': with no button inside of the arrows, up to where they are)
                room = Math.max(room, Math.min(room + (root.arrowsDragged ? root.liveSpread : root.sharedSpread), root.nameSpan / 2))
            }
            return half <= room ? 1 : Math.max(0.05, Math.floor(200 * room / half - 1) / 200)
        }
        const entry = root.blocks.find(block => block.text && block.text.visible && block.text.shrinks === true)
        if (entry === undefined) {
            return 1
        }
        const least = Math.round(200 * root.leastFit)
        const centred = root.spots.some(spot => spot.key === entry.key && spot.side === "C")
        for (const inMiddle of centred ? [true, false] : [false]) {
            const fitsAt = fit => {
                root.textFit = fit
                const result = root.placements(true, true, false, false)
                return result.fits && (!inMiddle || result.placed[entry.key].side === "C")
            }
            if (fitsAt(1)) {
                return 1
            }
            if (fitsAt(least / 200)) {
                let low = least
                let high = 200
                while (high - low > 1) {
                    const middle = Math.floor((low + high) / 2)
                    if (fitsAt(middle / 200)) {
                        low = middle
                    } else {
                        high = middle
                    }
                }
                return low / 200
            }
        }
        return least / 200
    }

    // Puts every block that is shown in its slots.
    function relayout() : void {
        if (root.row === null || root.cell <= 0) {
            return
        }
        if (root.row.width > 0) {
            // (the default order as slots: on the page the app opens on)
            root.measured("")
            if (root.measurePending && !root.dragging && !root.arrowsDragged) {
                root.measurePending = false
                root.loadCommon()
                root.load()
            }
        }
        root.shareArrows()
        if (root.arrowsOn && !root.dragging && !root.arrowsDragged) {
            // (as in common: with what was found for that)
            const same = root.wantedBounds.L === root.commonBounds.L && root.wantedBounds.R === root.commonBounds.R
                         && root.spotsText === root.textOf(root.commonSpots)
            root.bounds = same ? root.foundBounds : root.wantedBounds
        }
        root.textFit = root.findFit()
        for (const entry of root.blocks) {
            if (entry.text && entry.text.fit !== undefined) {
                entry.text.fit = root.textFit
            }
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
        crowded = crowded || root.iconsOnly
        root.wrapped = wrap
        root.crowded = crowded
        for (const entry of root.blocks) {
            if (entry.text && entry.text.twoLines !== undefined) {
                entry.text.splitAt = wrap ? entry.text.twoLines.at : -1
            }
        }
        let result = root.placements(false, false, wrap, false)
        if (!result.fits && result.around !== true) {
            root.tight = true
            result = root.placements(false, false, wrap, false)
            root.tight = false
        }
        const placed = result.placed
        root.adjusted = result.around === true
        const nameKey = root.blocks.find(entry => entry.centres)?.key ?? ""
        root.setSpread(placed[nameKey] === undefined ? 0
                       : result.spread ?? Math.min(root.wantedSpread(), root.freeSpread(placed, placed[nameKey], wrap)))
        root.closer = root.closeUp(placed, wrap, root.spread)
        const giver = placed[root.gives?.key ?? ""]
        root.given = giver?.packed === true ? root.contentWidth(root.block(root.gives.key), wrap) - giver.width : 0
        for (const key in placed) {
            const entry = root.block(key)
            const spot = placed[key]
            if (entry.text) {
                entry.text.width = spot.width
            }
            const items = root.shownItems(entry, wrap)
            let x = spot.packed === true ? spot.x
                  : spot.x + Math.round((spot.width - root.contentWidth(entry, wrap)) / 2) - (root.closer[key] ?? 0)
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

    // How far each block at the left end is drawn from the middle of its slots, towards the edge:
    // { key: pixels }. Blocks whose slots are next to each other are one gap apart, also where
    // one does not fill its slots. An empty slot between two of them stays, and so do the slots
    // themselves: what is dragged, saved and kept clear of goes by those.
    function closeUp(placed: var, wrap: bool, spread: real) : var {
        const result = {}
        const centre = root.arrowsOn ? placed[root.blocks.find(entry => entry.centres).key] : undefined
        const inner = centre !== undefined && centre.side === "C" ? root.innerNow(placed, root.arrowMeasures(centre, wrap), spread) : {}
        const m = centre !== undefined ? root.arrowMeasures(centre, wrap) : null
        const arrowEnd = m !== null ? Math.ceil(m.c - m.base - spread + root.arrowClear) : 0
        let last = ""
        let end = 0
        for (const key of Object.keys(placed).filter(key => placed[key].side === "L").sort((a, b) => placed[a].start - placed[b].start)) {
            const entry = root.block(key)
            const spot = placed[key]
            if (entry.text) {
                last = ""
                continue
            }
            const width = root.contentWidth(entry, wrap)
            const x = spot.x + Math.round((spot.width - width) / 2)
            // (an arrow can be between the two)
            const next = last !== "" && placed[last].start + placed[last].cells === spot.start && inner[last] === inner[key]
            // (one that is wider than its slots starts with them; what is after it keeps clear of it)
            // (and so does one that belongs beside another, or has an item with atStart)
            const atStart = entry.beside !== undefined || entry.items.some(item => item.atStart === true)
            // (between the arrow and the name: clear of that arrow)
            const clear = inner[key] ? Math.min(x, arrowEnd) : 0
            result[key] = next ? x - end - root.gap : x - Math.max(atStart ? spot.x : x, spot.x, clear, last !== "" ? end + root.gap : 0)
            end = x - result[key] + width
            last = key
        }
        const at = {}
        for (const key in root.hugs) {
            if (placed[key]?.side === "R" && placed[key].packed !== true) {
                result[key] = root.middleX(key, placed, wrap) - root.hugX(key, placed, wrap, inner, root.hugs, at)
            }
        }
        return result
    }

    // where a block starts in the middle of its slots
    function middleX(key: string, placed: var, wrap: bool) : real {
        return placed[key].x + Math.round((placed[key].width - root.contentWidth(root.block(key), wrap)) / 2)
    }

    // ... and where a block at the right end starts with those hugs (at: those found already)
    function hugX(key: string, placed: var, wrap: bool, inner: var, hugs: var, at: var) : real {
        if (at[key] !== undefined) {
            return at[key]
        }
        // (two that are to be beside each other: the first one stays, the other one comes to it)
        at[key] = root.middleX(key, placed, wrap)
        const own = placed[key]
        const hug = hugs[key]
        if (hug === undefined) {
            return at[key]
        }
        // (the one in the slots right beside its own, with no arrow between them)
        const beside = Object.keys(placed).find(other => placed[other].side === "R" && inner[other] === inner[key]
                                                         && (hug === "<" ? placed[other].start === own.start + own.cells
                                                                         : placed[other].start + placed[other].cells === own.start))
        const width = root.contentWidth(root.block(key), wrap)
        if (beside !== undefined) {
            const x = root.hugX(beside, placed, wrap, inner, hugs, at)
            at[key] = hug === "<" ? x + root.contentWidth(root.block(beside), wrap) + root.gap : x - root.gap - width
        } else if (!root.arrowsOn) {
            // (a page without that one: where it is with it)
            at[key] = hug === "<" ? own.x : own.x + own.width - width
        }
        return at[key]
    }

    // The dragged block, its middle (of its slots) at centre: pushed up against the one beside it
    // it is one gap from it, else in the middle of its slots.
    function hugDragged(centre: real) : void {
        const key = root.dragKey
        const own = root.placed[key]
        const hugs = Object.assign({}, root.startHugs)
        delete hugs[key]
        if (own?.packed === true) {
            // (they are all beside each other: so too where the bar has more room)
            const keys = Object.keys(root.placed).filter(other => root.placed[other].packed === true && root.snugKeys.includes(other))
                               .sort((a, b) => root.placed[a].start - root.placed[b].start)
            keys.forEach((other, index) => {
                delete hugs[other]
                if (index > 0) {
                    hugs[other] = ">"
                }
            })
        } else if (own !== undefined && own.side === "R" && root.snugKeys.includes(key)) {
            const name = root.arrowsOn ? root.placed[root.blocks.find(entry => entry.centres).key] : undefined
            const inner = name !== undefined && name.side === "C" ? root.innerNow(root.placed, root.arrowMeasures(name, root.wrapped), root.spread) : {}
            const off = centre - own.x - own.width / 2
            const hug = off < 0 ? "<" : ">"
            const tried = Object.assign({}, hugs, { [key]: hug })
            // (how far that is from the middle of its slots; from half of the way on it is there,
            // and only goes back a little before that)
            const way = Math.abs(root.hugX(key, root.placed, root.wrapped, inner, tried, {}) - root.middleX(key, root.placed, root.wrapped))
            if (way >= 1 && Math.abs(off) > way / 2 - (root.hugs[key] === hug ? Math.min(way / 4, 3 * root.zoom) : 0)) {
                hugs[key] = hug
            }
        }
        if (root.snugKeys.some(other => hugs[other] !== root.hugs[other])) {
            root.sliding = true
            slideEnd.restart()
            root.hugs = hugs
            root.relayout()
        }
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
        let taken = Object.keys(placed).filter(key => key !== root.dragKey).map(key => placed[key])
        const zones = root.dragZones()
        if (zones !== null) {
            // (the arrows are out from the name: those, and the name without the room beside it)
            const m = zones.m
            const near = m.base + root.startSpread - root.arrowClear
            const wide = m.size + root.arrowClear * 2
            taken = taken.filter(spot => spot.side !== "C").concat([
                { x: m.c - m.core - root.gap, width: (m.core + root.gap) * 2 },
                { x: m.c - near - wide, width: wide }, { x: m.c + near, width: wide }])
        }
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

    // A drag begins: what is dragged starts from where the buttons are shown, also where that is
    // not in their own spots (see placedAround; those are kept, for when nothing is moved).
    function adopt() : void {
        root.startKey = root.own.key
        root.startOwn = { spots: root.spots, bounds: root.bounds }
        root.startPlaced = root.placed
        const name = root.blocks.find(entry => entry.centres)?.key ?? ""
        if (!root.adjusted || root.placed[name] === undefined) {
            return
        }
        const spots = root.spots.map(spot => {
            const there = spot.key === name ? undefined : root.placed[spot.key]
            return there === undefined ? spot : { key: spot.key, side: there.side, cell: there.start }
        })
        const bySide = side => spots.map((spot, index) => ({ spot: spot, index: index })).filter(entry => entry.spot.side === side)
                                    .sort((a, b) => a.spot.cell - b.spot.cell || a.index - b.index).map(entry => entry.spot)
        root.spots = bySide("C").concat(bySide("L"), bySide("R"))
        const m = root.arrowMeasures(root.placed[name], root.wrapped)
        root.bounds = root.boundsFor(root.spots, root.innerNow(root.placed, m, root.spread), root.spread, m)
    }

    function begin(key: string, grabX: real) : void {
        if (root.locked || root.dragging || root.arrowsDragged || root.block(key) === undefined || root.placed[key] === undefined) {
            return
        }
        land.stop()
        root.adopt()
        root.startSpots = root.spots.slice()
        root.startBounds = root.bounds
        root.startHugs = root.hugs
        root.startSpread = root.spread
        root.grabX = grabX
        root.landing = false
        root.dragKey = key
        if (root.block(key).centres && root.arrowsOn && root.arrowDistance > 0) {
            // (the name is dragged with its arrows beside it; they go out again where it is put)
            root.sliding = true
            slideEnd.restart()
            root.relayout()
        }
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
        // (the arrows are out from the name: between the edge and the arrow, or the arrow and the
        // name, each for itself)
        const zones = root.dragZones()
        let first = 0
        if (zones !== null) {
            const m = zones.m
            const edge = side === "L" ? m.c : width - m.c
            const own = root.contentWidth(root.block(root.dragKey), root.wrapped)
            const pad = (cells * root.pitch - root.gap - own) / 2
            const last = distance => Math.floor((edge - pad - own - distance) / root.pitch + 0.001) + cells
            if (root.aimInner) {
                first = Math.max(0, Math.ceil((edge - pad - m.base - root.startSpread + root.arrowClear) / root.pitch - 0.001))
                cap = last(m.core + root.gap)
            } else {
                cap = last(m.base + root.startSpread + m.size + root.arrowClear)
            }
        }
        const inZone = key => zones === null || (zones.inner[key] === true) === root.aimInner
        const others = Object.keys(placed).filter(key => key !== root.dragKey && placed[key].side === side && inZone(key))
                             .map(key => ({ key: key, start: placed[key].start, cells: placed[key].cells,
                                            gone: root.passed[key].rel !== root.passed[key].base,
                                            before: root.passed[key].rel === "B" }))
        // (between those that stay)
        let low = first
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
        // (no room for it in whole slots outside of the arrow: all of them closer there, see packedRight)
        const closer = () => {
            if (zones === null || side !== "R" || root.aimInner || !root.snugKeys.includes(root.dragKey)) {
                return null
            }
            const sorted = others.filter(other => !root.block(other.key).passing).sort((a, b) => a.start - b.start)
            const runs = sorted.filter(other => other.before).concat([{ key: root.dragKey, cells: cells }], sorted.filter(other => !other.before))
            const m = zones.m
            const found = root.packedRight(runs.map(run => run.key), width - m.c - m.base - root.startSpread - m.size - root.arrowClear, root.wrapped)
            if (found === null) {
                return null
            }
            const starts = {}
            runs.reduce((next, run) => (starts[run.key] = next) + run.cells, 0)
            return Object.assign(root.spotsWith(side, starts), { x: found[root.dragKey].x, width: found[root.dragKey].width })
        }
        if (low + goneBefore + cells + goneAfter > high) {
            return closer()
        }
        const starts = {}
        const origin = placed[root.dragKey]
        if (origin.side === side && inZone(root.dragKey)) {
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
                return closer()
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
        starts[root.dragKey] = start
        return root.spotsWith(side, starts)
    }

    // The spots with the dragged block and those of its side at these slots (the blocks shown here
    // and not in starts at the ones they are in now; those not shown on this page keep theirs,
    // among them by their slot): { spots, start: the dragged block's }
    function spotsWith(side: string, starts: var) : var {
        const placed = root.startPlaced
        const start = starts[root.dragKey]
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
    function preview(spots: var, bounds: var) : void {
        if (root.textOf(spots) === root.spotsText) {
            root.bounds = bounds
            return
        }
        root.sliding = true
        slideEnd.restart()
        root.spots = spots
        root.bounds = bounds
        root.relayout()
    }

    // A button is dragged on a page whose arrows are out from the name in the middle: the
    // measures there, and what is between them and the name ({ m, inner: { key: true } }); null:
    // it is not so.
    function dragZones() : var {
        const key = root.blocks.find(entry => entry.centres)?.key ?? ""
        const spot = root.startPlaced[key]
        if (!root.arrowsOn || root.arrowDistance <= 0 || root.dragKey === key || spot === undefined || spot.side !== "C") {
            return null
        }
        const m = root.arrowMeasures(spot, root.wrapped)
        return { m: m, inner: root.innerNow(root.startPlaced, m, root.startSpread) }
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
        const centre = root.ghostX - (root.dragSpot.x + (root.closer[root.dragKey] ?? 0) - own.x) + own.width / 2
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
                root.preview(root.withSpot(root.target), root.bounds)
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
        // (inside of the arrow once its middle is past the arrow's, and out again as with a button)
        const zones = root.dragZones()
        if (zones !== null) {
            const at = zones.m.base + root.startSpread + zones.m.size / 2
            const inside = fresh && root.aimSide === "" ? zones.inner[root.dragKey] === true : fresh || root.aimInner
            root.aimInner = Math.abs(centre - zones.m.c) < at + (inside ? root.swapDeadZone : 0)
        } else {
            root.aimInner = false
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
            target = { side: side, cell: start, x: room.x ?? root.slotX(side, start, own.cells), width: room.width ?? own.width }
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
        let bounds = root.bounds
        if (zones !== null && target !== null) {
            const inner = Object.assign({}, zones.inner)
            inner[root.dragKey] = Math.abs(target.x + target.width / 2 - zones.m.c) < zones.m.base + root.startSpread + zones.m.size / 2
            const now = root.boundsFor(spots, inner, root.startSpread, zones.m)
            // (a side with nothing new on it: as it was)
            const same = other => other !== target.side && other !== root.startPlaced[root.dragKey].side
            bounds = { L: same("L") ? root.startBounds.L : now.L, R: same("R") ? root.startBounds.R : now.R }
        } else if (zones !== null) {
            bounds = root.startBounds
        }
        root.preview(spots, bounds)
        root.hugDragged(centre)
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
        root.spots = root.startOwn.spots
        root.bounds = root.startOwn.bounds
        root.hugs = root.startHugs
        root.relayout()
        root.dragKey = ""
        root.target = null
        if (root.arrowsOn && root.arrowDistance > 0) {
            root.relayout()
        }
    }

    function reset() : void {
        root.sliding = true
        slideEnd.restart()
        root.spots = root.own.key !== "" ? root.withName(root.measured("")) : root.measured("")
        root.bounds = root.wantedBounds = root.commonBounds
        root.hugs = {}
        root.relayout()
        root.changed(root.own.key, "", "")
        // (the layout such a page starts with, where it has one: own is that now)
        if (root.own.byDefault === true) {
            root.load()
            root.relayout()
        }
    }

    function later() : void {
        if (root.ready) {
            Qt.callLater(root.relayout)
        }
    }

    onOwnChanged: {
        if (!root.ready) {
            return
        }
        if (root.own.key !== root.ownKey) {
            // (another section: what is on its way into its spot is there, in the one it was
            // dragged in; what is still held goes back)
            if (root.landing) {
                land.stop()
                root.landed(true)
            }
            root.cancel()
            root.arrowBar.cancel()
        } else if (root.dragging || root.arrowsDragged || JSON.stringify(root.own) === root.ownText) {
            return
        }
        root.load()
        root.later()
    }
    onCommonChanged: {
        if (root.ready && !root.dragging && !root.arrowsDragged && JSON.stringify(root.common) !== root.commonText) {
            root.loadCommon()
            root.load()
            root.later()
        }
    }
    onArrowsSavedChanged: {
        if (root.ready && !root.dragging && !root.arrowsDragged && root.arrowsSaved !== root.arrowsText()) {
            root.loadArrows()
            root.load()
            root.relayout()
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
        root.loadCommon()
        root.load()
        root.relayout()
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
        onFinished: root.landed(false)
    }

    // what was dragged is in its spot (leaving: the page is being changed, it is saved right after)
    function landed(leaving: bool) : void {
        if (!root.fits()) {
            // no room for it there: back to where it came from
            root.spots = root.startSpots
            root.bounds = root.startBounds
            root.hugs = root.startHugs
            root.relayout()
        }
        const moved = root.spotsText !== root.textOf(root.startSpots) || root.hugs[root.dragKey] !== root.startHugs[root.dragKey]
        // (the name is in one place for all the sections, with the arrows)
        const common = moved && root.startKey !== "" && root.block(root.dragKey).centres
        if (moved && root.arrowDistance > 0) {
            root.wantedBounds = root.bounds
        } else if (!moved) {
            root.spots = root.startOwn.spots
            root.bounds = root.startOwn.bounds
            root.hugs = root.startHugs
        }
        if (common) {
            root.commonSpots = root.spots
            root.commonBounds = root.wantedBounds
        }
        root.landing = false
        root.dragKey = ""
        root.target = null
        if (root.arrowsOn) {
            // (the arrows as far out as they go now)
            root.sliding = true
            slideEnd.restart()
            root.relayout()
        }
        if (moved) {
            const saving = [root.startKey, root.savedText(root.spots), root.insideText(), common, root.arrowsText()]
            if (leaving) {
                Qt.callLater(() => root.save(...saving))
            } else {
                root.save(...saving)
            }
        }
    }

    // (the arrows before the layout they go with: that is read again with how far out they are)
    function save(key: string, spots: string, inside: string, common: bool, arrows: string) : void {
        root.changed(key, spots, inside)
        if (common) {
            if (arrows !== root.arrowsSaved) {
                root.arrowsMoved(arrows)
            }
            root.commonMoved(spots.replace(/[<>]/g, ""))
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
        // (room around the button for its outline; or for what is beside the name, where that is
        // higher than the name itself)
        readonly property real rim: Math.max(6, Math.ceil(((spot?.besideHeight ?? 0) - height) / 2) + 1)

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

    // ... and while the arrows beside the name are dragged: the same around each of the two
    Repeater {
        model: root.arrowsDragged ? 4 : 0

        Rectangle {
            required property int index
            readonly property real middle: root.nameItem.x + root.nameItem.width / 2
            readonly property real from: root.arrowBase + root.shownSpread
            // (the near side of an arrow, or the far one; to the left, or to the right)
            readonly property real out: index % 2 === 0 ? from - root.gap / 2 : from + root.nameItem.besideHeight + root.gap / 2

            x: Math.max(0, Math.min(root.width - width, Math.round(middle + (index < 2 ? -out : out) - width / 2)))
            y: Math.round((root.height - height) / 2)
            width: root.markWidth
            height: root.slotHeight
            radius: width / 2
            color: "#ffffff"
        }
    }
}
