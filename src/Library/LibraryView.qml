/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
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

import org.kde.ki18n
import org.kde.kirigami as Kirigami

import org.kde.haruna.settings

// Library home screen (grid of posters) and the page of a single show (its episodes)
Item {
    id: root

    // the show whose page is open, null when on the home screen
    property var currentTitle: null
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
    readonly property int loneSpotColumns: 4
    readonly property int loneSpotRows: 4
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
    // index of the season that has the episode to continue with, -1 if there is none
    readonly property int resumeSeasonIndex: {
        if (!currentTitle || resumePath === "") {
            return -1
        }
        return currentTitle.seasons.findIndex(season => season.episodes.some(episode => episode.path === resumePath))
    }

    // path of the episode to continue with in the open show: the one played last,
    // or the one after it if that one was watched to the end; empty if none was played yet
    property string resumePath: ""

    signal playRequested(string path)
    // the gear on the home screen was clicked
    signal settingsRequested()

    // The categories on the home screen: true for the wide cards with a mosaic of posters,
    // false for the folders' own icons from the file manager (CategoryTile.qml), which are
    // still read and kept up to date either way.
    readonly property bool categoryCards: true

    // The episode thumbnails. Until "Episodes per row" is picked they have the size set in the
    // tuning panel and as many as fit go in a row; with a number they scale to fill the width,
    // and the gap between them scales along.
    readonly property real episodesWidth: seasonsView.width - seasonsView.leftMargin - seasonsView.rightMargin
    readonly property int episodesFitting: Math.max(1, Math.floor((episodesWidth + Tuning.values.episodeGap)
                                                                  / (Tuning.values.episodeThumbSize + Tuning.values.episodeGap)))
    readonly property real episodeGapShare: Tuning.values.episodeGap / Tuning.values.episodeThumbSize
    readonly property int episodeThumbWidth: Tuning.episodesPerRow > 0
        ? Math.max(40, Math.floor(episodesWidth / (Tuning.episodesPerRow + (Tuning.episodesPerRow - 1) * episodeGapShare)))
        : Tuning.values.episodeThumbSize
    readonly property real episodeGap: Tuning.episodesPerRow > 0
        ? Math.floor((episodesWidth - Tuning.episodesPerRow * episodeThumbWidth) / Math.max(1, Tuning.episodesPerRow - 1))
        : Tuning.values.episodeGap

    // movies start at 8 per row, shows at 9
    Binding {
        target: Tuning
        property: "defaultShowsPerRow"
        value: root.moviesShown ? 8 : 9
    }

    // "Shows per row" is kept per category
    Binding {
        target: Tuning
        property: "category"
        value: root.currentCategory ? root.currentCategory.name : ""
    }

    // TEMPORARY: the spacing tuning panel (Ctrl+Shift+T, or from the settings window)
    function openTuningPanel() : void {
        tuningPanel.show()
        tuningPanel.raise()
    }

    TuningPanel {
        id: tuningPanel
    }
    // "Mark intro…" was chosen for the episode at path
    signal markIntroRequested(string path)
    // "Mark credits…" was chosen for the episode at path
    signal markCreditsRequested(string path)

    // { episodes: [paths], name } of the season of the open show that has the episode at url, else null
    function seasonOf(url: string) : var {
        if (!root.currentTitle || url === "") {
            return null
        }
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        for (const season of root.currentTitle.seasons) {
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
    function adjacentEpisode(url: string, delta: int) : var {
        // the movies of a collection are not episodes: one does not lead to the next
        if (!root.currentTitle || root.collectionShown) {
            return null
        }
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        const paths = []
        for (const season of root.currentTitle.seasons) {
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
        if (!root.currentTitle || url === "") {
            return null
        }
        const path = url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : url
        for (const season of root.currentTitle.seasons) {
            for (const episode of season.episodes) {
                if (episode.path === path) {
                    return {show: root.currentTitle.name, episode: episode.name}
                }
            }
        }
        return null
    }

    // works out the episode to continue with, highlights it and scrolls to it
    function updateResume() : void {
        if (!root.currentTitle || !root.visible) {
            return
        }
        const paths = []
        for (const season of root.currentTitle.seasons) {
            for (const episode of season.episodes) {
                paths.push(episode.path)
            }
        }
        root.resumePath = WatchHistory.resumeEpisode(paths)
        if (root.resumePath !== "" && !root.seasonFoldersShown) {
            scrollToResume.restart()
        }
    }

    onVisibleChanged: root.updateResume()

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
        if (title.isMovie) {
            root.playRequested(title.firstVideo)
            return
        }
        if (title.genre) {
            root.currentGenrePath = title.path
            return
        }
        root.currentTitle = title
    }

    // episodes of a season → season folders → category grid → home screen
    function goBack() : void {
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
        }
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

    // Only the shows on the list in the settings (SeasonTabLabelShows, "Bleach" to begin with)
    // have labels on the tabs of their season folders; the name is compared without case,
    // punctuation, years and tags.
    function hasTabLabels(title: var) : bool {
        return LibrarySettings.seasonTabLabels && root.onTabLabelList(title)
    }

    // the show is one of those that can have labels: its page has the Labelled / Plain button
    function onTabLabelList(title: var) : bool {
        if (!title) {
            return false
        }
        const plain = name => posters.cleanName(name).toLowerCase().replace(/[^\p{L}\p{N}]/gu, "")
        const wanted = plain(title.name)
        return wanted !== "" && LibrarySettings.seasonTabLabelShows.some(show => plain(show) === wanted)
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
        root.currentTitle = found
        if (found !== null && season !== "" && root.hasSeasonFolders(found)) {
            root.currentSeasonIndex = found.seasons.findIndex(entry => root.seasonKey(found, entry) === season)
        }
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
                titles.push({path: title.path, name: title.name, category: category.name})
            }
        }
        return titles
    }

    // thumbnails of a page that was closed don't need to be made any more
    onCurrentTitleChanged: {
        episodeThumbnails.cancelPending()
        root.currentSeasonIndex = -1
        root.resumePath = ""
        root.updateResume()
    }

    onCurrentSeasonIndexChanged: {
        episodeThumbnails.cancelPending()
        root.updateResume()
    }

    // scrolls the episode page to the episode to continue with, once the page is laid out
    Timer {
        id: scrollToResume

        interval: 150
        onTriggered: {
            if (!root.currentTitle || root.resumePath === "") {
                return
            }
            const seasons = root.shownSeasons
            for (let s = 0; s < seasons.length; s++) {
                const e = seasons[s].episodes.findIndex(episode => episode.path === root.resumePath)
                if (e < 0) {
                    continue
                }
                seasonsView.positionViewAtIndex(s, ListView.Beginning)
                const item = seasonsView.itemAtIndex(s)
                if (item) {
                    const top = seasonsView.originY - seasonsView.topMargin
                    const bottom = Math.max(top, seasonsView.originY + seasonsView.contentHeight
                                                 + seasonsView.bottomMargin - seasonsView.height)
                    const wanted = item.y + item.episodeY(e) - Kirigami.Units.largeSpacing
                    seasonsView.contentY = Math.max(top, Math.min(bottom, wanted))
                }
                return
            }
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
        anchors.topMargin: libraryToolBar.height
        style: LibrarySettings.backdrop
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ToolBar {
            id: libraryToolBar

            // a very narrow window: the buttons are just their icons and the sliders have no
            // name in front, so that everything on the bar still fits
            readonly property bool narrow: width < Kirigami.Units.gridUnit * 28

            Layout.fillWidth: true

            RowLayout {
                anchors.fill: parent

                ToolButton {
                    text: KI18n.i18nc("@action:button go back one level in the library", "Back")
                    icon.name: "go-previous"
                    visible: root.currentTitle !== null || root.currentCategory !== null
                    display: libraryToolBar.narrow ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    // A single click. The short lock makes a fast double-click go back exactly one level.
                    onClicked: {
                        if (root.navigationAllowed()) {
                            root.goBack()
                        }
                    }
                }

                Kirigami.Heading {
                    text: root.currentTitle
                          ? (root.multiSeason && root.currentSeasonIndex >= 0
                             ? "%1  —  %2".arg(root.currentTitleName).arg(root.currentTitle.seasons[root.currentSeasonIndex].name)
                             : root.currentTitleName)
                          : root.currentGenre
                            ? root.currentGenre.name
                            : root.currentCategory
                              ? root.currentCategory.name
                              : KI18n.i18nc("@title", "Library")
                    textFormat: Text.PlainText
                    level: 2
                    elide: Text.ElideRight
                    leftPadding: Kirigami.Units.largeSpacing
                    Layout.minimumWidth: Kirigami.Units.gridUnit * 2
                    // the controls come right after the title, what is left of the bar is after them
                    // (in a very narrow window it is cut short, the controls come first)
                    Layout.maximumWidth: showsPerRowBox.visible || episodesPerRowBox.visible
                                         ? root.width * (libraryToolBar.narrow ? (root.showPageShown ? 0.07 : 0.15) : 0.6)
                                         : root.width * 0.4
                }

                // right next to the title of a category grid or of a show's season folders;
                // kept per category
                PerRowBox {
                    id: showsPerRowBox

                    text: root.moviesShown ? "Movies per row" : "Shows per row"
                    value: Tuning.showsPerRow
                    onChosen: count => Tuning.setShowsPerRow(count)
                    compact: libraryToolBar.narrow
                    // it is the title that gives way when the bar is short of room
                    Layout.minimumWidth: implicitWidth
                    visible: root.seasonFoldersShown || root.collectionShown || (root.currentTitle === null && root.currentCategory !== null)
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }

                // the same on the pages with episodes; one setting for all of them
                PerRowBox {
                    id: episodesPerRowBox

                    text: "Episodes per row"
                    from: 3
                    // until a number is picked: how many fit now
                    value: Tuning.episodesPerRow > 0 ? Tuning.episodesPerRow
                                                     : Math.max(from, Math.min(to, root.episodesFitting))
                    onChosen: count => Tuning.set("episodesPerRow", count)
                    compact: libraryToolBar.narrow
                    // it is the title that gives way when the bar is short of room
                    Layout.minimumWidth: implicitWidth
                    visible: root.currentTitle !== null && !root.seasonFoldersShown && !root.collectionShown
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }

                // The look of the season folders: one button that flips between Labelled ("SE 01") and Plain.
                TabLabelBox {
                    id: tabLabelBox

                    // on the library's first page, and on the page of a show that has labels
                    visible: (root.currentTitle === null && root.currentCategory === null)
                             || (root.showPageShown && !episodesPerRowBox.visible && root.onTabLabelList(root.currentTitle))
                    compact: libraryToolBar.width < Kirigami.Units.gridUnit * (root.showPageShown ? 64 : 40)
                    Layout.minimumWidth: implicitWidth
                    Layout.leftMargin: libraryToolBar.narrow ? 0 : Kirigami.Units.largeSpacing * 2
                    // level with the slider's ruler: its number is below that
                    Layout.bottomMargin: showsPerRowBox.visible ? 12 : 0
                }

                Item {
                    Layout.fillWidth: true
                }

                // icon presets of the show that is open: its switch and "Save as preset"
                PresetBox {
                    visible: root.showPageShown
                    path: root.showPageShown ? root.currentTitle.path : ""
                    name: root.showPageShown ? root.currentTitle.name : ""
                    compact: libraryToolBar.width < Kirigami.Units.gridUnit * 64
                    collapsed: libraryToolBar.width < Kirigami.Units.gridUnit * 46
                    tiny: libraryToolBar.width < Kirigami.Units.gridUnit * 36
                    // the seasons and their episodes are looked over first
                    onSaveRequested: presetSaveDialog.openFor(root.presetOf(root.currentTitle), PresetEquip.seasonRanges(root.currentTitle),
                                                              root.ownPresetName(root.currentTitle))
                    onEquipRequested: (packId, packLabel) => presetEquipDialog.openFor(root.currentTitle.name, root.currentTitle.path, packId, packLabel)
                    Layout.minimumWidth: implicitWidth
                    Layout.rightMargin: libraryToolBar.narrow ? 0 : Kirigami.Units.largeSpacing
                    Layout.bottomMargin: showsPerRowBox.visible || episodesPerRowBox.visible ? 12 : 0
                }

                Label {
                    text: KI18n.i18nc("@info:status", "Fetching posters…")
                    visible: posters.busy && root.currentTitle === null
                    opacity: 0.7
                }

                BusyIndicator {
                    running: library.scanning || posters.busy
                    visible: running
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                }

                // icon presets: add a pack (.zip), or look at the ones others made
                ToolButton {
                    text: "Add preset…"
                    icon.name: "document-import"
                    display: libraryToolBar.width < Kirigami.Units.gridUnit * 52 ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    visible: root.currentTitle === null && root.currentCategory === null
                    onClicked: presetDialogs.pickFile()

                    ToolTip.text: "Add an icon preset (.zip)"
                    ToolTip.visible: hovered && display === AbstractButton.IconOnly
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                ToolButton {
                    text: "Browse presets"
                    icon.name: "get-hot-new-stuff"
                    display: libraryToolBar.width < Kirigami.Units.gridUnit * 52 ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    visible: root.currentTitle === null && root.currentCategory === null
                    onClicked: presetBrowser.open()

                    ToolTip.text: "Browse community presets"
                    ToolTip.visible: hovered && display === AbstractButton.IconOnly
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                ToolButton {
                    text: KI18n.i18nc("@action:button scan the library folders again", "Rescan")
                    icon.name: "view-refresh"
                    // just the icon in a very narrow window, so that the bar still fits
                    display: libraryToolBar.narrow ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    visible: root.currentTitle === null && root.currentCategory === null
                    enabled: !library.scanning
                    onClicked: library.refresh()
                }

                ToolButton {
                    text: KI18n.i18nc("@action:button", "Add Folder…")
                    icon.name: "folder-add"
                    // just the icon in a very narrow window, so that the bar still fits
                    display: libraryToolBar.narrow ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
                    visible: root.currentTitle === null && root.currentCategory === null
                    onClicked: folderDialog.open()
                }

                // settings: a small flat gear, drawn here so it looks the same with any icon theme
                Item {
                    id: settingsButton

                    visible: root.currentTitle === null && root.currentCategory === null
                    implicitWidth: Tuning.values.gearSize + Kirigami.Units.largeSpacing * 2
                    implicitHeight: implicitWidth

                    // Muon Dark: "menu highlight"
                    Rectangle {
                        anchors.fill: parent
                        radius: Kirigami.Units.cornerRadius
                        color: "#282828"
                        visible: settingsMouseArea.containsMouse
                    }

                    Shape {
                        x: (parent.width - 24 * scale) / 2
                        y: (parent.height - 24 * scale) / 2
                        width: 24
                        height: 24
                        scale: Tuning.values.gearSize / 24
                        transformOrigin: Item.TopLeft
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            // Muon Dark: "buttons active", white on hover
                            fillColor: settingsMouseArea.containsMouse ? "#ffffff" : "#e1e1e1"
                            strokeColor: "transparent"
                            strokeWidth: 0
                            fillRule: ShapePath.OddEvenFill

                            PathSvg {
                                path: "M19.14 12.94c.04-.3.06-.61.06-.94 0-.32-.02-.64-.07-.94l2.03-1.58a.49.49 0 0 0 .12-.61l-1.92-3.32a.488.488 0 0 0-.59-.22l-2.39.96c-.5-.38-1.03-.7-1.62-.94l-.36-2.54a.484.484 0 0 0-.48-.41h-3.84c-.24 0-.43.17-.47.41l-.36 2.54c-.59.24-1.13.57-1.62.94l-2.39-.96c-.22-.08-.47 0-.59.22L2.74 8.87c-.12.21-.08.47.12.61l2.03 1.58c-.05.3-.09.63-.09.94s.02.64.07.94l-2.03 1.58a.49.49 0 0 0-.12.61l1.92 3.32c.12.22.37.29.59.22l2.39-.96c.5.38 1.03.7 1.62.94l.36 2.54c.05.24.24.41.48.41h3.84c.24 0 .44-.17.47-.41l.36-2.54c.59-.24 1.13-.56 1.62-.94l2.39.96c.22.08.47 0 .59-.22l1.92-3.32c.12-.22.07-.47-.12-.61l-2.01-1.58zM12 15.6c-1.98 0-3.6-1.62-3.6-3.6s1.62-3.6 3.6-3.6 3.6 1.62 3.6 3.6-1.62 3.6-3.6 3.6z"
                            }
                        }
                    }

                    MouseArea {
                        id: settingsMouseArea

                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.settingsRequested()
                    }

                    ToolTip.text: KI18n.i18nc("@info:tooltip", "Settings")
                    ToolTip.visible: settingsMouseArea.containsMouse
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }
            }
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            visible: library.missingFolders.length > 0 && root.currentTitle === null
            type: Kirigami.MessageType.Warning
            text: KI18n.i18nc("@info %1 is a list of folder paths",
                              "Not found (is the drive connected?): %1", library.missingFolders.join(", "))
        }

        // home screen: one big tile per category (library folder)
        ScrollView {
            id: homeView

            visible: root.currentTitle === null && root.currentCategory === null
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                width: homeView.availableWidth
                height: Math.max(categoriesFlow.height + Kirigami.Units.gridUnit * 2, homeView.availableHeight)

                Flow {
                    id: categoriesFlow

                    readonly property int maxWidth: homeView.availableWidth - Kirigami.Units.gridUnit * 2
                    // categories that have something in them
                    readonly property int tileCount: library.categories.filter(category => category.titles.length > 0).length
                    // all tiles side by side when the window allows it
                    readonly property int tileWidth: root.categoryCards
                        // wide cards (16:9)
                        ? Math.max(Kirigami.Units.gridUnit * 8,
                                   Math.min(Tuning.values.homeTileSize * 1.4,
                                            (maxWidth - spacing * (tileCount - 1)) / Math.max(tileCount, 1),
                                            (homeView.availableHeight - Kirigami.Units.gridUnit * 4) * 16 / 9))
                        : Math.max(Math.min(Kirigami.Units.gridUnit * 10, Tuning.values.homeTileSize),
                                   Math.min(Tuning.values.homeTileSize,
                                            (maxWidth - spacing * (tileCount - 1)) / Math.max(tileCount, 1),
                                            (homeView.availableHeight - Kirigami.Units.gridUnit * 6) / 1.5))

                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: Tuning.values.homeTopOffset
                    // exactly as wide as a row of tiles, so that they are centered
                    width: Math.min(maxWidth, Math.max(tileWidth, tileCount * tileWidth + (tileCount - 1) * spacing))
                    spacing: Tuning.values.homeTileGap

                    Repeater {
                        model: library.categories

                        Item {
                            id: categoryItem

                            required property var modelData

                            function open() : void {
                                if (root.navigationAllowed()) {
                                    root.currentGenrePath = ""
                                    root.currentCategoryPath = modelData.path
                                }
                            }

                            visible: modelData.titles.length > 0
                            width: categoriesFlow.tileWidth
                            height: root.categoryCards ? categoryCard.height : (folderTile.item ? folderTile.item.height : 0)

                            CategoryCard {
                                id: categoryCard

                                visible: root.categoryCards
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
                                cardWidth: categoriesFlow.tileWidth
                                onActivated: categoryItem.open()
                            }

                            // the earlier look: the folder's own icon (set in the file manager)
                            Loader {
                                id: folderTile

                                active: !root.categoryCards
                                sourceComponent: CategoryTile {
                                    name: categoryItem.modelData.name
                                    icon: categoryItem.modelData.icon ?? ""
                                    posterUrls: {
                                        posters.revision
                                        return root.collagePosters(categoryItem.modelData)
                                    }
                                    tileWidth: categoriesFlow.tileWidth
                                    onActivated: categoryItem.open()
                                }
                            }
                        }
                    }
                }
            }
        }

        // category grid: the shows of one category, alphabetically
        ScrollView {
            id: categoryView

            visible: root.currentTitle === null && root.currentCategory !== null
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Grid {
                id: showsGrid

                // room for the posters between the side margins
                readonly property real innerWidth: categoryView.availableWidth - Tuning.values.gridSideMargin * 2
                // "Shows per row" chosen: the posters scale to fill the width; else they keep
                // their size and as many as fit go in a row
                readonly property int posterWidth: Tuning.showsPerRow > 0
                    ? Math.max(40, Math.floor((innerWidth - (Tuning.showsPerRow - 1) * columnSpacing) / Tuning.showsPerRow))
                    : Kirigami.Units.gridUnit * 9

                width: categoryView.availableWidth
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: Kirigami.Units.largeSpacing
                leftPadding: Tuning.values.gridSideMargin
                rightPadding: Tuning.values.gridSideMargin
                columnSpacing: Tuning.values.gridGapX
                rowSpacing: Tuning.values.gridGapY
                columns: Tuning.showsPerRow > 0
                         ? Tuning.showsPerRow
                         : Math.max(1, Math.floor((innerWidth + columnSpacing) / (posterWidth + columnSpacing)))

                Repeater {
                    model: root.gridTitles

                    // a show or a movie as its poster; a genre or a collection of movies as a folder
                    Item {
                        id: tile

                        required property var modelData
                        required property int index

                        readonly property bool collection: modelData.collection === true || modelData.genre === true
                        // numbered in the (alphabetical) order of the grid: "1. Assassination Classroom";
                        // the genre folders are not
                        readonly property string numberedName: root.genresShown ? modelData.name : "%1. %2".arg(index + 1).arg(modelData.name)
                        readonly property int movieCount: modelData.genre ? modelData.movieCount : (modelData.collection ? modelData.movies.length : 0)

                        width: showsGrid.posterWidth
                        // a folder stands on the same line as the posters next to it
                        height: collection
                                ? Math.max(folder.height, Math.round(width * 1.5) + folder.height - width)
                                : posterTile.height

                        PosterTile {
                            id: posterTile

                            visible: !tile.collection
                            // a movie shows how far it was watched
                            progressPath: root.moviesShown && !tile.collection ? tile.modelData.path : ""
                            posterWidth: showsGrid.posterWidth
                            name: tile.numberedName
                            // a chosen or downloaded poster, else an image found in the title's folder
                            poster: {
                                posters.revision
                                return tile.collection ? "" : root.posterOf(tile.modelData)
                            }
                            onActivated: root.openTitle(tile.modelData)
                            onContextMenuRequested: {
                                tileMenu.item = {
                                    path: tile.modelData.path,
                                    name: tile.modelData.name,
                                    firstVideo: tile.modelData.firstVideo,
                                    category: root.currentCategory.name,
                                    poster: true,
                                    kind: root.moviesShown ? "Movie" : "Show",
                                    where: root.whereText(),
                                }
                                tileMenu.popup()
                            }
                        }

                        // a collection of movies: a folder (with the icon given to it in the
                        // file manager, if any) that opens to its movies
                        Loader {
                            id: folder

                            anchors.bottom: parent.bottom
                            active: tile.collection
                            sourceComponent: SeasonTile {
                                tileWidth: showsGrid.posterWidth
                                name: tile.numberedName
                                icon: tile.modelData.icon ?? ""
                                episodeCount: tile.movieCount
                                countText: tile.movieCount === 1 ? "1 movie" : "%1 movies".arg(tile.movieCount)
                                onActivated: root.openTitle(tile.modelData)
                                onContextMenuRequested: {
                                    tileMenu.item = {
                                        path: tile.modelData.path,
                                        name: tile.modelData.name,
                                        poster: false,
                                        kind: tile.modelData.genre ? "Genre folder" : "Movie collection",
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
                readonly property int posterWidth: Math.max(40, Math.floor((innerWidth - (perRow - 1) * columnSpacing) / perRow))

                width: collectionView.availableWidth
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: Kirigami.Units.largeSpacing
                leftPadding: Tuning.values.gridSideMargin
                rightPadding: Tuning.values.gridSideMargin
                columnSpacing: Tuning.values.gridGapX
                rowSpacing: Tuning.values.gridGapY
                columns: perRow

                Repeater {
                    model: root.collectionShown ? root.currentTitle.movies : []

                    PosterTile {
                        id: movieTile

                        required property var modelData
                        required property int index

                        progressPath: modelData.path
                        posterWidth: collectionGrid.posterWidth
                        name: "%1. %2".arg(index + 1).arg(modelData.name)
                        poster: {
                            posters.revision
                            return posters.posterFor(modelData.path)
                        }
                        onActivated: {
                            if (root.navigationAllowed()) {
                                root.playRequested(movieTile.modelData.path)
                            }
                        }
                        onContextMenuRequested: {
                            tileMenu.item = {
                                path: movieTile.modelData.path,
                                name: movieTile.modelData.name,
                                firstVideo: movieTile.modelData.path,
                                category: root.currentCategory.name,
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

            visible: root.seasonFoldersShown
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                id: seasonsGrid

                readonly property var seasons: root.seasonFoldersShown ? root.currentTitle.seasons : []
                readonly property real innerWidth: seasonFoldersView.availableWidth - Tuning.values.gridSideMargin * 2
                // follows "Shows per row" like the posters of the category grid
                readonly property int tileWidth: Tuning.showsPerRow > 0
                    ? Math.max(40, Math.floor((innerWidth - (Tuning.showsPerRow - 1) * Tuning.values.gridGapX) / Tuning.showsPerRow))
                    : Kirigami.Units.gridUnit * 11
                // height of a season tile, set by the first one
                property real tileHeight: 0

                // the spot of each season (spots are numbered row by row from the top left)
                readonly property var spots: root.seasonFoldersShown ? tileSpots.spotsFor(root.currentTitle) : []
                // rows of spots: those of a page, more for a show with more seasons than fit on it
                readonly property int rows: Math.max(root.loneSpotRows, Math.ceil(Math.max(seasons.length, Math.max(...spots, 0) + 1) / root.loneSpotColumns))
                readonly property int spotCount: root.loneSpotColumns * rows

                // The open backdrop, in the coordinates of this page: between the inner edges of the
                // curtains (the whole width for a backdrop without curtains), from the top of the
                // page to its bottom. Follows the window, the backdrop is drawn to its size.
                readonly property real stageLeft: backdrop.sideWidth
                readonly property real stageRight: Math.max(stageLeft, root.width - backdrop.sideWidth)
                readonly property real stageTop: 0
                // (the height of the page, not asked from the scroll view: its size follows this item's)
                readonly property real stageBottom: Math.max(0, root.height - libraryToolBar.height)
                // the first and the last column keep their distance to the curtains, the first and the
                // last row to the top and the bottom; when it gets tight, only the gaps between shrink
                readonly property real firstX: stageLeft + root.loneSpotEdgeInset
                readonly property real lastX: Math.max(firstX, stageRight - root.loneSpotEdgeInset - tileWidth)
                // Top and bottom: when the rows don't fit under each other with that distance, it
                // gives way (down to a few pixels) before the rows start to overlap.
                readonly property real edgeY: Math.min(root.loneSpotEdgeInset, Math.max(Kirigami.Units.smallSpacing,
                    (stageBottom - stageTop - root.loneSpotRows * tileHeight - (root.loneSpotRows - 1) * Kirigami.Units.largeSpacing) / 2))
                readonly property real firstY: stageTop + edgeY
                readonly property real lastY: Math.max(firstY, stageBottom - edgeY - tileHeight)
                readonly property real stepX: root.loneSpotColumns < 2 ? 0 : (lastX - firstX) / (root.loneSpotColumns - 1)
                // rows past those of a page go on below with the same spacing
                readonly property real stepY: root.loneSpotRows < 2 ? tileHeight + Kirigami.Units.largeSpacing
                                                                    : (lastY - firstY) / (root.loneSpotRows - 1)
                function spotX(spot: int) : real {
                    return firstX + (spot % root.loneSpotColumns) * stepX
                }
                function spotY(spot: int) : real {
                    return firstY + Math.floor(spot / root.loneSpotColumns) * stepY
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

                // The dragged tile goes to the spot, a tile that is already there takes its old spot.
                function drop(index: int, spot: int) : void {
                    const changed = spots.slice()
                    const other = changed.indexOf(spot)
                    if (other >= 0 && other !== index) {
                        changed[other] = changed[index]
                    }
                    changed[index] = spot
                    settling = true
                    settled.restart()
                    draggedIndex = -1
                    tileSpots.save(root.currentTitle, changed)
                }

                Timer {
                    id: settled

                    interval: Kirigami.Units.longDuration + 50
                    onTriggered: seasonsGrid.settling = false
                }

                width: seasonFoldersView.availableWidth
                // down to the last row of spots when there are more rows than fit on the page (it
                // scrolls then); never less than the page, for the right-click on it
                implicitHeight: rows > root.loneSpotRows ? spotY(spotCount - 1) + tileHeight + edgeY : 0
                height: Math.max(stageBottom, implicitHeight)

                // right-click on the empty backdrop
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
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
                    model: seasonsGrid.seasons

                    SeasonTile {
                        id: seasonTile

                        required property var modelData
                        required property int index

                        readonly property int spot: seasonsGrid.spots[index] ?? index
                        readonly property bool dragged: seasonsGrid.draggedIndex === index

                        tileWidth: seasonsGrid.tileWidth
                        x: dragged ? seasonsGrid.dragX : seasonsGrid.spotX(spot)
                        y: dragged ? seasonsGrid.dragY : seasonsGrid.spotY(spot)
                        // the dragged tile is above the others
                        z: dragged ? 2 : 1

                        Behavior on x {
                            enabled: seasonsGrid.settling && !seasonTile.dragged
                            NumberAnimation {
                                duration: Kirigami.Units.longDuration
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on y {
                            enabled: seasonsGrid.settling && !seasonTile.dragged
                            NumberAnimation {
                                duration: Kirigami.Units.longDuration
                                easing.type: Easing.OutCubic
                            }
                        }

                        name: modelData.name !== "" ? modelData.name : root.currentTitleName
                        // the preset's picture if the show uses one, else the folder's own
                        readonly property var shownPicture: {
                            return root.seasonPicture(modelData)
                        }

                        icon: shownPicture.icon
                        episodeCount: modelData.episodes.length
                        current: index === root.resumeSeasonIndex
                        tabLabel: root.hasTabLabels(root.currentTitle) ? root.tabLabelOf(modelData) : ""
                        tab: shownPicture.tab

                        Binding {
                            target: seasonsGrid
                            property: "tileHeight"
                            value: seasonTile.height
                            when: seasonTile.index === 0
                        }

                        draggable: true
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
                            if (root.navigationAllowed()) {
                                root.currentSeasonIndex = seasonTile.index
                            }
                        }
                        onContextMenuRequested: {
                            tileMenu.item = {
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
                leftMargin: Kirigami.Units.largeSpacing
                rightMargin: Kirigami.Units.largeSpacing
                // keep about a screen of seasons around the visible area alive
                cacheBuffer: Math.max(0, height)

                delegate: Column {
                    id: season

                    required property var modelData

                    // y of an episode's tile inside this season
                    function episodeY(index: int) : real {
                        const tile = episodesRepeater.itemAt(index)
                        return tile ? episodesFlow.y + tile.y : 0
                    }

                    width: seasonsView.width - seasonsView.leftMargin - seasonsView.rightMargin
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

                        width: parent.width
                        spacing: root.episodeGap

                        Repeater {
                            id: episodesRepeater

                            model: season.modelData.episodes

                            EpisodeTile {
                                id: episode

                                required property var modelData
                                required property int index

                                name: modelData.name
                                path: modelData.path
                                number: index + 1
                                thumbnailWidth: root.episodeThumbWidth
                                current: modelData.path === root.resumePath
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
        visible: root.nothingHere
        icon.name: "folder"
        text: "Nothing here yet"
    }

    Kirigami.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        visible: root.currentTitle === null && library.titleCount === 0 && !library.scanning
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
            text: "Reset position"
            icon.name: "edit-reset"
            // the season tiles of a show can be moved: back to season order
            visible: tileMenu.item !== null && tileMenu.item.movable === true
            height: visible ? implicitHeight : 0
            onTriggered: tileSpots.reset(root.currentTitle.path)
        }
    }

    // right-click on the empty backdrop of a show's season tiles
    Menu {
        id: rowMenu

        MenuItem {
            text: "Reset position"
            icon.name: "edit-reset"
            onTriggered: {
                if (root.currentTitle !== null) {
                    tileSpots.reset(root.currentTitle.path)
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

        category: "SeasonTileSpots"
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/haruna/season-tile-spots.conf"
    }

    QtObject {
        id: tileSpots

        // { path of the show's folder: { season (root.seasonKey): number of its spot } }
        // (or just the number of the spot, as it was saved for a show with a single season)
        readonly property var byShow: {
            try {
                return JSON.parse(spotSettings.gridSpots) ?? {}
            } catch (error) {
                return {}
            }
        }

        // The spot of each season of the show, in the order of its seasons. The seasons that were
        // moved are where they were put, the others fill the free spots in order.
        function spotsFor(title: var) : var {
            const seasons = title.seasons
            const saved = byShow[title.path]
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
            if (spots.every((spot, index) => spot === index)) {
                // in season order: nothing to remember
                delete changed[title.path]
            } else {
                const bySeason = {}
                title.seasons.forEach((season, index) => bySeason[root.seasonKey(title, season)] = spots[index])
                changed[title.path] = bySeason
            }
            spotSettings.gridSpots = JSON.stringify(changed)
            spotSettings.sync()
        }

        function reset(path: string) : void {
            const changed = Object.assign({}, byShow)
            delete changed[path]
            spotSettings.gridSpots = JSON.stringify(changed)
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

    // icon presets: saving a show as a pack, adding one, and the community's
    PresetDialogs {
        id: presetDialogs

        anchors.fill: parent
        categories: library.categories
    }

    PresetSaveDialog {
        id: presetSaveDialog

        onSaveRequested: show => presetDialogs.save(show)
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

    PresetBrowser {
        id: presetBrowser

        categories: library.categories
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
