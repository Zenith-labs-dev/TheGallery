/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick

// The crossfade between two pages of the library. turn(change) takes a picture of the page
// as it is on the screen, lets change() put the other page in its place under that picture,
// and fades the picture out: the old page fades out while the new one fades in.
// Between two fades it does nothing and holds no picture.
Item {
    id: root

    // what is faded: the whole library (this item is in it, so a fade that is cut short by the
    // next one goes on from what is on the screen then)
    required property Item page
    // off: the pages change at once
    property bool on: true
    property int length: 320
    // at most this long the old page stays up while the pictures of the new one are read
    readonly property int longestWait: 250

    // the change that waits for the picture of the old page
    property var pending: null
    // the picture of the old page (seen only while a page is being turned), and the one of
    // another size that a fade was cut short with (it stays up until the new one is taken)
    property ShaderEffectSource picture: null
    property ShaderEffectSource lastPicture: null
    // a page is being turned
    readonly property bool turning: pending !== null || (picture !== null && picture.visible)
    // (its pictures may be there already: then the fade starts as soon as it is drawn)
    property bool quick: false

    function turn(change: var, quick = false) : void {
        root.quick = quick
        if (!root.on || !root.page.visible || root.width <= 0 || root.height <= 0) {
            root.finish()
            change()
            return
        }
        if (root.pending !== null) {
            const first = root.pending
            root.pending = () => {
                first()
                change()
            }
            return
        }
        fade.stop()
        settle.stop()
        root.pending = change
        // A picture keeps its size, and after the window was resized there is a new one. The page
        // has the picture in it, and when Qt takes such a picture again in another size it frees
        // the old one while the frame that is being drawn still uses it.
        const wide = Math.round(Math.ceil(root.page.width) * Screen.devicePixelRatio)
        const high = Math.round(Math.ceil(root.page.height) * Screen.devicePixelRatio)
        if (root.picture === null || root.picture.textureSize.width !== wide || root.picture.textureSize.height !== high) {
            if (root.picture !== null && root.picture.visible) {
                root.lastPicture = root.picture
            } else {
                root.drop(root.picture)
            }
            root.picture = pictureOfPage.createObject(root, { textureSize: Qt.size(wide, high) })
        }
        if (!root.picture.visible) {
            // (not to be seen yet, but drawn: something hidden takes no picture)
            root.picture.opacity = 0.004
            root.picture.sourceItem = root.page
            root.picture.visible = true
        }
        root.picture.scheduleUpdate()
        noPicture.restart()
    }

    // no fade is going on any more, and a change that still waits is made
    function finish() : void {
        fade.stop()
        settle.stop()
        noPicture.stop()
        root.drop(root.lastPicture)
        root.lastPicture = null
        if (root.picture !== null) {
            root.picture.visible = false
            root.picture.sourceItem = null
        }
        if (root.pending !== null) {
            const change = root.pending
            root.pending = null
            change()
        }
    }

    function drop(old: ShaderEffectSource) : void {
        if (old !== null) {
            old.visible = false
            old.sourceItem = null
            old.destroy()
        }
    }

    // is a picture in the part of the page that is on the screen still being read?
    function reading(item: Item) : bool {
        if (!item.visible || item === root) {
            return false
        }
        if (item instanceof Image && item.status === Image.Loading) {
            const spot = item.mapToItem(root, 0, 0)
            if (spot.x < root.width && spot.y < root.height && spot.x + item.width > 0 && spot.y + item.height > 0) {
                return true
            }
        }
        for (const child of item.children) {
            if (root.reading(child)) {
                return true
            }
        }
        return false
    }

    Component {
        id: pictureOfPage

        ShaderEffectSource {
            id: taken

            anchors.fill: parent
            visible: false
            live: false
            recursive: true
            onScheduledUpdateCompleted: {
                if (root.pending === null || root.picture !== taken) {
                    return
                }
                noPicture.stop()
                const change = root.pending
                root.pending = null
                taken.opacity = 1
                root.drop(root.lastPicture)
                root.lastPicture = null
                change()
                settle.begin()
            }
        }
    }

    // a window that is not drawn (minimised) gives no picture: the page changes without it
    Timer {
        id: noPicture

        interval: 600
        onTriggered: root.finish()
    }

    // The new page under the picture: the fade waits until it was really drawn, with its
    // pictures. (The first time a kind of page is drawn can take long enough to swallow the
    // whole fade.) This only keeps the frames coming, they are counted below.
    FrameAnimation {
        id: settle

        // frames that are on the screen, and how many there were when all was ready
        property int drawn: 0
        property int readyAt: -1

        function begin() : void {
            drawn = 0
            readyAt = -1
            restart()
        }
    }

    Connections {
        target: settle.running ? root.Window.window : null
        function onFrameSwapped() {
            settle.drawn += 1
            if (settle.drawn < 2) {
                return
            }
            if (root.quick && settle.drawn === 2 && !root.reading(root.page)) {
                settle.stop()
                fade.begin()
                return
            }
            if (settle.readyAt < 0) {
                if (settle.elapsedTime * 1000 >= root.longestWait || !root.reading(root.page)) {
                    settle.readyAt = settle.drawn
                }
                return
            }
            // (the one that was under way then may be without what came last)
            if (settle.drawn >= settle.readyAt + 2) {
                settle.stop()
                fade.begin()
            }
        }
    }

    // The fade itself, with a slow start and end. It is moved by frames and not by the clock
    // alone: where one frame takes long (something on the new page is drawn for the first
    // time) the fade waits for it and goes on from there, it never skips ahead.
    FrameAnimation {
        id: fade

        property real progress: 0

        function begin() : void {
            progress = 0
            restart()
        }

        onTriggered: {
            progress = Math.min(1, progress + Math.min(frameTime, 0.05) * 1000 / Math.max(1, root.length))
            const eased = progress < 0.5 ? 2 * progress * progress : 1 - 2 * (1 - progress) * (1 - progress)
            root.picture.opacity = 1 - eased
            if (progress >= 1) {
                root.finish()
            }
        }
    }

    Connections {
        target: root.page
        function onVisibleChanged() {
            if (!root.page.visible) {
                root.finish()
            }
        }
    }
}
