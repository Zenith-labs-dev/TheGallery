/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects

import org.kde.ki18n
import org.kde.kirigami as Kirigami

import org.kde.haruna.settings

// Library home screen (grid of posters) and the page of a single show (its episodes)
Item {
    id: root

    // the show whose page is open, null when on the home screen
    property var currentTitle: null
    // The Presets page (all icon presets) is open: from the paintbrush button of the top bar,
    // which is there on every page and in the player
    property bool eleganceOpen: false
    // where it was opened from, to go back to: { category, genre, title, season }
    property var eleganceReturn: null
    // The arrows on the curtains of a show's page go to the show before and after it in its
    // category, in the order of the category's page. They take the place of the open show:
    // Back goes up to the category from there, as from any show.
    readonly property var arrowShows: currentCategory !== null && showPageShown
        ? sortedTitles(currentCategory).filter(title => !title.genre && !title.isMovie && !title.collection)
        : []
    readonly property int arrowIndex: currentTitle !== null ? arrowShows.findIndex(title => title.path === currentTitle.path) : -1
    readonly property var previousShow: arrowIndex > 0 ? arrowShows[arrowIndex - 1] : null
    readonly property var nextShow: arrowIndex >= 0 && arrowIndex < arrowShows.length - 1 ? arrowShows[arrowIndex + 1] : null
    // On the episodes of a season of a show with season folders the arrows go to the season
    // before and after it instead, in the order of the folders on the show's page (their
    // spots), and never to another show: { name, seasonIndex }, null at the first / last one.
    readonly property bool seasonArrows: multiSeason && currentSeasonIndex >= 0
    readonly property var arrowSeasons: {
        if (!seasonArrows) {
            return []
        }
        if (SeasonOrder.orders[currentTitle.path] !== undefined) {
            // dragged into an order of its own: that order, in both layouts
            return currentTitle.seasons.map((season, index) => ({name: season.name, seasonIndex: index, spot: index}))
        }
        const spots = tileSpots.spotsFor(currentTitle)
        return currentTitle.seasons
            .map((season, index) => ({name: season.name, seasonIndex: index, spot: spots[index] ?? index}))
            .sort((a, b) => a.spot - b.spot || a.seasonIndex - b.seasonIndex)
    }
    readonly property int arrowSeasonIndex: arrowSeasons.findIndex(entry => entry.seasonIndex === currentSeasonIndex)
    readonly property var previousSeason: arrowSeasonIndex > 0 ? arrowSeasons[arrowSeasonIndex - 1] : null
    readonly property var nextSeason: arrowSeasonIndex >= 0 && arrowSeasonIndex < arrowSeasons.length - 1
                                      ? arrowSeasons[arrowSeasonIndex + 1] : null

    // The arrows beside a section's name in the top bar, on the section's own page: to the
    // section before and after it, in the order of the cards on the home page. At the first and
    // the last one the arrow with nowhere to go is dimmed; with this on they go round instead.
    readonly property bool sectionArrowsLoop: false
    readonly property bool sectionArrowsShown: currentCategory !== null && currentTitle === null && currentGenre === null
                                               && detailMovie === null && !eleganceOpen
    readonly property var previousSection: sectionArrowsShown ? sectionBeside(-1) : null
    readonly property var nextSection: sectionArrowsShown ? sectionBeside(1) : null

    // On the page of a genre of the movies the same arrows, in the same place, go to the genre
    // before and after it, in the order of the folders on the movies' page (as they are on the
    // drive). At the first and the last one the arrow with nowhere to go is dimmed, as there. Not
    // in a collection or on a movie's page.
    readonly property var genres: moviesShown ? currentCategory.titles.filter(title => title.genre === true) : []
    readonly property bool genreArrowsShown: currentGenre !== null && currentTitle === null && detailMovie === null
                                             && !eleganceOpen && genres.length > 1
    readonly property var previousGenre: genreArrowsShown ? genreBeside(-1) : null
    readonly property var nextGenre: genreArrowsShown ? genreBeside(1) : null
    // the arrows are in the bar: to the sections, or to the genres
    readonly property bool barArrowsShown: sectionArrowsShown || genreArrowsShown

    function genreBeside(step: int) : var {
        const at = root.genres.findIndex(genre => genre.path === root.currentGenrePath)
        return at < 0 ? null : root.genres[at + step] ?? null
    }

    // (from its top, see onPageKeyChanged)
    function openGenre(genre: var) : void {
        if (!genre || topBar.arrowsDragged || !root.navigationAllowed()) {
            return
        }
        const path = genre.path
        pageFade.turn(() => root.currentGenrePath = path, LibrarySettings.preloadNeighbours)
    }

    // (a section hidden from the home page is passed over; one that is open all the same has
    // the ones around its place in the library)
    function sectionBeside(step: int) : var {
        const all = library.categories
        const at = all.findIndex(category => category.path === root.currentCategoryPath)
        for (let i = 1; at >= 0 && i < all.length; ++i) {
            let next = at + step * i
            if (root.sectionArrowsLoop) {
                next = (next + all.length) % all.length
            } else if (next < 0 || next >= all.length) {
                return null
            }
            if (categoriesFlow.shown.some(category => category.path === all[next].path)) {
                return all[next]
            }
        }
        return null
    }

    // a section's page, as from its card
    function openSection(section: var) : void {
        if (!section || topBar.arrowsDragged || !root.navigationAllowed()) {
            return
        }
        const path = section.path
        pageFade.turn(() => {
            root.currentGenrePath = ""
            root.currentCategoryPath = path
        }, LibrarySettings.preloadNeighbours)
    }

    // ---- the sections beside the open one, read in the background (see SectionPreload) ----
    // a video plays, here or on the TV
    property bool videoPlaying: false

    // The pictures of the tiles on the first screenful of a section's page, as the tiles there
    // ask for them: [{ url, width, height, crop }]; genre: of the page of that genre of it
    function firstPictures(section: var, genre = null) : var {
        const room = root.height - root.topHeight
        const found = []
        const add = (url, width, height, crop) => {
            found.push({ url: (url ?? "").toString(), width: width, height: height, crop: crop })
        }
        if (room <= 0 || root.width <= 0) {
            return found
        }
        const folder = (url, tileWidth) => {
            const width = (tileWidth - Kirigami.Units.largeSpacing * 2) * Screen.devicePixelRatio
            add(url, width, width, false)
        }
        if (genre === null && (root.isYouTube(section) || root.hasMovieFolders(section))) {
            const layout = root.layoutOf(section, false)
            const width = seasonsGrid.tileWidthFor(layout.columns, layout.size)
            for (const title of section.titles.slice(0, layout.columns * Math.ceil(room / width))) {
                folder(section.movies === true ? root.movieFolderIcon(title) : title.isMovie ? "" : library.folderIcon(title.path), width)
            }
            return found
        }
        // (a genre of the movies has its own)
        const key = genre !== null ? root.movieLevelKey(section, "genres") : section.settingsKey ?? section.name
        const saved = Tuning.overrides["showsPerRow." + key] ?? 0
        const columns = saved >= 4 && saved <= 12 ? saved : 8
        const rowSpacing = Tuning.rowGap(Tuning.rowSpacingStep(Tuning.overrides["rowSpacing." + key]), Tuning.values.gridGapY)
        const posterWidth = width => Math.max(40, Math.floor((width - Tuning.values.gridSideMargin * 2
                                                              - (columns - 1) * Tuning.values.gridGapX) / columns))
        const rowHeight = width => Math.round(width * 1.5) + Tuning.values.gridTitleGap + gridNameMetrics.height + rowSpacing
        const titles = root.sortedTitles(genre ?? section)
        // (the bar to scroll it, where it is longer than the page, makes the posters smaller)
        const inside = section.movies === true && root.moviePosterMargin > 0
        let width = inside ? root.moviePosterWidth(columns) : posterWidth(root.width)
        if (!inside && Math.ceil(titles.length / columns) * rowHeight(width) - rowSpacing + Kirigami.Units.largeSpacing * 2 > room) {
            width = posterWidth(root.width - categoryView.ScrollBar.vertical.width)
        }
        // (folders beside movies: in their own rows above them)
        const folders = section.movies === true ? titles.filter(title => isMovieFolder(title)) : []
        if (folders.length > 0) {
            const layout = genre !== null ? root.genreLayoutOf(section) : root.layoutOf(section, false)
            const folderWidth = seasonsGrid.tileWidthFor(layout.columns, layout.size)
            for (const title of folders.slice(0, layout.columns * Math.ceil(room / folderWidth))) {
                folder(root.movieFolderIcon(title), folderWidth)
            }
        }
        const others = folders.length > 0 ? titles.filter(title => !isMovieFolder(title)) : titles
        for (const title of others.slice(0, columns * Math.ceil(room / rowHeight(width)))) {
            add(root.posterOf(title), width * 2, width * 3, true)
        }
        return found
    }

    FontMetrics {
        id: gridNameMetrics

        font.pointSize: Tuning.values.gridTitleSize
    }

    SectionPreload {
        id: sectionPreload

        // (only while nothing else goes on: see preloadRest)
        go: LibrarySettings.preloadNeighbours && root.visible && root.barArrowsShown && !root.videoPlaying
            && !pageFade.turning && !preloadRest.running
    }

    // how long the page has to be at rest, wholly read, before anything is read for the others
    Timer {
        id: preloadRest

        interval: 500
        onTriggered: {
            if (!LibrarySettings.preloadNeighbours) {
                sectionPreload.clear()
                return
            }
            if (!root.visible || !root.barArrowsShown || root.videoPlaying) {
                return
            }
            if (pageFade.turning || pageFade.reading(root)) {
                Qt.callLater(preloadRest.restart)
                return
            }
            // (with the open one: its pictures are there anyway, and it is beside the next one)
            // (on a genre's page the genres beside it; and what its section's page had stays, for Back)
            const genres = [root.nextGenre, root.previousGenre, root.genreArrowsShown ? root.currentGenre : null]
            const sections = root.genreArrowsShown ? [root.currentCategory, root.sectionBeside(1), root.sectionBeside(-1)]
                                                   : [root.nextSection, root.previousSection, root.currentCategory]
            sectionPreload.keep(genres.concat(sections)
                .filter((page, index, all) => page && all.findIndex(other => other && other.path === page.path) === index)
                .map(page => ({ path: page.path, pictures: page.genre === true ? root.firstPictures(root.currentCategory, page)
                                                                               : root.firstPictures(page) })))
        }
    }

    // (what they are, or how large, may be different now; or the page is being moved)
    readonly property var preloadFor: [LibrarySettings.preloadNeighbours, visible, barArrowsShown, videoPlaying, nextSection, currentGenre,
                                       previousSection, currentCategoryPath, width, height, topHeight, posters.revision,
                                       presetRevision, Tuning.overrides, pageFade.turning, categoryView.contentItem.contentY,
                                       seasonFoldersView.contentItem.contentY]
    onPreloadForChanged: {
        if (LibrarySettings.preloadNeighbours ? barArrowsShown : true) {
            preloadRest.restart()
        }
    }

    // ---- the page the mouse points at, read ahead in the same way ----
    // On the first page the sections; on any other the page of the tile under the mouse: a
    // show's season folders, a season's episode thumbnails (the ones that are there already:
    // none is made for this), a genre's or a collection's posters. One picture at a time, after
    // the sections beside the open one, and not while a video plays, the library is scanned,
    // thumbnails are made, or the computer runs on its battery. Nothing but reading.
    // { kind: "section" | "show" | "season" | "genre" | "collection", what, show }
    property var pointedAt: null
    function pointed(kind: string, what: var, on: bool) : void {
        if (on) {
            root.pointedAt = { kind: kind, what: what, show: root.currentTitle }
        } else if (root.pointedAt !== null && root.pointedAt.what.path === what.path) {
            root.pointedAt = null
        }
    }
    // the first screenful of a show's page of season folders, as its tiles ask for them
    function seasonPicturesOf(title: var) : var {
        const room = root.height - root.topHeight
        if (room <= 0 || root.width <= 0 || root.presetRevision < 0 || !title.seasons) {
            return []
        }
        const layout = root.layoutOf(title, root.liveActionShown)
        const width = seasonsGrid.tileWidthFor(layout.columns, layout.size)
        const side = (width - Kirigami.Units.largeSpacing * 2) * Screen.devicePixelRatio
        return title.seasons.slice(0, Math.min(20, layout.columns * Math.ceil(room / width))).map(season => {
            const preset = PresetStore.seasonIcon(title.path, root.seasonNumberOf(season), season.name ?? "")
            return { url: (preset.icon || season.icon || "").toString(), width: side, height: side, crop: false }
        })
    }
    // the thumbnails of a season's first episodes that are there already (the others are looked up)
    function episodePicturesOf(season: var) : var {
        const paths = (season.episodes ?? []).slice(0, 30).map(episode => episode.path)
        episodeThumbnails.prepare(paths)
        return paths.map(path => episodeThumbnails.known(path)).filter(url => url !== "")
                    .map(url => ({ url: url, width: 0, height: 0, crop: false }))
    }
    // the posters of a collection's first movies
    function collectionPicturesOf(collection: var) : var {
        if (root.moviePosterMargin <= 0 || root.currentCategory === null) {
            return []
        }
        const saved = Tuning.overrides["showsPerRow." + root.movieLevelKey(root.currentCategory, "collections")] ?? 0
        const columns = saved >= 4 && saved <= 12 ? saved : Tuning.defaultShowsPerRow
        const width = root.moviePosterWidth(columns)
        return (collection.movies ?? []).slice(0, columns * 3).map(movie => {
            return { url: (posters.posterFor(movie.path) ?? "").toString(), width: width * 2, height: width * 3, crop: true }
        })
    }

    SectionPreload {
        id: aheadPreload

        go: LibrarySettings.preloadNeighbours && root.visible && !root.videoPlaying && !pageFade.turning
            && !preloadRest.running && !aheadRest.running && sectionPreload.done
    }

    Timer {
        id: aheadRest

        interval: 250
        onTriggered: {
            if (!LibrarySettings.preloadNeighbours) {
                aheadPreload.clear()
                return
            }
            if (!root.visible || root.videoPlaying || root.eleganceOpen) {
                return
            }
            if (pageFade.turning || pageFade.reading(root)) {
                Qt.callLater(aheadRest.restart)
                return
            }
            // (the drive is busy, or the battery is in use: later)
            if (library.scanning || episodeThumbnails.busy() || library.onBattery()) {
                aheadLater.restart()
                return
            }
            const at = root.pointedAt
            const pages = []
            if (root.homeShown) {
                const sections = library.categories.slice(0, 6)
                if (at !== null && at.kind === "section") {
                    sections.sort((a, b) => (b.path === at.what.path ? 1 : 0) - (a.path === at.what.path ? 1 : 0))
                }
                for (const section of sections) {
                    pages.push({ path: section.path, pictures: root.firstPictures(section) })
                }
            } else if (at === null) {
                // (what was read for the last one stays: it may just have been clicked)
                return
            } else if (at.kind === "genre" && root.currentCategory !== null) {
                pages.push({ path: at.what.path, pictures: root.firstPictures(root.currentCategory, at.what) })
            } else if (at.kind === "collection") {
                pages.push({ path: at.what.path, pictures: root.collectionPicturesOf(at.what) })
            } else if (at.kind === "show" && at.what.isMovie !== true && at.what.seasons) {
                pages.push({ path: at.what.path, pictures: root.seasonPicturesOf(at.what) })
                if (at.what.seasons.length === 1) {
                    pages.push({ path: at.what.seasons[0].path ?? at.what.path + "#1", pictures: root.episodePicturesOf(at.what.seasons[0]) })
                }
            } else if (at.kind === "season") {
                pages.push({ path: at.what.path ?? "season", pictures: root.episodePicturesOf(at.what) })
            }
            aheadPreload.keep(pages)
        }
    }
    Timer {
        id: aheadLater

        interval: 3000
        onTriggered: aheadRest.restart()
    }
    // (thumbnails that were looked up are there now)
    property int thumbnailsKnown: 0
    Connections {
        target: episodeThumbnails

        function onReady() {
            root.thumbnailsKnown += 1
        }
    }
    readonly property var aheadFor: [LibrarySettings.preloadNeighbours, visible, videoPlaying, homeShown, pointedAt, currentCategoryPath,
                                     currentTitle, width, height, topHeight, posters.revision, presetRevision, Tuning.overrides,
                                     pageFade.turning, thumbnailsKnown]
    onAheadForChanged: aheadRest.restart()

    // "Next Episode" while one plays: the file of the next one is read ahead (see Library.readAhead)
    function readAheadNext(url: string) : void {
        if (!LibrarySettings.preloadNeighbours || library.onBattery()) {
            return
        }
        const next = root.adjacentEpisode(url, 1)
        if (next) {
            library.readAhead(next)
        }
    }
    function stopReadAhead() : void {
        library.stopReadAhead()
    }

    // Where the user dragged the arrows: { left: { x, y }, right: { x, y } }, null where they
    // are by themselves (the top outer corners of the curtains). x: how far the arrow's middle
    // is from its own edge of the window, as a share of the curtain's width; y: how far down
    // it is under the bar, as a share of the height under the bar. So they keep their place on
    // the curtains whatever size the window is.
    property var arrowSpots: null
    // the arrows are being moved: dragged about, with "Done" (or Esc) to finish
    property bool arrowsMoving: false

    function loadArrowSpots() : void {
        let spots = null
        try {
            const saved = spotSettings.showArrows !== "" ? JSON.parse(spotSettings.showArrows) : null
            const fine = spot => spot && Number.isFinite(spot.x) && Number.isFinite(spot.y)
            if (saved && fine(saved.left) && fine(saved.right)) {
                spots = {left: {x: saved.left.x, y: saved.left.y}, right: {x: saved.right.x, y: saved.right.y}}
            }
        } catch (error) {
        }
        root.arrowSpotsOwn = spots !== null
        root.arrowSpots = spots ?? root.arrowSpotsAtFirst()
    }
    // where they are until they are dragged: near the middle of each curtain, a little under the bar
    function arrowSpotsAtFirst() : var {
        return {left: {x: 0.4855769230769231, y: 0.06775067750677506}, right: {x: 0.4855769230769231, y: 0.06775067750677506}}
    }
    // they were dragged (what is saved; else they are where they are at first)
    property bool arrowSpotsOwn: false

    function saveArrowSpots() : void {
        spotSettings.showArrows = root.arrowSpots && root.arrowSpotsOwn ? JSON.stringify(root.arrowSpots) : ""
        spotSettings.sync()
    }

    function resetArrowSpots() : void {
        root.arrowSpots = root.arrowSpotsAtFirst()
        root.arrowSpotsOwn = false
        root.saveArrowSpots()
    }

    onShowPageShownChanged: {
        if (!root.showPageShown) {
            root.arrowsMoving = false
        }
    }

    // to the main page of a show next to the open one
    function arrowTo(title: var) : void {
        if (!title || !root.currentTitle || !root.navigationAllowed()) {
            return
        }
        pageFade.turn(() => {
            root.currentTitle = title
            root.currentSeasonIndex = -1
        })
    }
    function arrowToSeason(season: var) : void {
        if (!season || !root.seasonArrows || !root.navigationAllowed()) {
            return
        }
        pageFade.turn(() => root.currentSeasonIndex = season.seasonIndex)
    }
    // ... and whether that was the player
    property bool eleganceFromPlayer: false
    // The Elegance button of the top bar: where it is on the first page (the player's bar
    // puts its own there too)
    property real eleganceHomeX: 371
    // While the Presets page is open the button stays exactly where it was when it was
    // clicked, and the word "Presets" comes to its right: its place then.
    property real eleganceHeldX: 371
    property real eleganceHeldBottom: 0
    // the library's first page
    readonly property bool homeShown: currentTitle === null && currentCategory === null && !eleganceOpen
    readonly property string currentTitleName: currentTitle ? currentTitle.name : ""
    // path of the category (library folder) whose grid is open, empty when on the home screen
    property string currentCategoryPath: ""
    readonly property var currentCategory: {
        for (const category of library.categories) {
            if (category.path === currentCategoryPath) {
                return category
            }
        }
        return null
    }

    // ---- The spots of a show's season tiles: they fill them in order and can be dragged around ----
    // spots across and rows down on a page (a show with more seasons gets more rows, the page scrolls)
    // (4 or 5 across, picked with the "4 | 5" toggle on the show's page)
    readonly property int loneSpotColumns: seasonLayout.columns
    readonly property int loneSpotRows: 4
    // the least room between two folders next to each other, and between the text under a
    // row and the folders of the row below (their gold tab labels are at their very top)
    readonly property real loneSpotMinGapX: 12
    readonly property real loneSpotRowGap: 16
    // To make room for larger folders the curtains are pulled back towards the edges of the
    // window: by up to about 2 inches each, and never so far that less than this is left of one.
    readonly property real curtainPullLimit: 192
    // On a show's page of season folders the curtains are at the same place for every show:
    // this share of the window's width is left of each (where they are for five folders in a
    // row at size 7). The folders fit between them, whatever their size and number in a row.
    readonly property real seasonCurtainShare: 0.0875
    readonly property real seasonCurtain: backdrop.style === "theater"
                                          ? Math.min(backdrop.curtainWidth, Math.round(root.width * seasonCurtainShare)) : 0
    readonly property real curtainLeast: 24
    // How far the outer spots stay away from the edges of the open backdrop: from the inner edge of
    // the curtains at the sides, from the top and from the bottom of the page. In logical pixels
    // (48 ≈ half an inch). The spots in between are spread evenly, so all the gaps are equal.
    readonly property real loneSpotEdgeInset: 48
    // --------------------------------------------------------------------------------------------

    // A show with more than one season opens to its season folders. Index of the season whose
    // episodes are shown, -1 while the season folders are shown.
    property int currentSeasonIndex: -1
    readonly property bool multiSeason: root.hasSeasonFolders(currentTitle)
    readonly property bool seasonFoldersShown: multiSeason && currentSeasonIndex < 0
    // The category of YouTube videos is open (by the name of its folder): its shows are folders
    // with the icon they have in the file manager, on a page like that of a show's season
    // folders. Never posters.
    readonly property bool inYouTube: currentCategory !== null && isYouTube(currentCategory)
    function isYouTube(category: var) : bool {
        return category.movies !== true
            && [category.name, category.path.split("/").pop()].some(name => name.toLowerCase().replace(/[^a-z]/g, "").includes("youtube"))
    }
    readonly property bool youTubeShown: inYouTube && currentTitle === null
    // The genre folders of the movies are on such a page too. (Where there are movies loose beside
    // them these are posters, and the page is a grid of posters.)
    function hasMovieFolders(category: var) : bool {
        return category.movies === true && category.titles.length > 0
            && category.titles.every(title => isMovieFolder(title))
    }
    readonly property bool movieFoldersShown: genresShown && currentTitle === null && hasMovieFolders(currentCategory)
    // The page of a genre: the folders in it (its collections) are as large as those on the page of
    // the genres and in the same places, the movies beside them are posters under them. (The same
    // where there are movies loose beside the genres.)
    readonly property var movieFolders: moviesShown && !movieFoldersShown ? gridTitles.filter(title => isMovieFolder(title)) : []
    readonly property var gridPosters: movieFolders.length > 0 ? gridTitles.filter(title => !isMovieFolder(title)) : gridTitles
    readonly property bool genreFoldersShown: currentTitle === null && movieFolders.length > 0
    // The picture of a folder of the movies: its own icon; a genre folder that has none and is
    // called as one of the usual genres ("Action", "sci-fi", "Animation") is shown with the
    // picture that comes with the app for it, unless that is switched off. Only shown: nothing
    // is written to the folder.
    function movieFolderIcon(folder: var) : string {
        if (folder.icon) {
            return folder.icon
        }
        if (folder.genre !== true || !LibrarySettings.builtInGenreIcons) {
            return ""
        }
        const picture = ({ action: "action", animated: "animated", animation: "animated", classic: "classic", classics: "classic",
                           comedy: "comedy", drama: "drama", horror: "horror", sciencefiction: "science-fiction",
                           scifi: "science-fiction" })[String(folder.name).toLowerCase().replace(/[^a-z]/g, "")]
        return picture ? Qt.resolvedUrl("icons/genres/genre-" + picture + ".png").toString() : ""
    }
    function isMovieFolder(title: var) : bool {
        return title.genre === true || title.collection === true
    }
    // the folders of a category are on the page for folders
    readonly property bool categoryFoldersShown: youTubeShown || movieFoldersShown
    // a page of folders is open: the season folders of a show, or those of a category
    readonly property bool folderPageShown: seasonFoldersShown || categoryFoldersShown
    // Movies as posters (those of a genre, of a collection) are between the curtains, which are
    // where they are on the page of the folders; as far from them as the folders there.
    readonly property bool moviePostersShown: collectionShown || (moviesShown && currentTitle === null && !movieFoldersShown)
    readonly property real moviePosterMargin: episodeCurtain > 0 ? seasonCurtain + loneSpotEdgeInset : 0
    // how wide they are, and what is left over at each side of so many in a row
    function moviePosterWidth(columns: int) : int {
        return Math.max(40, Math.floor((root.width - moviePosterMargin * 2 - (columns - 1) * Tuning.values.gridGapX) / columns))
    }
    function moviePosterSide(columns: int) : real {
        return Math.max(0, Math.floor((root.width - columns * moviePosterWidth(columns) - (columns - 1) * Tuning.values.gridGapX) / 2))
    }
    // the seasons whose episodes are listed: the opened one, or the only one of a single-season show
    // a collection of movies ("Kill Bill") is open: its movies are shown as posters
    readonly property bool collectionShown: currentTitle !== null && currentTitle.collection === true
    readonly property bool moviesShown: currentCategory !== null && currentCategory.movies === true

    // path of the genre folder ("Movies" > "Action") whose movies are shown, empty when none is open
    property string currentGenrePath: ""
    readonly property var currentGenre: {
        if (currentCategory !== null && currentGenrePath !== "") {
            for (const title of currentCategory.titles) {
                if (title.genre && title.path === currentGenrePath) {
                    return title
                }
            }
        }
        return null
    }
    // the genre folders of the movies (and the movies loose next to them) are shown, as on the drive
    readonly property bool genresShown: moviesShown && currentGenre === null
    // what the grid shows: the shows of a category or the movies of a genre, alphabetically;
    // or the genre folders, in the order of the drive
    readonly property var gridTitles: currentGenre !== null
        ? sortedTitles(currentGenre)
        : (genresShown ? currentCategory.titles : sortedTitles(currentCategory))

    // every movie of a movies category (or of a genre), the ones inside collections too
    function moviesOf(category: var) : var {
        const movies = []
        for (const title of category.titles) {
            if (title.genre) {
                for (const movie of root.moviesOf(title)) {
                    movies.push(movie)
                }
            } else if (title.collection) {
                for (const movie of title.movies) {
                    movies.push(movie)
                }
            } else {
                movies.push(title)
            }
        }
        return movies
    }

    // The lowest pages, where what is listed are the video files themselves: the episodes of a
    // season (or of a show without season folders, a channel of videos), the movies of a genre
    // or a collection; and the page of one movie. (A genre with nothing but collections in it
    // is a page of folders.)
    readonly property bool videoFilesShown: !eleganceOpen
        && (detailMovie !== null
            || (currentTitle !== null ? !seasonFoldersShown
                                      : currentGenre !== null && currentGenre.titles.some(title => title.collection !== true)))

    // path of every movie in the library -> { name, category }
    readonly property var movieIndex: {
        const index = {}
        for (const category of library.categories) {
            if (category.movies) {
                for (const movie of root.moviesOf(category)) {
                    index[movie.path] = {name: movie.name, category: category.name}
                }
            }
        }
        return index
    }

    // { name, category } when url is a movie of the library, else null
    function movieInfo(url: string) : var {
        if (url === "") {
            return null
        }
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        return root.movieIndex[path] ?? null
    }

    readonly property var shownSeasons: {
        if (!currentTitle || collectionShown) {
            return []
        }
        if (!multiSeason) {
            return currentTitle.seasons
        }
        return currentSeasonIndex >= 0 ? [currentTitle.seasons[currentSeasonIndex]] : []
    }
    signal playRequested(string path)
    // "Play from start" on a movie's page: from the beginning, wherever it had stopped
    signal playFromStartRequested(string path)
    // set by the window: where playback of a file stopped, in seconds
    property var positionOf: null

    // The "Get more" button of the top bar is there on a category's own grid and on the grids
    // of its genres (not in a collection, a show or a movie's page), unless it was switched
    // off for the category.
    readonly property bool getMoreShown: {
        if (root.currentCategory === null || root.currentTitle !== null || root.detailMovie !== null || root.eleganceOpen) {
            return false
        }
        return root.getMoreFor(root.currentCategory)
    }
    function getMoreFor(category: var) : bool {
        const same = path => path.replace(/\/+$/, "")
        const folder = Libraries.folders.find(entry => same(entry.path) === same(category.path))
        return folder ? folder.getMore !== false : true
    }

    // ---- a movie's page ----
    // the movie whose page is open { path, name, year, firstVideo }, null when none is
    property var detailMovie: null
    readonly property string detailVideo: detailMovie ? (detailMovie.firstVideo ?? detailMovie.path) : ""
    // (read again whenever something was played)
    property real detailPosition: 0
    property real detailProgress: 0

    function refreshDetail() : void {
        if (root.detailMovie === null) {
            return
        }
        root.detailProgress = WatchHistory.progress(root.detailVideo)
        root.detailPosition = root.positionOf ? root.positionOf(root.detailVideo) : 0
    }

    function openMovie(movie: var) : void {
        if (root.navigationAllowed()) {
            pageFade.turn(() => root.showMovie(movie))
        }
    }

    // (for when navigationAllowed() was asked already: it only says yes once per click)
    function showMovie(movie: var) : void {
        root.detailMovie = movie
        root.refreshDetail()
        // what it is, when that is not known yet: by the name its poster was matched to
        const match = posters.matchInfo(movie.path)
        const matched = (match.status === "matched" || match.status === "doubtful") && (match.matchedName ?? "") !== ""
        MovieInfo.request(root.detailVideo, matched ? match.matchedName : movie.name, movie.year || (match.year ?? ""))
    }

    function movieMenuItem(movie: var) : var {
        return {
            path: movie.path,
            name: movie.name,
            firstVideo: movie.firstVideo ?? movie.path,
            category: root.currentCategory.hint ?? root.currentCategory.name,
            poster: true,
            kind: "Movie",
            where: root.whereText(),
        }
    }

    // ---- playing on the TV (the library is then a window of its own, see Main.qml) ----
    // url of what is playing there, empty when nothing is
    property string nowPlayingUrl: ""

    readonly property string nowPlayingPath: nowPlayingUrl.startsWith("file://")
        ? decodeURIComponent(nowPlayingUrl.substring(7)) : nowPlayingUrl
    // the player is still open, but it was stopped or its file is at the end: nothing is lit
    property bool nowPlayingEnded: false
    // the file whose tile is lit
    readonly property string litPath: nowPlayingEnded ? "" : nowPlayingPath
    // where the playing file is in the library, null if it is not in it (or nothing is playing)
    readonly property var nowPlaying: root.locate(nowPlayingPath)
    // Everything on the way from the first page to what is playing glows: its category's
    // card, its show (or genre and collection), its season. Their paths; a season is
    // "<the show's path>#<its place among the seasons>".
    readonly property var nowPlayingLit: {
        const at = root.nowPlayingEnded ? null : root.nowPlaying
        const lit = {}
        if (at) {
            lit[at.category.path] = true
            if (at.show) {
                lit[at.show.path] = true
                lit[at.show.path + "#" + at.seasonIndex] = true
            } else {
                if (at.genre) {
                    lit[at.genre.path] = true
                }
                if (at.collection) {
                    lit[at.collection.path] = true
                }
            }
        }
        return lit
    }
    // the bar (and the things under it start below this)
    readonly property real topHeight: libraryToolBar.height
    // the outline of the top bar's buttons: one height for all of them, a text button's
    readonly property real barButtonHeight: rescanMeasure.implicitHeight

    // How large the top bar is: 1 as it was made, up to 2.5 times that (its bottom edge is
    // dragged; one size for every page). Everything on it grows with it, drawn at that size.
    readonly property real barZoom: barZoomDragged > 0 ? barZoomDragged : Math.max(1, Math.min(2.5, LibrarySettings.headerZoom))
    // while the edge is dragged: the size so far (saved when it is let go)
    property real barZoomDragged: 0
    // the text and the icons of the bar's buttons at that size (0: the style's own icon size)
    readonly property real barFontSize: Kirigami.Theme.defaultFont.pointSize * barZoom
    readonly property int barIconSize: barZoom > 1 ? Math.round(Kirigami.Units.iconSizes.smallMedium * barZoom) : 0
    readonly property real barTitleSize: headingSize.font.pointSize * barZoom

    // the name with a thin space on each side of "Tube" (room for its red box, see barTitle)
    function withTubeRoom(name: string) : string {
        const at = name.toLowerCase().indexOf("tube")
        return name.slice(0, at) + "\u2009" + name.slice(at, at + 4) + "\u2009" + name.slice(at + 4)
    }

    // (the size of a page name, to make it larger)
    Kirigami.Heading {
        id: headingSize

        level: 2
        visible: false
    }

    // (never seen: the name of every section as it is in the bar on its page, in full size, and the
    // buttons that are not the same there, for the arrows beside the name: see TopBarLayout's pages)
    Item {
        id: sectionSizes

        property int revision: 0
        readonly property var pages: {
            revision
            const found = []
            for (let i = 0; i < sectionNames.count; ++i) {
                const size = sectionNames.itemAt(i)
                if (size) {
                    found.push({ key: size.modelData.path, half: size.half, text: size.textWidth,
                                 // (the box with 4 and 5 of the movies is not counted: the page it is on makes
                                 // room for it, the arrows do not)
                                 widths: { perRow: root.barSmallWidth, movieColumns: 0, findMore: size.findMore, columns: size.columns } })
                }
            }
            return found
        }

        // the "More ..." button is as wide on every section as the longest of its words needs
        readonly property real moreWidth: {
            revision
            let widest = 0
            for (let i = 0; i < sectionNames.count; ++i) {
                widest = Math.max(widest, sectionNames.itemAt(i)?.moreWidth ?? 0)
            }
            return Math.ceil(widest)
        }

        visible: false

        Repeater {
            id: sectionNames

            model: categoriesFlow.shown
            onItemAdded: sectionSizes.revision++
            onItemRemoved: sectionSizes.revision++

            Item {
                id: sectionSize

                required property var modelData
                readonly property real half: nameSize.half
                readonly property real textWidth: nameSize.textWidth
                readonly property real findMore: root.getMoreFor(modelData) ? sectionSizes.moreWidth : 0
                readonly property real moreWidth: root.isYouTube(modelData) ? 0 : findMoreSize.implicitWidth
                // (for the place of the arrows: in a small bar only the numbers of the box count, and
                // the buttons of the page make room for the rest of it)
                readonly property real columns: !root.isYouTube(modelData) ? 0
                    : libraryToolBar.width / root.barZoom < Kirigami.Units.gridUnit * 64 ? columnsToggle.numbersWidth : columnsToggle.width

                // (all of it as in barTitle and its lettering; no Heading: that has a weight of its
                // own, which can be set after the section's)
                Text {
                    id: nameSize

                    readonly property string name: sectionSize.modelData.name
                    readonly property string styleKey: SectionFonts.keyOf(name)
                    readonly property var sectionFont: styleKey !== "" && !LibrarySettings.sectionFontsOff.includes(name.trim().toLowerCase())
                                                       ? SectionFonts.of(name) : null
                    readonly property var style: sectionFont !== null ? sectionFont.lettering : null
                    readonly property real size: sectionFont !== null ? root.barTitleSize * sectionFont.scale * 4 / 3 : 0
                    readonly property real outline: style ? (style.inner > 0 ? Math.max(1, size * style.inner) : 0)
                                                            + (style.outer > 0 ? Math.max(1, size * style.outer) : 0) : 0
                    readonly property real edge: style && style.depth > 0 ? Math.max(1, size * style.depth) * (style.depthSlant > 0 ? style.depthSlant : 0) : 0
                    readonly property real highlight: style && style.highlight > 0 ? Math.max(1, size * style.highlight) : 0
                    readonly property real textWidth: {
                        sizeMetrics.font // (measured again with the font it is in now)
                        implicitWidth
                        return sizeMetrics.advanceWidth(text) + (style ? Math.ceil(outline * 2.6 + edge) : 0)
                    }
                    // from its middle to the end of its letters, with their outlines
                    readonly property real half: {
                        sizeMetrics.font
                        implicitWidth
                        const letters = sizeMetrics.tightBoundingRect(text)
                        return style ? (letters.width - style.upright * letters.height + (style.snap === true ? Math.max(edge, highlight) : 0)) / 2 + outline
                                     : letters.width / 2
                    }

                    textFormat: Text.PlainText
                    text: styleKey === "youtube videos" && sectionFont !== null && name.toLowerCase().includes("tube") ? root.withTubeRoom(name)
                          : style && style.capitals === true ? name.toUpperCase() : name
                    font.pointSize: root.barTitleSize * (sectionFont ? sectionFont.scale : 1)
                    font.family: sectionFont ? sectionFont.family : headingSize.font.family
                    font.bold: sectionFont ? sectionFont.bold : headingSize.font.bold
                    font.variableAxes: sectionFont ? sectionFont.axes : ({})
                    font.letterSpacing: style ? (style.gap !== undefined ? size * style.gap : outline * style.spacing) : 0
                }

                FontMetrics {
                    id: sizeMetrics

                    font: nameSize.font
                }

                // (beside the name, not in it: it would take over its font)
                ToolButton {
                    id: findMoreSize

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize
                    text: Shop.findLabel(sectionSize.modelData.name, sectionSize.modelData.movies === true)
                }
            }
        }
    }

    // The bar's buttons come in two sizes: wide ones with a word (Back, Donate, Rescan, Add), as
    // wide as the widest of them is as the style makes it, so that no word is cut; and small ones
    // with just an icon (and the wide ones with just their icon, where the bar is short of room),
    // half of that. All as tall as the buttons are, and they grow with the bar.
    // Two small ones side by side, with the gap between them, are as wide as a wide one: the
    // slots of the bar (see TopBarLayout) are these two sizes.
    readonly property real barGap: Math.round(5 * barZoom)
    // (and the slots of the bar are half a small one, less the gap: a whole number of pixels)
    readonly property real barSmallWidth: {
        const small = Math.ceil((Math.max(backMeasure.implicitWidth, donateMeasure.implicitWidth, rescanMeasure.implicitWidth,
                                          addFolderMeasure.implicitWidth) - barGap) / 2)
        return small + (small - barGap) % 2
    }
    readonly property real barWideWidth: barSmallWidth * 2 + barGap
    // the icons of the wide buttons, as the style draws them
    readonly property real barWideIconSize: barIconSize > 0 ? barIconSize : 24

    // (never seen: the wide buttons as the style makes them, to know how wide they are)
    Item {
        visible: false

        ToolButton {
            id: backMeasure

            font.pointSize: root.barFontSize
            icon.width: root.barIconSize
            icon.height: root.barIconSize
            icon.name: backButton.icon.name
            text: backButton.text
        }

        ToolButton {
            id: donateMeasure

            font.pointSize: root.barFontSize
            text: donateButton.text
        }

        ToolButton {
            id: rescanMeasure

            font.pointSize: root.barFontSize
            icon.width: root.barIconSize
            icon.height: root.barIconSize
            icon.name: rescanButton.icon.name
            text: rescanButton.text
        }

        ToolButton {
            id: addFolderMeasure

            font.pointSize: root.barFontSize
            icon.width: root.barIconSize
            icon.height: root.barIconSize
            icon.name: addFolderButton.icon.name
            text: addFolderButton.text
        }
    }

    // Where a file is in the library, whatever page is open:
    // an episode { category, show, seasonIndex, episodeIndex } or
    // a movie { category, genre (or null), collection (or null), movie }; null if it is not there.
    function locate(path: string) : var {
        if (path === "") {
            return null
        }
        for (const category of library.categories) {
            if (category.movies) {
                const inTitles = (titles, genre) => {
                    for (const title of titles) {
                        if (title.genre) {
                            const found = inTitles(title.titles, title)
                            if (found) {
                                return found
                            }
                        } else if (title.collection) {
                            const movie = title.movies.find(entry => entry.path === path || entry.firstVideo === path)
                            if (movie) {
                                return {category: category, genre: genre, collection: title, movie: movie}
                            }
                        } else if (title.path === path || title.firstVideo === path) {
                            return {category: category, genre: genre, collection: null, movie: title}
                        }
                    }
                    return null
                }
                const found = inTitles(category.titles, null)
                if (found) {
                    return found
                }
                continue
            }
            for (const show of category.titles) {
                if (!show.seasons) {
                    continue
                }
                for (let s = 0; s < show.seasons.length; s++) {
                    const e = show.seasons[s].episodes.findIndex(episode => episode.path === path)
                    if (e >= 0) {
                        return {category: category, show: show, seasonIndex: s, episodeIndex: e}
                    }
                }
            }
        }
        return null
    }

    // "Change drive…" was asked for: the page to pick a drive is open
    property bool setupOpen: false
    // the gear on the home screen was clicked
    signal settingsRequested()
    // the window the library is in is full screen; toggled from the top bar's menu
    property bool fullScreen: false
    signal fullScreenToggleRequested()

    // F11: the library full screen, or not (in whichever window it is)
    Shortcut {
        sequence: "F11"
        enabled: root.visible
        onActivated: root.fullScreenToggleRequested()
    }
    // F as well, in the library's own window (with a TV connected): in the player's window the
    // player's F (its Toggle Fullscreen) already does the same there, and one key is not taken twice
    property bool fullScreenKeyF: false
    Shortcut {
        sequence: "F"
        enabled: root.visible && root.fullScreenKeyF
        onActivated: root.fullScreenToggleRequested()
    }
    // Ctrl+Left / Ctrl+Right: the arrows beside a section's name. Also only in the library's own
    // window: in the player's they are the player's (Seek Big Step), and would be taken twice.
    Shortcut {
        sequence: "Ctrl+Left"
        enabled: root.visible && root.fullScreenKeyF && root.previousSection !== null
        onActivated: root.openSection(root.previousSection)
    }
    Shortcut {
        sequence: "Ctrl+Right"
        enabled: root.visible && root.fullScreenKeyF && root.nextSection !== null
        onActivated: root.openSection(root.nextSection)
    }

    // the Help menu's "Support The Gallery": the same window as the Donate button's
    function openDonate() : void {
        donateDialog.bringUp()
    }

    // Back on the Elegance page, when it was opened from the player
    signal backToPlayerRequested()

    // The categories on the home screen: true for the wide cards with a mosaic of posters,
    // false for the folders' own icons from the file manager (CategoryTile.qml), which are
    // still read and kept up to date either way.
    readonly property bool categoryCards: true

    // The episode thumbnails. Until "Episodes per row" is picked they have the size set in the
    // code and as many as fit go in a row; with a number they scale to fill the width,
    // and the gap between them scales along.
    // The arrows to the show before and after (ShowArrow): how large they are, and the room at
    // each side of a page of episodes that is kept free for them, from the window's edge to
    // the thumbnails, so that an arrow is never over a thumbnail.
    readonly property int showArrowEdge: 14
    readonly property int showArrowSize: Math.round(Math.max(30, Math.min(46, Math.max(backdrop.sideWidth, 48) * 0.42)))
    // (beside a section's name: as large on all of them, also where the curtains are pulled back)
    readonly property int sectionArrowSize: Math.round(Math.max(30, Math.min(46, Math.max(backdrop.style === "theater" ? backdrop.curtainWidth : 0, 48) * 0.42)))
    // With curtains at the sides the thumbnails stay between them: the room at each side is
    // then the curtain (as wide as it is by itself, not pulled back) and a small gap.
    readonly property real episodeCurtain: backdrop.style === "theater" ? backdrop.curtainWidth : 0
    readonly property int episodeSideRoom: Math.max(showArrowEdge + showArrowSize + Kirigami.Units.largeSpacing,
                                                    Math.ceil(episodeCurtain) + Kirigami.Units.largeSpacing)
    // (at the right the scrollbar's room is part of it)
    readonly property int episodeRightRoom: Math.max(Kirigami.Units.largeSpacing, episodeSideRoom - showView.ScrollBar.vertical.width)

    // The width the episodes are laid out in: that of the page with the room of its scrollbar
    // always taken off, whether the scrollbar is there or not. (Laid out in the width that is
    // left next to the scrollbar, a page that just fits never settles: with the scrollbar the
    // thumbnails get smaller and the page shorter, so the scrollbar goes, so they get larger
    // and the page longer, so it comes back, without end.)
    readonly property real episodesWidth: showView.width - showView.ScrollBar.vertical.width
                                          - episodeSideRoom - episodeRightRoom
    readonly property int episodesFitting: Math.max(1, Math.floor((episodesWidth + Tuning.values.episodeGap)
                                                                  / (Tuning.values.episodeThumbSize + Tuning.values.episodeGap)))
    readonly property real episodeGapShare: Tuning.values.episodeGap / Tuning.values.episodeThumbSize
    readonly property int episodeThumbWidth: Tuning.episodesPerRow > 0
        ? Math.max(40, Math.floor(episodesWidth / (Tuning.episodesPerRow + (Tuning.episodesPerRow - 1) * episodeGapShare)))
        : Tuning.values.episodeThumbSize
    readonly property real episodeGap: Tuning.episodesPerRow > 0
        ? Math.floor((episodesWidth - Tuning.episodesPerRow * episodeThumbWidth) / Math.max(1, Tuning.episodesPerRow - 1))
        : Tuning.values.episodeGap

    readonly property int episodeRowSlack: Tuning.episodesPerRow > 0
        ? Math.max(0, Math.floor((episodesWidth - Tuning.episodesPerRow * episodeThumbWidth
                                  - (Tuning.episodesPerRow - 1) * episodeGap) / 2))
        : 0

    // movies start at 8 per row, shows at 9
    Binding {
        target: Tuning
        property: "defaultShowsPerRow"
        value: 8
    }

    // "Shows per row" is kept per category
    Binding {
        target: Tuning
        property: "category"
        value: root.currentCategory ? (root.currentCategory.settingsKey ?? root.currentCategory.name) : ""
    }
    // ... and in the movies per level: the genres' pages have one, the collections' another
    Binding {
        target: Tuning
        property: "page"
        value: !root.moviesShown ? ""
               : root.collectionShown ? root.movieLevelKey(root.currentCategory, "collections")
               : root.currentGenre !== null ? root.movieLevelKey(root.currentCategory, "genres") : ""
    }

    // The pages of the movies had one setting for all of them at first (the section's); now each
    // level has its own. The first time, a level gets what the section had.
    function carryMovieSettings() : void {
        const values = {}
        for (const section of library.categories) {
            const key = section.settingsKey ?? section.name
            if (section.movies !== true || section.titles.length === 0 || Tuning.overrides["perLevel." + key] === 1) {
                continue
            }
            const genres = section.titles.filter(title => title.genre === true)
            const collections = section.titles.concat(...genres.map(genre => genre.titles ?? []))
                                       .filter(title => title.collection === true)
            // (a level that has pages gets what the section had, unless it has its own already)
            const carry = (level, pages, what, sectionKey) => {
                const value = pages.length > 0 ? Tuning.overrides[sectionKey] : undefined
                const own = what + root.movieLevelKey(section, level)
                if (value !== undefined && value !== null && Tuning.overrides[own] === undefined) {
                    values[own] = value
                }
            }
            carry("genres", genres, "seasonLayout:", "seasonLayout:" + section.path)
            for (const what of ["showsPerRow.", "rowSpacing."]) {
                carry("genres", genres, what, what + key)
                carry("collections", collections, what, what + key)
            }
            values["perLevel." + key] = 1
        }
        if (Object.keys(values).length > 0) {
            Tuning.setRecords(values)
        }
    }
    Connections {
        target: library
        function onCategoriesChanged() {
            Qt.callLater(root.carryMovieSettings)
        }
    }

    // "Mark intro…" was chosen for the episode at path
    signal markIntroRequested(string path)
    // "Mark credits…" was chosen for the episode at path
    signal markCreditsRequested(string path)

    // { episodes: [paths], name } of the season of the open show that has the episode at url, else null
    function seasonOf(url: string) : var {
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        const show = root.showWith(path)
        if (show === null) {
            return null
        }
        for (const season of show.seasons) {
            if (season.episodes.some(episode => episode.path === path)) {
                return {episodes: season.episodes.map(episode => episode.path), name: season.name}
            }
        }
        return null
    }

    // intros and credits are found by sound, a season at a time: the seasons on screen now
    function analyseShownSeasons() : void {
        for (const season of root.shownSeasons) {
            IntroStore.queueSeason(season.episodes.map(episode => episode.path), season.name, true)
        }
    }

    // ... and the rest of the library in the background, when nothing is playing
    function analyseLibrary() : void {
        for (const category of library.categories) {
            if (category.movies) {
                // each movie on its own: where its credits start
                for (const movie of root.moviesOf(category)) {
                    IntroStore.queueMovie(movie.path)
                }
                continue
            }
            for (const title of category.titles) {
                for (const season of title.seasons) {
                    IntroStore.queueSeason(season.episodes.map(episode => episode.path), season.name, false)
                }
            }
        }
    }

    onShownSeasonsChanged: root.analyseShownSeasons()

    // The episode before (delta -1) or after (delta 1) the one at url, in the order of the open
    // show's page, across seasons. Empty at either end, null if url is not an episode of the show.
    // The show that has the episode at path: the open one, or (while the library is browsed
    // with something playing on the TV) the playing one. Null for anything else.
    function showWith(path: string) : var {
        const has = show => show.seasons.some(season => season.episodes.some(episode => episode.path === path))
        // the movies of a collection are not episodes: one does not lead to the next
        if (path !== "" && root.currentTitle && !root.collectionShown && has(root.currentTitle)) {
            return root.currentTitle
        }
        const playing = root.nowPlaying
        if (path !== "" && playing !== null && playing.show && has(playing.show)) {
            return playing.show
        }
        return null
    }

    function adjacentEpisode(url: string, delta: int) : var {
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        const show = root.showWith(path)
        if (show === null) {
            return null
        }
        const paths = []
        for (const season of show.seasons) {
            for (const episode of season.episodes) {
                paths.push(episode.path)
            }
        }
        const index = paths.indexOf(path)
        if (index < 0) {
            return null
        }
        const target = index + delta
        return target >= 0 && target < paths.length ? paths[target] : ""
    }

    // { show, episode } names of the episode at url if it belongs to the open show, else null
    function episodeInfo(url: string) : var {
        const movie = root.movieInfo(url)
        if (movie) {
            return {show: movie.category, episode: movie.name}
        }
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        const show = root.showWith(path)
        if (show === null) {
            return null
        }
        for (const season of show.seasons) {
            for (const episode of season.episodes) {
                if (episode.path === path) {
                    return {show: show.name, episode: episode.name}
                }
            }
        }
        return null
    }

    // True unless a page was opened a moment ago. Opening something starts a short lock,
    // so that the clicks of one (double or triple) click can never open two things in a row.
    function navigationAllowed() : bool {
        if (navigationLock.running) {
            return false
        }
        navigationLock.start()
        return true
    }

    function openTitle(title: var) : void {
        if (!root.navigationAllowed()) {
            return
        }
        pageFade.turn(() => {
            if (title.isMovie) {
                root.showMovie(title)
            } else if (title.genre) {
                root.currentGenrePath = title.path
            } else {
                root.currentTitle = title
            }
        })
    }

    // episodes of a season → season folders → category grid → home screen
    // The show, movie or collection in path, null if it is not in the library.
    function findTitle(path: string) : var {
        let found = null
        const search = titles => {
            for (const title of titles) {
                if (title.genre) {
                    search(title.titles)
                } else if (title.path === path) {
                    found = title
                }
            }
        }
        for (const category of library.categories) {
            search(category.titles)
        }
        return found
    }

    // Opens the page the episode at url is on: its season (or its show, if that has no season
    // folders), whatever was open before. Nothing changes for a file that is no episode of the
    // library (a movie's page is the one it was played from). For Back in the player.
    function openParentOf(url: string) : void {
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        if (path === "") {
            return
        }
        const holds = title => !title.genre && !title.isMovie && !title.collection && title.seasons
                               && title.seasons.some(season => season.episodes.some(episode => episode.path === path))
        for (const category of library.categories) {
            const show = category.titles.find(holds)
            if (!show) {
                continue
            }
            root.eleganceReturn = null
            root.eleganceFromPlayer = false
            root.eleganceOpen = false
            root.currentGenrePath = ""
            root.currentCategoryPath = category.path
            const season = show.seasons.findIndex(season => season.episodes.some(episode => episode.path === path))
            if (!root.currentTitle || root.currentTitle.path !== show.path) {
                root.currentTitle = show
            }
            // (a show without season folders lists its episodes on its own page)
            root.currentSeasonIndex = root.hasSeasonFolders(show) ? season : -1
            return
        }
    }

    // Opens the Elegance page over whatever is open; the button again returns there, Back goes to the first page.
    function openElegance(fromPlayer: bool) : void {
        if (root.eleganceOpen) {
            return
        }
        if (fromPlayer) {
            root.showElegance(true)
        } else {
            pageFade.turn(() => root.showElegance(false))
        }
    }

    function showElegance(fromPlayer: bool) : void {
        root.eleganceReturn = {
            category: root.currentCategoryPath,
            genre: root.currentGenrePath,
            title: root.currentTitle ? root.currentTitle.path : "",
            season: root.currentSeasonIndex,
        }
        root.eleganceFromPlayer = fromPlayer
        // (the player's bar has its own button, at the spot of the first page)
        root.eleganceHeldX = fromPlayer ? root.eleganceHomeX : eleganceButton.x
        root.eleganceHeldBottom = fromPlayer ? 0 : eleganceButton.Layout.bottomMargin
        root.currentTitle = null
        root.currentGenrePath = ""
        root.currentCategoryPath = ""
        root.eleganceOpen = true
    }

    function closeElegance() : void {
        if (root.eleganceFromPlayer) {
            root.leaveElegance()
        } else {
            pageFade.turn(root.leaveElegance)
        }
    }

    function leaveElegance() : void {
        const spot = root.eleganceReturn
        const fromPlayer = root.eleganceFromPlayer
        root.eleganceReturn = null
        root.eleganceFromPlayer = false
        root.eleganceOpen = false
        if (spot) {
            root.keepPlace = true
            root.currentCategoryPath = spot.category
            root.currentGenrePath = spot.genre
            const title = spot.title !== "" ? root.findTitle(spot.title) : null
            // (changing the title goes to its season folders, the season comes after it)
            root.currentTitle = title
            if (title !== null && spot.season >= 0 && spot.season < title.seasons.length) {
                root.currentSeasonIndex = spot.season
            }
            root.keepPlace = false
        }
        if (fromPlayer) {
            root.backToPlayerRequested()
        }
    }

    function goBack() : void {
        if (root.homeShown) {
            return
        }
        pageFade.turn(root.goUp)
    }

    function goUp() : void {
        // Always up one level, however one got here: a season → its show, a show → its
        // category, a category → the first page.
        if (root.eleganceOpen) {
            // Elegance is on the first page, wherever it was opened from
            root.eleganceReturn = null
            root.eleganceFromPlayer = false
            root.eleganceOpen = false
            return
        }
        if (root.detailMovie !== null) {
            // a movie's page → the grid it was opened from
            root.detailMovie = null
            return
        }
        if (root.multiSeason && root.currentSeasonIndex >= 0) {
            root.currentSeasonIndex = -1
        } else if (root.currentTitle !== null) {
            root.currentTitle = null
        } else if (root.currentGenre !== null) {
            // movies of a genre → the genre folders
            root.currentGenrePath = ""
        } else {
            root.currentGenrePath = ""
            root.currentCategoryPath = ""
        }
    }

    // Does the show open to season folders? With several seasons, and also with a single one
    // that is a folder of its own on the drive (every folder on the drive is shown as a folder).
    // Episodes that sit loose in the show's folder are listed right away.
    // The number of a season, -1 for a folder that is not a numbered season (Specials, Extras, ...).
    function seasonNumberOf(season: var) : int {
        if (season.number !== undefined) {
            return season.number
        }
        // a library saved before the number was part of it
        const match = /^(?:Season|Series|S)\s*0*(\d+)\b/i.exec(season.name ?? "")
        return match ? parseInt(match[1]) : -1
    }

    // ---- icon presets (see PresetStore) ----

    // changes whenever a preset is added or switched on or off
    readonly property int presetRevision: PresetStore.revision

    // The picture of a show or movie: the one of the preset the show uses, else a chosen or
    // downloaded poster, else an image found in its folder.
    function posterOf(title: var) : string {
        // (read here, so that whatever shows the picture follows a preset being switched)
        if (root.presetRevision < 0) {
            return ""
        }
        return PresetStore.showIcon(title.path) || posters.posterFor(title.path) || title.poster
    }

    // { icon, tab } of a season folder of the show that is open: the preset's, if the show
    // uses one that has a picture for it, else the folder's own.
    function seasonPicture(season: var) : var {
        if (root.presetRevision < 0) {
            return {icon: "", tab: {}}
        }
        const preset = root.currentTitle ? PresetStore.seasonIcon(root.currentTitle.path, root.seasonNumberOf(season), season.name ?? "") : {}
        if (preset.icon) {
            return preset
        }
        return {icon: season.icon ?? "", tab: season.tab ?? {}}
    }

    // the show that is open, as a pack is made of it: the pictures it and its seasons use now
    function presetOf(title: var) : var {
        const seasons = []
        for (const season of title.seasons) {
            // only seasons with a folder of their own have a picture
            if (!season.path || season.path === title.path) {
                continue
            }
            seasons.push({
                number: root.seasonNumberOf(season),
                name: season.name,
                icon: root.seasonPicture(season).icon,
                // the folder as it is called on the drive
                folder: season.path.split("/").pop(),
            })
        }
        return {
            name: title.name,
            // other spellings: the name without years and tags, and the name it was matched to online
            aliases: [posters.cleanName(title.name), posters.matchInfo(title.path).matchedName ?? ""].filter(name => name !== ""),
            showIcon: root.posterOf(title),
            seasons: seasons,
            // how the show's season folders are laid out now: goes into the pack
            layout: {perRow: root.seasonLayout.columns, folderSize: root.seasonLayout.size},
            // the colour of its tab labels now: what "Save as preset" starts with
            labelColor: PresetStore.labelColorFor(title.path),
        }
    }

    // How the season folders of the open show are laid out: { columns (4 or 5), size (the
    // step of "Folder size" for that many in a row), key }. Kept per show. A show that uses
    // a preset which brings a layout opens in that one, and what is changed while the preset
    // is on is kept apart (under key), so switching the preset off shows what the show had
    // before. A show that was never set: 5 in a row.
    readonly property var seasonLayout: {
        // (the page of a category's folders has one too)
        // (the movies: the page of the genres has one, and the genres' pages one together)
        if (root.moviesShown && root.currentGenre !== null && root.currentTitle === null) {
            return root.genreLayoutOf(root.currentCategory)
        }
        return root.layoutOf(root.moviesShown ? root.currentCategory
                             : root.currentTitle ?? (root.categoryFoldersShown ? root.currentCategory : null), root.liveActionShown)
    }
    // The pages inside the movies share their settings by level: every genre's page has those
    // of "genres", every collection's those of "collections" (and the page of the genres the
    // section's own). What a level's are kept under: "Movies//genres".
    function movieLevelKey(section: var, level: string) : string {
        return (section.settingsKey ?? section.name) + "//" + level
    }
    // the layout of the folders on the genres' pages: 5 in a row until it is set
    function genreLayoutOf(section: var) : var {
        return root.layoutOf(section, false, "seasonLayout:" + root.movieLevelKey(section, "genres"))
    }
    function layoutOf(title: var, liveAction: bool, ownKey = "") : var {
        if (!title || root.presetRevision < 0) {
            return {columns: 5, size: Tuning.seasonFolderDefault, rows: Tuning.rowSpacingDefault, key: ""}
        }
        const preset = ownKey !== "" ? {} : PresetStore.layoutFor(title.path)
        const key = ownKey !== "" ? ownKey : "seasonLayout:" + title.path + (preset.pack ? "#" + preset.pack : "")
        const saved = Tuning.record(key)
        // (never set: 5 in a row, the genres on the movies' own page 4)
        const columns = saved.columns === 4 || saved.columns === 5 ? saved.columns
                        : (preset.columns ?? (title.movies === true && ownKey === "" ? 4 : 5))
        // (what a show has until it is set: larger folders in closer rows for live action)
        const usual = columns === 5 && liveAction ? {size: 7, rows: Tuning.rowSpacingTightest}
                                                            : {size: Tuning.seasonFolderDefault, rows: Tuning.rowSpacingDefault}
        let size = saved["size" + columns]
        if (!(size >= 1 && size <= Tuning.seasonFolderSteps)) {
            size = preset.columns === columns && preset.size >= 1 ? preset.size : usual.size
        }
        // (the row spacing of that layout: only what was picked here, a preset brings none)
        const rows = saved["rows" + columns]
        return {columns: columns, size: size,
                rows: rows >= Tuning.rowSpacingTightest && rows <= Tuning.rowSpacingRoomiest ? rows : usual.rows, key: key}
    }

    // the open category holds live action shows: by its folder's name ("Live Action", "live-action")
    readonly property bool liveActionShown: currentCategory !== null && !moviesShown
        && String(currentCategory.name).toLowerCase().replace(/[^a-z]/g, "") === "liveaction"

    function setSeasonLayout(what: string, value: int) : void {
        if (root.seasonLayout.key === "") {
            return
        }
        const changed = Object.assign({}, Tuning.record(root.seasonLayout.key))
        changed[what] = value
        Tuning.setRecord(root.seasonLayout.key, changed)
    }

    // what the user's own preset of the show is called (their newest one), empty if they made none
    function ownPresetName(title: var) : string {
        const creator = LibrarySettings.presetCreator.trim()
        const own = PresetStore.stateFor(title.path, title.name).packs.filter(pack => pack.creator === creator)
        own.sort((a, b) => b.version - a.version)
        return own.length > 0 ? own[0].name : ""
    }

    // a show's page (not a movie, a collection or a genre): where its preset controls are
    readonly property bool showPageShown: currentTitle !== null && !moviesShown && !collectionShown && currentTitle.isMovie !== true

    // The labels on the tabs of the season folders are part of a preset's look: a show has
    // them only while a preset is switched on for it and the look is "Labelled" (the Folders
    // button). No preset, or the "Plain" look: no labels.
    function hasTabLabels(title: var) : bool {
        return LibrarySettings.seasonTabLabels && root.presetOn(title)
    }

    // a preset is switched on for the show: its page has the Labelled / Plain button
    function presetOn(title: var) : bool {
        if (!title || root.presetRevision < 0) {
            return false
        }
        return PresetStore.stateFor(title.path, title.name).on === true
    }

    // What is written on the tab of a season's folder: "No. 3" (or "S 3", "SE 3", as set) for a numbered season,
    // the folder's own name for any other (Specials, Extras, ...).
    function tabLabelOf(season: var) : string {
        const number = root.seasonNumberOf(season)
        if (number < 0) {
            return season.name ?? ""
        }
        // two digits, if that is set: No. 03, S03
        const digits = LibrarySettings.seasonTabLabelTwoDigits ? String(number).padStart(2, "0") : String(number)
        // always a space between the letters and the number
        const style = LibrarySettings.seasonTabLabelStyle
        return (style === "short" ? "S %1" : style === "se" ? "SE %1" : "No. %1").arg(digits)
    }

    function hasSeasonFolders(title: var) : bool {
        if (!title || !title.seasons || title.collection) {
            return false
        }
        if (title.seasons.length > 1) {
            return true
        }
        if (title.seasons.length < 1) {
            return false
        }
        const path = title.seasons[0].path ?? ""
        return path !== "" && path !== title.path
    }

    // how a season is known in the list of removed items (as HiddenStore::seasonKey)
    function seasonKey(title: var, season: var) : string {
        const path = season.path ?? ""
        return path !== "" && path !== title.path ? path : title.path + "//" + season.name
    }

    // where the open page is, for the list of removed items: "Movies > Classic > Kill Bill"
    function whereText() : string {
        const parts = []
        if (root.currentCategory) {
            parts.push(root.currentCategory.name)
        }
        if (root.currentGenre) {
            parts.push(root.currentGenre.name)
        }
        if (root.currentTitle) {
            parts.push(root.currentTitleName)
            if (root.multiSeason && root.currentSeasonIndex >= 0) {
                parts.push(root.currentTitle.seasons[root.currentSeasonIndex].name)
            }
        }
        return parts.join(" > ")
    }

    // The library changed (rescan, something removed or restored): the open show, collection
    // and season are looked up again, so the page shows what is there now. A page whose
    // show or season is gone closes to the level above.
    function refreshCurrentTitle() : void {
        if (root.currentTitle === null) {
            return
        }
        const path = root.currentTitle.path
        const season = root.multiSeason && root.currentSeasonIndex >= 0
            ? root.seasonKey(root.currentTitle, root.currentTitle.seasons[root.currentSeasonIndex]) : ""
        let found = null
        const search = titles => {
            for (const title of titles) {
                if (title.genre) {
                    search(title.titles)
                } else if (title.path === path) {
                    found = title
                }
            }
        }
        for (const category of library.categories) {
            search(category.titles)
        }
        // (changing the title goes back to its season folders)
        const down = seasonsView.contentY - seasonsView.originY
        root.keepPlace = true
        root.currentTitle = found
        if (found !== null && season !== "" && root.hasSeasonFolders(found)) {
            root.currentSeasonIndex = found.seasons.findIndex(entry => root.seasonKey(found, entry) === season)
        }
        root.keepPlace = false
        // (its episodes are listed anew: still as far down as they were)
        Qt.callLater(() => {
            seasonsView.forceLayout()
            const most = seasonsView.contentHeight + seasonsView.bottomMargin - seasonsView.height
            seasonsView.contentY = seasonsView.originY + Math.max(-seasonsView.topMargin, Math.min(most, down))
        })
    }

    // an empty folder is open: a genre or collection without movies, a show or season without episodes
    readonly property bool nothingHere: {
        if (root.currentTitle !== null) {
            if (root.collectionShown) {
                return root.currentTitle.movies.length === 0
            }
            return !root.seasonFoldersShown && root.shownSeasons.every(season => season.episodes.length === 0)
        }
        return root.currentGenre !== null && root.currentGenre.titles.length === 0
    }

    // the files of the open folder that are not shown, and why (from the scan): an empty page
    // says so instead of being blank, a page with tiles has a small line at the bottom
    readonly property var skippedHere: {
        if (root.currentTitle === null || root.collectionShown || !root.currentTitle.skipped) {
            return []
        }
        const all = root.currentTitle.skipped
        const showPath = root.currentTitle.path
        if (root.seasonFoldersShown) {
            return all.filter(file => file.folder === showPath)
        }
        if (root.currentSeasonIndex >= 0) {
            const seasonPath = root.currentTitle.seasons[root.currentSeasonIndex].path
            if (seasonPath && seasonPath !== showPath) {
                return all.filter(file => file.folder === seasonPath || file.folder.startsWith(seasonPath + "/"))
            }
        }
        return all
    }
    // ---- the top bar's layout, one for each section ----
    // (see TopBarLayout) Saved by the section's folder, as "topBar:<folder>"; a section that has
    // none has the default one. The home page's is in LibrarySettings, as the one for all pages was.
    function barLayoutKey(path: string) : string {
        return "topBar:" + path.replace(/\/+$/, "")
    }
    // What the bar of each kind of page is like until its buttons are dragged: the slots of
    // the buttons (counted from the nearest end of the bar), "inside": from which slots on
    // they are between the arrows and the name; "arrows": the layout the arrows' place is
    // from; "spread": how far the arrows are from the name (see TopBarLayout.arrowsSaved).
    readonly property var barDefaults: ({
        home: { slots: "back:L0,gear:L0,columns:L8,perRow:L10,tabLabel:L11,title:C0,findMore:R0,switcher:R0,busy:R0,fetching:R0,presetBox:R0,donate:R6,info:R7,brush:R10,hover:R12,addFolder:R13,rescan:R17" },
        shows: { slots: "back:L0,gear:L0,perRow:L5,movieColumns:L5,findMore:L8,columns:L8,tabLabel:L11,title:C0,donate:R0,switcher:R0,busy:R0,fetching:R0,presetBox:R0,brush:R5,info:R7,hover:R8,addFolder:R13,rescan:R17",
                 inside: "L15:R15" },
        movies: { slots: "back:L0,gear:L0,perRow:L5,movieColumns:L8,columns:L8,tabLabel:L11,title:C0,donate:R0,switcher:R0,busy:R0,fetching:R0,presetBox:R0,findMore:R4>,info:R7,brush:R10>,hover:R12>,addFolder:R13,rescan:R17",
                  inside: "L15:R15" },
        youTube: { slots: "back:L0,gear:L0,perRow:L5,movieColumns:L5,columns:L8,findMore:L8,tabLabel:L11,title:C0,donate:R0,switcher:R0,busy:R0,fetching:R0,presetBox:R0,brush:R5,info:R7,hover:R8,addFolder:R13,rescan:R17",
                   inside: "L16:R15" },
        arrows: { slots: "back:L0,gear:L0,perRow:L5,movieColumns:L5,findMore:L7,columns:L8,tabLabel:L11,title:C0,donate:R0,switcher:R0,busy:R0,fetching:R0,presetBox:R0,brush:R5,info:R7,hover:R8,addFolder:R13,rescan:R17" },
        spread: "179.821:L15:R15",
    })
    // a saved layout, or the one that kind of page starts with where nothing was saved
    function barLayoutOr(saved: var, kind: string) : var {
        return saved.slots || saved.older || saved.order ? saved : Object.assign({}, root.barDefaults[kind], { byDefault: true })
    }
    readonly property var savedHomeBarLayout: ({ slots: LibrarySettings.topBarFineSlots,
                                                 older: LibrarySettings.topBarSlots, order: LibrarySettings.topBarOrder })
    readonly property var homeBarLayout: Object.assign({ key: "" }, root.barLayoutOr(root.savedHomeBarLayout, "home"))
    readonly property string barKind: root.moviesShown ? "movies" : root.currentCategory !== null && root.isYouTube(root.currentCategory) ? "youTube" : "shows"
    readonly property var barLayout: root.currentCategoryPath === "" ? root.homeBarLayout
        : Object.assign({}, root.barLayoutOr(Tuning.overrides.topBarBefore === undefined ? root.savedHomeBarLayout
                                                                                          : Tuning.record(root.barLayoutKey(root.currentCategoryPath)), root.barKind),
                        { key: root.currentCategoryPath })
    // the layout the arrows' place is from: the one they were last put in, else the first one
    readonly property var barCommon: {
        const saved = Tuning.overrides.topBarArrows
        if (saved && (saved.slots || saved.older || saved.order)) {
            return saved
        }
        const home = root.savedHomeBarLayout
        return home.slots || home.older || home.order ? Object.assign({ key: "" }, home) : root.barDefaults.arrows
    }
    // The first time: there was one layout for all the pages until then, and every section there is
    // starts as a copy of it (those of another library when that is opened).
    function copyBarLayouts() : void {
        const first = Tuning.overrides.topBarBefore === undefined
        const before = first ? { slots: LibrarySettings.topBarFineSlots, older: LibrarySettings.topBarSlots, order: LibrarySettings.topBarOrder,
                                 inside: /:(L\d+:R\d+)$/.exec(LibrarySettings.sectionArrowSpread)?.[1] ?? "",
                                 libraries: Libraries.libraries.map(entry => entry.id) } : Tuning.record("topBarBefore")
        if (!first && !before.libraries?.includes(Libraries.currentId)) {
            return
        }
        const layout = { slots: before.slots, older: before.older, order: before.order, inside: before.inside }
        const values = {}
        for (const folder of Libraries.folders) {
            values[root.barLayoutKey(folder.path)] = layout
        }
        if (first) {
            values.topBarArrows = layout
        }
        values.topBarBefore = Object.assign({}, before, { libraries: before.libraries.filter(id => id !== Libraries.currentId) })
        Tuning.setRecords(values)
    }
    Component.onCompleted: {
        root.copyBarLayouts()
        Qt.callLater(root.carryMovieSettings)
    }
    Connections {
        target: Libraries

        function onChanged() {
            root.copyBarLayouts()
        }
    }
    readonly property bool sectionLayoutsDefault: library.categories.every(category => {
        const layout = Tuning.record(root.barLayoutKey(category.path))
        return !layout.slots && !layout.older && !layout.order
    })
    // "Reset top bar layout" in the settings: the same as "Reset top bar layout" on the first
    // page and "Reset all sections", both of the bar's own menu
    function resetAllBarLayouts() : void {
        if (root.currentCategoryPath === "") {
            topBar.reset()
        } else {
            LibrarySettings.topBarFineSlots = ""
            LibrarySettings.topBarSlots = ""
            LibrarySettings.topBarOrder = ""
            LibrarySettings.save()
        }
        root.resetSectionLayouts()
    }
    Connections {
        target: Tuning

        function onBarResetRequested() {
            root.resetAllBarLayouts()
        }
    }
    function resetSectionLayouts() : void {
        const values = {}
        for (const category of library.categories) {
            values[root.barLayoutKey(category.path)] = {}
        }
        if (root.currentCategoryPath !== "") {
            topBar.reset()
        }
        Tuning.setRecords(values)
    }

    // The kind of page that is open, for the look of the tile under the mouse (each kind keeps
    // its own, in every section; what was picked when it was one for all of them until then): "home", "grid" (the shows, movies or videos of a library folder, a genre, a
    // collection), "folders" (a show's season folders), "episodes"; "" where there are no tiles
    readonly property string hoverLevel: {
        if (root.eleganceOpen) {
            return ""
        }
        if (root.homeShown) {
            return "home"
        }
        if (root.currentTitle === null || root.collectionShown) {
            return root.currentCategory !== null ? "grid" : ""
        }
        if (root.currentTitle.isMovie === true) {
            return ""
        }
        return root.seasonFoldersShown ? "folders" : "episodes"
    }
    readonly property string hoverKey: "hoverOutline:" + root.currentCategoryPath
    // there: a thin white outline instead of the glow
    readonly property bool hoverOutline: {
        const own = root.currentCategoryPath !== "" ? Tuning.record(root.hoverKey)[root.hoverLevel] : undefined
        if (own !== undefined) {
            return own === true
        }
        switch (root.hoverLevel) {
        case "home":
            return LibrarySettings.hoverOutlineHome
        case "grid":
            return LibrarySettings.hoverOutlineGrid
        case "folders":
            return LibrarySettings.hoverOutlineFolders
        case "episodes":
            return LibrarySettings.hoverOutlineEpisodes
        }
        return false
    }
    function setHoverOutline(outline: bool) : void {
        if (root.hoverLevel === "home") {
            LibrarySettings.hoverOutlineHome = outline
            LibrarySettings.save()
        } else if (root.hoverLevel !== "" && root.currentCategoryPath !== "") {
            const changed = Object.assign({}, Tuning.record(root.hoverKey))
            changed[root.hoverLevel] = outline
            Tuning.setRecord(root.hoverKey, changed)
        }
    }

    // the line at the bottom is opened: the note is shown above it
    property bool skippedOpen: false
    onSkippedHereChanged: skippedOpen = false

    // "29 files skipped: 28 hidden (name starts with a dot), 1 has no video ending."
    function skippedSummary(files: var) : string {
        const count = reason => files.filter(file => file.reason === reason).length
        const parts = []
        const hidden = count("hidden")
        const notVideo = count("notVideo")
        const unreadable = count("unreadable")
        if (hidden > 0) {
            parts.push("%1 hidden (name starts with a dot)".arg(hidden))
        }
        if (notVideo > 0) {
            parts.push("%1 %2 no video ending".arg(notVideo).arg(notVideo === 1 ? "has" : "have"))
        }
        if (unreadable > 0) {
            parts.push("%1 can't be read".arg(unreadable))
        }
        return "%1 %2 skipped: %3.".arg(files.length).arg(files.length === 1 ? "file" : "files").arg(parts.join(", "))
    }

    // the skipped files by reason, each with up to 5 of their names
    function skippedGroups(files: var) : var {
        const reasons = [{reason: "hidden", title: "Hidden (the name starts with a dot):"},
                         {reason: "notVideo", title: "No video file ending:"},
                         {reason: "unreadable", title: "Can't be read:"}]
        const groups = []
        for (const entry of reasons) {
            const names = files.filter(file => file.reason === entry.reason).map(file => file.name)
            if (names.length > 0) {
                groups.push({title: entry.title, names: names.slice(0, 5), more: Math.max(0, names.length - 5)})
            }
        }
        return groups
    }

    function sortedTitles(category: var) : var {
        if (!category) {
            return []
        }
        // as on the drive: the folders first, then the files, each by name (see Library)
        return category.titles
    }

    // up to 4 posters for a category's collage, taken from its first titles that have one
    function collagePosters(category: var, count = 4) : var {
        const urls = []
        const titles = category && category.movies
            ? root.moviesOf(category).sort((a, b) => a.name.localeCompare(b.name, undefined, {numeric: true, sensitivity: "base"}))
            : root.sortedTitles(category)
        for (const title of titles) {
            const url = root.posterOf(title)
            if (url !== "") {
                urls.push(url)
            }
            if (urls.length === count) {
                break
            }
        }
        return urls
    }

    // list of { path, name, category } of every title, for the poster lookup
    function allTitles() : var {
        const titles = []
        for (const category of library.categories) {
            // a collection has no poster of its own, its movies do
            const entries = category.movies ? root.moviesOf(category) : category.titles
            for (const title of entries) {
                titles.push({path: title.path, name: title.name, category: category.hint ?? category.name})
            }
        }
        return titles
    }

    // thumbnails of a page that was closed don't need to be made any more
    onCurrentTitleChanged: {
        episodeThumbnails.cancelPending()
        root.currentSeasonIndex = -1
    }

    onCurrentSeasonIndexChanged: episodeThumbnails.cancelPending()

    // Every page starts at its top when it is opened. Back on a page that was left for one
    // inside it, it is where it was.
    readonly property string pageKey: {
        const steps = []
        if (root.currentCategoryPath !== "") {
            steps.push(root.currentCategoryPath)
        }
        if (root.currentGenrePath !== "") {
            steps.push(root.currentGenrePath)
        }
        if (root.currentTitle !== null) {
            steps.push(root.currentTitle.path)
            if (root.currentSeasonIndex >= 0) {
                steps.push(root.currentSeasonIndex)
            }
        }
        return steps.map(step => step + "\n").join("")
    }
    property string lastPageKey: ""
    // the page that is open is only put back in its place, not opened
    property bool keepPlace: false

    onPageKeyChanged: {
        const back = root.lastPageKey.startsWith(root.pageKey)
        root.lastPageKey = root.pageKey
        if (!back && !root.keepPlace) {
            if (root.currentTitle === null && root.currentGenrePath === "") {
                seasonsGrid.categoryY = 0
            }
            root.pageToTop()
            // (and once what is on the page has changed)
            Qt.callLater(root.pageToTop)
        }
    }

    // (asked of the title itself: what is worked out from it may not be up to date yet)
    function pageToTop() : void {
        const title = root.currentTitle
        if (title === null) {
            categoryView.contentItem.contentY = 0
            if (root.categoryFoldersShown) {
                seasonFoldersView.contentItem.contentY = 0
            }
        } else if (title.collection === true) {
            collectionView.contentItem.contentY = 0
        } else if (root.currentSeasonIndex < 0 && root.hasSeasonFolders(title)) {
            seasonFoldersView.contentItem.contentY = 0
        } else {
            // (laid out first: where its top is, is known then)
            seasonsView.forceLayout()
            seasonsView.contentY = seasonsView.originY - seasonsView.topMargin
        }
    }

    // the file manager's video thumbnails, missing ones are made in the background
    EpisodeThumbnails {
        id: episodeThumbnails
    }

    Timer {
        id: navigationLock

        interval: 400
    }

    Library {
        id: library

        onCategoriesChanged: {
            root.refreshCurrentTitle()
            posters.ensurePosters(root.allTitles())
            root.analyseLibrary()
        }
        Component.onCompleted: {
            posters.ensurePosters(root.allTitles())
            root.analyseLibrary()
        }
    }

    // posters are looked up online in the background and cached in the app's data folder
    PosterStore {
        id: posters
    }

    // nothing below the library (the video) gets mouse events
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
        onClicked: function(mouse) {
            if (mouse.button === Qt.BackButton) {
                root.goBack()
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Kirigami.Theme.backgroundColor
    }

    // the backdrop chosen in the settings, under the bar with the title
    Backdrop {
        id: backdrop

        anchors.fill: parent
        anchors.topMargin: root.topHeight
        style: LibrarySettings.backdrop
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ToolBar {
            id: libraryToolBar

            // a very narrow window: the buttons are just their icons and the sliders have no
            // name in front, so that everything on the bar still fits
            readonly property bool narrow: width / root.barZoom < Kirigami.Units.gridUnit * 28

            Layout.fillWidth: true
            // (its own height as it was made, times the size it is dragged to)
            Layout.preferredHeight: Math.round(implicitHeight * root.barZoom)

            // right-click anywhere on the bar (but on what has a menu of its own): lock its size
            // or its buttons, or its buttons back in their own order
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: mouse => {
                    // on a section's name (on its own page): its Special font too, at the top
                    const onName = barTitle.visible && barTitle.sectionKey !== ""
                                   && barTitle.contains(mapToItem(barTitle, mouse.x, mouse.y))
                                   && Math.abs(mapToItem(barTitle, mouse.x, mouse.y).x - barTitle.width / 2) <= barTitle.width / 2 - barTitle.besideFree
                    barMenu.onArrow = false
                    barMenu.section = onName ? barTitle.sectionKey : ""
                    barMenu.popup()
                }
            }

            // Its bottom edge: dragged down the bar is taller, up shorter (from its size as it
            // was made to 2.5 times that); a double-click puts it back to that. Not while its size
            // is locked (right-click on the bar: Lock header size): then it stays as it is, and a
            // try at dragging it shows why.
            MouseArea {
                id: barEdge

                readonly property bool locked: LibrarySettings.headerSizeLocked

                property real startY: 0
                property real startHeight: 1
                property real startZoom: 1

                // (on the bar itself: what is put in it is kept inside its padding)
                parent: libraryToolBar
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 6
                z: 10
                hoverEnabled: true
                preventStealing: true
                // (on it, and all the while it is dragged)
                readonly property bool resizing: (containsMouse || pressed) && !locked
                onResizingChanged: library.setResizeCursor(resizing)
                onPressed: mouse => {
                    hinted = false
                    startY = mapToItem(root, mouse.x, mouse.y).y
                    startHeight = Math.max(1, libraryToolBar.height)
                    startZoom = root.barZoom
                }
                // (this press was told the size is locked)
                property bool hinted: false
                onPositionChanged: mouse => {
                    if (pressed && locked) {
                        if (!hinted && Math.abs(mapToItem(root, mouse.x, mouse.y).y - startY) > 6 * root.barZoom) {
                            hinted = true
                            topBar.lockedHint(mapToItem(toolRow, mouse.x, mouse.y).x,
                                              "Header size is locked (right-click to unlock)")
                        }
                    } else if (pressed) {
                        const down = mapToItem(root, mouse.x, mouse.y).y - startY
                        root.barZoomDragged = Math.max(1, Math.min(2.5, startZoom * (startHeight + down) / startHeight))
                    }
                }
                onReleased: {
                    if (root.barZoomDragged > 0) {
                        LibrarySettings.headerZoom = root.barZoomDragged
                        LibrarySettings.save()
                        root.barZoomDragged = 0
                    }
                }
                onDoubleClicked: {
                    if (locked) {
                        return
                    }
                    root.barZoomDragged = 0
                    // (the size it has until it is changed)
                    LibrarySettings.headerZoom = 1.3958333333333333
                    LibrarySettings.save()
                }
            }

            // (its things are put in their slots by topBar below)
            Item {
                id: toolRow

                anchors.fill: parent

                BarButton {
                    id: backButton

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize
                    iconSize: root.barWideIconSize
                    implicitWidth: display === AbstractButton.IconOnly ? root.barSmallWidth : root.barWideWidth
                    implicitHeight: root.barButtonHeight

                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "back"; bar: topBar }

                    text: KI18n.i18nc("@action:button go back one level in the library", "Back")
                    icon.name: "go-previous"
                    visible: root.currentTitle !== null || root.currentCategory !== null || root.eleganceOpen
                    // (just its icon in a very narrow window, or where the bar has no room for its word)
                    display: libraryToolBar.narrow || topBar.crowded ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    // A single click. The short lock makes a fast double-click go back exactly one level.
                    onClicked: {
                        if (root.navigationAllowed()) {
                            root.goBack()
                        }
                    }
                }

                Kirigami.Heading {
                    id: barTitle

                    // the page's name, and where it is broken onto a second line (-1: nowhere;
                    // set by topBar, where the bar has no room for it on one)
                    readonly property string fullName: root.currentTitle
                          ? (root.multiSeason && root.currentSeasonIndex >= 0
                             ? "%1  —  %2".arg(root.currentTitleName).arg(root.currentTitle.seasons[root.currentSeasonIndex].name)
                             : root.currentTitleName)
                          : root.currentGenre
                            ? root.currentGenre.name
                            : root.currentCategory
                              ? (tubeBoxShown ? root.withTubeRoom(root.currentCategory.name)
                                 : capitalsShown ? root.currentCategory.name.toUpperCase() : root.currentCategory.name)
                              : capitalsShown ? KI18n.i18nc("@title", "Library").toUpperCase() : KI18n.i18nc("@title", "Library")
                    // the YouTube Videos page: "Tube" in a red box, as in YouTube's classic logo
                    // (a thin space on each side of it makes room for the box); not with its
                    // Special font off
                    readonly property bool tubeBoxShown: styleKey === "youtube videos" && sectionFont !== null
                                                         && root.currentCategory.name.toLowerCase().includes("tube")
                    // (in capitals, where the section's lettering is in them)
                    readonly property bool capitalsShown: sectionFont !== null && sectionFont.lettering !== null
                                                          && sectionFont.lettering.capitals === true
                    property int splitAt: -1
                    // on a main section's own page its name is in that section's font (see
                    // SectionFonts.qml), unless that was switched off (right-click on the name:
                    // Special font); a show's or a genre's name is in the normal one
                    // (and on the home page "Library", in its brass plaque: key "library", no section's)
                    readonly property string styleKey: root.currentTitle === null && !root.currentGenre
                                                       ? (root.currentCategory !== null ? SectionFonts.keyOf(root.currentCategory.name) : "library")
                                                       : ""
                    // (what its Special font is switched off by: the section's own name, as two
                    // sections, "Movies" and "Cinema", can be in the same style)
                    readonly property string sectionKey: styleKey === "" || styleKey === "library" ? styleKey
                                                         : root.currentCategory.name.trim().toLowerCase()
                    readonly property var sectionFont: sectionKey !== "" && !LibrarySettings.sectionFontsOff.includes(sectionKey)
                                                       ? (styleKey === "library" ? SectionFonts.ofLibrary() : SectionFonts.of(root.currentCategory.name))
                                                       : null
                    // how wide it is on one line, and where it breaks best onto two (at the space
                    // that makes the longer of the two lines the shortest)
                    // (measured again whenever the text is laid out again: a font just loaded can
                    // measure differently a moment later, with nothing else about it changed)
                    readonly property real oneLineWidth: {
                        implicitWidth
                        return titleMetrics.advanceWidth(fullName) + letteringRoom
                    }
                    // A section's name in its style that is longer than the bar has room for is made
                    // just so much smaller that it fits, on one line (fit: 1, its full size; set by
                    // topBar). Not the names the styles are called by ("Live Action"): they are short.
                    // (On a section's own page any name: the arrows beside it stay where they are.)
                    readonly property bool shrinks: root.barArrowsShown || (sectionFont !== null && styleKey !== "library" && sectionKey !== styleKey)
                    property real fit: 1
                    readonly property real nameSize: root.barTitleSize * (shrinks ? fit : 1)
                    // (how wide it is in its full size)
                    readonly property real fullWidth: {
                        implicitWidth
                        fullMetrics.font // (measured again with the font it is in now)
                        return shrinks ? fullMetrics.advanceWidth(fullName) + letteringRoom / fit : oneLineWidth
                    }
                    onFullWidthChanged: topBar.later()
                    FontMetrics {
                        id: fullMetrics

                        font.pointSize: root.barTitleSize * (barTitle.sectionFont ? barTitle.sectionFont.scale : 1)
                        font.family: barTitle.font.family
                        font.bold: barTitle.font.bold
                        font.variableAxes: barTitle.font.variableAxes
                        font.letterSpacing: barTitle.font.letterSpacing / (barTitle.shrinks ? barTitle.fit : 1)
                    }
                    readonly property var twoLines: {
                        implicitWidth
                        let best = { at: -1, width: oneLineWidth }
                        if (shrinks) {
                            return best
                        }
                        for (let at = fullName.indexOf(" "); at > 0; at = fullName.indexOf(" ", at + 1)) {
                            const first = fullName.slice(0, at).trim()
                            const second = fullName.slice(at + 1).trim()
                            if (first === "" || second === "") {
                                continue
                            }
                            const width = Math.max(titleMetrics.advanceWidth(first), titleMetrics.advanceWidth(second))
                            if (best.at < 0 || width < best.width) {
                                best = { at: at, width: width }
                            }
                        }
                        return best
                    }

                    font.pointSize: nameSize * (sectionFont ? sectionFont.scale : 1)
                    font.family: sectionFont ? sectionFont.family : headingSize.font.family
                    font.bold: sectionFont ? sectionFont.bold : headingSize.font.bold
                    font.variableAxes: sectionFont ? sectionFont.axes : ({})
                    // (and in the section's own colour; the Anime and Cartoons pages' names are drawn,
                    // see lettering. With its Special font off the name is plain: normal font and colour.)
                    readonly property var letteringStyle: sectionFont !== null ? sectionFont.lettering : null
                    // (the lettering's outlines, from the size the name is in; its letters a little
                    // apart, and room for the outlines at both ends)
                    readonly property real letteringSize: sectionFont !== null ? nameSize * sectionFont.scale * 4 / 3 : 0
                    readonly property real innerWidth: letteringStyle && letteringStyle.inner > 0 ? Math.max(1, letteringSize * letteringStyle.inner) : 0
                    readonly property real outlineWidth: letteringStyle ? innerWidth + (letteringStyle.outer > 0 ? Math.max(1, letteringSize * letteringStyle.outer) : 0) : 0
                    // (how deep its 3D edge is, and how far right it goes for each unit down)
                    readonly property real letteringDepth: letteringStyle && letteringStyle.depth > 0 ? Math.max(1, letteringSize * letteringStyle.depth) : 0
                    readonly property real letteringSlant: letteringStyle && letteringStyle.depthSlant > 0 ? letteringStyle.depthSlant : 0
                    // (its letters apart by a part of the outlines' width, or of the name's size: gap)
                    font.letterSpacing: letteringStyle ? (letteringStyle.gap !== undefined ? letteringSize * letteringStyle.gap
                                                                                          : outlineWidth * letteringStyle.spacing) : 0
                    // (and for a plaque around it, room for it and its shadow at both ends)
                    readonly property real letteringRoom: letteringStyle ? Math.ceil(outlineWidth * 2.6 + letteringDepth * letteringSlant)
                                                                           + (lettering.plaque ? 2 * (Math.ceil(lettering.bounds.height * lettering.plaque.padX) + plaqueCanvas.room) : 0)
                                                                         : 0
                    // (the Library's name in a plain style: in the normal colour)
                    color: sectionFont === null ? headingSize.color
                           : letteringStyle ? "transparent"
                           : styleKey === "library" ? headingSize.color
                           : SectionFonts.colourOf(root.currentCategory.name)
                    text: splitAt > 0 ? fullName.slice(0, splitAt).trim() + "\n" + fullName.slice(splitAt + 1).trim() : fullName
                    textFormat: Text.PlainText
                    level: 2
                    // (in the middle of its slots: as wide as they are, see topBar)
                    horizontalAlignment: Text.AlignHCenter
                    // (in a very narrow window a show's page has no room for its name: only "…" was
                    // left of it, and the bar's controls need that room)
                    // (and on the Presets page the word is to the right of its button)
                    visible: !root.eleganceOpen && !(libraryToolBar.narrow && root.showPageShown && root.seasonFoldersShown)

                    // (moved along the bar like a button; it is no button, a click does nothing)
                    BarDragArea {
                        key: "title"
                        bar: topBar
                        isButton: false
                        // (with the arrows out from it, there can be buttons beside it)
                        anchors.leftMargin: barTitle.besideFree
                        anchors.rightMargin: barTitle.besideFree
                    }

                    // ---- the arrows to the section (or the genre) before and after this one ----
                    // They are part of the name for the bar: as much room is kept for them at
                    // either side (see TopBarLayout; the same on every section), so it stays in the middle and
                    // nothing comes over them, and they are moved along the bar with it.
                    // (the gap from the letters to an arrow, in pixels: 14 to 16 with a taller bar)
                    readonly property int arrowGap: Math.round(14 + (root.barZoom - 1) * 4 / 3)
                    readonly property int besideRoom: root.barArrowsShown ? 2 * (arrowGap + root.sectionArrowSize) : 0
                    readonly property int besideHeight: root.barArrowsShown ? root.sectionArrowSize : 0
                    onBesideRoomChanged: topBar.later()
                    onLettersHalfChanged: topBar.later()
                    // (how much of its block is free at either side: the arrows are in the same place
                    // for every name, and may have been dragged out)
                    readonly property real besideFree: !root.barArrowsShown ? 0
                        : Math.max(0, (width - oneLineWidth - (topBar.spread > 0 ? 0 : besideRoom)) / 2)
                    // (over the buttons while they are dragged across them)
                    z: topBar.arrowsDragged || topBar.arrowsGliding ? 1 : 0
                    // (from the middle of the name to the end of its letters, with their outlines)
                    readonly property real lettersHalf: {
                        if (!lettering.visible) {
                            titleMetrics.font
                            implicitWidth
                            return (splitAt > 0 ? twoLines.width : titleMetrics.tightBoundingRect(fullName).width) / 2
                        }
                        // (letters that lean are stood straight: that much narrower)
                        return (lettering.bounds.width - lettering.upright * lettering.bounds.height
                                + (lettering.snap ? Math.max(lettering.depth * lettering.slant, lettering.highlight) : 0)) / 2
                               + lettering.thick
                    }

                    // (the very arrows of a show's page and its seasons, as large as there. Dragged,
                    // when the bar's buttons are not locked, both go as far out from the name)
                    component SectionArrow: ShowArrow {
                        id: sectionArrow

                        required property var section

                        visible: root.barArrowsShown
                        target: section ? { name: (pointsLeft ? "Previous: %1" : "Next: %1").arg(section.name) } : null
                        endText: root.genreArrowsShown ? (pointsLeft ? "First genre" : "Last genre")
                                                       : (pointsLeft ? "First section" : "Last section")
                        width: root.sectionArrowSize
                        height: width
                        x: Math.round(pointsLeft ? barTitle.width / 2 - topBar.arrowBase - width - topBar.shownSpread
                                                 : barTitle.width / 2 + topBar.arrowBase + topBar.shownSpread)
                        y: Math.round((barTitle.height - height) / 2)
                        ToolTip.visible: arrowHover.hovered && !topBar.arrowBar.dragging
                        // (the bar's menu, with Reset arrow position in it, where it can be dragged)
                        onMenuRequested: {
                            if (!LibrarySettings.topBarLocked) {
                                barMenu.section = ""
                                barMenu.onArrow = true
                                barMenu.popup()
                            }
                        }

                        HoverHandler {
                            id: arrowHover
                        }

                        // (a click is this one's; moved further, it is a drag and never a click)
                        BarDragArea {
                            key: sectionArrow.pointsLeft ? "left" : "right"
                            bar: topBar.arrowBar
                            isButton: false
                            onActivated: root.genreArrowsShown ? root.openGenre(sectionArrow.section) : root.openSection(sectionArrow.section)
                        }
                    }

                    SectionArrow {
                        pointsLeft: true
                        section: root.genreArrowsShown ? root.previousGenre : root.previousSection
                    }

                    SectionArrow {
                        pointsLeft: false
                        section: root.genreArrowsShown ? root.nextGenre : root.nextSection
                    }

                    FontMetrics {
                        id: titleMetrics

                        font: barTitle.font
                    }

                    // the red box behind "Tube": around its capitals' height, with corners a
                    // third of its height, on the line "Tube" is on
                    Rectangle {
                        readonly property var box: {
                            titleMetrics.font // (measured again with the font it is in now)
                            barTitle.implicitWidth
                            const name = barTitle.fullName
                            const at = name.indexOf("\u2009")
                            if (!barTitle.tubeBoxShown || at < 0) {
                                return null
                            }
                            const split = barTitle.splitAt
                            const second = split > 0 && split < at
                            const line = split > 0 ? (second ? name.slice(split + 1).trim() : name.slice(0, split).trim()) : name
                            const start = line.indexOf("\u2009")
                            const thin = titleMetrics.advanceWidth("\u2009")
                            const lineX = (barTitle.width - titleMetrics.advanceWidth(line)) / 2
                            const left = lineX + titleMetrics.advanceWidth(line.slice(0, start)) + thin * 0.2
                            const right = lineX + titleMetrics.advanceWidth(line.slice(0, start + 5)) + thin * 0.8
                            const lineHeight = barTitle.lineCount > 0 ? barTitle.contentHeight / barTitle.lineCount : barTitle.contentHeight
                            const capHeight = titleMetrics.tightBoundingRect("T").height
                            const height = capHeight * 1.7
                            const capMiddle = (second ? lineHeight : 0) + titleMetrics.ascent - capHeight / 2
                            return { x: left, y: capMiddle - height / 2, width: right - left, height: height }
                        }

                        visible: box !== null
                        z: -1
                        x: box ? box.x : 0
                        y: box ? box.y : 0
                        width: box ? box.width : 0
                        height: box ? box.height : 0
                        radius: height / 3
                        color: SectionFonts.tubeRed
                    }

                    // The Anime and Cartoons pages' names (see SectionFonts.qml): filled (from one
                    // colour at the top of the letters to another at the bottom), with an even outline
                    // (or two) and a small shadow, the whole name as one smooth outline (drawn as
                    // shapes, crisp at any size), its letters level and a little apart; on Anime
                    // with fine screentone dots over the lower part of the letters. Where the name's
                    // own text would be (it is not drawn then, see its colour), and as large as it.
                    Item {
                        id: lettering

                        readonly property var style: barTitle.letteringStyle
                        readonly property string text: style ? barTitle.fullName : ""
                        // (letters of very many small parts, as a worn font's, are drawn as text: as
                        // shapes they take seconds to make; their face and shadow, see faceText)
                        readonly property bool textFace: style !== null && style.textFace === true
                        readonly property string shapeText: textFace ? "" : text
                        // (where the text's line starts, for those: its letters' baseline less its ascent)
                        readonly property real lineTop: textY - bounds.y - titleMetrics.ascent
                        // (the outlines' and shadow's sizes from the name's: they grow with the bar)
                        readonly property real thick: barTitle.outlineWidth
                        readonly property real inner: barTitle.innerWidth
                        // (how far the font's letters lean, to stand them straight: see transform)
                        readonly property real upright: style ? style.upright : 0
                        // (where it is drawn, so that it falls as far right of the letters once they
                        // are stood straight)
                        // (and how deep its 3D edge is, if it has one: its shadow is then under that, soft)
                        readonly property real depth: barTitle.letteringDepth
                        readonly property real slant: barTitle.letteringSlant
                        // (a thin highlight along the letters' top and left edges, if they have one: the
                        // letters in its colour, their face that much further down and right)
                        readonly property real highlight: style && style.highlight > 0 ? Math.max(1, barTitle.letteringSize * style.highlight) : 0
                        readonly property real shadowBlur: style && style.shadowBlur > 0 ? barTitle.letteringSize * style.shadowBlur : 0
                        // (scratches cut out of the letters, if they have them: see scratchLayer)
                        readonly property bool scratched: style !== null && style.scratches > 0
                        // (letters engraved in a brass plaque, the Library's: see plaqueCanvas, engraveLayer)
                        readonly property bool engraved: style !== null && style.engraved === true
                        readonly property var plaque: style && style.plaque !== undefined ? style.plaque : null
                        // (the plate: its letters' height around them, on whole pixels of the screen)
                        readonly property rect plate: {
                            if (!plaque) {
                                return Qt.rect(0, 0, 0, 0)
                            }
                            const tall = bounds.height
                            const left = onPixel(textX + bounds.x - tall * plaque.padX, origin.x)
                            const right = onPixel(textX + bounds.x + bounds.width + tall * plaque.padX, origin.x)
                            const top = onPixel(textY - tall * plaque.padY, origin.y)
                            const bottom = onPixel(textY + tall + tall * plaque.padY, origin.y)
                            return Qt.rect(left, top, right - left, bottom - top)
                        }
                        readonly property point shadow: style && style.shadowOffset !== undefined
                                                        ? Qt.point(barTitle.letteringSize * style.shadowOffset[0] + depth * slant,
                                                                   depth + barTitle.letteringSize * style.shadowOffset[1])
                                                        : Qt.point(thick * 0.6 - upright * thick * 1.1, thick * 1.1)
                        // where the text starts, how far its tops are below its line's top, and how
                        // wide and tall its letters are
                        readonly property real textWidth: {
                            titleMetrics.font // (measured again with the font it is in now)
                            barTitle.implicitWidth
                            return titleMetrics.advanceWidth(barTitle.fullName) - barTitle.font.letterSpacing
                        }
                        readonly property rect bounds: {
                            titleMetrics.font
                            barTitle.implicitWidth
                            return titleMetrics.tightBoundingRect(barTitle.fullName)
                        }
                        // (with snap, the text starts on whole pixels of the screen: its edges crisp,
                        // not between two pixels)
                        readonly property bool snap: style !== null && style.snap === true
                        readonly property point origin: {
                            barTitle.x; barTitle.y; barTitle.width; barTitle.height
                            lettering.Window.width; lettering.Window.height
                            return snap ? lettering.mapToItem(null, 0, 0) : Qt.point(0, 0)
                        }
                        function onPixel(at: real, origin: real) : real {
                            if (!snap) {
                                return at
                            }
                            const ratio = Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
                            return Math.round((origin + at) * ratio) / ratio - origin
                        }
                        // (with snap its visible letters are in the middle, not the room the font
                        // leaves around them: that is more on one side in some fonts; with their 3D
                        // edge where it goes right, or their highlight)
                        // (letters drawn as text: in the middle as the text item lays them out, which at
                        // small sizes is not quite as measured)
                        readonly property real textX: onPixel(textFace ? (barTitle.width - (faceText.implicitWidth - barTitle.font.letterSpacing)) / 2
                                                              : snap ? (barTitle.width - bounds.width - Math.max(depth * slant, highlight)) / 2 - bounds.x
                                                                     : (barTitle.width - textWidth) / 2, origin.x)
                        // (letters with a 3D edge a little higher, the edge's depth halved: the whole
                        // of them in the middle)
                        readonly property real textY: {
                            titleMetrics.font
                            return onPixel(titleMetrics.ascent + bounds.y - depth / 2, origin.y)
                        }
                        // (letters that lean are stood straight: each part of them moved back left as
                        // far as it leans, around the middle of their height, so they stay where
                        // they were. Each shape is stood straight itself, before it is drawn: its
                        // outlines as even, and its edges as crisp.)
                        readonly property matrix4x4 straighten: {
                            const middle = textY + bounds.height / 2
                            return Qt.matrix4x4(1, upright, 0, -upright * middle,
                                                0, 1, 0, 0,
                                                0, 0, 1, 0,
                                                0, 0, 0, 1)
                        }

                        visible: style !== null
                        anchors.fill: parent

                        // The Library's brass plaque, behind its engraved name: a plate with rounded
                        // corners and a thin bevel (light on its top and left, dark on its bottom and
                        // right), a brass face with a soft diagonal sheen and a fine brushed grain
                        // across it (the same every time), small screws in its corners when the bar is
                        // larger, and a soft shadow under it. On whole pixels of the screen.
                        Canvas {
                            id: plaqueCanvas

                            readonly property var plaque: lettering.plaque
                            readonly property real tall: lettering.bounds.height
                            // (room around the plate for its shadow)
                            readonly property int room: plaque ? Math.ceil(tall * (plaque.shadowBlur * 1.5 + plaque.shadowOffset)) + 1 : 0
                            readonly property bool screwsShown: plaque !== null && plaque.screws === true && root.barZoom >= plaque.screwsMinZoom
                            // (drawn again whenever where it is, or how large, changes)
                            readonly property var place: [lettering.plate, tall, room, screwsShown, plaque]

                            x: lettering.plate.x - room
                            y: lettering.plate.y - room
                            width: lettering.plate.width + 2 * room
                            height: lettering.plate.height + 2 * room
                            visible: plaque !== null
                            onPlaceChanged: requestPaint()
                            onPaint: {
                                const context = getContext("2d")
                                context.reset()
                                if (!plaque || lettering.plate.width <= 0) {
                                    return
                                }
                                const left = room
                                const top = room
                                const wide = lettering.plate.width
                                const high = lettering.plate.height
                                const radius = Math.max(1, tall * plaque.radius)
                                const bevel = Math.max(1, Math.round(tall * plaque.bevel))
                                function rounded(x, y, w, h, r) {
                                    context.beginPath()
                                    context.moveTo(x + r, y)
                                    context.arcTo(x + w, y, x + w, y + h, r)
                                    context.arcTo(x + w, y + h, x, y + h, r)
                                    context.arcTo(x, y + h, x, y, r)
                                    context.arcTo(x, y, x + w, y, r)
                                    context.closePath()
                                }
                                // the shadow under the plate
                                context.save()
                                context.shadowColor = Qt.rgba(0, 0, 0, plaque.shadowOpacity)
                                context.shadowBlur = tall * plaque.shadowBlur
                                context.shadowOffsetX = 0
                                context.shadowOffsetY = tall * plaque.shadowOffset
                                context.fillStyle = plaque.dark
                                rounded(left, top, wide, high, radius)
                                context.fill()
                                context.restore()
                                // the bevel: dark, light where it is not the bottom or the right
                                context.save()
                                rounded(left, top, wide, high, radius)
                                context.clip()
                                context.fillStyle = plaque.dark
                                context.fillRect(left, top, wide, high)
                                context.fillStyle = plaque.light
                                context.fillRect(left, top, wide - bevel, high - bevel)
                                // the face: brass, with a soft sheen going across it diagonally
                                const faceLeft = left + bevel
                                const faceTop = top + bevel
                                const faceWide = wide - 2 * bevel
                                const faceHigh = high - 2 * bevel
                                const reach = (faceWide + faceHigh) / 2
                                const face = context.createLinearGradient(faceLeft, faceTop, faceLeft + reach, faceTop + reach)
                                const mid = Qt.color(plaque.mid)
                                const light = Qt.color(plaque.light)
                                const dark = Qt.color(plaque.dark)
                                face.addColorStop(0, Qt.tint(mid, Qt.rgba(light.r, light.g, light.b, plaque.sheen * 0.4)))
                                face.addColorStop(0.3, mid)
                                face.addColorStop(0.45, Qt.tint(mid, Qt.rgba(light.r, light.g, light.b, plaque.sheen)))
                                face.addColorStop(0.62, mid)
                                face.addColorStop(1, Qt.tint(mid, Qt.rgba(dark.r, dark.g, dark.b, plaque.sheen * 0.5)))
                                context.fillStyle = face
                                rounded(faceLeft, faceTop, faceWide, faceHigh, Math.max(0.5, radius - bevel))
                                context.fill()
                                context.clip()
                                // its brushed grain: fine streaks across it, a little lighter or darker
                                let seed = 220
                                function random() {
                                    seed = (seed * 16807) % 2147483647
                                    return seed / 2147483647
                                }
                                for (let y = faceTop; y < faceTop + faceHigh; ++y) {
                                    for (let x = faceLeft - random() * faceWide * 0.2; x < faceLeft + faceWide;) {
                                        const length = faceWide * (0.01 + random() * 0.12)
                                        const strength = plaque.grain * (random() * 2 - 1)
                                        context.fillStyle = strength > 0 ? Qt.rgba(1, 1, 1, strength) : Qt.rgba(0, 0, 0, -strength)
                                        context.fillRect(x, y, length, 1)
                                        x += length
                                    }
                                }
                                // the screws: small dark brass heads with a slot, lit from the top left
                                if (screwsShown) {
                                    const size = Math.max(1.5, tall * 0.07)
                                    const inset = bevel + tall * 0.3
                                    const screw = Qt.color(plaque.screwColour)
                                    for (const at of [[faceLeft - bevel + inset, faceTop - bevel + inset],
                                                      [left + wide - inset, faceTop - bevel + inset],
                                                      [faceLeft - bevel + inset, top + high - inset],
                                                      [left + wide - inset, top + high - inset]]) {
                                        const head = context.createRadialGradient(at[0] - size * 0.35, at[1] - size * 0.35, 0, at[0], at[1], size)
                                        head.addColorStop(0, Qt.tint(screw, Qt.rgba(light.r, light.g, light.b, 0.55)))
                                        head.addColorStop(1, screw)
                                        context.fillStyle = head
                                        context.beginPath()
                                        context.arc(at[0], at[1], size, 0, 2 * Math.PI)
                                        context.fill()
                                        context.strokeStyle = Qt.rgba(0.12, 0.08, 0.03, 0.85)
                                        context.lineWidth = Math.max(1, size * 0.28)
                                        context.beginPath()
                                        context.moveTo(at[0] - size * 0.7, at[1] + size * 0.7)
                                        context.lineTo(at[0] + size * 0.7, at[1] - size * 0.7)
                                        context.stroke()
                                    }
                                }
                                context.restore()
                            }
                        }

                        // the shadow: the outlined name, a little down and to the right, see-through
                        // (made see-through as one, so that where its parts overlap is no darker; a
                        // soft one with room around it to be soft in)
                        Item {
                            readonly property int room: Math.ceil(lettering.shadowBlur * 2)

                            anchors.fill: parent
                            anchors.margins: -room
                            opacity: lettering.style && lettering.style.shadowOpacity !== undefined ? lettering.style.shadowOpacity : 0.45
                            // (none for letters that have no shadow: engraved ones)
                            visible: opacity > 0
                            layer.enabled: lettering.visible
                            layer.samples: 4
                            layer.effect: lettering.shadowBlur > 0 ? softShadow : null

                            Component {
                                id: softShadow

                                MultiEffect {
                                    blurEnabled: true
                                    blur: 1
                                    blurMax: Math.max(1, Math.round(lettering.shadowBlur))
                                    autoPaddingEnabled: false
                                }
                            }

                            Shape {
                                x: parent.room
                                y: parent.room
                                width: lettering.width
                                height: lettering.height
                                preferredRendererType: Shape.CurveRenderer
                                transform: Matrix4x4 { matrix: lettering.straighten }

                                ShapePath {
                                    strokeColor: lettering.thick > 0 ? "black" : "transparent"
                                    strokeWidth: lettering.thick > 0 ? lettering.thick * 2 : -1
                                    // (letters made of overlapping parts are filled where they overlap)
                                    fillRule: ShapePath.WindingFill
                                    fillColor: "black"
                                    joinStyle: ShapePath.RoundJoin
                                    capStyle: ShapePath.RoundCap

                                    PathText {
                                        x: lettering.textX + lettering.shadow.x
                                        y: lettering.textY + lettering.shadow.y
                                        font: barTitle.font
                                        text: lettering.shapeText
                                    }
                                }
                            }
                            Text {
                                x: parent.room + lettering.textX + lettering.shadow.x
                                y: parent.room + lettering.lineTop + lettering.shadow.y
                                visible: lettering.textFace
                                font: barTitle.font
                                color: "black"
                                textFormat: Text.PlainText
                                text: lettering.textFace ? lettering.text : ""
                            }
                        }
                        // the 3D edge: the outlined letters again and again, each a little further down
                        // (and right, where it slants),
                        // from the back (darkest) to the front (as many as it is pixels deep: solid)
                        Repeater {
                            model: lettering.depth > 0 ? Math.ceil(lettering.depth) : 0

                            Shape {
                                id: edgeLayer

                                required property int index
                                readonly property int count: Math.ceil(lettering.depth)
                                // (0 at the back, 1 at the front)
                                readonly property real toFront: count > 1 ? index / (count - 1) : 1
                                readonly property color front: lettering.style ? lettering.style.edgeFront : "transparent"
                                readonly property color back: lettering.style ? lettering.style.edgeBack : "transparent"
                                // (how far down this one is)
                                readonly property real down: lettering.depth * (count - index) / count

                                width: lettering.width
                                height: lettering.height
                                preferredRendererType: Shape.CurveRenderer
                                transform: Matrix4x4 { matrix: lettering.straighten }

                                ShapePath {
                                    readonly property color colour: Qt.tint(edgeLayer.back, Qt.rgba(edgeLayer.front.r, edgeLayer.front.g,
                                                                                                    edgeLayer.front.b, edgeLayer.toFront))
                                    strokeColor: lettering.thick > 0 ? colour : "transparent"
                                    strokeWidth: lettering.thick > 0 ? lettering.thick * 2 : -1
                                    fillRule: ShapePath.WindingFill
                                    fillColor: colour
                                    joinStyle: ShapePath.RoundJoin
                                    capStyle: ShapePath.RoundCap

                                    PathText {
                                        x: lettering.textX + lettering.slant * edgeLayer.down
                                        y: lettering.textY + edgeLayer.down
                                        font: barTitle.font
                                        text: lettering.text
                                    }
                                }
                            }
                        }
                        // the outer outline, the inner one, and the letters inside them
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            transform: Matrix4x4 { matrix: lettering.straighten }

                            ShapePath {
                                strokeColor: lettering.style && lettering.thick > 0 ? lettering.style.outerColour : "transparent"
                                strokeWidth: lettering.thick > 0 ? lettering.thick * 2 : -1
                                fillRule: ShapePath.WindingFill
                                fillColor: strokeColor
                                joinStyle: ShapePath.RoundJoin
                                capStyle: ShapePath.RoundCap

                                PathText {
                                    x: lettering.textX
                                    y: lettering.textY
                                    font: barTitle.font
                                    text: lettering.thick > 0 ? lettering.shapeText : ""
                                }
                            }
                            ShapePath {
                                strokeColor: lettering.style && lettering.inner > 0 ? lettering.style.innerColour : "transparent"
                                strokeWidth: lettering.inner > 0 ? lettering.inner * 2 : -1
                                fillRule: ShapePath.WindingFill
                                fillColor: strokeColor
                                joinStyle: ShapePath.RoundJoin
                                capStyle: ShapePath.RoundCap

                                PathText {
                                    x: lettering.textX
                                    y: lettering.textY
                                    font: barTitle.font
                                    text: lettering.inner > 0 ? lettering.shapeText : ""
                                }
                            }
                            // (the highlight: the letters in its colour, under their face)
                            ShapePath {
                                strokeColor: "transparent"
                                strokeWidth: -1
                                fillRule: ShapePath.WindingFill
                                fillColor: lettering.highlight > 0 ? lettering.style.highlightColour : "transparent"

                                PathText {
                                    x: lettering.textX
                                    y: lettering.textY
                                    font: barTitle.font
                                    text: lettering.highlight > 0 ? lettering.shapeText : ""
                                }
                            }
                            ShapePath {
                                strokeColor: "transparent"
                                strokeWidth: -1
                                fillRule: ShapePath.WindingFill
                                fillGradient: LinearGradient {
                                    x1: 0
                                    y1: lettering.textY + lettering.highlight
                                    x2: 0
                                    y2: lettering.textY + lettering.highlight + lettering.bounds.height

                                    GradientStop { position: 0; color: lettering.style && !lettering.scratched && !lettering.engraved ? lettering.style.fillTop : "transparent" }
                                    GradientStop { position: 1; color: lettering.style && !lettering.scratched && !lettering.engraved ? lettering.style.fillBottom : "transparent" }
                                }

                                PathText {
                                    x: lettering.textX + lettering.highlight
                                    y: lettering.textY + lettering.highlight
                                    font: barTitle.font
                                    text: lettering.shapeText
                                }
                            }
                        }

                        // Engraved letters (the Library's, in its brass plaque): a light lip along the
                        // cuts' lower edges (the letters in its colour, a little lower, under them),
                        // then the cuts, darker, with a shadow inside their upper edges (the letters in
                        // its colour, and in theirs a little lower over that, kept to the letters' own
                        // shape by a mask). On whole pixels of the screen, as crisp as other letters.
                        Item {
                            id: engraveLayer

                            readonly property real lip: lettering.engraved ? Math.max(1, Math.round(barTitle.letteringSize * lettering.style.lip)) : 0
                            readonly property real cutShadow: lettering.engraved ? Math.max(1, Math.round(barTitle.letteringSize * lettering.style.cutShadow)) : 0

                            x: lettering.snap ? Math.round(lettering.origin.x) - lettering.origin.x : 0
                            y: lettering.snap ? Math.round(lettering.origin.y) - lettering.origin.y : 0
                            width: lettering.width
                            height: lettering.height
                            visible: lettering.engraved

                            Shape {
                                x: -engraveLayer.x
                                y: -engraveLayer.y
                                width: lettering.width
                                height: lettering.height
                                preferredRendererType: Shape.CurveRenderer
                                transform: Matrix4x4 { matrix: lettering.straighten }

                                ShapePath {
                                    strokeColor: "transparent"
                                    strokeWidth: -1
                                    fillRule: ShapePath.WindingFill
                                    fillColor: lettering.engraved ? lettering.style.lipColour : "transparent"

                                    PathText {
                                        x: lettering.textX
                                        y: lettering.textY + engraveLayer.lip
                                        font: barTitle.font
                                        text: lettering.engraved ? lettering.text : ""
                                    }
                                }
                            }
                            Item {
                                id: engraveCut

                                anchors.fill: parent

                                Shape {
                                    x: -engraveLayer.x
                                    y: -engraveLayer.y
                                    width: lettering.width
                                    height: lettering.height
                                    preferredRendererType: Shape.CurveRenderer
                                    transform: Matrix4x4 { matrix: lettering.straighten }

                                    ShapePath {
                                        strokeColor: "transparent"
                                        strokeWidth: -1
                                        fillRule: ShapePath.WindingFill
                                        fillColor: lettering.engraved ? lettering.style.cutShadowColour : "transparent"

                                        PathText {
                                            x: lettering.textX
                                            y: lettering.textY
                                            font: barTitle.font
                                            text: lettering.engraved ? lettering.text : ""
                                        }
                                    }
                                    ShapePath {
                                        strokeColor: "transparent"
                                        strokeWidth: -1
                                        fillRule: ShapePath.WindingFill
                                        fillGradient: LinearGradient {
                                            x1: 0
                                            y1: lettering.textY
                                            x2: 0
                                            y2: lettering.textY + lettering.bounds.height

                                            GradientStop { position: 0; color: lettering.engraved ? lettering.style.fillTop : "transparent" }
                                            GradientStop { position: 1; color: lettering.engraved ? lettering.style.fillBottom : "transparent" }
                                        }

                                        PathText {
                                            x: lettering.textX
                                            y: lettering.textY + engraveLayer.cutShadow
                                            font: barTitle.font
                                            text: lettering.engraved ? lettering.text : ""
                                        }
                                    }
                                }
                            }
                            // (the letters' own shape, as the mask)
                            Item {
                                id: engraveMask

                                anchors.fill: parent

                                Shape {
                                    x: -engraveLayer.x
                                    y: -engraveLayer.y
                                    width: lettering.width
                                    height: lettering.height
                                    preferredRendererType: Shape.CurveRenderer
                                    transform: Matrix4x4 { matrix: lettering.straighten }

                                    ShapePath {
                                        strokeColor: "transparent"
                                        strokeWidth: -1
                                        fillRule: ShapePath.WindingFill
                                        fillColor: "white"

                                        PathText {
                                            x: lettering.textX
                                            y: lettering.textY
                                            font: barTitle.font
                                            text: lettering.engraved ? lettering.text : ""
                                        }
                                    }
                                }
                            }
                            ShaderEffectSource {
                                id: engraveCutSource

                                anchors.fill: parent
                                visible: false
                                sourceItem: lettering.engraved ? engraveCut : null
                                hideSource: true
                            }
                            ShaderEffectSource {
                                id: engraveMaskSource

                                anchors.fill: parent
                                visible: false
                                sourceItem: lettering.engraved ? engraveMask : null
                                hideSource: true
                            }
                            MultiEffect {
                                anchors.fill: parent
                                visible: lettering.engraved
                                source: engraveCutSource
                                maskEnabled: true
                                maskSource: engraveMaskSource
                                maskThresholdMin: 0.5
                                maskSpreadAtMin: 1.0
                            }
                        }

                        // (the face of letters drawn as text)
                        Text {
                            id: faceText

                            x: lettering.textX
                            y: lettering.lineTop
                            visible: lettering.textFace
                            font: barTitle.font
                            color: lettering.style ? lettering.style.fillTop : "transparent"
                            textFormat: Text.PlainText
                            text: lettering.textFace ? lettering.text : ""
                        }

                        // Scratched letters: their face drawn through a mask with the scratches, chips
                        // and nicks cut out of it (each letter its own, from where it is in the name,
                        // so the same every time; finer ones too when the bar is larger). On whole
                        // pixels of the screen, so the cuts are as crisp as the letters.
                        Item {
                            id: scratchLayer

                            x: lettering.snap ? Math.round(lettering.origin.x) - lettering.origin.x : 0
                            y: lettering.snap ? Math.round(lettering.origin.y) - lettering.origin.y : 0
                            width: lettering.width
                            height: lettering.height
                            visible: lettering.scratched

                            Item {
                                id: scratchFace

                                anchors.fill: parent

                                Shape {
                                    x: -scratchLayer.x
                                    y: -scratchLayer.y
                                    width: lettering.width
                                    height: lettering.height
                                    preferredRendererType: Shape.CurveRenderer
                                    transform: Matrix4x4 { matrix: lettering.straighten }

                                    ShapePath {
                                        strokeColor: "transparent"
                                        strokeWidth: -1
                                        fillRule: ShapePath.WindingFill
                                        fillGradient: LinearGradient {
                                            x1: 0
                                            y1: lettering.textY
                                            x2: 0
                                            y2: lettering.textY + lettering.bounds.height

                                            GradientStop { position: 0; color: lettering.style ? lettering.style.fillTop : "transparent" }
                                            GradientStop { position: 1; color: lettering.style ? lettering.style.fillBottom : "transparent" }
                                        }

                                        PathText {
                                            x: lettering.textX
                                            y: lettering.textY
                                            font: barTitle.font
                                            text: lettering.scratched ? lettering.text : ""
                                        }
                                    }
                                }
                            }
                            // (white where the face shows, the scratches cut out of it)
                            Canvas {
                                id: scratchMask

                                // (drawn again whenever where the letters are, or how large, changes)
                                readonly property var place: [lettering.text, lettering.textX, lettering.textY, lettering.bounds.width,
                                                              lettering.bounds.height, barTitle.letteringSize, root.barZoom,
                                                              scratchLayer.x, scratchLayer.y, lettering.scratched]

                                anchors.fill: parent
                                onPlaceChanged: requestPaint()
                                onPaint: {
                                    const context = getContext("2d")
                                    context.reset()
                                    if (!lettering.scratched) {
                                        return
                                    }
                                    context.fillStyle = "white"
                                    context.fillRect(0, 0, width, height)
                                    context.translate(-scratchLayer.x, -scratchLayer.y)
                                    context.globalCompositeOperation = "destination-out"
                                    context.fillStyle = "black"

                                    const name = lettering.text
                                    const size = barTitle.letteringSize
                                    const strength = lettering.style.scratches
                                    const detail = root.barZoom >= lettering.style.scratchDetailZoom
                                    const baseline = lettering.textY - lettering.bounds.y
                                    const line = Math.max(0.9, size * 0.02 * strength)
                                    const chip = Math.max(1, size * 0.03 * strength)

                                    // a thin sliver from one point to another, pointed at both ends
                                    function sliver(x0, y0, x1, y1, width, random) {
                                        const length = Math.hypot(x1 - x0, y1 - y0)
                                        if (length < 1) {
                                            return
                                        }
                                        const nx = -(y1 - y0) / length
                                        const ny = (x1 - x0) / length
                                        const widths = [0, 0.55, 1, 0.75, 0.35, 0]
                                        const points = widths.map((w, k) => {
                                            const t = k / (widths.length - 1)
                                            return { x: x0 + (x1 - x0) * t, y: y0 + (y1 - y0) * t,
                                                     half: width * w * (0.8 + random() * 0.4) / 2 }
                                        })
                                        context.beginPath()
                                        points.forEach((p, k) => {
                                            if (k === 0) {
                                                context.moveTo(p.x + nx * p.half, p.y + ny * p.half)
                                            } else {
                                                context.lineTo(p.x + nx * p.half, p.y + ny * p.half)
                                            }
                                        })
                                        for (let k = points.length - 1; k >= 0; --k) {
                                            context.lineTo(points[k].x - nx * points[k].half, points[k].y - ny * points[k].half)
                                        }
                                        context.closePath()
                                        context.fill()
                                    }
                                    // a small sharp chip around a point
                                    function chipAt(x, y, sizeOf, random) {
                                        context.beginPath()
                                        const corners = 3 + Math.floor(random() * 2)
                                        const turn = random() * Math.PI * 2
                                        for (let k = 0; k < corners; ++k) {
                                            const angle = turn + k * Math.PI * 2 / corners + (random() - 0.5) * 0.8
                                            const reach = sizeOf * (0.35 + random() * 0.65)
                                            const px = x + Math.cos(angle) * reach
                                            const py = y + Math.sin(angle) * reach
                                            if (k === 0) {
                                                context.moveTo(px, py)
                                            } else {
                                                context.lineTo(px, py)
                                            }
                                        }
                                        context.closePath()
                                        context.fill()
                                    }

                                    for (let i = 0; i < name.length; ++i) {
                                        const letter = name[i]
                                        if (letter.trim() === "") {
                                            continue
                                        }
                                        // (each letter's own, the same every time)
                                        let seed = (letter.charCodeAt(0) * 7919 + i * 104729 + 12345) >>> 0
                                        const random = () => {
                                            seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
                                            return seed / 4294967296
                                        }
                                        const box = titleMetrics.tightBoundingRect(letter)
                                        const left = lettering.textX + titleMetrics.advanceWidth(name.slice(0, i)) + box.x
                                        const top = baseline + box.y
                                        const w = box.width
                                        const h = box.height
                                        // (mostly one way, now and then the other)
                                        const way = random() < 0.7 ? 1 : -1

                                        // long slashes across most of the letter, with chips along them
                                        const long = 1 + (random() < 0.55 ? 1 : 0)
                                        for (let k = 0; k < long; ++k) {
                                            const startX = way > 0 ? left + w * (0.05 + random() * 0.4) : left + w * (0.55 + random() * 0.4)
                                            const startY = top + h * random() * 0.25
                                            const endX = startX + way * w * (0.3 + random() * 0.45)
                                            const endY = top + h * (0.7 + random() * 0.3)
                                            const width = line * (0.8 + random() * 0.5)
                                            sliver(startX, startY, endX, endY, width, random)
                                            const chips = 1 + Math.floor(random() * 3)
                                            for (let c = 0; c < chips; ++c) {
                                                const t = 0.15 + random() * 0.7
                                                const side = random() < 0.5 ? -1 : 1
                                                chipAt(startX + (endX - startX) * t + side * width * (0.6 + random()),
                                                       startY + (endY - startY) * t, chip * (0.6 + random() * 0.7), random)
                                            }
                                        }
                                        // short scratches here and there
                                        const short = 1 + Math.floor(random() * 2) + (detail ? 2 : 0)
                                        for (let k = 0; k < short; ++k) {
                                            const length = h * (0.15 + random() * 0.3)
                                            const angle = (random() < 0.8 ? way : -way) * (0.5 + random() * 0.6) + Math.PI / 2
                                            const cx = left + w * (0.1 + random() * 0.8)
                                            const cy = top + h * (0.1 + random() * 0.8)
                                            const dx = Math.cos(angle) * length / 2
                                            const dy = Math.sin(angle) * length / 2
                                            sliver(cx - dx, cy - dy, cx + dx, cy + dy, line * (0.6 + random() * 0.4), random)
                                        }
                                        // rough nicks at its edges
                                        const nicks = 1 + (random() < 0.6 ? 1 : 0)
                                        for (let k = 0; k < nicks; ++k) {
                                            const edge = Math.floor(random() * 4)
                                            const along = 0.15 + random() * 0.7
                                            const nx = edge === 0 ? left : edge === 1 ? left + w : left + w * along
                                            const ny = edge === 2 ? top : edge === 3 ? top + h : top + h * along
                                            chipAt(nx, ny, chip * (1 + random() * 0.8), random)
                                        }
                                        // fine flecks, when the bar is larger
                                        if (detail) {
                                            const flecks = 2 + Math.floor(random() * 3)
                                            for (let k = 0; k < flecks; ++k) {
                                                chipAt(left + w * random(), top + h * random(), chip * (0.4 + random() * 0.4), random)
                                            }
                                        }
                                    }
                                }
                            }
                            ShaderEffectSource {
                                id: scratchFaceSource

                                anchors.fill: parent
                                visible: false
                                sourceItem: lettering.scratched ? scratchFace : null
                                hideSource: true
                            }
                            ShaderEffectSource {
                                id: scratchMaskSource

                                anchors.fill: parent
                                visible: false
                                sourceItem: lettering.scratched ? scratchMask : null
                                hideSource: true
                            }
                            MultiEffect {
                                anchors.fill: parent
                                visible: lettering.scratched
                                source: scratchFaceSource
                                maskEnabled: true
                                maskSource: scratchMaskSource
                                maskThresholdMin: 0.5
                                maskSpreadAtMin: 1.0
                            }
                        }

                        // the screentone: fine dots, growing towards the bottom of the letters, only
                        // inside them (the dots themselves are not stood straight: they are round)
                        Canvas {
                            id: screentone

                            readonly property bool shown: lettering.style !== null && lettering.style.halftone === true
                                                          && root.barZoom >= lettering.style.halftoneMinZoom
                            // (drawn again whenever where the letters are changes)
                            readonly property var place: [lettering.textX, lettering.textY, lettering.textWidth,
                                                          lettering.bounds.height, barTitle.letteringSize, shown]

                            anchors.fill: parent
                            // (painted only while shown: it is drawn through the mask below instead)
                            visible: shown
                            onPlaceChanged: requestPaint()
                            onPaint: {
                                const context = getContext("2d")
                                context.reset()
                                if (!shown) {
                                    return
                                }
                                const step = Math.max(2.5, barTitle.letteringSize * 0.075)
                                const top = lettering.textY
                                const height = lettering.bounds.height
                                const from = top + height * 0.45
                                context.fillStyle = Qt.rgba(184 / 255, 41 / 255, 0, lettering.style.halftoneAlpha)
                                let row = 0
                                for (let y = from; y < top + height + step; y += step * 0.866, ++row) {
                                    const radius = step * 0.42 * Math.min(1, (y - from) / (height * 0.55))
                                    if (radius < 0.3) {
                                        continue
                                    }
                                    // (as far left and right as the letters reach once stood straight)
                                    const lean = lettering.upright * height / 2
                                    for (let x = lettering.textX - lettering.thick - lean + (row % 2 ? step / 2 : 0);
                                         x < lettering.textX + lettering.textWidth + lettering.thick + lean; x += step) {
                                        context.beginPath()
                                        context.arc(x, y, radius, 0, 2 * Math.PI)
                                        context.fill()
                                    }
                                }
                            }
                        }
                        // (the letters' shape, stood straight, as the mask)
                        Item {
                            id: screentoneMask

                            anchors.fill: parent
                            // (drawn only as the mask, see below)
                            visible: screentone.shown

                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                transform: Matrix4x4 { matrix: lettering.straighten }

                                ShapePath {
                                    strokeColor: "transparent"
                                    strokeWidth: -1
                                    fillRule: ShapePath.WindingFill
                                    fillColor: "white"

                                    PathText {
                                        x: lettering.textX
                                        y: lettering.textY
                                        font: barTitle.font
                                        text: screentone.shown ? lettering.text : ""
                                    }
                                }
                            }
                        }
                        ShaderEffectSource {
                            id: screentoneSource

                            anchors.fill: parent
                            visible: false
                            sourceItem: screentone.shown ? screentone : null
                            hideSource: true
                        }
                        ShaderEffectSource {
                            id: screentoneMaskSource

                            anchors.fill: parent
                            visible: false
                            sourceItem: screentone.shown ? screentoneMask : null
                            hideSource: true
                        }
                        MultiEffect {
                            anchors.fill: parent
                            visible: screentone.shown
                            source: screentoneSource
                            maskEnabled: true
                            maskSource: screentoneMaskSource
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                    }
                }

                // How many per row ("Movies per row", "Shows per row", "Episodes per row"), and on a
                // show's page with season folders how large they are ("Folder size", right =
                // larger; one setting for all shows): a small button with a grid on it, on the
                // pages with such a grid; its slider and number come out under it when it is
                // clicked, and are away again on every page.
                ToolButton {
                    id: perRowButton

                    // (one of the bar's small buttons)
                    implicitWidth: root.barSmallWidth
                    implicitHeight: root.barButtonHeight

                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "perRow"; bar: topBar }

                    // (the keyboard's focus as large as the button: see BarButton)
                    readonly property int focusInset: visualFocus && !hovered && !down && !checked ? -3 : 0
                    topInset: focusInset
                    bottomInset: focusInset
                    leftInset: focusInset
                    rightInset: focusInset

                    // a category's grid (or a movie collection's), or a page of episodes
                    readonly property bool shows: !folders && (root.collectionShown || (root.currentTitle === null && root.currentCategory !== null))
                    readonly property bool episodes: root.currentTitle !== null && !root.seasonFoldersShown && !root.collectionShown
                    // (a genre with nothing but folders in it has no posters to set)
                    readonly property bool folders: root.folderPageShown || (root.genreFoldersShown && root.gridPosters.length === 0)
                    readonly property string name: folders ? "Folder size"
                                                           : episodes ? "Episodes per row" : (root.moviesShown ? "Movies per row" : "Shows per row")

                    visible: shows || episodes || folders
                    // (no text of its own: the style would draw it, cut short, under the grid)
                    Accessible.name: name
                    checked: perRowPanel.visible
                    onClicked: {
                        if (perRowPanel.visible) {
                            perRowPanel.close()
                        } else {
                            perRowPanel.openUnder()
                        }
                    }
                    onVisibleChanged: perRowPanel.close()
                    onNameChanged: perRowPanel.close()

                    // a plain grid, drawn here so it looks the same with any icon theme
                    // (as wide as the icons on the bar's other small buttons)
                    contentItem: Item {
                        id: perRowIcon

                        readonly property real size: Tuning.values.gearSize * 0.8 * root.barZoom

                        Grid {
                            anchors.centerIn: parent
                            columns: 3
                            spacing: Math.round(perRowIcon.size * 0.1)

                            Repeater {
                                model: 9

                                Rectangle {
                                    width: Math.round(perRowIcon.size * 0.265)
                                    height: width
                                    radius: root.barZoom
                                    // Gallery Dark: "buttons active", white on hover
                                    color: perRowButton.hovered || perRowPanel.visible ? "#ffffff" : "#e1e1e1"
                                }
                            }
                        }
                    }

                    ToolTip.text: name
                    ToolTip.visible: hovered && !perRowPanel.visible && !topBar.dragging
                    ToolTip.delay: Kirigami.Units.toolTipDelay

                    Connections {
                        target: topBar
                        function onDraggingChanged() {
                            perRowPanel.close()
                        }
                    }

                    Popup {
                        id: perRowPanel

                        // (kept inside the window)
                        property real shift: 0

                        onClosed: {
                            previewFade.stop()
                            opacity = 1
                        }

                        SequentialAnimation {
                            id: previewFade

                            NumberAnimation {
                                target: perRowPanel
                                property: "opacity"
                                to: 0
                                duration: pageFade.length
                                easing.type: Easing.InOutQuad
                            }
                            NumberAnimation {
                                target: perRowPanel
                                property: "opacity"
                                to: 1
                                duration: pageFade.length
                                easing.type: Easing.InOutQuad
                            }
                        }

                        function openUnder() : void {
                            const left = perRowButton.mapToItem(root, 0, 0).x
                            shift = Math.min(0, root.width - Kirigami.Units.largeSpacing - left - implicitWidth)
                            open()
                        }

                        x: shift
                        y: perRowButton.height + Kirigami.Units.smallSpacing
                        padding: Kirigami.Units.largeSpacing
                        // (Esc closes it)
                        focus: true
                        // (a click on the button itself closes it there)
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                        enter: null
                        exit: null

                        // Gallery Dark
                        background: Rectangle {
                            color: "#141414"
                            radius: 4
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.16)
                        }

                        contentItem: Column {
                            spacing: Kirigami.Units.largeSpacing

                            PerRowBox {
                                id: sizeBox

                                // (the two sliders under each other, whatever their names)
                                anchors.right: parent.right
                                text: perRowButton.name
                                from: perRowButton.folders ? 1 : (perRowButton.episodes ? 3 : 4)
                                to: perRowButton.folders ? Tuning.seasonFolderSteps : 12
                                value: perRowButton.folders
                                       ? root.seasonLayout.size
                                       : perRowButton.episodes
                                       // until a number is picked: how many fit now
                                       ? (Tuning.episodesPerRow > 0 ? Tuning.episodesPerRow : Math.max(from, Math.min(to, root.episodesFitting)))
                                       : Tuning.showsPerRow
                                onChosen: count => {
                                    if (perRowButton.folders) {
                                        root.setSeasonLayout("size" + root.seasonLayout.columns, count)
                                    } else if (perRowButton.episodes) {
                                        Tuning.set("episodesPerRow." + Tuning.category, count)
                                    } else {
                                        Tuning.setShowsPerRow(count)
                                    }
                                }
                            }

                            // "Row spacing": only how far the rows are from each other, the 8th
                            // notch is the spacing the grid has by itself
                            PerRowBox {
                                anchors.right: parent.right
                                text: "Row spacing"
                                // (the notches are numbered from 1; what is kept is a step, see Tuning)
                                from: Tuning.rowSpacingTightest + Tuning.rowSpacingShift
                                to: Tuning.rowSpacingRoomiest + Tuning.rowSpacingShift
                                value: Tuning.rowSpacingShift + (perRowButton.folders ? root.seasonLayout.rows
                                     : perRowButton.episodes ? Tuning.episodesRowSpacing : Tuning.showsRowSpacing)
                                onChosen: notch => {
                                    const step = notch - Tuning.rowSpacingShift
                                    if (perRowButton.folders) {
                                        root.setSeasonLayout("rows" + root.seasonLayout.columns, step)
                                    } else if (perRowButton.episodes) {
                                        Tuning.set("episodesRowSpacing." + Tuning.category, step)
                                    } else {
                                        Tuning.setShowsRowSpacing(step)
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Qt.rgba(1, 1, 1, 0.16)
                            }

                            // "Page transitions": the fade between the pages (see PageFade),
                            // one setting for the whole library. Switched off, its speed and
                            // "Preview" fold away under the switch.
                            Column {
                                anchors.right: parent.right
                                // (the panel is as wide as the speed needs, also while that is folded)
                                width: Math.max(parent.width, transitionsDetails.width)

                                Item {
                                    width: parent.width
                                    implicitWidth: transitionsLabel.implicitWidth + Kirigami.Units.largeSpacing * 2 + transitionsSwitch.implicitWidth
                                    implicitHeight: transitionsSwitch.implicitHeight

                                    Label {
                                        id: transitionsLabel

                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Page transitions"
                                        color: "#c8c8c8"
                                        font.pointSize: 9
                                    }

                                    Switch {
                                        id: transitionsSwitch

                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        Accessible.name: transitionsLabel.text
                                        checked: LibrarySettings.pageTransitions
                                        onClicked: {
                                            LibrarySettings.pageTransitions = checked
                                            LibrarySettings.save()
                                        }
                                    }
                                }

                                Item {
                                    id: transitionsFold

                                    // 1: all of it is there, 0: folded away
                                    property real shown: LibrarySettings.pageTransitions ? 1 : 0

                                    anchors.right: parent.right
                                    // (as wide when it is folded: the panel keeps its width)
                                    width: transitionsDetails.width
                                    height: Math.round((Kirigami.Units.largeSpacing + transitionsDetails.height) * shown)
                                    clip: shown < 1

                                    Behavior on shown {
                                        enabled: perRowPanel.visible
                                        NumberAnimation {
                                            duration: 200
                                            easing.type: Easing.InOutQuad
                                        }
                                    }

                                    Column {
                                        id: transitionsDetails

                                        y: Kirigami.Units.largeSpacing
                                        spacing: Kirigami.Units.largeSpacing

                                        // 0.1 to 1 second in steps of 0.01, a tick is 0.05
                                        Row {
                                            anchors.right: parent.right
                                            spacing: 10
                                            enabled: transitionsFold.shown > 0

                                            Label {
                                                y: speedSlider.y + (speedSlider.rowHeight - height) / 2
                                                text: "Speed"
                                                color: "#c8c8c8"
                                                font.pointSize: 9
                                                opacity: enabled ? 1 : 0.4
                                            }

                                            RulerSlider {
                                                id: speedSlider

                                                from: 10
                                                to: 100
                                                tickEvery: 5
                                                stepWidth: 10.6 / 5
                                                value: Math.round(LibrarySettings.pageTransitionLength / 10)
                                                textOf: count => "%1 s".arg((count / 100).toFixed(2))
                                                typed: false
                                                arrowKeys: true
                                                onChosen: count => {
                                                    LibrarySettings.pageTransitionLength = count * 10
                                                    LibrarySettings.save()
                                                }
                                            }
                                        }

                                        // these settings fade out and in again, each as long as a page does
                                        Button {
                                            anchors.right: parent.right
                                            text: "Preview"
                                            enabled: transitionsFold.shown > 0
                                            onClicked: previewFade.restart()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // season folders per row: 4 or 5, each layout with its own folder size and spots
                ColumnsToggle {
                    id: columnsToggle

                    zoom: root.barZoom

                    value: root.seasonLayout.columns
                    onChosen: count => root.setSeasonLayout("columns", count)
                    visible: root.folderPageShown && !root.movieFoldersShown
                    // (YouTube: where its slots start, as the box of the movies)
                    readonly property bool atStart: root.inYouTube
                }

                // the same for the folders of the movies, right beside the button before it
                ColumnsToggle {
                    id: movieColumnsToggle

                    zoom: root.barZoom

                    value: root.seasonLayout.columns
                    onChosen: count => root.setSeasonLayout("columns", count)
                    visible: root.movieFoldersShown || root.genreFoldersShown
                }

                // The look of the season folders: two joined boxes, Plain and Labelled ("SE 01").
                TabLabelBox {
                    id: tabLabelBox

                    zoom: root.barZoom
                    tipShown: !topBar.dragging

                    // on the library's first page, and on a show's page: greyed out there
                    // unless a preset is switched on for the show (the labels come with a preset)
                    visible: root.showPageShown && !perRowButton.episodes
                    applies: root.presetOn(root.currentTitle)
                    compact: libraryToolBar.width / root.barZoom < Kirigami.Units.gridUnit * (root.showPageShown ? 64 : 40)
                }

                // Straight to the Elegance page, from every page; shown as selected there, and
                // clicked again (or Back) it returns to where you were. In its slot on every page
                // (see topBar), so it does not jump around.
                EleganceButton {
                    id: eleganceButton

                    // (one of the bar's small buttons)
                    implicitWidth: root.barSmallWidth
                    implicitHeight: root.barButtonHeight

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize

                    tipShown: !topBar.dragging
                    // (the corners of BarOutline)
                    plateRadius: 4

                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "brush"; bar: topBar }

                    selected: root.eleganceOpen
                    // (where it is on the first page: the player's bar has its button there too)
                    onXChanged: {
                        if (root.homeShown) {
                            root.eleganceHomeX = x
                        }
                    }
                    onClicked: {
                        if (!root.navigationAllowed()) {
                            return
                        }
                        if (root.eleganceOpen) {
                            root.closeElegance()
                        } else {
                            root.openElegance(false)
                        }
                    }
                }

                // the name of the Presets page, to the right of its button
                Kirigami.Heading {
                    id: elegancePageName

                    font.pointSize: root.barTitleSize

                    visible: root.eleganceOpen
                    text: "Presets"
                    level: 2
                }

                // icon presets of the show that is open: its switch and "Save as preset"
                PresetBox {
                    id: presetBox

                    zoom: root.barZoom

                    visible: root.showPageShown
                    path: root.showPageShown ? root.currentTitle.path : ""
                    name: root.showPageShown ? root.currentTitle.name : ""
                    compact: libraryToolBar.width / root.barZoom < Kirigami.Units.gridUnit * 64
                    collapsed: libraryToolBar.width / root.barZoom < Kirigami.Units.gridUnit * 46
                    tiny: libraryToolBar.width / root.barZoom < Kirigami.Units.gridUnit * 36
                    // the seasons and their episodes are looked over first
                    onSaveRequested: presetSaveDialog.openFor(root.presetOf(root.currentTitle), PresetEquip.seasonRanges(root.currentTitle),
                                                              root.ownPresetName(root.currentTitle))
                    onEquipRequested: (packId, packLabel) => presetEquipDialog.openFor(root.currentTitle.name, root.currentTitle.path, packId, packLabel)
                }

                // (Plain / SE 01, 4 | 5 and the preset controls are moved along the bar like the
                // buttons: a press that moves, or is held, drags them; a click is their own)
                BarDragArea {
                    anchors.fill: columnsToggle
                    visible: columnsToggle.visible
                    z: 1
                    key: "columns"
                    bar: topBar
                    isButton: false
                    passClicks: true
                }

                BarDragArea {
                    anchors.fill: movieColumnsToggle
                    visible: movieColumnsToggle.visible
                    z: 1
                    key: "movieColumns"
                    bar: topBar
                    isButton: false
                    passClicks: true
                }

                BarDragArea {
                    anchors.fill: tabLabelBox
                    visible: tabLabelBox.visible
                    z: 1
                    key: "tabLabel"
                    bar: topBar
                    isButton: false
                    passClicks: true
                }

                BarDragArea {
                    anchors.fill: presetBox
                    visible: presetBox.visible
                    z: 1
                    key: "presetBox"
                    bar: topBar
                    isButton: false
                    passClicks: true
                }

                Label {
                    id: fetchingLabel

                    text: KI18n.i18nc("@info:status", "Fetching posters…")
                    font.pointSize: root.barFontSize
                    visible: posters.busy && root.currentTitle === null
                    opacity: 0.7
                }

                BusyIndicator {
                    id: busySpinner

                    running: library.scanning || posters.busy
                    visible: running
                    width: Math.round(Kirigami.Units.iconSizes.medium * root.barZoom)
                    height: width
                }

                // "Get more": the panel to look for more of what this category holds, under it
                ToolButton {
                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "findMore"; bar: topBar }

                    id: getMoreButton

                    // (the shows' sections: where its slots start, as far from the grid button as that is
                    // from Back)
                    readonly property bool atStart: root.currentCategory !== null && root.currentCategory.movies !== true && !root.inYouTube

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize

                    text: root.currentCategory ? Shop.findLabel(root.currentCategory.name, root.moviesShown) : ""
                    visible: root.getMoreShown
                    width: sectionSizes.moreWidth
                    // (as high as its outline: what the style draws under the mouse fills all of it)
                    implicitHeight: root.barButtonHeight

                    // (the keyboard's focus as large as the button: see BarButton)
                    readonly property int focusInset: visualFocus && !hovered && !down ? -3 : 0
                    topInset: focusInset
                    bottomInset: focusInset
                    leftInset: focusInset
                    rightInset: focusInset

                    onClicked: getMoreDialog.openFor(root.currentCategory.name, root.moviesShown, getMoreButton)

                    ToolTip.text: "Find more for this category on Blu-ray"
                    ToolTip.visible: hovered && !getMoreDialog.visible && !topBar.dragging
                    ToolTip.delay: Kirigami.Units.toolTipDelay

                    // right-click: leave it out of this category
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: getMoreMenu.popup()
                    }
                }

                BarButton {
                    id: rescanButton

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize
                    iconSize: root.barWideIconSize
                    implicitWidth: display === AbstractButton.IconOnly ? root.barSmallWidth : root.barWideWidth
                    implicitHeight: root.barButtonHeight

                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "rescan"; bar: topBar }

                    text: KI18n.i18nc("@action:button scan the library folders again", "Rescan")
                    icon.name: "view-refresh"
                    // just the icon in a very narrow window, so that the bar still fits
                    display: libraryToolBar.narrow || topBar.crowded || (librarySwitcher.visible && libraryToolBar.width / root.barZoom < Kirigami.Units.gridUnit * 58)
                             ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    visible: root.homeShown
                    enabled: !library.scanning
                    onClicked: library.refresh()
                }

                BarButton {
                    id: addFolderButton

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize
                    iconSize: root.barWideIconSize
                    implicitWidth: display === AbstractButton.IconOnly ? root.barSmallWidth : root.barWideWidth
                    implicitHeight: root.barButtonHeight

                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "addFolder"; bar: topBar }

                    // (short, so that it fits the size of the wide buttons; the whole name is in its tooltip)
                    text: KI18n.i18nc("@action:button add a folder to the library", "Add")
                    icon.name: "folder-add"
                    // just the icon in a very narrow window, so that the bar still fits
                    display: libraryToolBar.narrow || topBar.crowded || (librarySwitcher.visible && libraryToolBar.width / root.barZoom < Kirigami.Units.gridUnit * 58)
                             ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    visible: root.homeShown
                    onClicked: folderDialog.open()

                    ToolTip.text: KI18n.i18nc("@info:tooltip", "Add Folder")
                    ToolTip.visible: hovered && !topBar.dragging
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                // "Getting your shows & movies in": what turning discs into files needs
                ToolButton {
                    id: moviesInButton

                    // (one of the bar's small buttons)
                    implicitWidth: root.barSmallWidth
                    implicitHeight: root.barButtonHeight

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize

                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "info"; bar: topBar }

                    // (the keyboard's focus as large as the button: see BarButton)
                    readonly property int focusInset: visualFocus && !hovered && !down ? -3 : 0
                    topInset: focusInset
                    bottomInset: focusInset
                    leftInset: focusInset
                    rightInset: focusInset

                    icon.name: "help-about"
                    display: AbstractButton.IconOnly
                    // ("&&" is a plain "&" on a button)
                    text: "Getting your shows && movies in"
                    visible: root.homeShown
                    onClicked: moviesInDialog.open()

                    ToolTip.text: moviesInDialog.title
                    ToolTip.visible: hovered && !topBar.dragging
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                // the libraries that were set up: a quick way to another drive
                ComboBox {
                    id: librarySwitcher

                    visible: root.homeShown && Libraries.libraries.length > 1
                    model: Libraries.libraries
                    textRole: "name"
                    valueRole: "id"
                    currentIndex: Libraries.libraries.findIndex(entry => entry.current)
                    implicitWidth: Kirigami.Units.gridUnit * (libraryToolBar.narrow ? 6 : 10) * root.barZoom
                    font.pointSize: root.barFontSize
                    onActivated: index => Libraries.switchTo(Libraries.libraries[index].id)

                    ToolTip.text: "Switch to another library"
                    ToolTip.visible: hovered && !popup.visible
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                // The look of the tile under the mouse on this kind of page: the soft glow or a thin
                // white outline. Each kind of page (home, grids, season folders, episodes) keeps its own.
                // (drawn here, like the gear: a small tile, glowing or outlined, as the tiles will be)
                Item {
                    id: hoverButton

                    BarOutline { barHeight: root.barButtonHeight }

                    visible: root.hoverLevel !== ""
                    // (one of the bar's small buttons)
                    implicitWidth: root.barSmallWidth
                    implicitHeight: root.barButtonHeight

                    // Gallery Dark: "menu highlight"
                    Rectangle {
                        anchors.fill: parent
                        // (the corners of BarOutline)
                        radius: 4
                        color: "#282828"
                        visible: hoverMouseArea.containsMouse
                    }

                    Kirigami.ShadowedRectangle {
                        anchors.centerIn: parent
                        width: Math.round(Tuning.values.gearSize * 0.8 * root.barZoom)
                        height: Math.round(Tuning.values.gearSize * 0.6 * root.barZoom)
                        radius: 3 * root.barZoom
                        color: Qt.rgba(1, 1, 1, 0.3)
                        shadow.size: 7 * root.barZoom
                        shadow.color: Qt.rgba(1, 1, 1, 0.85)
                        opacity: root.hoverOutline ? 0 : 1

                        Behavior on opacity {
                            NumberAnimation { duration: 60; easing.type: Easing.OutQuad }
                        }
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.round(Tuning.values.gearSize * 0.8 * root.barZoom)
                        height: Math.round(Tuning.values.gearSize * 0.6 * root.barZoom)
                        radius: 3 * root.barZoom
                        color: "transparent"
                        border.width: Math.round(2 * root.barZoom)
                        // Gallery Dark: "buttons active", white on hover
                        border.color: hoverMouseArea.containsMouse ? "#ffffff" : "#e1e1e1"
                        antialiasing: true
                        opacity: root.hoverOutline ? 1 : 0

                        Behavior on opacity {
                            NumberAnimation { duration: 60; easing.type: Easing.OutQuad }
                        }
                    }

                    BarDragArea {
                        id: hoverMouseArea

                        key: "hover"
                        bar: topBar
                        isButton: false
                        hoverEnabled: true
                        onActivated: root.setHoverOutline(!root.hoverOutline)
                    }

                    ToolTip.text: root.hoverOutline ? "Hover: Outline" : "Hover: Glow"
                    ToolTip.visible: hoverMouseArea.containsMouse && !topBar.dragging
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                // "Donate": on every page of the library but the lowest ones, just left of the gear
                BarButton {
                    id: donateButton

                    font.pointSize: root.barFontSize
                    icon.width: root.barIconSize
                    icon.height: root.barIconSize
                    iconSize: root.barWideIconSize
                    implicitWidth: display === AbstractButton.IconOnly ? root.barSmallWidth : root.barWideWidth
                    implicitHeight: root.barButtonHeight
                    // (a little less room beside its word where the movies' buttons need it: see gives of topBar)
                    readonly property real naturalWidth: implicitWidth
                    width: naturalWidth - topBar.given

                    BarOutline { barHeight: root.barButtonHeight }
                    BarDragArea { key: "donate"; bar: topBar }

                    text: "Donate"
                    visible: !root.videoFilesShown
                    onClicked: donateDialog.bringUp()

                    ToolTip.text: "Don't hate, donate!"
                    ToolTip.visible: hovered && !topBar.dragging
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                // settings: a small flat gear, drawn here so it looks the same with any icon theme
                Item {
                    id: settingsButton

                    BarOutline { barHeight: root.barButtonHeight }

                    visible: root.homeShown
                    // (one of the bar's small buttons)
                    implicitWidth: root.barSmallWidth
                    implicitHeight: root.barButtonHeight

                    // Gallery Dark: "menu highlight"
                    Rectangle {
                        anchors.fill: parent
                        // (the corners of BarOutline)
                        radius: 4
                        color: "#282828"
                        visible: settingsMouseArea.containsMouse
                    }

                    Shape {
                        x: (parent.width - 24 * scale) / 2
                        y: (parent.height - 24 * scale) / 2
                        width: 24
                        height: 24
                        scale: Tuning.values.gearSize * root.barZoom / 24
                        transformOrigin: Item.TopLeft
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            // Gallery Dark: "buttons active", white on hover
                            fillColor: settingsMouseArea.containsMouse ? "#ffffff" : "#e1e1e1"
                            strokeColor: "transparent"
                            strokeWidth: 0
                            fillRule: ShapePath.OddEvenFill

                            PathSvg {
                                path: "M19.14 12.94c.04-.3.06-.61.06-.94 0-.32-.02-.64-.07-.94l2.03-1.58a.49.49 0 0 0 .12-.61l-1.92-3.32a.488.488 0 0 0-.59-.22l-2.39.96c-.5-.38-1.03-.7-1.62-.94l-.36-2.54a.484.484 0 0 0-.48-.41h-3.84c-.24 0-.43.17-.47.41l-.36 2.54c-.59.24-1.13.57-1.62.94l-2.39-.96c-.22-.08-.47 0-.59.22L2.74 8.87c-.12.21-.08.47.12.61l2.03 1.58c-.05.3-.09.63-.09.94s.02.64.07.94l-2.03 1.58a.49.49 0 0 0-.12.61l1.92 3.32c.12.22.37.29.59.22l2.39-.96c.5.38 1.03.7 1.62.94l.36 2.54c.05.24.24.41.48.41h3.84c.24 0 .44-.17.47-.41l.36-2.54c.59-.24 1.13-.56 1.62-.94l2.39.96c.22.08.47 0 .59-.22l1.92-3.32c.12-.22.07-.47-.12-.61l-2.01-1.58zM12 15.6c-1.98 0-3.6-1.62-3.6-3.6s1.62-3.6 3.6-3.6 3.6 1.62 3.6 3.6-1.62 3.6-3.6 3.6z"
                            }
                        }
                    }

                    BarDragArea {
                        id: settingsMouseArea

                        key: "gear"
                        bar: topBar
                        isButton: false
                        hoverEnabled: true
                        onActivated: root.settingsRequested()
                    }

                    ToolTip.text: KI18n.i18nc("@info:tooltip", "Settings")
                    ToolTip.visible: settingsMouseArea.containsMouse && !topBar.dragging
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }
            }

            // The slots of the bar: its buttons (and the page's name) are dragged along it (pressed
            // and held first) into the slots, and stay there, each section's as they were put in it.
            TopBarLayout {
                id: topBar

                anchors.fill: toolRow
                row: toolRow
                blocks: [
                    { key: "back", items: [backButton], shrinks: true },
                    { key: "title", items: [barTitle], wide: true, text: barTitle, centres: true },
                    { key: "perRow", items: [perRowButton] },
                    { key: "movieColumns", items: [movieColumnsToggle], beside: "perRow" },
                    { key: "columns", items: [columnsToggle] },
                    { key: "tabLabel", items: [tabLabelBox] },
                    { key: "brush", items: [eleganceButton, elegancePageName] },
                    { key: "spacer", items: [] },
                    { key: "presetBox", items: [presetBox] },
                    { key: "fetching", items: [fetchingLabel], passing: true },
                    { key: "busy", items: [busySpinner], passing: true },
                    { key: "findMore", items: [getMoreButton] },
                    { key: "rescan", items: [rescanButton], shrinks: true },
                    { key: "addFolder", items: [addFolderButton], shrinks: true },
                    { key: "info", items: [moviesInButton] },
                    { key: "switcher", items: [librarySwitcher] },
                    { key: "hover", items: [hoverButton] },
                    // (not there on a genre's page, but its place is: all is where it is on the movies' page)
                    { key: "donate", items: [donateButton], kept: root.genreArrowsShown },
                    { key: "gear", items: [settingsButton] },
                ]
                cell: (root.barSmallWidth - root.barGap) / 2
                gap: root.barGap
                markWidth: Math.max(2, Math.round(2 * root.barZoom))
                zoom: root.barZoom
                locked: LibrarySettings.topBarLocked
                slotHeight: root.barButtonHeight
                // (the two sliders that were on the bar are one button now)
                renamed: ({ showsPerRow: "perRow" })
                // (the movies' buttons at the right, with the "More ..." button among them)
                snugKeys: root.moviesShown ? ["findMore", "donate", "brush", "hover"] : []
                // (as much room beside its word as "More movies" has, at the least)
                gives: root.moviesShown ? ({ key: "donate", most: Math.round(root.barSmallWidth * 0.4) }) : null
                own: root.barLayout
                // (the one the arrows were last put in: the same place in every section)
                common: root.barCommon
                pages: sectionSizes.pages
                page: root.sectionArrowsShown ? root.currentCategoryPath : ""
                hold: pageFade.turning
                arrowsSaved: LibrarySettings.sectionArrowSpread !== "" ? LibrarySettings.sectionArrowSpread : root.barDefaults.spread
                onArrowsMoved: text => {
                    LibrarySettings.sectionArrowSpread = text
                    LibrarySettings.save()
                }
                onCommonMoved: spots => Tuning.setRecord("topBarArrows", { slots: spots })
                onChanged: (key, spots, inside) => {
                    if (key !== "") {
                        Tuning.setRecord(root.barLayoutKey(key), spots !== "" ? { slots: spots, inside: inside } : {})
                        return
                    }
                    LibrarySettings.topBarFineSlots = spots
                    if (spots === "") {
                        // (back as it is by default: the older ones are no longer taken over)
                        LibrarySettings.topBarSlots = ""
                        LibrarySettings.topBarOrder = ""
                    }
                    LibrarySettings.save()
                }
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            visible: library.missingFolders.length > 0 && root.currentTitle === null && Libraries.connected
            type: Kirigami.MessageType.Warning
            text: KI18n.i18nc("@info %1 is a list of folder paths",
                              "Not found (is the drive connected?): %1", library.missingFolders.join(", "))
        }

        // why a folder could not be added
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            visible: Libraries.problem !== "" && root.homeShown
            type: Kirigami.MessageType.Warning
            text: Libraries.problem
            showCloseButton: true
            onVisibleChanged: {
                if (!visible && root.homeShown) {
                    Libraries.clearProblem()
                }
            }
        }

        // home screen: one big tile per category (library folder)
        ScrollView {
            id: homeView

            visible: root.homeShown
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                width: homeView.availableWidth
                height: Math.max(categoriesFlow.height + categoriesFlow.keptAbove * 2 + Kirigami.Units.gridUnit * 2, homeView.availableHeight)

                // right-click on the empty page: the cards hidden from it, to bring them back
                // (no menu when none is hidden)
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onClicked: {
                        if (homeCardMenu.hiddenFolders.length > 0) {
                            homeCardMenu.path = ""
                            homeCardMenu.popup()
                        }
                    }
                }

                // The categories (the folders in use) as a grid of big cards between the curtains,
                // all the same size.
                Column {
                    id: categoriesFlow

                    // one card for each folder in use, in the order chosen for them; not the
                    // ones that were hidden from this page (they stay in the library)
                    readonly property var shown: {
                        const same = path => path.replace(/\/+$/, "")
                        const hidden = Libraries.folders.filter(folder => folder.hidden === true).map(folder => same(folder.path))
                        const cards = library.categories.filter(category => !hidden.includes(same(category.path)))
                        // (never an empty page)
                        return cards.length > 0 ? cards : library.categories
                    }
                    // up to 3 cards in one row, 4 as 2 x 2, 3 across up to 9, then 4: they wrap to more rows
                    readonly property int columns: shown.length <= 3 ? Math.max(1, shown.length)
                                                                     : (shown.length === 4 ? 2 : (shown.length <= 9 ? 3 : 4))
                    readonly property int rows: Math.max(1, Math.ceil(shown.length / columns))
                    // the rows of cards: [[category, …], …]
                    readonly property var cardRows: {
                        const result = []
                        for (let i = 0; i < shown.length; i += columns) {
                            result.push(shown.slice(i, i + columns))
                        }
                        return result
                    }

                    // between the curtains
                    readonly property real maxWidth: Math.max(Kirigami.Units.gridUnit * 10,
                                                              homeView.availableWidth - backdrop.sideWidth * 2 - Kirigami.Units.gridUnit * 2)
                    readonly property real gap: Tuning.values.homeTileGap
                    // Under the grid there was once a row with a small card (a part of a big one's
                    // size). The cards keep the size and the place they had with it.
                    readonly property real smallShare: 0.42
                    readonly property int belowRows: 1
                    // The big cards (16:9), all the same size: as big as the width between the
                    // curtains allows, and the height, so that the grid is seen at once (in a
                    // small window they stay readable and the page scrolls).
                    readonly property int tileWidth: {
                        const byWidth = (maxWidth - gap * (columns - 1)) / columns
                        const room = homeView.availableHeight - Kirigami.Units.gridUnit * 2 - gap * (rows - 1 + belowRows)
                        const byHeight = room / (rows + belowRows * smallShare) * 16 / 9
                        return Math.round(Math.max(Kirigami.Units.gridUnit * 7, Math.min(byWidth, byHeight)))
                    }
                    readonly property int smallWidth: Math.round(Math.max(Kirigami.Units.gridUnit * 6, tileWidth * smallShare))
                    // (how far up the grid stays, as when that row was under it)
                    readonly property real keptAbove: (Math.round(smallWidth * 9 / 16) + gap) / 2

                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: Tuning.values.homeTopOffset - keptAbove
                    // packs put into the presets folder since the last time are added (the folder is only read)
                    Component.onCompleted: Qt.callLater(PresetStore.syncFolder)
                    spacing: gap

                    component CategoryEntry : Item {
                        id: categoryItem

                        required property var modelData
                        property int tileWidth: categoriesFlow.tileWidth

                        function open() : void {
                            root.openSection(modelData)
                        }

                        width: tileWidth
                        height: root.categoryCards ? categoryCard.height : (folderTile.item ? folderTile.item.height : 0)

                        CategoryCard {
                            id: categoryCard
                            hoverOutline: root.hoverOutline
                            onUnderMouseChanged: root.pointed("section", categoryItem.modelData, underMouse)

                            visible: root.categoryCards
                            playing: root.nowPlayingLit[categoryItem.modelData.path] === true
                            name: categoryItem.modelData.name
                            countText: {
                                if (categoryItem.modelData.movies) {
                                    const count = root.moviesOf(categoryItem.modelData).length
                                    return count === 1 ? "1 movie" : "%1 movies".arg(count)
                                }
                                const count = categoryItem.modelData.titles.length
                                return count === 1 ? "1 show" : "%1 shows".arg(count)
                            }
                            // the category's posters in the order of its shows: the same every time
                            posterUrls: {
                                posters.revision
                                return root.categoryCards ? root.collagePosters(categoryItem.modelData, 21) : []
                            }
                            cardWidth: categoryItem.tileWidth
                            onActivated: categoryItem.open()
                        }

                        // right-click: hide the card from this page
                        MouseArea {
                            anchors.fill: parent
                            z: 1
                            acceptedButtons: Qt.RightButton
                            onClicked: {
                                homeCardMenu.path = categoryItem.modelData.path
                                homeCardMenu.popup()
                            }
                        }

                        // the earlier look: the folder's own icon (set in the file manager)
                        Loader {
                            id: folderTile

                            active: !root.categoryCards
                            sourceComponent: CategoryTile {
                                hoverOutline: root.hoverOutline
                                name: categoryItem.modelData.name
                                icon: categoryItem.modelData.icon ?? ""
                                posterUrls: {
                                    posters.revision
                                    return root.collagePosters(categoryItem.modelData)
                                }
                                tileWidth: categoryItem.tileWidth
                                onActivated: categoryItem.open()
                            }
                        }
                    }

                    // the cards, row by row (a last row that is not full sits in the middle)
                    Repeater {
                        model: categoriesFlow.cardRows

                        Row {
                            id: cardRow

                            required property var modelData

                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: categoriesFlow.gap

                            Repeater {
                                model: cardRow.modelData

                                CategoryEntry {}
                            }
                        }
                    }
                }
            }
        }

        // "Elegance": all the icon presets
        ElegancePage {
            id: elegancePage

            visible: root.eleganceOpen
            categories: library.categories
            sideMargin: backdrop.sideWidth
            Layout.fillWidth: true
            Layout.fillHeight: true
            onShowRequested: (categoryPath, showPath) => {
                if (!root.navigationAllowed()) {
                    return
                }
                for (const category of library.categories) {
                    const title = category.path === categoryPath ? category.titles.find(title => title.path === showPath) : undefined
                    if (title) {
                        pageFade.turn(() => {
                            root.eleganceReturn = null
                            root.eleganceFromPlayer = false
                            root.eleganceOpen = false
                            root.currentGenrePath = ""
                            root.currentCategoryPath = categoryPath
                            root.currentTitle = title
                        })
                        return
                    }
                }
            }
        }

        // category grid: the shows of one category, alphabetically; or the movies of a genre, with
        // its folders above them
        ScrollView {
            id: categoryView

            visible: root.currentTitle === null && root.currentCategory !== null && !root.categoryFoldersShown
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                width: categoryView.availableWidth
                implicitHeight: showsGrid.y + showsGrid.height

                // The folders among the movies of a genre: above the posters, laid out as those on the
                // page of the genres (see seasonsGrid), with the same number in a row.
                Item {
                    id: folderRows

                    readonly property var folders: root.categoryFoldersShown ? [] : root.movieFolders
                    readonly property int rows: Math.ceil(folders.length / root.loneSpotColumns)
                    readonly property real stepY: seasonsGrid.stepFor(seasonsGrid.clearTopOf(folders, folder => root.movieFolderIcon(folder)))
                    readonly property real gap: stepY - seasonsGrid.tileHeight
                    // a name on two lines, as there: its whole row has room for the second one, and the
                    // rows under it move down by what the gap does not take of it
                    property int wrapRevision: 0
                    readonly property var wrappedRows: {
                        wrapRevision
                        const found = []
                        for (let i = 0; i < folderTiles.count; i++) {
                            if (folderTiles.itemAt(i)?.nameWraps) {
                                found[Math.floor(i / root.loneSpotColumns)] = true
                            }
                        }
                        return found
                    }
                    readonly property real secondLine: nameMetrics.lineSpacing
                    readonly property real wrapShift: Math.max(0, Math.min(secondLine, secondLine - gap))
                    function rowY(row: int) : real {
                        return seasonsGrid.firstY + row * stepY + wrappedRows.slice(0, row).filter(wrapped => wrapped).length * wrapShift
                    }

                    width: parent.width
                    // (to the posters as far as from row to row; whole pixels, so that these stay sharp)
                    height: rows === 0 ? 0 : Math.round(rowY(rows - 1) + seasonsGrid.tileHeight + (wrappedRows[rows - 1] === true ? secondLine : 0)
                                                        + Math.max(0, gap - showsGrid.topPadding))

                    Repeater {
                        id: folderTiles

                        model: folderRows.folders

                        SeasonTile {
                            id: collectionTile

                            required property var modelData
                            required property int index

                            readonly property int row: Math.floor(index / root.loneSpotColumns)
                            readonly property int movieCount: modelData.movieCount ?? modelData.movies?.length ?? 0

                            hoverOutline: root.hoverOutline
                            onUnderMouseChanged: root.pointed(modelData.genre === true ? "genre" : "collection", modelData, underMouse)
                            playing: root.nowPlayingLit[modelData.path] === true
                            x: seasonsGrid.spotX(index)
                            y: folderRows.rowY(row)
                            tileWidth: seasonsGrid.tileWidth
                            textWidth: Math.max(seasonsGrid.tileWidth, seasonsGrid.stepX - Kirigami.Units.largeSpacing)
                            twoNameLines: folderRows.wrappedRows[row] === true
                            onNameWrapsChanged: folderRows.wrapRevision += 1
                            roomAbove: row === 0 ? seasonsGrid.firstY
                                                 : folderRows.gap - (folderRows.wrappedRows[row - 1] === true ? folderRows.secondLine - folderRows.wrapShift : 0)
                            name: root.genresShown ? modelData.name : "%1. %2".arg(index + 1).arg(modelData.name)
                            icon: root.movieFolderIcon(modelData)
                            episodeCount: movieCount
                            countText: movieCount === 1 ? "1 movie" : "%1 movies".arg(movieCount)
                            onActivated: root.openTitle(collectionTile.modelData)
                            onContextMenuRequested: {
                                tileMenu.item = {
                                    path: collectionTile.modelData.path,
                                    name: collectionTile.modelData.name,
                                    poster: false,
                                    kind: collectionTile.modelData.genre ? "Genre folder" : "Movie collection",
                                    where: root.whereText(),
                                }
                                tileMenu.popup()
                            }
                        }
                    }
                }

                Grid {
                    id: showsGrid

                    y: folderRows.height

                    // (movies: between the curtains)
                    readonly property bool inside: root.moviesShown && root.moviePosterMargin > 0
                    readonly property real sideMargin: inside ? root.moviePosterSide(columns) : Tuning.values.gridSideMargin
                    // room for the posters between the side margins
                    readonly property real innerWidth: categoryView.availableWidth - Tuning.values.gridSideMargin * 2
                    // "Shows per row" chosen: the posters scale to fill the width; else they keep
                    // their size and as many as fit go in a row
                    readonly property int posterWidth: inside ? root.moviePosterWidth(columns) : Tuning.showsPerRow > 0
                        ? Math.max(40, Math.floor((innerWidth - (Tuning.showsPerRow - 1) * columnSpacing) / Tuning.showsPerRow))
                        : Kirigami.Units.gridUnit * 9

                    width: categoryView.availableWidth
                    topPadding: Kirigami.Units.largeSpacing
                    bottomPadding: Kirigami.Units.largeSpacing
                    leftPadding: sideMargin
                    rightPadding: sideMargin
                    columnSpacing: Tuning.values.gridGapX
                    rowSpacing: Tuning.rowGap(Tuning.showsRowSpacing, Tuning.values.gridGapY)
                    columns: Tuning.showsPerRow > 0
                             ? Tuning.showsPerRow
                             : Math.max(1, Math.floor((innerWidth + columnSpacing) / (posterWidth + columnSpacing)))

                    Repeater {
                        model: root.categoryFoldersShown ? [] : root.gridPosters

                        // a show or a movie as its poster
                        Item {
                            id: tile

                            required property var modelData
                            required property int index

                            // numbered in the (alphabetical) order of the grid: "1. Assassination Classroom"
                            // (from 1 under the folders of a genre too: those have their own numbers);
                            // those beside the genres are not
                            readonly property string numberedName: root.genresShown ? modelData.name
                                                                   : "%1. %2".arg(index + 1).arg(modelData.name)

                            // (the light behind a tile is also behind the ones next to it)
                            z: posterTile.z
                            // up to the names of the row above, or to the top of the page
                            readonly property real roomAbove: y > showsGrid.topPadding ? showsGrid.rowSpacing : showsGrid.topPadding

                            width: showsGrid.posterWidth
                            height: posterTile.height

                            PosterTile {
                                id: posterTile
                                hoverOutline: root.hoverOutline
                                onUnderMouseChanged: root.pointed("show", tile.modelData, underMouse)

                                // a movie shows how far it was watched
                                progressPath: root.moviesShown ? tile.modelData.path : ""
                                // the playing movie, or the show that what is playing belongs to
                                playing: (progressPath !== "" && progressPath === root.litPath)
                                         || root.nowPlayingLit[tile.modelData.path] === true
                                posterWidth: showsGrid.posterWidth
                                roomAbove: tile.roomAbove
                                name: tile.numberedName
                                // a chosen or downloaded poster, else an image found in the title's folder
                                poster: {
                                    posters.revision
                                    return root.posterOf(tile.modelData)
                                }
                                onActivated: root.openTitle(tile.modelData)
                                onContextMenuRequested: {
                                    tileMenu.item = {
                                        path: tile.modelData.path,
                                        name: tile.modelData.name,
                                        firstVideo: tile.modelData.firstVideo,
                                        category: root.currentCategory.hint ?? root.currentCategory.name,
                                        poster: true,
                                        kind: root.moviesShown ? "Movie" : "Show",
                                        where: root.whereText(),
                                    }
                                    tileMenu.popup()
                                }
                            }
                        }
                    }
                }
            }
        }

        // a collection of movies: its movies as posters, in the order of their files
        ScrollView {
            id: collectionView

            visible: root.collectionShown
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Grid {
                id: collectionGrid

                readonly property real innerWidth: collectionView.availableWidth - Tuning.values.gridSideMargin * 2
                readonly property int perRow: Math.max(1, Tuning.showsPerRow)
                readonly property int posterWidth: root.moviePosterMargin > 0 ? root.moviePosterWidth(perRow)
                                                 : Math.max(40, Math.floor((innerWidth - (perRow - 1) * columnSpacing) / perRow))
                readonly property real sideMargin: root.moviePosterMargin > 0 ? root.moviePosterSide(perRow) : Tuning.values.gridSideMargin

                width: collectionView.availableWidth
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: Kirigami.Units.largeSpacing
                leftPadding: sideMargin
                rightPadding: sideMargin
                columnSpacing: Tuning.values.gridGapX
                rowSpacing: Tuning.rowGap(Tuning.showsRowSpacing, Tuning.values.gridGapY)
                columns: perRow

                Repeater {
                    model: root.collectionShown ? root.currentTitle.movies : []

                    PosterTile {
                        id: movieTile
                        hoverOutline: root.hoverOutline

                        required property var modelData
                        required property int index

                        progressPath: modelData.path
                        playing: progressPath === root.litPath
                        posterWidth: collectionGrid.posterWidth
                        roomAbove: y > collectionGrid.topPadding ? collectionGrid.rowSpacing : collectionGrid.topPadding
                        name: "%1. %2".arg(index + 1).arg(modelData.name)
                        poster: {
                            posters.revision
                            return posters.posterFor(modelData.path)
                        }
                        onActivated: root.openMovie(movieTile.modelData)
                        onContextMenuRequested: {
                            tileMenu.item = {
                                path: movieTile.modelData.path,
                                name: movieTile.modelData.name,
                                firstVideo: movieTile.modelData.path,
                                category: root.currentCategory.hint ?? root.currentCategory.name,
                                poster: true,
                                kind: "Movie",
                                where: root.whereText(),
                            }
                            tileMenu.popup()
                        }
                    }
                }
            }
        }

        // Show page of a show with season folders: one folder tile per season. The tiles sit on the
        // spots of a grid on the open backdrop (between the curtains), in season order from the top
        // left; any tile can be dragged to another spot, which is remembered per show.
        ScrollView {
            id: seasonFoldersView

            visible: root.folderPageShown
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                id: seasonsGrid

                // (or the folders of a category, as the YouTube videos: they are in the order of the drive and stay there)
                readonly property var seasons: root.categoryFoldersShown ? root.gridTitles
                                             : root.seasonFoldersShown && root.currentTitle ? root.currentTitle.seasons : []
                // { icon, tab } of one of them
                function pictureOf(folder: var) : var {
                    if (!root.categoryFoldersShown) {
                        return root.seasonPicture(folder)
                    }
                    if (root.movieFoldersShown) {
                        return {icon: root.movieFolderIcon(folder), tab: {}}
                    }
                    // (a video that is in no folder has the plain folder)
                    return {icon: folder.isMovie ? "" : library.folderIcon(folder.path), tab: {}}
                }
                // The page of a category's folders and that of a show's seasons are the same view:
                // a show starts at its top, and back on the other page it is where it was.
                property real categoryY: 0
                Connections {
                    target: root
                    function onCategoryFoldersShownChanged() {
                        const page = seasonFoldersView.contentItem
                        if (root.categoryFoldersShown) {
                            Qt.callLater(() => page.contentY = Math.min(seasonsGrid.categoryY, Math.max(0, seasonsGrid.height - page.height)))
                        } else {
                            page.contentY = 0
                        }
                    }
                }
                // the name and the number of episodes under a folder
                readonly property real textHeight: Tuning.values.seasonTitleGap + nameMetrics.height + countMetrics.height
                // A name that is too long for one line goes on to a second. The folders and the
                // rows stay where they are; only the counts of the row that name is in sit one
                // line lower, all of them, so that they stay in line.
                // (the rows with such a name; wrapRevision: a tile's name got or lost its second line)
                property int wrapRevision: 0
                readonly property var wrappedRows: {
                    wrapRevision
                    const found = {}
                    for (let i = 0; i < seasonTiles.count; i++) {
                        const tile = seasonTiles.itemAt(i)
                        if (tile && tile.nameWraps) {
                            found[Math.floor(tile.spot / root.loneSpotColumns)] = true
                        }
                    }
                    return found
                }
                // How large the folders are is picked with "Folder size" (Tuning.seasonFolderSize),
                // as a share of the largest size: the columns of a page next to each other with
                // their gap, the distance to the curtains at both sides, and the curtains pulled
                // back as far as they go. The curtains are only pulled back as far as the
                // folders need it. The rows are under each other; what doesn't fit scrolls.
                readonly property real curtainNormal: backdrop.style === "theater" ? backdrop.curtainWidth : 0
                readonly property real curtainSmallest: Math.min(curtainNormal, Math.max(root.curtainLeast, curtainNormal - root.curtainPullLimit))
                // what the columns need besides the folders themselves
                function besidesFor(columns: int) : real {
                    return root.loneSpotEdgeInset * 2 + (columns - 1) * root.loneSpotMinGapX
                }
                readonly property real besides: besidesFor(root.loneSpotColumns)
                // (the curtains stay where they are: a size that is too large for the room
                // between them is as large as fits there)
                readonly property real curtainShown: root.seasonCurtain
                function tileWidthFor(columns: int, size: int) : int {
                    const besides = besidesFor(columns)
                    const largest = (root.width - curtainSmallest * 2 - besides) / columns
                    return Math.max(28, Math.min(Math.floor(largest * Tuning.seasonFolderShare(size)),
                                                 Math.floor((root.width - curtainShown * 2 - besides) / columns)))
                }
                readonly property int tileWidth: tileWidthFor(root.loneSpotColumns, root.seasonLayout.size)
                // the room between the rows grows and shrinks with the folders
                readonly property real rowGap: Math.max(root.loneSpotRowGap, Math.round(tileWidth * 0.14))

                Binding {
                    target: backdrop
                    property: "pullBack"
                    value: root.folderPageShown || (root.moviePostersShown && root.detailMovie === null) ? seasonsGrid.curtainNormal - seasonsGrid.curtainShown : 0
                }
                // height of a season tile (a folder is as high as it is wide)
                readonly property real tileHeight: tileWidth + textHeight

                FontMetrics {
                    id: nameMetrics

                    font.pointSize: Tuning.values.gridTitleSize
                    font.bold: true
                }

                FontMetrics {
                    id: countMetrics

                    font: Kirigami.Theme.smallFont
                }

                // the spot of each season (spots are numbered row by row from the top left)
                readonly property var spots: root.categoryFoldersShown ? seasons.map((_, index) => index) : root.seasonFoldersShown ? tileSpots.spotsFor(root.currentTitle) : []
                // rows of spots: those of a page, more for a show with more seasons than fit on it
                readonly property int rows: Math.max(root.loneSpotRows, Math.ceil(Math.max(seasons.length, Math.max(...spots, 0) + 1) / root.loneSpotColumns))
                readonly property int spotCount: root.loneSpotColumns * rows

                // The open backdrop, in the coordinates of this page: between the inner edges of the
                // curtains (the whole width for a backdrop without curtains), from the top of the
                // page to its bottom. Follows the window, the backdrop is drawn to its size.
                readonly property real stageLeft: curtainShown
                readonly property real stageRight: Math.max(stageLeft, root.width - curtainShown)
                readonly property real stageTop: 0
                // (the height of the page, not asked from the scroll view: its size follows this item's)
                readonly property real stageBottom: Math.max(0, root.height - root.topHeight)
                // the first and the last column keep their distance to the curtains, the first and the
                // last row to the top and the bottom; when it gets tight, only the gaps between shrink
                readonly property real firstX: stageLeft + root.loneSpotEdgeInset
                readonly property real lastX: Math.max(firstX, stageRight - root.loneSpotEdgeInset - tileWidth)
                // Top and bottom: when the rows don't fit under each other with that distance, it
                // gives way (down to a few pixels) before the rows start to overlap.
                readonly property real edgeY: Math.min(root.loneSpotEdgeInset, Math.max(Kirigami.Units.largeSpacing,
                    (stageBottom - stageTop - root.loneSpotRows * tileHeight - (root.loneSpotRows - 1) * rowGap) / 2))
                readonly property real firstY: stageTop + edgeY
                readonly property real lastY: Math.max(firstY, stageBottom - edgeY - tileHeight)
                readonly property real stepX: root.loneSpotColumns < 2 ? 0 : (lastX - firstX) / (root.loneSpotColumns - 1)
                // rows past those of a page go on below with the same spacing
                // never closer than a folder, its text and the room between rows: where even the
                // smallest folders don't fit under each other on the page, it scrolls
                readonly property real usualStepY: Math.max(tileHeight + rowGap,
                                                            root.loneSpotRows < 2 ? 0 : (lastY - firstY) / (root.loneSpotRows - 1))
                // ("Row spacing": the room between the rows that this comes to, closer or wider)
                // (a folder's picture keeps largeSpacing clear at its top, see SeasonTile)
                // What is see-through at the top of every picture shown here, as pixels of a
                // tile: the tightest row spacing takes that away too. None where a season
                // has no picture of its own (a folder is drawn for it).
                readonly property real clearTop: {
                    return clearTopOf(seasons, folder => pictureOf(folder).icon)
                }
                function clearTopOf(folders: var, iconOf: var) : real {
                    if (root.seasonLayout.rows > Tuning.rowSpacingTightest || folders.length === 0) {
                        return 0
                    }
                    let least = 1
                    for (const folder of folders) {
                        const icon = iconOf(folder)
                        least = Math.min(least, icon ? PresetStore.clearTopOf(icon) : 0)
                    }
                    return least * Math.max(0, tileWidth - Kirigami.Units.largeSpacing * 2)
                }
                function stepFor(clearTop: real) : real {
                    return tileHeight + Tuning.rowGap(root.seasonLayout.rows, usualStepY - tileHeight, Kirigami.Units.largeSpacing, clearTop)
                }
                readonly property real stepY: stepFor(clearTop)
                function spotX(spot: int) : real {
                    return firstX + (spot % root.loneSpotColumns) * stepX
                }
                // How far the rows under a row with a name on two lines move down for it: not at
                // all where the room between the rows takes the second line, by what is missing
                // where it doesn't (rows set close together), so that nothing ends up on top of
                // each other.
                readonly property real wrapShift: Math.max(0, Math.min(nameMetrics.lineSpacing, nameMetrics.lineSpacing - (stepY - tileHeight)))
                function spotY(spot: int) : real {
                    const row = Math.floor(spot / root.loneSpotColumns)
                    let shift = 0
                    if (wrapShift > 0) {
                        for (const wrapped in wrappedRows) {
                            if (Number(wrapped) < row) {
                                shift += wrapShift
                            }
                        }
                    }
                    return firstY + row * stepY + shift
                }

                // index of the season whose tile is dragged, -1 if none
                property int draggedIndex: -1
                readonly property bool dragging: draggedIndex >= 0
                property point dragStart: Qt.point(0, 0)
                property real dragX: 0
                property real dragY: 0
                // after a tile is let go, the tiles slide to their spots
                property bool settling: false
                // the spot the dragged tile would land on if let go now
                readonly property int nearestSpot: {
                    let best = 0
                    let bestDistance = Infinity
                    for (let i = 0; i < spotCount; i++) {
                        const distance = Math.hypot(spotX(i) - dragX, spotY(i) - dragY)
                        if (distance < bestDistance) {
                            best = i
                            bestDistance = distance
                        }
                    }
                    return best
                }

                // Where everything is once the dragged tile is put on the spot. On a free spot it
                // just sits there. On another tile's spot it takes that place in the row and the
                // tiles between the two move up by one to make room.
                // { spots: the spot of each season, order: the seasons (their indexes) by spot }
                function arranged(index: int, spot: int) : var {
                    const result = spots.slice()
                    const other = result.indexOf(spot)
                    if (other >= 0 && other !== index) {
                        const bySpot = result.map((_, i) => i).sort((a, b) => result[a] - result[b])
                        const places = bySpot.map(i => result[i])
                        const forward = result[index] < spot
                        const rest = bySpot.filter(i => i !== index)
                        rest.splice(rest.indexOf(other) + (forward ? 1 : 0), 0, index)
                        rest.forEach((season, place) => result[season] = places[place])
                    } else {
                        result[index] = spot
                    }
                    return {spots: result, order: result.map((_, i) => i).sort((a, b) => result[a] - result[b])}
                }
                // the spots while a tile is dragged: the others already make room for it
                readonly property var shownSpots: dragging && draggedIndex < spots.length ? arranged(draggedIndex, nearestSpot).spots : spots

                // The dragged tile goes to the spot. The order the folders are in after that is
                // the show's season order from then on (SeasonOrder), unless it is the same as before.
                function drop(index: int, spot: int) : void {
                    const title = root.currentTitle
                    const result = arranged(index, spot)
                    const reordered = result.order.some((season, place) => season !== place)
                    settling = true
                    settled.restart()
                    draggedIndex = -1
                    // (in the order they are in now, so that folders one after the other need no remembering)
                    const inOrder = {path: title.path, seasons: result.order.map(season => title.seasons[season])}
                    tileSpots.save(inOrder, result.order.map(season => result.spots[season]))
                    if (reordered || SeasonOrder.orders[title.path] !== undefined) {
                        tileSpots.followOrder(inOrder)
                        SeasonOrder.setOrder(title.path, inOrder.seasons.map(season => root.seasonKey(title, season)))
                    }
                }

                Timer {
                    id: settled

                    interval: Kirigami.Units.longDuration + 50
                    onTriggered: seasonsGrid.settling = false
                }

                width: seasonFoldersView.availableWidth
                // down to the last row of spots when there are more rows than fit on the page (it
                // scrolls then); never less than the page, for the right-click on it
                // (and to the second line of a name in the last row)
                implicitHeight: spotY(spotCount - 1) + tileHeight + edgeY + (wrappedRows[rows - 1] === true ? nameMetrics.lineSpacing : 0)
                height: Math.max(stageBottom, implicitHeight)

                // right-click on the empty backdrop
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    enabled: !root.categoryFoldersShown
                    onClicked: rowMenu.popup()
                }

                // all the spots, as faint outlines while a tile is dragged
                Repeater {
                    model: seasonsGrid.dragging ? seasonsGrid.spotCount : 0

                    Rectangle {
                        required property int index

                        x: seasonsGrid.spotX(index)
                        y: seasonsGrid.spotY(index)
                        width: seasonsGrid.tileWidth
                        height: seasonsGrid.tileHeight
                        radius: Kirigami.Units.cornerRadius
                        color: Qt.rgba(1, 1, 1, index === seasonsGrid.nearestSpot ? 0.08 : 0)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, index === seasonsGrid.nearestSpot ? 0.5 : 0.2)
                    }
                }

                Repeater {
                    id: seasonTiles

                    model: seasonsGrid.seasons

                    SeasonTile {
                        id: seasonTile
                        hoverOutline: root.hoverOutline
                        onUnderMouseChanged: root.pointed(root.categoryFoldersShown ? "show" : "season", modelData, underMouse)

                        required property var modelData
                        required property int index

                        readonly property int spot: seasonsGrid.shownSpots[index] ?? index
                        readonly property bool dragged: seasonsGrid.draggedIndex === index

                        tileWidth: seasonsGrid.tileWidth
                        // the texts may use the room up to the next folder
                        textWidth: Math.max(seasonsGrid.tileWidth, seasonsGrid.stepX - Kirigami.Units.largeSpacing)
                        twoNameLines: seasonsGrid.wrappedRows[Math.floor(spot / root.loneSpotColumns)] === true
                        onNameWrapsChanged: seasonsGrid.wrapRevision += 1
                        x: dragged ? seasonsGrid.dragX : seasonsGrid.spotX(spot)
                        y: dragged ? seasonsGrid.dragY : seasonsGrid.spotY(spot)
                        // (from its top to the text of the row above; that has a line more where a
                        // name is on two lines, and the rows under it only move down by what is missing)
                        roomAbove: {
                            const row = Math.floor(spot / root.loneSpotColumns)
                            if (row === 0) {
                                return seasonsGrid.firstY
                            }
                            const taller = seasonsGrid.wrappedRows[row - 1] === true ? nameMetrics.lineSpacing - seasonsGrid.wrapShift : 0
                            return seasonsGrid.stepY - seasonsGrid.tileHeight - taller
                        }
                        // the dragged tile is above the others
                        z: dragged ? 2 : 1

                        Behavior on x {
                            enabled: (seasonsGrid.settling || seasonsGrid.dragging) && !seasonTile.dragged
                            NumberAnimation {
                                duration: Kirigami.Units.longDuration
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on y {
                            enabled: (seasonsGrid.settling || seasonsGrid.dragging) && !seasonTile.dragged
                            NumberAnimation {
                                duration: Kirigami.Units.longDuration
                                easing.type: Easing.OutCubic
                            }
                        }

                        name: modelData.name !== "" ? modelData.name : root.currentTitleName
                        // the preset's picture if the show uses one, else the folder's own
                        readonly property var shownPicture: {
                            return seasonsGrid.pictureOf(modelData)
                        }

                        icon: shownPicture.icon
                        // (a show among the YouTube videos knows its number, a season has its episodes)
                        // (a genre or a collection its movies)
                        readonly property int movieCount: !root.movieFoldersShown ? 0 : modelData.movieCount ?? modelData.movies?.length ?? 0
                        episodeCount: root.movieFoldersShown ? movieCount : modelData.episodeCount ?? modelData.episodes?.length ?? 0
                        countText: !root.movieFoldersShown ? "" : movieCount === 1 ? "1 movie" : "%1 movies".arg(movieCount)
                        playing: root.categoryFoldersShown ? root.nowPlayingLit[modelData.path] === true
                               : root.currentTitle !== null && root.nowPlayingLit[root.currentTitle.path + "#" + index] === true
                        tabLabel: root.hasTabLabels(root.currentTitle) ? root.tabLabelOf(modelData) : ""
                        // the colour the preset in use gives its labels
                        tabLabelColor: root.presetRevision >= 0 && root.currentTitle
                                       ? PresetStore.labelColorFor(root.currentTitle.path) : "gold"
                        tab: shownPicture.tab

                        draggable: !root.categoryFoldersShown
                        onDragStarted: {
                            seasonsGrid.settling = false
                            seasonsGrid.dragStart = Qt.point(seasonTile.x, seasonTile.y)
                            seasonsGrid.dragX = seasonTile.x
                            seasonsGrid.dragY = seasonTile.y
                            seasonsGrid.draggedIndex = seasonTile.index
                        }
                        onDragMoved: (dx, dy) => {
                            // not off the page
                            const maxX = Math.max(0, seasonsGrid.width - seasonTile.width)
                            const maxY = Math.max(0, seasonsGrid.height - seasonTile.height)
                            seasonsGrid.dragX = Math.max(0, Math.min(maxX, seasonsGrid.dragStart.x + dx))
                            seasonsGrid.dragY = Math.max(0, Math.min(maxY, seasonsGrid.dragStart.y + dy))
                        }
                        onDragEnded: seasonsGrid.drop(seasonTile.index, seasonsGrid.nearestSpot)

                        onActivated: {
                            if (root.categoryFoldersShown) {
                                seasonsGrid.categoryY = seasonFoldersView.contentItem.contentY
                                root.openTitle(seasonTile.modelData)
                            } else if (root.navigationAllowed()) {
                                const index = seasonTile.index
                                pageFade.turn(() => root.currentSeasonIndex = index)
                            }
                        }
                        onContextMenuRequested: {
                            tileMenu.item = root.categoryFoldersShown ? {
                                path: seasonTile.modelData.path,
                                name: seasonTile.name,
                                poster: false,
                                kind: !root.movieFoldersShown ? "Show" : seasonTile.modelData.genre ? "Genre folder" : "Movie collection",
                                where: root.whereText(),
                            } : {
                                path: root.seasonKey(root.currentTitle, seasonTile.modelData),
                                name: seasonTile.name,
                                poster: false,
                                kind: "Season",
                                where: root.whereText(),
                                movable: true,
                            }
                            tileMenu.popup()
                        }
                    }
                }
            }
        }

        // episodes: a grid of episode thumbnails (of the opened season, or of a single-season show)
        ScrollView {
            id: showView

            visible: root.currentTitle !== null && !root.seasonFoldersShown && !root.collectionShown
            // The page only scrolls up and down. (Left to itself a bar to scroll sideways came
            // along with the other one, took a strip off the page's height and so kept that
            // one there on a page that would fit without the two.)
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            Layout.fillWidth: true
            Layout.fillHeight: true

            // one delegate per season, so only the seasons near the visible area ask for thumbnails
            ListView {
                id: seasonsView

                model: root.shownSeasons
                clip: true
                spacing: Tuning.values.seasonGap
                topMargin: Kirigami.Units.largeSpacing
                bottomMargin: Kirigami.Units.largeSpacing
                // keep about a screen of seasons around the visible area alive
                cacheBuffer: Math.max(0, height)

                delegate: Column {
                    id: season

                    required property var modelData

                    // (the room for the arrows at the sides is inside each season, as padding)
                    width: root.episodeSideRoom + root.episodesWidth
                    // (the few pixels a full row leaves over are shared between the two sides)
                    leftPadding: root.episodeSideRoom + root.episodeRowSlack
                    spacing: Kirigami.Units.largeSpacing

                    Kirigami.Heading {
                        // a season opened from its folder has its name in the bar at the top
                        visible: season.modelData.name !== "" && !root.multiSeason
                        text: season.modelData.name
                        textFormat: Text.PlainText
                        level: 3
                        font.bold: true
                    }

                    Flow {
                        id: episodesFlow

                        width: root.episodesWidth
                        spacing: root.episodeGap

                        Repeater {
                            id: episodesRepeater

                            model: season.modelData.episodes

                            EpisodeTile {
                                id: episode
                                hoverOutline: root.hoverOutline

                                required property var modelData
                                required property int index

                                name: modelData.name
                                path: modelData.path
                                number: index + 1
                                thumbnailWidth: root.episodeThumbWidth
                                // ("Row spacing": a Flow has one spacing for both ways, so the
                                // tile itself is that much taller or shorter for the rows)
                                extraBelow: Tuning.rowGap(Tuning.episodesRowSpacing, root.episodeGap) - root.episodeGap
                                playing: modelData.path === root.litPath
                                roomAbove: y > 0 ? root.episodeGap + extraBelow : Kirigami.Units.largeSpacing
                                thumbnails: episodeThumbnails
                                onActivated: {
                                    if (root.navigationAllowed()) {
                                        root.playRequested(episode.modelData.path)
                                    }
                                }
                                onContextMenuRequested: {
                                    episodeMenu.path = episode.modelData.path
                                    episodeMenu.name = episode.modelData.name
                                    episodeMenu.popup()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Kirigami.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        visible: root.nothingHere && root.skippedHere.length === 0
        icon.name: "folder"
        text: "Nothing here yet"
    }

    // An empty page because files were skipped: what was skipped and why, where the tiles would
    // be. Only explains; nothing is changed.
    SkippedNote {
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 34)
        visible: root.nothingHere && root.skippedHere.length > 0
        summary: root.skippedSummary(root.skippedHere)
        groups: root.skippedGroups(root.skippedHere)
    }

    // A page with tiles where some files were skipped: a small line at the bottom, that opens
    // the same note above it
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Kirigami.Units.smallSpacing
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 34)
        spacing: Kirigami.Units.smallSpacing
        visible: !root.nothingHere && root.skippedHere.length > 0

        SkippedNote {
            width: parent.width
            visible: root.skippedOpen
            framed: true
            summary: root.skippedSummary(root.skippedHere)
            groups: root.skippedGroups(root.skippedHere)
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.skippedOpen
                  ? "Hide"
                  : "%1 %2 skipped, show why".arg(root.skippedHere.length).arg(root.skippedHere.length === 1 ? "file" : "files")
            opacity: skippedLineMouse.containsMouse ? 0.9 : 0.55
            font.pointSize: Kirigami.Theme.smallFont.pointSize

            MouseArea {
                id: skippedLineMouse

                anchors.fill: parent
                anchors.margins: -Kirigami.Units.smallSpacing
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.skippedOpen = !root.skippedOpen
            }
        }
    }

    Kirigami.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        visible: root.currentTitle === null && library.titleCount === 0 && !library.scanning && !root.eleganceOpen
        icon.name: "folder-videos"
        text: library.folders.length === 0
              ? KI18n.i18nc("@info", "No library folders yet")
              : KI18n.i18nc("@info", "No shows or movies found")
        explanation: library.folders.length === 0
                     ? KI18n.i18nc("@info", "Add a folder that contains one folder per show or movie.")
                     : ""
    }

    Menu {
        id: episodeMenu

        property string name: ""
        property string path: ""

        MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Mark intro…")
            icon.name: "media-skip-forward"
            onTriggered: root.markIntroRequested(episodeMenu.path)
        }

        MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Mark credits…")
            icon.name: "media-skip-forward"
            onTriggered: root.markCreditsRequested(episodeMenu.path)
        }
        MenuItem {
            text: "Remove from library"
            icon.name: "list-remove"
            onTriggered: removeDialog.openFor({path: episodeMenu.path, name: episodeMenu.name, kind: "Episode", where: root.whereText()})
        }
    }

    Menu {
        id: tileMenu

        property var item: null

        MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Change poster…")
            icon.name: "viewimage"
            // folders have no poster
            visible: tileMenu.item !== null && tileMenu.item.poster === true
            height: visible ? implicitHeight : 0
            onTriggered: changePosterDialog.openFor(tileMenu.item)
        }
        MenuItem {
            text: "Remove from library"
            icon.name: "list-remove"
            onTriggered: removeDialog.openFor(tileMenu.item)
        }
        MenuItem {
            text: "Reset to default order"
            icon.name: "edit-reset"
            // the season tiles of a show can be moved: back to season order
            visible: tileMenu.item !== null && tileMenu.item.movable === true
            height: visible ? implicitHeight : 0
            onTriggered: {
                const path = root.currentTitle.path
                tileSpots.reset(path)
                SeasonOrder.reset(path)
            }
        }
    }

    // right-click on the empty backdrop of a show's season tiles
    Menu {
        id: rowMenu

        MenuItem {
            text: "Reset to default order"
            icon.name: "edit-reset"
            onTriggered: {
                if (root.currentTitle !== null) {
                    const path = root.currentTitle.path
                    tileSpots.reset(path)
                    SeasonOrder.reset(path)
                }
            }
        }
    }

    // Where the season tiles of a show sit: each on one of the spots of a grid, per show.
    // Kept with the app's settings in the home folder (never next to the show on the drive).
    Settings {
        id: spotSettings

        // as JSON, see tileSpots; a show that is not in it has its seasons in order
        property string gridSpots: "{}"
        // how many spots across the saved numbers count with (4 until the grid became 5 across)
        property int gridColumns: 4
        // the same for the layout with 4 folders in a row, which has its own spots
        property string gridSpots4: "{}"
        // where the user put the arrows to the show before and after, as JSON (see root.arrowSpots);
        // empty: where they are by themselves
        property string showArrows: ""

        // Saved for a grid with another number of spots across: every saved spot moves to the
        // same row and column of the grid as it is now.
        Component.onCompleted: {
            root.loadArrowSpots()
            const columns = 5
            if (gridColumns === columns) {
                return
            }
            const old = gridColumns >= 1 ? gridColumns : 4
            const moved = spot => Number.isInteger(spot) && spot >= 0
                                  ? Math.floor(spot / old) * columns + Math.min(spot % old, columns - 1) : spot
            let saved = {}
            try {
                saved = JSON.parse(gridSpots) ?? {}
            } catch (error) {
                saved = {}
            }
            for (const path of Object.keys(saved)) {
                if (Number.isInteger(saved[path])) {
                    saved[path] = moved(saved[path])
                } else if (saved[path] && typeof saved[path] === "object") {
                    for (const season of Object.keys(saved[path])) {
                        saved[path][season] = moved(saved[path][season])
                    }
                }
            }
            gridSpots = JSON.stringify(saved)
            gridColumns = columns
            sync()
        }

        category: "SeasonTileSpots"
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/thegallery/season-tile-spots.conf"
    }

    QtObject {
        id: tileSpots

        // { path of the show's folder: { season (root.seasonKey): number of its spot } }
        // (or just the number of the spot, as it was saved for a show with a single season)
        // Each of the two layouts (5 and 4 folders in a row) has its own: byShow is that of the
        // layout in use, otherShows that of the other one.
        readonly property bool four: root.loneSpotColumns === 4
        readonly property var byShow: parsed(four ? spotSettings.gridSpots4 : spotSettings.gridSpots)
        readonly property var otherShows: parsed(four ? spotSettings.gridSpots : spotSettings.gridSpots4)

        function parsed(text: string) : var {
            try {
                return JSON.parse(text) ?? {}
            } catch (error) {
                return {}
            }
        }

        function store(shows: var) : void {
            if (four) {
                spotSettings.gridSpots4 = JSON.stringify(shows)
            } else {
                spotSettings.gridSpots = JSON.stringify(shows)
            }
            spotSettings.sync()
        }

        // What is saved for a show in this layout. A show that was only arranged in the other
        // layout keeps those spots where this layout has them: the same row and column (a
        // folder from a column this layout doesn't have goes back in line with the others).
        function savedFor(path: string) : var {
            const own = byShow[path]
            if (own !== undefined) {
                return own
            }
            const other = otherShows[path]
            const from = four ? 5 : 4
            const to = root.loneSpotColumns
            const moved = spot => Number.isInteger(spot) && spot >= 0 && spot % from < to
                                  ? Math.floor(spot / from) * to + spot % from : -1
            if (Number.isInteger(other)) {
                return moved(other)
            }
            if (other && typeof other === "object") {
                const result = {}
                for (const season of Object.keys(other)) {
                    result[season] = moved(other[season])
                }
                return result
            }
            return undefined
        }

        // The spot of each season of the show, in the order of its seasons. The seasons that were
        // moved are where they were put, the others fill the free spots in order.
        function spotsFor(title: var) : var {
            if (!title) {
                return []
            }
            const seasons = title.seasons
            const saved = savedFor(title.path)
            const spots = new Array(seasons.length).fill(-1)
            const taken = new Set()
            for (let i = 0; i < seasons.length; i++) {
                let spot = -1
                if (Number.isInteger(saved)) {
                    spot = seasons.length === 1 ? saved : -1
                } else if (saved && typeof saved === "object") {
                    spot = saved[root.seasonKey(title, seasons[i])] ?? -1
                }
                if (Number.isInteger(spot) && spot >= 0 && spot < 4096 && !taken.has(spot)) {
                    spots[i] = spot
                    taken.add(spot)
                }
            }
            let free = 0
            for (let i = 0; i < seasons.length; i++) {
                if (spots[i] >= 0) {
                    continue
                }
                while (taken.has(free)) {
                    free++
                }
                spots[i] = free
                taken.add(free)
            }
            return spots
        }

        function save(title: var, spots: var) : void {
            const changed = Object.assign({}, byShow)
            if (spots.every((spot, index) => spot === index) && otherShows[title.path] === undefined) {
                // in season order (and not arranged in the other layout, whose spots would
                // show here otherwise): nothing to remember
                delete changed[title.path]
            } else {
                const bySeason = {}
                title.seasons.forEach((season, index) => bySeason[root.seasonKey(title, season)] = spots[index])
                changed[title.path] = bySeason
            }
            store(changed)
        }

        // The show's seasons were dragged into the order of title.seasons in this layout. What
        // the other layout remembers for the show keeps its spots, with the seasons on them
        // in that same order.
        function followOrder(title: var) : void {
            const other = otherShows[title.path]
            if (!other || typeof other !== "object") {
                return
            }
            const placed = title.seasons.map(season => root.seasonKey(title, season))
                                        .filter(season => Number.isInteger(other[season]))
            const places = placed.map(season => other[season]).sort((a, b) => a - b)
            const changed = Object.assign({}, otherShows)
            changed[title.path] = Object.assign({}, other)
            placed.forEach((season, index) => changed[title.path][season] = places[index])
            if (four) {
                spotSettings.gridSpots = JSON.stringify(changed)
            } else {
                spotSettings.gridSpots4 = JSON.stringify(changed)
            }
            spotSettings.sync()
        }

        // back in season order, in both layouts
        function reset(path: string) : void {
            for (const key of ["gridSpots", "gridSpots4"]) {
                const changed = parsed(spotSettings[key])
                delete changed[path]
                spotSettings[key] = JSON.stringify(changed)
            }
            spotSettings.sync()
        }
    }

    // "Remove from library" only hides it in the app (see HiddenStore): nothing on the drive is touched
    Dialog {
        id: removeDialog

        property var item: null

        function openFor(item: var) : void {
            removeDialog.item = item
            removeDialog.open()
        }

        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 28)
        modal: true
        title: "Remove from library"

        contentItem: Label {
            text: removeDialog.item
                  ? "Remove '%1' from the library? The file stays on your drive.".arg(removeDialog.item.name)
                  : ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }

        footer: DialogButtonBox {
            Button {
                text: "Remove"
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
            Button {
                text: "Cancel"
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            }
        }

        onAccepted: {
            const item = removeDialog.item
            HiddenStore.hide(item.path, item.name, item.kind, item.where)
        }
    }

    // icon presets: saving a show as a pack, and adding one that was dropped on the window
    PresetDialogs {
        id: presetDialogs

        anchors.fill: parent
        categories: library.categories
    }

    PresetSaveDialog {
        id: presetSaveDialog

        onSaveRequested: show => presetDialogs.save(show)
    }

    // the show before and the show after: an arrow in the top outer corner of each curtain,
    // just under the bar, as far from the top as from the window's edge; or where the user
    // dragged them ("Move arrows" in their menu)
    Repeater {
        id: showArrows

        model: 2

        ShowArrow {
            id: showArrow

            required property int index
            readonly property real strip: Math.max(backdrop.sideWidth, 48)
            // (clear of the scroll bar at the right edge)
            readonly property int edge: root.showArrowEdge
            // on a page of episodes: in the room kept free at the side, never over a thumbnail
            readonly property bool besideEpisodes: showView.visible
            readonly property string side: pointsLeft ? "left" : "right"
            readonly property var spot: root.arrowSpots ? root.arrowSpots[side] : null
            // its middle: how far from its own edge of the window, and how far down. Kept on
            // the curtain, inside the window and under the bar.
            readonly property real underBar: root.height - root.topHeight
            readonly property real least: width / 2 + 2
            readonly property real farthest: Math.max(least, strip - width / 2)
            readonly property real lowest: Math.max(least, underBar - width / 2 - 2)
            // (where it was put, and where it is shown: beside episodes always at the same distance)
            readonly property real placedFromEdge: spot ? Math.max(least, Math.min(farthest, spot.x * strip)) : edge + width / 2
            // (with curtains: on the middle of its curtain, which the thumbnails stay clear of)
            // (and so on the page of season folders, whose curtains are at one place for every show)
            readonly property bool onSeasonCurtain: root.seasonFoldersShown && root.seasonCurtain > 0
            readonly property real fromEdge: besideEpisodes
                                             ? (root.episodeCurtain > 0 ? Math.max(least, root.episodeCurtain / 2) : edge + width / 2)
                                             : onSeasonCurtain ? Math.max(least, root.seasonCurtain / 2) : placedFromEdge
            readonly property real fromBar: spot ? Math.max(least, Math.min(lowest, spot.y * underBar)) : edge + height / 2

            visible: root.showPageShown && !root.eleganceOpen && root.arrowIndex >= 0
            pointsLeft: index === 0
            moving: root.arrowsMoving
            target: root.seasonArrows ? (pointsLeft ? root.previousSeason : root.nextSeason)
                                      : (pointsLeft ? root.previousShow : root.nextShow)
            endText: root.seasonArrows
                     ? (pointsLeft ? "First season" : "Last season")
                     : root.currentCategory
                       ? (pointsLeft ? "First show in %1" : "Last show in %1").arg(root.currentCategory.name)
                       : ""
            width: root.showArrowSize
            height: width
            x: Math.round((pointsLeft ? fromEdge : root.width - fromEdge) - width / 2)
            y: Math.round(root.topHeight + fromBar - height / 2)
            z: 5
            onClicked: root.seasonArrows ? root.arrowToSeason(target) : root.arrowTo(target)
            onMenuRequested: arrowMenu.popup()
            onDragged: (middleX, middleY, alone) => {
                // (beside episodes it only moves up and down: how far from the edge it was put stays)
                const distance = besideEpisodes || onSeasonCurtain ? placedFromEdge
                                                : Math.max(least, Math.min(farthest, pointsLeft ? middleX : root.width - middleX))
                const down = Math.max(least, Math.min(lowest, middleY - root.topHeight))
                const placed = {x: distance / strip, y: down / underBar}
                // the other arrow: mirrored (as high, as far from its own edge), or left where it is
                const other = pointsLeft ? "right" : "left"
                const otherArrow = showArrows.itemAt(pointsLeft ? 1 : 0)
                const spots = {}
                spots[side] = placed
                spots[other] = alone ? {x: otherArrow.placedFromEdge / strip, y: otherArrow.fromBar / underBar} : placed
                root.arrowSpots = spots
                root.arrowSpotsOwn = true
            }
            onDropped: root.saveArrowSpots()
        }
    }

    Menu {
        id: arrowMenu

        MenuItem {
            text: "Move arrows"
            enabled: !root.arrowsMoving
            onTriggered: {
                root.arrowsMoving = true
                arrowsDone.forceActiveFocus()
            }
        }
        MenuItem {
            text: "Reset position"
            onTriggered: root.resetArrowSpots()
        }
    }

    // while the arrows are moved: how, and the button that finishes it (Esc does too)
    Rectangle {
        visible: root.arrowsMoving
        z: 6
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.topHeight + Kirigami.Units.largeSpacing
        width: Math.min(arrowsMovingRow.implicitWidth + Kirigami.Units.largeSpacing * 2, root.width - Kirigami.Units.largeSpacing * 2)
        height: arrowsMovingRow.implicitHeight + Kirigami.Units.smallSpacing * 2
        radius: 4
        color: Qt.alpha("#1C1C1C", 0.9)
        border.width: 1
        border.color: Qt.alpha("#E0B65A", 0.35)

        RowLayout {
            id: arrowsMovingRow

            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            Label {
                text: "Drag an arrow. Hold Shift to move just one."
                color: "#d8d8d8"
                elide: Text.ElideRight
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                Layout.fillWidth: true
            }
            Button {
                id: arrowsDone

                text: "Done"
                onClicked: root.arrowsMoving = false
                Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
                Keys.onEscapePressed: root.arrowsMoving = false
            }
        }
    }

    // copies episodes into the season folders of a preset; the new folders then show its pictures
    PresetEquipDialog {
        id: presetEquipDialog

        libraryFolders: library.folders
        onCopied: target => {
            if (root.currentTitle && root.currentTitle.path === target) {
                PresetStore.choose(target, presetEquipDialog.packId)
                PresetStore.setOn(target, root.currentTitle.name, true)
            }
            library.refresh()
        }
    }

    // a preset pack (.zip) dropped on the library is checked and offered to be added
    DropArea {
        anchors.fill: parent
        onEntered: drag => {
            drag.accepted = drag.hasUrls && drag.urls.some(url => url.toString().toLowerCase().endsWith(".zip"))
        }
        onDropped: drop => {
            const file = drop.urls.find(url => url.toString().toLowerCase().endsWith(".zip"))
            if (file) {
                drop.accept()
                presetDialogs.check(file)
            }
        }
    }

    // another library, or other categories: back to the first page
    Connections {
        target: Libraries
        function onFoldersChanged() {
            root.eleganceOpen = false
            root.currentTitle = null
            root.currentGenrePath = ""
            root.currentCategoryPath = ""
        }
        function onSetupRequested() {
            root.setupOpen = true
        }
    }

    // the drive of the library is not plugged in
    Rectangle {
        id: missingDrive

        anchors.fill: parent
        anchors.topMargin: libraryToolBar.height
        visible: Libraries.hasLibrary && !Libraries.connected && !librarySetup.visible
        color: Kirigami.Theme.backgroundColor

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
        }

        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 30)
            spacing: Kirigami.Units.largeSpacing

            Kirigami.Icon {
                source: "drive-removable-media"
                implicitWidth: Kirigami.Units.iconSizes.huge
                implicitHeight: Kirigami.Units.iconSizes.huge
                opacity: 0.7
                Layout.alignment: Qt.AlignHCenter
            }

            Kirigami.Heading {
                text: "%1 isn't connected".arg(Libraries.currentName)
                level: 1
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }

            Label {
                text: "Plug it in and your library comes back by itself, with everything as you left it.\n(%1)".arg(Libraries.currentRoot)
                wrapMode: Text.WordWrap
                opacity: 0.7
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.largeSpacing

                Button {
                    text: "Retry"
                    icon.name: "view-refresh"
                    onClicked: Libraries.retry()
                }

                Button {
                    text: "Change drive…"
                    icon.name: "drive-removable-media"
                    onClicked: root.setupOpen = true
                }
            }
        }
    }

    // A movie's page, over the grid it was opened from (the bar with Back stays).
    MovieDetailPage {
        id: movieDetail

        anchors.fill: parent
        anchors.topMargin: root.topHeight
        visible: root.detailMovie !== null && !root.eleganceOpen && !root.setupOpen
        path: root.detailVideo
        name: root.detailMovie ? root.detailMovie.name : ""
        fileYear: root.detailMovie ? (root.detailMovie.year ?? "") : ""
        poster: {
            posters.revision
            return root.detailMovie && !root.inYouTube ? posters.posterFor(root.detailMovie.path) : ""
        }
        progress: root.detailProgress
        position: root.detailPosition
        onPlayRequested: root.playRequested(root.detailVideo)
        onPlayFromStartRequested: root.playFromStartRequested(root.detailVideo)
        onBackRequested: root.goBack()
        onContextMenuRequested: {
            tileMenu.item = root.movieMenuItem(root.detailMovie)
            tileMenu.popup()
        }
    }

    // moving between the pages: the one that is left fades out while the other fades in
    PageFade {
        id: pageFade

        anchors.fill: parent
        page: root
        on: LibrarySettings.pageTransitions
        length: LibrarySettings.pageTransitionLength
    }

    // the page closes when the library goes elsewhere, or the movie is no longer in it
    Connections {
        target: root
        function onCurrentCategoryPathChanged() {
            root.detailMovie = null
        }
        function onCurrentGenrePathChanged() {
            root.detailMovie = null
        }
        function onCurrentTitleChanged() {
            root.detailMovie = null
        }
        function onMovieIndexChanged() {
            if (root.detailMovie !== null && !root.movieIndex[root.detailMovie.path]) {
                root.detailMovie = null
            }
        }
        // back from the player: how far it was watched now
        function onVisibleChanged() {
            root.refreshDetail()
        }
        function onNowPlayingUrlChanged() {
            root.refreshDetail()
        }
    }

    Connections {
        target: WatchHistory
        function onChanged() {
            root.refreshDetail()
        }
    }

    MoviesInDialog {
        id: moviesInDialog
    }

    DonateDialog {
        id: donateDialog

        // (opened from the Help menu where the button is not shown: into its own middle)
        minimiseTo: donateButton.visible ? donateButton : null
    }

    Menu {
        id: homeCardMenu

        // the card that was right-clicked; empty: the page itself
        property string path: ""
        // the categories whose card is hidden from the home page: [ { path, name, … } ]
        readonly property var hiddenFolders: Libraries.folders.filter(folder => folder.hidden === true)

        MenuItem {
            text: "Hide from home"
            icon.name: "view-hidden"
            visible: homeCardMenu.path !== ""
            height: visible ? implicitHeight : 0
            // (one card always stays)
            enabled: Libraries.folders.filter(folder => !folder.hidden).length > 1
            onTriggered: {
                const same = path => path.replace(/\/+$/, "")
                const folder = Libraries.folders.find(entry => same(entry.path) === same(homeCardMenu.path))
                if (folder) {
                    Libraries.setFolderHidden(folder.path, true)
                }
            }
        }

        MenuSeparator {
            visible: homeCardMenu.path !== "" && homeCardMenu.hiddenFolders.length > 0
            height: visible ? implicitHeight : 0
        }

        // The cards hidden from the home page, each with an empty box: ticking it brings the
        // card back, where it was. Only the card: the folder itself is not touched or scanned.
        Instantiator {
            model: homeCardMenu.hiddenFolders

            delegate: MenuItem {
                required property var modelData

                text: modelData.name
                checkable: true
                checked: false
                onTriggered: {
                    // (closed first: the item goes from the menu as the card comes back)
                    const path = modelData.path
                    homeCardMenu.close()
                    Libraries.setFolderHidden(path, false)
                }
            }

            onObjectAdded: (index, object) => homeCardMenu.addItem(object)
            onObjectRemoved: (index, object) => homeCardMenu.removeItem(object)
        }
    }

    Menu {
        id: barMenu

        // the section whose name was right-clicked ("anime"), "" anywhere else on the bar
        property string section: ""
        // an arrow beside a section's name was
        property bool onArrow: false

        MenuItem {
            text: "Reset arrow position"
            visible: barMenu.onArrow
            height: visible ? implicitHeight : 0
            enabled: LibrarySettings.sectionArrowSpread !== ""
            onTriggered: topBar.resetArrows()
        }

        MenuSeparator {
            visible: barMenu.onArrow
            height: visible ? implicitHeight : 0
        }

        // that section's name in its own font (ticked) or in the normal one; each section its own
        MenuItem {
            text: "Special font"
            visible: barMenu.section !== ""
            height: visible ? implicitHeight : 0
            checkable: true
            checked: barMenu.section !== "" && !LibrarySettings.sectionFontsOff.includes(barMenu.section)
            onToggled: {
                const off = LibrarySettings.sectionFontsOff.filter(key => key !== barMenu.section)
                if (!checked) {
                    off.push(barMenu.section)
                }
                LibrarySettings.sectionFontsOff = off
                LibrarySettings.save()
                checked = Qt.binding(() => barMenu.section !== "" && !LibrarySettings.sectionFontsOff.includes(barMenu.section))
            }
        }

        MenuSeparator {
            visible: barMenu.section !== ""
            height: visible ? implicitHeight : 0
        }

        MenuItem {
            text: "Reset top bar layout"
            icon.name: "edit-reset"
            enabled: !topBar.isDefault
            onTriggered: topBar.reset()
        }

        // (the one above is for the section that is open)
        MenuItem {
            text: "Reset all sections"
            icon.name: "edit-reset"
            enabled: !root.sectionLayoutsDefault
            onTriggered: root.resetSectionLayouts()
        }

        MenuItem {
            text: "Lock header size"
            checkable: true
            checked: LibrarySettings.headerSizeLocked
            onToggled: {
                LibrarySettings.headerSizeLocked = checked
                LibrarySettings.save()
                // (ticked or not as the setting is, whichever menu it was changed in)
                checked = Qt.binding(() => LibrarySettings.headerSizeLocked)
            }
        }

        MenuItem {
            text: "Lock buttons"
            checkable: true
            checked: LibrarySettings.topBarLocked
            onToggled: {
                LibrarySettings.topBarLocked = checked
                LibrarySettings.save()
                // (ticked or not as the setting is, whichever menu it was changed in)
                checked = Qt.binding(() => LibrarySettings.topBarLocked)
            }
        }

        MenuItem {
            text: "Full screen"
            checkable: true
            checked: root.fullScreen
            onToggled: {
                root.fullScreenToggleRequested()
                // (ticked or not as the window is)
                checked = Qt.binding(() => root.fullScreen)
            }
        }
    }

    Menu {
        id: getMoreMenu

        MenuItem {
            text: "Leave “Get more” out of this category"
            icon.name: "list-remove"
            onTriggered: Libraries.setFolderGetMore(root.currentCategory.path, false)
        }

        MenuItem {
            text: "Lock header size"
            checkable: true
            checked: LibrarySettings.headerSizeLocked
            onToggled: {
                LibrarySettings.headerSizeLocked = checked
                LibrarySettings.save()
                // (ticked or not as the setting is, whichever menu it was changed in)
                checked = Qt.binding(() => LibrarySettings.headerSizeLocked)
            }
        }

        MenuItem {
            text: "Lock buttons"
            checkable: true
            checked: LibrarySettings.topBarLocked
            onToggled: {
                LibrarySettings.topBarLocked = checked
                LibrarySettings.save()
                // (ticked or not as the setting is, whichever menu it was changed in)
                checked = Qt.binding(() => LibrarySettings.topBarLocked)
            }
        }

        MenuItem {
            text: "Full screen"
            checkable: true
            checked: root.fullScreen
            onToggled: {
                root.fullScreenToggleRequested()
                // (ticked or not as the window is)
                checked = Qt.binding(() => root.fullScreen)
            }
        }
    }

    GetMoreDialog {
        id: getMoreDialog

        onMoviesInRequested: moviesInDialog.open()
    }

    // "Add Folder…": shows or movies, when the folder does not say
    FolderKindDialog {
        asker: "library"
    }

    // "Pick where your shows and movies are": the first time, and for "Change drive…"
    LibrarySetup {
        id: librarySetup

        anchors.fill: parent
        visible: !Libraries.hasLibrary || root.setupOpen
        onFinished: root.setupOpen = false
    }

    ChangePosterDialog {
        id: changePosterDialog

        posters: posters
    }

    FolderDialog {
        id: folderDialog

        title: KI18n.i18nc("@title:window", "Add Library Folder")
        onAccepted: library.addFolder(selectedFolder)
    }
}
