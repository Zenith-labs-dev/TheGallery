/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma Singleton

import QtQuick

import org.kde.kirigami as Kirigami

// The names of the library's main sections, each in a font of its own: on the section's card on
// the home page, and in the top bar on the section's own page. Nothing else uses them.
// The fonts are part of the app (fonts/, each with its licence file next to it). One that could
// not be loaded is not used: that name keeps the normal font.
QtObject {
    id: root

    readonly property FontLoader bangers: FontLoader { source: Qt.resolvedUrl("fonts/Bangers-Regular.ttf") }
    readonly property FontLoader luckiestGuy: FontLoader { source: Qt.resolvedUrl("fonts/LuckiestGuy-Regular.ttf") }
    readonly property FontLoader bebasNeue: FontLoader { source: Qt.resolvedUrl("fonts/BebasNeue-Regular.ttf") }
    readonly property FontLoader limelight: FontLoader { source: Qt.resolvedUrl("fonts/Limelight-Regular.ttf") }
    readonly property FontLoader roboto: FontLoader { source: Qt.resolvedUrl("fonts/Roboto-VariableFont.ttf") }
    // (YouTube's own lettering is not free to ship; Oswald is a free reworking of the Alternate
    // Gothic of its classic logo)
    readonly property FontLoader oswald: FontLoader { source: Qt.resolvedUrl("fonts/Oswald-VariableFont.ttf") }
    // (a bold Japanese-style display font, for Anime's white letters with a red 3D edge)
    readonly property FontLoader shojumaru: FontLoader { source: Qt.resolvedUrl("fonts/Shojumaru-Regular.ttf") }
    // (tall condensed heavy fonts, for Movies' red poster letters)
    readonly property FontLoader anton: FontLoader { source: Qt.resolvedUrl("fonts/Anton-Regular.ttf") }
    readonly property FontLoader leagueGothic: FontLoader { source: Qt.resolvedUrl("fonts/LeagueGothic-VariableFont.ttf") }

    // (to measure how tall the capitals of a font are, next to the normal font's: each font
    // measured by its own, so that nothing is changed while a name's size is worked out)
    component Metrics: FontMetrics {
        property FontLoader loader
        property bool bold: false
        // (a font with all its weights in one file: the weight to show it in, 0: its own)
        property int weight: 0

        font.family: loader.name
        font.pixelSize: 200
        font.bold: bold
        font.variableAxes: weight > 0 ? { "wght": weight } : {}
    }
    readonly property FontMetrics normalMetrics: FontMetrics {
        font.family: Kirigami.Theme.defaultFont.family
        font.pixelSize: 200
        font.bold: true
    }

    // section name (as its folder is called) -> its font, whether it is the bold of it, and how
    // much larger it is made than capitals as tall as the normal font's (a name all in capitals,
    // and a narrow one, look smaller than a normal name with capitals as tall)
    // Each also has a colour of its own, for its name in the top bar on its page.
    // A section with a "lettering" has its name drawn (see LibraryView.qml): filled from fillTop at
    // the top of its letters to fillBottom at the bottom, an outline of inner (a part of the
    // name's size; 0: none) in innerColour right around them, one of outer in outerColour around
    // that, a small shadow, and screentone dots over their lower part where halftone is (as strong
    // as halftoneAlpha, and only from a header zoom of halftoneMinZoom); its letters spacing (a
    // part of the outlines' width) apart; upright: how far its font leans (across for each unit up),
    // to stand its letters straight (0: as the font has them); snap: whether they start on whole
    // pixels of the screen, crisp. Where depth is, its letters stand out as a solid of that depth
    // (a part of the name's size) downwards, from edgeFront at the front to edgeBack at the back,
    // with a soft shadow (shadowOffset below it and to the right, shadowBlur soft, shadowOpacity
    // dark; parts of the name's size) in place of the small one. capitals: the name in capitals.
    // depthSlant: how far right its 3D edge goes for each unit down; highlight: a line of that
    // width (a part of the name's size) in highlightColour along its letters' top and left edges;
    // outer 0: no outline; gap: its letters that far apart (a part of the name's size), in place
    // of spacing. scratches: how strongly scratches, chips and nicks are cut out of its letters
    // (0: none; each letter's own), finer ones too from a header zoom of scratchDetailZoom.
    // textFace: its face and shadow drawn as text (a font of very many small parts, quick to draw).
    // the Anime page's looks, by name: the one shown is animeStyle
    readonly property var animeStyles: ({
        // (calm orange comic lettering: amber at the top to burnt orange, a thin cream and a thick
        // dark red-brown outline, faint screentone only when the bar is larger)
        // (1.456: a little larger than the other names, 1.3 and 12 % more; Bangers leans about 11.7°,
        // its letters are stood straight)
        "bangers": { metrics: root.bangersMetrics, optical: 1.456, colour: "#ff7a00",
                     lettering: { fillTop: "#efa63a", fillBottom: "#dd7a26", inner: 0.018, innerColour: "#fff3dc",
                                  outer: 0.08, outerColour: "#7a2410", spacing: 1.0, upright: 0.207, snap: true,
                                  halftone: true, halftoneAlpha: 0.18, halftoneMinZoom: 1.5 } },
        // (white brush-cut letters with a thin deep red outline and a deep red 3D edge, a soft
        // shadow under them; as large as the Bangers ones)
        "brush": { metrics: root.shojumaruMetrics, optical: 1.456, colour: "#ff7a00",
                   lettering: root.brushLettering },
    })
    readonly property var brushLettering: ({
        capitals: true, fillTop: "#fffdf8", fillBottom: "#f1ebe3", inner: 0, innerColour: "transparent",
        outer: 0.03, outerColour: "#6e0b14", spacing: 3.0, upright: 0, snap: true, halftone: false,
        depth: 0.12, edgeFront: "#a3121f", edgeBack: "#6e0b14",
        shadowOffset: [0, 0.04], shadowBlur: 0.08, shadowOpacity: 0.6,
    })
    readonly property string animeStyle: "bangers"
    // the Movies page's looks, by name: the one shown is moviesStyle
    readonly property var moviesStyles: ({
        "limelight": { metrics: root.limelightMetrics, optical: 1.1, colour: "#d4af37" },
        // (tall bright red poster capitals with a thin white highlight on their top and left
        // edges, a darker red 3D edge going down and a little right, a soft shadow; as tall as
        // Anime's letters)
        "poster": { metrics: root.bebasNeueMetrics, optical: 1.456, colour: "#d4af37",
                    lettering: root.posterLettering },
    })
    readonly property var posterLettering: ({
        capitals: true, fillTop: "#e3201b", fillBottom: "#c8161a", inner: 0, innerColour: "transparent",
        outer: 0, outerColour: "transparent", gap: 0.05, upright: 0, snap: true, halftone: false,
        highlight: 0.02, highlightColour: "#ffffff",
        depth: 0.12, depthSlant: 0.35, edgeFront: "#8e0e0e", edgeBack: "#5a0808",
        shadowOffset: [0.02, 0.04], shadowBlur: 0.08, shadowOpacity: 0.6,
    })
    readonly property string moviesStyle: "poster"
    // the Live Action page's looks, by name: the one shown is liveActionStyle
    readonly property var liveActionStyles: ({
        "bebas": { metrics: root.bebasNeueMetrics, optical: 1.35, colour: "#f2f2f2" },
        // (the same clean white capitals, slashed and worn: scratches, chips and nicks cut out of
        // each letter, with a soft dark shadow; as tall as Anime's letters)
        "action": { metrics: root.bebasNeueMetrics, optical: 1.456, colour: "#f2f2f2",
                    lettering: root.actionLettering },
    })
    readonly property var actionLettering: ({
        capitals: true, fillTop: "#fbf8f2", fillBottom: "#fbf8f2", inner: 0, innerColour: "transparent",
        outer: 0, outerColour: "transparent", gap: 0.04, upright: 0, snap: true, halftone: false,
        textFace: false, scratches: 1.0, scratchDetailZoom: 1.75,
        shadowOffset: [0.02, 0.03], shadowBlur: 0.06, shadowOpacity: 0.85,
    })
    readonly property string liveActionStyle: "bebas"
    readonly property var sections: ({
        "anime": root.animeStyles[root.animeStyle],
        // (yellow letters with a thick dark red outline)
        "cartoons": { metrics: root.luckiestGuyMetrics, optical: 1.15, colour: "#ffd21f",
                      lettering: { fillTop: "#ffd21f", fillBottom: "#ffd21f", inner: 0, innerColour: "transparent",
                                   outer: 0.09, outerColour: "#8b1a1a", spacing: 0.8, upright: 0, halftone: false } },
        "live action": root.liveActionStyles[root.liveActionStyle],
        "movies": root.moviesStyles[root.moviesStyle],
        // (in white, with "Tube" in a red box, as in YouTube's classic logo: see LibraryView.qml)
        "youtube videos": { metrics: root.oswaldMetrics, optical: 1.15, colour: "#ffffff" },
    })
    readonly property Metrics bangersMetrics: Metrics { loader: root.bangers }
    readonly property Metrics luckiestGuyMetrics: Metrics { loader: root.luckiestGuy }
    readonly property Metrics bebasNeueMetrics: Metrics { loader: root.bebasNeue }
    readonly property Metrics limelightMetrics: Metrics { loader: root.limelight }
    readonly property Metrics robotoMetrics: Metrics { loader: root.roboto; bold: true }
    readonly property Metrics oswaldMetrics: Metrics { loader: root.oswald; bold: true }
    readonly property Metrics shojumaruMetrics: Metrics { loader: root.shojumaru }
    readonly property Metrics antonMetrics: Metrics { loader: root.anton }
    readonly property Metrics leagueGothicMetrics: Metrics { loader: root.leagueGothic }

    // the red of the box around "Tube" on the YouTube Videos page
    readonly property color tubeRed: "#ff0000"

    // { family, bold, axes, scale, lettering } for the section of that name, null for any other (or when its font
    // is missing). scale: what the size of the name is multiplied by, so that it looks as large as
    // a name in the normal font (these fonts run larger or smaller than it).
    // the section's key ("anime"), "" for a name that is none of them
    function keyOf(name: string) : string {
        const key = name.trim().toLowerCase()
        return root.sections[key] !== undefined ? key : ""
    }

    // the colour of the section's name in the top bar ("" for a name that is none of them)
    function colourOf(name: string) : string {
        const key = root.keyOf(name)
        return key !== "" ? root.sections[key].colour : ""
    }

    function of(name: string) : var {
        const section = root.sections[name.trim().toLowerCase()]
        if (section === undefined || section.metrics.loader.status !== FontLoader.Ready || section.metrics.loader.name === "") {
            return null
        }
        const normal = root.normalMetrics.tightBoundingRect("H").height
        const own = section.metrics.tightBoundingRect("H").height
        return {
            family: section.metrics.loader.name,
            bold: section.metrics.bold,
            axes: section.metrics.weight > 0 ? { "wght": section.metrics.weight } : {},
            scale: (normal > 0 && own > 0 ? normal / own : 1) * section.optical,
            lettering: section.lettering !== undefined ? section.lettering : null,
        }
    }
}
