/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Effects

// The order of the things on the library's top bar, and dragging its buttons along it.
//
// The bar is a row of "blocks": most are one item, the Presets button is three (it moves with the
// items that place it). A button's BarDragArea calls begin(), move() and end(); while a button is
// dragged a picture of it (lifted a little: a shadow, a touch brighter) follows the pointer, the
// others change places as it passes them (and slide there), the spot it would land on is marked,
// and let go it glides into that spot. Things that are not shown on a
// page keep their place in the order.
//
// It lies over the row, and takes no mouse events.
Item {
    id: root

    // the row (a RowLayout) whose children are ordered
    required property Item row
    // the blocks in their default order, each: { key: string, items: [Item], geom: [Item] }
    // (geom: the items that count for where the block is; without it, all of them)
    required property var blocks
    // extra transforms of single items: [{ item: Item, transform: Translate }]
    property var extras: []
    // the order that was saved ("": the default one)
    property string saved: ""
    // blocks that had another key in an older order: { old: new }
    property var renamed: ({})

    readonly property var defaultOrder: blocks.map(block => block.key)
    property var order: defaultOrder
    readonly property bool isDefault: order.join(",") === defaultOrder.join(",")

    // the key of the block that is dragged, "" when none is
    property string dragKey: ""
    readonly property bool dragging: dragKey !== ""
    // the others slide to their new spots (only for changes of the order, not of the page)
    property bool sliding: false

    // (where in the picture it was taken hold of, and where the pointer is, in the row)
    property real grabX: 0
    property real pointerX: 0
    // where the picture of the dragged button is, and: let go, on its way into its spot
    property real ghostX: 0
    property bool landing: false
    readonly property Item dragSpot: root.dragging ? (root.block(root.dragKey).geom ?? root.block(root.dragKey).items)[0] : null
    property var startOrder: []
    property bool settling: false
    property bool ready: false

    // a button was dropped at a new spot: to be saved
    signal changed(string order)

    function block(key: string) : var {
        return root.blocks.find(entry => entry.key === key)
    }

    function indexOf(key: string) : int {
        return root.order.indexOf(key)
    }

    // The saved text as an order. An order saved by another version of the bar is kept as far
    // as it goes: what is no block any more is left out, and a block it does not have comes
    // right after the one it follows in the default order.
    function parse(text: string) : var {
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

    // puts the row's children in the order
    function apply(keys: var) : void {
        let last = null
        for (const key of keys) {
            for (const item of root.block(key).items) {
                if (last !== null) {
                    ItemOrder.stackAfter(item, last)
                }
                last = item
            }
        }
    }

    function setOrder(keys: var, slide: bool) : void {
        if (keys.join(",") === root.order.join(",")) {
            return
        }
        if (slide) {
            root.sliding = true
            slideEnd.restart()
        }
        root.apply(keys)
        root.order = keys
    }

    // where a block is in the row: { shown, left, right, centre }
    function place(key: string) : var {
        const entry = root.block(key)
        let left = Infinity
        let right = -Infinity
        for (const item of (entry.geom ?? entry.items)) {
            if (item.visible) {
                left = Math.min(left, item.x)
                right = Math.max(right, item.x + item.width)
            }
        }
        return { shown: left <= right, left: left, right: right, centre: (left + right) / 2 }
    }

    // the next block that is shown, to the left (step -1) or to the right (step 1) of the dragged one
    function neighbour(step: int) : string {
        for (let i = root.indexOf(root.dragKey) + step; i >= 0 && i < root.order.length; i += step) {
            if (root.place(root.order[i]).shown) {
                return root.order[i]
            }
        }
        return ""
    }

    function begin(key: string, grabX: real) : void {
        if (root.dragging || root.block(key) === undefined) {
            return
        }
        slideEnd.stop()
        root.startOrder = root.order.slice()
        root.grabX = grabX
        root.landing = false
        root.dragKey = key
        root.ghostX = root.dragSpot.x
        root.sliding = true
    }

    // the pointer, in the row's coordinates
    function move(x: real) : void {
        if (!root.dragging || root.landing) {
            return
        }
        root.pointerX = x
        root.ghostX = Math.max(0, Math.min(root.row.width - root.dragSpot.width, x - root.grabX))
        if (root.settling) {
            // (the row is still being laid out after the last change of places)
            return
        }
        // its edge past the middle of the one next to it: they change places
        const next = root.neighbour(1)
        const previous = root.neighbour(-1)
        let keys = null
        if (next !== "" && root.ghostX + root.dragSpot.width > root.place(next).centre) {
            keys = root.order.filter(key => key !== root.dragKey)
            keys.splice(keys.indexOf(next) + 1, 0, root.dragKey)
        } else if (previous !== "" && root.ghostX < root.place(previous).centre) {
            keys = root.order.filter(key => key !== root.dragKey)
            keys.splice(keys.indexOf(previous), 0, root.dragKey)
        }
        if (keys !== null) {
            root.apply(keys)
            root.order = keys
            root.settling = true
            settle.restart()
        }
    }

    // everything that is shown is inside the bar
    function fits() : bool {
        for (const entry of root.blocks) {
            for (const item of entry.items) {
                if (item.visible && item.width > 0 && (item.x < -0.5 || item.x + item.width > root.row.width + 0.5)) {
                    return false
                }
            }
        }
        return true
    }

    function end() : void {
        if (!root.dragging || root.landing) {
            return
        }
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
        settle.stop()
        root.settling = false
        root.landing = false
        root.apply(root.startOrder)
        root.order = root.startOrder
        root.dragKey = ""
        slideEnd.restart()
    }

    function reset() : void {
        root.setOrder(root.defaultOrder, true)
        root.changed("")
    }

    onSavedChanged: {
        if (root.ready && !root.dragging) {
            root.setOrder(root.parse(root.saved), true)
        }
    }

    Component.onCompleted: {
        // every item of the bar can slide to a new spot
        for (const entry of root.blocks) {
            for (const item of entry.items) {
                const slide = slideComponent.createObject(root, { item: item })
                const extra = root.extras.filter(one => one.item === item).map(one => one.transform)
                item.transform = extra.concat([slide])
            }
        }
        const keys = root.parse(root.saved)
        root.apply(keys)
        root.order = keys
        root.ready = true
    }

    Timer {
        id: settle

        interval: 20
        onTriggered: {
            root.settling = false
            root.move(root.pointerX)
        }
    }

    NumberAnimation {
        id: land

        target: root
        property: "ghostX"
        duration: 130
        easing.type: Easing.OutCubic
        onFinished: {
            settle.stop()
            root.settling = false
            if (!root.fits()) {
                // no room for it there: back to where it came from
                root.apply(root.startOrder)
                root.order = root.startOrder
            }
            const moved = root.order.join(",") !== root.startOrder.join(",")
            root.landing = false
            root.dragKey = ""
            slideEnd.restart()
            if (moved) {
                root.changed(root.isDefault ? "" : root.order.join(","))
            }
        }
    }

    Timer {
        id: slideEnd

        interval: 400
        onTriggered: root.sliding = false
    }

    // an item's way to its new spot: it is put there at once by the row, and shown where it was,
    // then moved over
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
                duration: 180
                easing.type: Easing.OutCubic
            }

            Component.onCompleted: slide.last = slide.item.x
        }
    }

    // Where the dragged button lands: a thin bright line in the middle of the room kept for it.
    // (Not a frame or a patch of the button's size: next to the button under the pointer that
    // reads as its outline left behind.)
    Rectangle {
        readonly property Item spot: root.dragSpot

        visible: spot !== null && !root.landing
        x: spot ? spot.x + (spot.width - width) / 2 : 0
        y: spot ? spot.y + 2 : 0
        width: 2
        height: spot ? spot.height - 4 : 0
        radius: 1
        color: Qt.rgba(1, 1, 1, 0.8)

        Behavior on x {
            enabled: root.dragging
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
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
}
