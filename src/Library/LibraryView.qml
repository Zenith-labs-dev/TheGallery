/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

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

    // A show with more than one season opens to its season folders. Index of the season whose
    // episodes are shown, -1 while the season folders are shown.
    property int currentSeasonIndex: -1
    readonly property bool multiSeason: currentTitle !== null && currentTitle.seasons.length > 1
    readonly property bool seasonFoldersShown: multiSeason && currentSeasonIndex < 0
    // the seasons whose episodes are listed: the opened one, or the only one of a single-season show
    readonly property var shownSeasons: {
        if (!currentTitle) {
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
        if (!root.currentTitle) {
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
        root.currentTitle = title
    }

    // episodes of a season → season folders → category grid → home screen
    function goBack() : void {
        if (root.multiSeason && root.currentSeasonIndex >= 0) {
            root.currentSeasonIndex = -1
        } else if (root.currentTitle !== null) {
            root.currentTitle = null
        } else {
            root.currentCategoryPath = ""
        }
    }

    function sortedTitles(category: var) : var {
        if (!category) {
            return []
        }
        return Array.from(category.titles).sort((a, b) => {
            return a.name.localeCompare(b.name, undefined, {numeric: true, sensitivity: "base"})
        })
    }

    // up to 4 posters for a category's collage, taken from its first titles that have one
    function collagePosters(category: var, count = 4) : var {
        const urls = []
        for (const title of root.sortedTitles(category)) {
            const url = posters.posterFor(title.path) || title.poster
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
            for (const title of category.titles) {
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
        anchors.fill: parent
        anchors.topMargin: libraryToolBar.height
        style: LibrarySettings.backdrop
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ToolBar {
            id: libraryToolBar

            Layout.fillWidth: true

            RowLayout {
                anchors.fill: parent

                ToolButton {
                    text: KI18n.i18nc("@action:button go back one level in the library", "Back")
                    icon.name: "go-previous"
                    visible: root.currentTitle !== null || root.currentCategory !== null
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
                          : root.currentCategory
                            ? root.currentCategory.name
                            : KI18n.i18nc("@title", "Library")
                    textFormat: Text.PlainText
                    level: 2
                    elide: Text.ElideRight
                    leftPadding: Kirigami.Units.largeSpacing
                    Layout.fillWidth: !showsPerRowBox.visible && !episodesPerRowBox.visible
                    Layout.maximumWidth: showsPerRowBox.visible || episodesPerRowBox.visible ? parent.width * 0.6 : -1
                }

                // right next to the title of a category grid or of a show's season folders;
                // kept per category
                PerRowBox {
                    id: showsPerRowBox

                    text: "Shows per row"
                    value: Tuning.showsPerRow
                    onChosen: count => Tuning.setShowsPerRow(count)
                    visible: root.seasonFoldersShown || (root.currentTitle === null && root.currentCategory !== null)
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
                    visible: root.currentTitle !== null && !root.seasonFoldersShown
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }

                Item {
                    visible: showsPerRowBox.visible || episodesPerRowBox.visible
                    Layout.fillWidth: true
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

                ToolButton {
                    text: KI18n.i18nc("@action:button scan the library folders again", "Rescan")
                    icon.name: "view-refresh"
                    visible: root.currentTitle === null && root.currentCategory === null
                    enabled: !library.scanning
                    onClicked: library.refresh()
                }

                ToolButton {
                    text: KI18n.i18nc("@action:button", "Add Folder…")
                    icon.name: "folder-add"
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
                                showCount: categoryItem.modelData.titles.length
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
                    model: root.sortedTitles(root.currentCategory)

                    PosterTile {
                        id: tile

                        required property var modelData
                        required property int index

                        posterWidth: showsGrid.posterWidth
                        // numbered in the (alphabetical) order of the grid: "1. Assassination Classroom"
                        name: "%1. %2".arg(index + 1).arg(modelData.name)
                        // a chosen or downloaded poster, else an image found in the title's folder
                        poster: {
                            posters.revision
                            return posters.posterFor(modelData.path) || modelData.poster
                        }
                        onActivated: root.openTitle(tile.modelData)
                        onContextMenuRequested: {
                            tileMenu.item = {
                                path: tile.modelData.path,
                                name: tile.modelData.name,
                                firstVideo: tile.modelData.firstVideo,
                                category: root.currentCategory.name,
                            }
                            tileMenu.popup()
                        }
                    }
                }
            }
        }

        // show page of a show with several seasons: one folder tile per season
        ScrollView {
            id: seasonFoldersView

            visible: root.seasonFoldersShown
            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            Grid {
                id: seasonsGrid

                readonly property real innerWidth: seasonFoldersView.availableWidth - Tuning.values.gridSideMargin * 2
                // follows "Shows per row" like the posters of the category grid
                readonly property int tileWidth: Tuning.showsPerRow > 0
                    ? Math.max(40, Math.floor((innerWidth - (Tuning.showsPerRow - 1) * columnSpacing) / Tuning.showsPerRow))
                    : Kirigami.Units.gridUnit * 11

                width: seasonFoldersView.availableWidth
                topPadding: Kirigami.Units.largeSpacing
                bottomPadding: Kirigami.Units.largeSpacing
                leftPadding: Tuning.values.gridSideMargin
                rightPadding: Tuning.values.gridSideMargin
                columnSpacing: Tuning.values.gridGapX
                rowSpacing: Tuning.values.gridGapY
                columns: Tuning.showsPerRow > 0
                         ? Tuning.showsPerRow
                         : Math.max(1, Math.floor((innerWidth + columnSpacing) / (tileWidth + columnSpacing)))

                Repeater {
                    model: root.seasonFoldersShown ? root.currentTitle.seasons : []

                    SeasonTile {
                        id: seasonTile

                        required property var modelData
                        required property int index

                        tileWidth: seasonsGrid.tileWidth

                        name: modelData.name !== "" ? modelData.name : root.currentTitleName
                        icon: modelData.icon ?? ""
                        episodeCount: modelData.episodes.length
                        current: index === root.resumeSeasonIndex
                        onActivated: {
                            if (root.navigationAllowed()) {
                                root.currentSeasonIndex = seasonTile.index
                            }
                        }
                    }
                }
            }
        }

        // episodes: a grid of episode thumbnails (of the opened season, or of a single-season show)
        ScrollView {
            id: showView

            visible: root.currentTitle !== null && !root.seasonFoldersShown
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
    }

    Menu {
        id: tileMenu

        property var item: null

        MenuItem {
            text: KI18n.i18nc("@action:inmenu", "Change poster…")
            icon.name: "viewimage"
            onTriggered: changePosterDialog.openFor(tileMenu.item)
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
