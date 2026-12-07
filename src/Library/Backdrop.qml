/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick

// The backdrop behind the library's screens. Drawn here (no image files), once per size:
// it stays still, and scrolling the grids over it costs nothing extra.
// All of them are kept dark, so that posters and text stay easy to see.
Item {
    id: root

    // "plain", "theater", "starfield", "filmstrip" or "livingroom"
    property string style: "plain"

    // How wide the curtain at each side is ("theater"), 0 for the backdrops without curtains:
    // the open backdrop is between sideWidth and width - sideWidth.
    readonly property real curtainWidth: Math.min(width * 0.13, 230)
    // How far the curtains are pulled back towards the edges of the window, to make room on
    // the stage: they slide out as they are (their folds keep their width), this much of each
    // is then outside the window.
    property real pullBack: 0
    readonly property real shownCurtain: Math.max(0, curtainWidth - Math.max(0, pullBack))
    readonly property real sideWidth: style === "theater" ? shownCurtain : 0

    onStyleChanged: canvas.requestPaint()
    onPullBackChanged: canvas.requestPaint()

    Canvas {
        id: canvas

        anchors.fill: parent
        visible: root.style !== "plain"
        // a paint asked for while hidden (coming from "plain") is dropped: ask again once shown
        onVisibleChanged: {
            if (visible) {
                requestPaint()
            }
        }

        // always the same "random" numbers, so the stars don't move when the window is resized
        function generator(seed) {
            let state = seed
            return function() {
                state |= 0
                state = state + 0x6D2B79F5 | 0
                let t = Math.imul(state ^ state >>> 15, 1 | state)
                t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
                return ((t ^ t >>> 14) >>> 0) / 4294967296
            }
        }

        function glow(ctx, x, y, radius, stops) {
            const gradient = ctx.createRadialGradient(x, y, 0, x, y, radius)
            for (const stop of stops) {
                gradient.addColorStop(stop[0], stop[1])
            }
            ctx.fillStyle = gradient
            ctx.fillRect(0, 0, width, height)
        }

        // darker towards the edges
        function vignette(ctx, strength) {
            glow(ctx, width / 2, height / 2, Math.max(width, height) * 0.75,
                 [[0, "rgba(0,0,0,0)"], [0.55, "rgba(0,0,0,0)"], [1, "rgba(0,0,0," + strength + ")"]])
        }

        // dark red velvet curtains at the sides, a soft spotlight behind the grid
        function paintTheater(ctx) {
            const w = width
            const h = height
            ctx.fillStyle = "#070405"
            ctx.fillRect(0, 0, w, h)
            glow(ctx, w / 2, h * 0.4, Math.max(w, h) * 0.55,
                 [[0, "rgba(255,214,160,0.13)"], [0.5, "rgba(255,190,130,0.05)"], [1, "rgba(0,0,0,0)"]])

            // (pulled back: the outer part of each curtain is outside the window)
            const pulled = root.curtainWidth - root.shownCurtain
            const curtain = root.shownCurtain
            const folds = 5
            const fold = root.curtainWidth / folds
            for (const left of [true, false]) {
                for (let i = 0; i < folds; ++i) {
                    const x = left ? i * fold - pulled : w - (i + 1) * fold + pulled
                    const gradient = ctx.createLinearGradient(x, 0, x + fold, 0)
                    gradient.addColorStop(0, "#160204")
                    gradient.addColorStop(left ? 0.45 : 0.55, "#470a0e")
                    gradient.addColorStop(1, "#100203")
                    ctx.fillStyle = gradient
                    ctx.fillRect(x, 0, fold + 1, h)
                }
                // the curtain's shadow on the stage
                const edge = left ? curtain : w - curtain
                const shadow = ctx.createLinearGradient(edge, 0, edge + (left ? 70 : -70), 0)
                shadow.addColorStop(0, "rgba(0,0,0,0.55)")
                shadow.addColorStop(1, "rgba(0,0,0,0)")
                ctx.fillStyle = shadow
                ctx.fillRect(left ? edge : edge - 70, 0, 70, h)
            }
            // the curtains get darker towards the floor
            const down = ctx.createLinearGradient(0, 0, 0, h)
            down.addColorStop(0, "rgba(0,0,0,0.1)")
            down.addColorStop(1, "rgba(0,0,0,0.5)")
            ctx.fillStyle = down
            ctx.fillRect(0, 0, curtain, h)
            ctx.fillRect(w - curtain, 0, curtain, h)
        }

        // deep space: faint stars and a soft blue nebula
        function paintStarfield(ctx) {
            const w = width
            const h = height
            const base = ctx.createLinearGradient(0, 0, 0, h)
            base.addColorStop(0, "#02030a")
            base.addColorStop(1, "#050714")
            ctx.fillStyle = base
            ctx.fillRect(0, 0, w, h)

            const size = Math.max(w, h)
            glow(ctx, w * 0.72, h * 0.3, size * 0.5, [[0, "rgba(40,70,150,0.17)"], [1, "rgba(40,70,150,0)"]])
            glow(ctx, w * 0.25, h * 0.75, size * 0.45, [[0, "rgba(20,110,120,0.11)"], [1, "rgba(20,110,120,0)"]])
            glow(ctx, w * 0.5, h * 0.5, size * 0.4, [[0, "rgba(60,60,140,0.07)"], [1, "rgba(60,60,140,0)"]])

            const random = generator(20261203)
            const colors = ["255,255,255", "200,215,255", "255,240,215"]
            const count = Math.round(w * h / 5000)
            for (let i = 0; i < count; ++i) {
                const x = random() * w
                const y = random() * h
                const big = random() < 0.04
                const radius = big ? 1.3 + random() * 0.5 : 0.4 + random() * 0.7
                const alpha = big ? 0.6 + random() * 0.2 : 0.15 + random() * 0.4
                ctx.fillStyle = "rgba(" + colors[Math.floor(random() * colors.length)] + "," + alpha.toFixed(2) + ")"
                ctx.beginPath()
                ctx.arc(x, y, radius, 0, Math.PI * 2)
                ctx.fill()
            }
            vignette(ctx, 0.45)
        }

        function reel(ctx, x, y, radius) {
            ctx.strokeStyle = "rgba(255,255,255,0.04)"
            ctx.lineWidth = 3
            ctx.beginPath()
            ctx.arc(x, y, radius, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(x, y, radius * 0.16, 0, Math.PI * 2)
            ctx.stroke()
            ctx.fillStyle = "rgba(255,255,255,0.022)"
            for (let i = 0; i < 5; ++i) {
                const angle = i * Math.PI * 2 / 5 - Math.PI / 2
                ctx.beginPath()
                ctx.arc(x + Math.cos(angle) * radius * 0.56, y + Math.sin(angle) * radius * 0.56, radius * 0.25, 0, Math.PI * 2)
                ctx.fill()
            }
        }

        // dark film: faint reels and frame lines, sprocket holes along the top and the bottom
        function paintFilmstrip(ctx) {
            const w = width
            const h = height
            ctx.fillStyle = "#0b0b0b"
            ctx.fillRect(0, 0, w, h)
            const sheen = ctx.createLinearGradient(0, 0, w, h)
            sheen.addColorStop(0, "rgba(255,255,255,0.03)")
            sheen.addColorStop(0.5, "rgba(255,255,255,0)")
            sheen.addColorStop(1, "rgba(255,255,255,0.02)")
            ctx.fillStyle = sheen
            ctx.fillRect(0, 0, w, h)

            reel(ctx, w * 0.86, h * 0.34, h * 0.3)
            reel(ctx, w * 0.12, h * 0.76, h * 0.22)

            const band = 38
            // frame lines between the two edges
            ctx.fillStyle = "rgba(255,255,255,0.03)"
            for (let x = 110; x < w; x += 220) {
                ctx.fillRect(x, band, 2, h - band * 2)
            }
            for (const y of [0, h - band]) {
                ctx.fillStyle = "#151515"
                ctx.fillRect(0, y, w, band)
                ctx.fillStyle = "#262626"
                ctx.fillRect(0, y === 0 ? band - 1 : y, w, 1)
                // sprocket holes
                for (let x = 12; x < w; x += 34) {
                    ctx.fillStyle = "#040404"
                    ctx.strokeStyle = "#2a2a2a"
                    ctx.lineWidth = 1
                    ctx.beginPath()
                    ctx.roundedRect(x, y + 9, 16, 20, 3, 3)
                    ctx.fill()
                    ctx.stroke()
                }
            }
        }

        // a dim wall, a faint warm lamp glow from the top right
        function paintLivingRoom(ctx) {
            const w = width
            const h = height
            ctx.fillStyle = "#120e0b"
            ctx.fillRect(0, 0, w, h)
            // wallpaper stripes, barely there
            ctx.fillStyle = "rgba(255,230,200,0.016)"
            for (let x = 0; x < w; x += 48) {
                ctx.fillRect(x, 0, 24, h)
            }
            const size = Math.max(w, h)
            glow(ctx, w * 0.86, h * 0.16, size * 0.6,
                 [[0, "rgba(255,176,96,0.20)"], [0.4, "rgba(255,150,70,0.07)"], [1, "rgba(255,150,70,0)"]])
            // wood panelling along the bottom
            const panel = Math.round(h * 0.2)
            ctx.fillStyle = "rgba(0,0,0,0.3)"
            ctx.fillRect(0, h - panel, w, panel)
            ctx.fillStyle = "rgba(255,220,180,0.06)"
            ctx.fillRect(0, h - panel, w, 3)
            vignette(ctx, 0.5)
        }

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            if (width <= 0 || height <= 0) {
                return
            }
            switch (root.style) {
            case "theater":
                paintTheater(ctx)
                break
            case "starfield":
                paintStarfield(ctx)
                break
            case "filmstrip":
                paintFilmstrip(ctx)
                break
            case "livingroom":
                paintLivingRoom(ctx)
                break
            }
        }
    }
}
