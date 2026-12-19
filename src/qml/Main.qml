/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs

import org.kde.ki18n
import org.kde.kirigami as Kirigami
import org.kde.config as KConfig

import org.kde.haruna
import org.kde.haruna.library
import org.kde.haruna.playlist
import org.kde.haruna.transcript
import org.kde.haruna.utilities
import org.kde.haruna.settings
import org.kde.haruna.youtube

ApplicationWindow {
    id: appWindow

    property bool containsMouse: false
    property int previousVisibility: Window.Windowed
    property Kirigami.InlineMessage errorBox: null
    property var acceptedSubtitleTypes: ["application/x-subrip", "text/x-ssa", "text/x-microdvd"]
    // true while the library (home screen or a show's page) covers the player
    property bool libraryOpen: LibrarySettings.showOnStartup && CommandLineOptions.startupUrls.length === 0
    // { name, category } when a movie of the library is playing, else null
    readonly property var playingMovie: libraryView.movieInfo(mpv.currentUrl.toString())
    readonly property string libraryBackText: libraryView.currentTitleName !== ""
        ? KI18n.i18nc("@action:button %1 is the name of a show", "Back to %1", libraryView.currentTitleName)
        : playingMovie !== null
          ? KI18n.i18nc("@action:button %1 is the name of the folder of movies", "Back to %1", playingMovie.category)
          : KI18n.i18nc("@action:button", "Back to Library")

    // The player's Back buttons. Shares the library's short lock, so the clicks of
    // one double-click can't also press the library's Back button that appears in its place.
    function backFromPlayer() : void {
        if (libraryView.navigationAllowed()) {
            // up one level: the season (or the show) the playing episode is in
            libraryView.openParentOf(mpv.currentUrl.toString())
            appWindow.showLibrary()
        }
    }

    // The top bar's Elegance button in the player: the Elegance page, and the button again returns here.
    property bool pausedBeforeElegance: true
    // where the library's first page has its Elegance button (the player's bar puts its own there)
    readonly property real eleganceSpotX: libraryView.eleganceHomeX
    function openEleganceFromPlayer() : void {
        if (!libraryView.navigationAllowed()) {
            return
        }
        if (appWindow.tvMode) {
            // the library is on the monitor: it goes to the Elegance page, the TV plays on
            libraryView.openElegance(false)
            libraryWindow.raise()
            return
        }
        appWindow.pausedBeforeElegance = mpv.pause
        appWindow.showLibrary()
        libraryView.openElegance(true)
    }

    // ---- playing on the TV ----
    // With a second display connected, this window is the player: it is hidden until something
    // plays, then shows full screen on the TV. The library is in a window of its own on the
    // main monitor (libraryWindow) and stays there. With one display everything is in this
    // window, as before.
    // the TV: the display remembered for it if it is connected, else the first one that is not
    // the main monitor; null with one display, or with "Play on the TV" switched off
    readonly property var tvScreen: {
        const screens = Application.screens
        if (!LibrarySettings.playOnSecondScreen || screens.length < 2) {
            return null
        }
        for (let i = 0; i < screens.length; i++) {
            if (screens[i].name === LibrarySettings.secondScreenName) {
                return screens[i]
            }
        }
        return screens[1]
    }
    // where the library goes: the main monitor, or another display if that one is the TV
    readonly property var monitorScreen: {
        const screens = Application.screens
        for (let i = 0; i < screens.length; i++) {
            if (appWindow.tvScreen === null || screens[i].name !== appWindow.tvScreen.name) {
                return screens[i]
            }
        }
        return null
    }
    readonly property bool tvMode: tvScreen !== null
    // the player window was put on the TV
    property bool onTv: false
    // something is playing (or paused) on the TV: it glows in the library
    readonly property bool tvPlaying: tvMode && appWindow.visible && !libraryOpen && mpv.currentUrl.toString() !== ""
    // played from the library before the player was ready (it is, once its window has shown)
    property string pendingTvPath: ""

    function showOnTv() : void {
        if (!appWindow.tvMode || (appWindow.visible && appWindow.onTv)) {
            return
        }
        appWindow.screen = appWindow.tvScreen
        appWindow.x = appWindow.tvScreen.virtualX
        appWindow.y = appWindow.tvScreen.virtualY
        appWindow.width = appWindow.tvScreen.width
        appWindow.height = appWindow.tvScreen.height
        appWindow.showFullScreen()
        appWindow.onTv = true
    }

    // Closing the player on the TV: playback stops, the library stays.
    function closeTvPlayer() : void {
        mpv.rememberProgressNow()
        mpv.stop()
        appWindow.pendingTvPath = ""
        appWindow.libraryOpen = true
        appWindow.hide()
    }

    onTvScreenChanged: {
        // the TV is remembered
        if (appWindow.tvScreen !== null && appWindow.tvScreen.name !== LibrarySettings.secondScreenName) {
            LibrarySettings.secondScreenName = appWindow.tvScreen.name
            LibrarySettings.save()
        }
        // (another display was chosen for it while something plays)
        if (appWindow.tvMode && appWindow.visible && appWindow.onTv) {
            appWindow.onTv = false
            appWindow.showOnTv()
            libraryWindow.showOnMonitor()
        }
    }

    onTvModeChanged: {
        if (appWindow.tvMode) {
            // a TV was connected: the library moves to its own window, the video to the TV
            libraryWindow.showOnMonitor()
            if (appWindow.libraryOpen) {
                appWindow.hide()
            } else {
                appWindow.showOnTv()
            }
        } else {
            // the TV is gone: one window again. What was playing plays on in it.
            libraryWindow.hide()
            appWindow.onTv = false
            if (!appWindow.visible) {
                appWindow.showMaximized()
            }
        }
    }

    // "Change drive…" in the settings: the page for it is in the library
    Connections {
        target: Libraries
        function onSetupRequested() {
            if (!appWindow.tvMode && !appWindow.libraryOpen) {
                appWindow.showLibrary()
            }
            const window = appWindow.tvMode ? libraryWindow : appWindow
            window.raise()
            window.requestActivate()
        }
    }

    function showLibrary() : void {
        if (appWindow.tvMode) {
            // (on the TV there is no library to go back to: the player closes)
            appWindow.closeTvPlayer()
            return
        }
        // so the episode's progress line is up to date when its page appears
        mpv.rememberProgressNow()
        mpv.pause = true
        appWindow.libraryOpen = true
        // (full screen or not as the library was, whatever the player was)
        appWindow.applyLibraryFullScreen()
    }

    // ---- the library full screen ----
    // The window the library is in: its own on the monitor with a TV connected, else this one.
    readonly property var libraryHost: appWindow.tvMode ? libraryWindow : appWindow
    readonly property bool libraryFullScreen: appWindow.libraryHost.visibility === Window.FullScreen

    // The library's window full screen, or not, as it was set (F11, or its top bar's menu).
    function applyLibraryFullScreen() : void {
        const host = appWindow.libraryHost
        if (LibrarySettings.libraryFullScreen) {
            host.showFullScreen()
        } else if (host.visibility === Window.FullScreen) {
            if (host === appWindow) {
                appWindow.exitFullscreen()
            } else {
                libraryWindow.showMaximized()
            }
        }
    }

    function toggleLibraryFullScreen() : void {
        LibrarySettings.libraryFullScreen = !appWindow.libraryFullScreen
        LibrarySettings.save()
        appWindow.applyLibraryFullScreen()
    }

    // F11 in the player: the player's own full screen (as its F); in the library the library's
    // (remembered, see LibraryView)
    Shortcut {
        sequence: "F11"
        enabled: !appWindow.libraryOpen
        onActivated: appWindow.toggleFullScreen()
    }

    // Plays the episode before/after the playing one in the library's order (N and P keys).
    // Returns false when the playing file is not an episode of the open show, the playlist decides then.
    function playLibraryNeighbour(delta: int) : bool {
        if (appWindow.libraryOpen) {
            // browsing the library, nothing should start playing behind it
            return true
        }
        const neighbour = libraryView.adjacentEpisode(mpv.currentUrl.toString(), delta)
        if (neighbour === null) {
            return false
        }
        if (neighbour !== "") {
            appWindow.openFile(neighbour, RecentFilesModel.OpenedFrom.Playlist)
        }
        return true
    }

    // { show, episode } when url is an episode of the show open in the library, else null (for the play bar)
    function libraryEpisodeInfo(url: string) : var {
        return libraryView.episodeInfo(url)
    }

    function playFromLibrary(path: string) : void {
        appWindow.libraryOpen = false
        if (appWindow.tvMode) {
            appWindow.showOnTv()
            // the keyboard goes to the player, also when it was already open on the TV:
            // it stayed with the library then, and Space did nothing
            appWindow.requestActivate()
            if (!mpv.isReady) {
                // (the player can't show video before its window has: it plays as soon as it is ready)
                appWindow.pendingTvPath = path
                return
            }
        }
        appWindow.openFile(path, RecentFilesModel.OpenedFrom.Other)
        mpv.focus = true
    }

    function initPlaylist() : void {
        if (!playlist.isReady || !mpv.isReady) {
            return
        }
        if ((appWindow.libraryOpen || LibrarySettings.showOnStartup) && CommandLineOptions.startupUrls.length === 0) {
            // starting on the library home screen, nothing should start playing behind it
            // (with the library in its own window the player is only ready once something plays)
            return
        }
        playlist.manager.initialize(CommandLineOptions.startupUrls)
        if (CommandLineOptions.startupUrls.length > 0) {
            Models.recentFilesModel.addRecentFile(CommandLineOptions.startupUrls[0], RecentFilesModel.OpenedFrom.ExternalApp)
        }
    }

    function openFile(path: string, openedFrom: int) : void {
        mpv.stop()
        Models.recentFilesModel.addRecentFile(path, openedFrom)
        playlist.manager.defaultPlaylist.addItem(path, PlaylistModel.Clear)
    }

    function isFullScreen() : bool {
        return appWindow.visibility === Window.FullScreen
    }

    function isMaximized() : bool {
        return appWindow.visibility === Window.Maximized
    }

    function toggleFullScreen() : void {
        if (!isFullScreen()) {
            appWindow.showFullScreen()
        } else {
            exitFullscreen()
        }
    }

    // Esc while "Next Episode" counts down only stops that. False when it wasn't counting.
    function cancelNextEpisodeCountdown() : bool {
        if (!skipButton.counting) {
            return false
        }
        skipButton.cancelCountdown()
        return true
    }

    function exitFullscreen() : void {
        if (appWindow.previousVisibility === Window.Maximized) {
            appWindow.show()
            appWindow.showMaximized()
        } else {
            appWindow.showNormal()
        }
    }

    function resizeWindow() : void {
        if (SystemUtils.isPlatformWayland() || !GeneralSettings.resizeWindowToVideo || isFullScreen()) {
            return
        }

        appWindow.width = mpv.videoWidth
        appWindow.height = mpv.videoHeight
                + (footerItem.isFloating ? 0 : footerItem.height)
                + (headerItem.visible ? headerItem.height : 0)
                + (menuBar.visible ? menuBar.height : 0)
    }

    objectName: "HarunaMainWindow"

    // (with a TV connected the window stays hidden until something plays)
    visible: !(appWindow.tvMode && appWindow.libraryOpen)
    title: appWindow.libraryOpen
           ? KI18n.i18nc("@title:window", "Library")
           : mpv.mediaTitle || "The Gallery"
    width: 1000
    height: 600
    minimumWidth: 400
    minimumHeight: 200
    color: Kirigami.Theme.backgroundColor

    Component.onCompleted: {
        HarunaApp.setupEventFilter(appWindow)
        // (the app's dark colours had another name once: who picked them keeps them)
        if (GeneralSettings.colorScheme === "Muon Dark") {
            GeneralSettings.colorScheme = "Gallery Dark"
            GeneralSettings.save()
        }
        HarunaApp.activateColorScheme(GeneralSettings.colorScheme)

        const hasCommandLineFile = HarunaApp.url(0).toString() !== ""
        const hasLastPlayedFile = GeneralSettings.lastPlayedFile !== ""
        const hasFileToOpen = hasCommandLineFile || (PlaybackSettings.openLastPlayedFile && hasLastPlayedFile)
        // (from here on the window is shown and hidden by hand)
        appWindow.visible = !(appWindow.tvMode && appWindow.libraryOpen)
        if (appWindow.tvMode) {
            if (appWindow.tvScreen !== null && appWindow.tvScreen.name !== LibrarySettings.secondScreenName) {
                LibrarySettings.secondScreenName = appWindow.tvScreen.name
                LibrarySettings.save()
            }
            libraryWindow.showOnMonitor()
            if (!appWindow.libraryOpen) {
                appWindow.showOnTv()
            }
        } else if (GeneralSettings.fullscreenOnStartUp && hasFileToOpen) {
            toggleFullScreen()
        } else if (appWindow.libraryOpen) {
            // starting on the library home screen: always maximised (the panel stays visible),
            // whatever size the window was closed at; full screen if it was closed full screen
            if (LibrarySettings.libraryFullScreen) {
                // (out of full screen it is maximised, as it starts otherwise)
                appWindow.previousVisibility = Window.Maximized
                appWindow.showFullScreen()
            } else {
                appWindow.showMaximized()
            }
        }
    }

    onVisibilityChanged: function(visibility) {
        if (PlaybackSettings.pauseWhileMinimized) {
            if (visibility === Window.Minimized) {
                if (mpv.pause) {
                    mpv.preMinimizePlaybackState = MpvVideo.PlaybackState.Paused
                } else {
                    mpv.preMinimizePlaybackState = MpvVideo.PlaybackState.Playing
                }
                mpv.pause = true
            }
            if (previousVisibility === Window.Minimized
                    && visibility === Window.Windowed | Window.Maximized | Window.FullScreen) {
                if (mpv.preMinimizePlaybackState === MpvVideo.PlaybackState.Playing) {
                    mpv.pause = false
                }
            }
        }

        // used to restore window state, when exiting fullscreen,
        // to the one it had before going fullscreen
        if (visibility !== Window.FullScreen) {
            previousVisibility = visibility
        }
    }

    onClosing: function(close) {
        if (appWindow.tvMode) {
            // the player on the TV: closing it stops playback, the library stays open
            close.accepted = false
            appWindow.closeTvPlayer()
            return
        }
        const settingsWindow = settingsLoader.item as Window
        const sortConfigWindow = playlist.advancedSortWindow.item as Kirigami.ApplicationWindow
        settingsWindow?.close()
        sortConfigWindow?.close()
    }

    header: Header {
        id: headerItem

        m_mpv: mpv
        m_menuBarLoader: menuBarLoader
    }

    menuBar: MenuBarLoader {
        id: menuBarLoader

        // (the library has its own bar: where it is shown in this window, on a computer with one
        // screen, the player's menus are out of the way until a video plays; nothing is saved.
        // With a TV the library has its own window, and nothing is different here.)
        state: !appWindow.isFullScreen() && GeneralSettings.showMenuBar && !(appWindow.libraryOpen && !appWindow.tvMode)
               ? "visible"
               : "hidden"
        m_mpv: mpv
        onVisibleChanged: appWindow.resizeWindow()
    }


    Loader {
        active: false
        sourceComponent: KConfig.WindowStateSaver {
            configGroupName: "MainWindow"
        }
        Component.onCompleted: active = GeneralSettings.rememberWindowGeometry
    }

    MprisItem {
        mpvItem: mpv
        window: appWindow
        activePlaylist: playlist.manager.activePlaylist

        onRaise: { HarunaApp.raiseWindow() }
        onOpenUri: function(uri) {
            appWindow.openFile(uri, RecentFilesModel.OpenedFrom.ExternalApp)
        }
    }

    MpvVideo {
        id: mpv

        playlistsManager: playlist.manager
        enabled: !appWindow.libraryOpen
        // an episode of the open show (null for any other file)
        libraryEpisode: libraryView.adjacentEpisode(mpv.currentUrl.toString(), 1) !== null
        // Half a minute into an episode the file of the next one is read ahead, once, so that
        // "Next Episode" starts sooner (only reading; see Library.readAhead)
        property string readAheadFor: ""
        onPositionChanged: {
            const url = mpv.currentUrl.toString()
            if (mpv.position > 30 && mpv.readAheadFor !== url) {
                mpv.readAheadFor = url
                libraryView.readAheadNext(url)
            }
        }

        width: appWindow.contentItem.width
        height: appWindow.isFullScreen()
                ? appWindow.contentItem.height
                : appWindow.contentItem.height - (footerItem.isFloating ? 0 : footerItem.height)
        anchors.left: playlist.edge === Qt.LeftEdge
                      ? PlaylistSettings.overlayVideo ? appWindow.contentItem.left : playlist.right
                      : transcript.right
        anchors.right: playlist.edge === Qt.RightEdge
                       ? PlaylistSettings.overlayVideo ? appWindow.contentItem.right : playlist.left
                       : transcript.left
        anchors.top: appWindow.contentItem.top

        onFilesDropped: function(urls, mode) {
            playlist.manager.defaultPlaylist.addFilesAndFolders(urls, mode)
            if (mode === PlaylistModel.Behavior.Clear) {
                Models.recentFilesModel.addRecentFile(playlist.manager.activeItemPath(), RecentFilesModel.OpenedFrom.Playlist)
            }
        }

        onVideoReconfig: {
            appWindow.resizeWindow()
        }

        onEofPlayNext: {
            Models.recentFilesModel.addRecentFile(playlist.manager.activeItemPath(), RecentFilesModel.OpenedFrom.Playlist)
        }

        onIsReadyChanged: {
            osd.active = true
            appWindow.initPlaylist()
            if (mpv.isReady && appWindow.pendingTvPath !== "") {
                const path = appWindow.pendingTvPath
                appWindow.pendingTvPath = ""
                appWindow.openFile(path, RecentFilesModel.OpenedFrom.Other)
                mpv.focus = true
            }
        }

        Osd {
            id: osd

            maxWidth: mpv.width
        }
    }

    // extra space outside the playlist so that the playlist is not closed
    // when the mouse leaves it by mistake (dragging items, resizing the playlist)
    Item {
        // when window width is very small, there is only 50 pixels not covered by the playlist
        // in that case the extra space is reduced to 30 to allow the playlist to be closed with the mouse
        width: playlist.width >= Window.window.width - 70 ? 30 : 50
        height: playlist.height
        anchors.right: PlaylistSettings.position === "right" ? playlist.left : undefined
        anchors.left: PlaylistSettings.position === "left" ? playlist.right : undefined
        visible: playlist.visible
        HoverHandler {}
    }

    Transcript {
        id: transcript

        m_mpv: mpv
        enabled: !appWindow.libraryOpen
        height: mpv.height
        mainWindowWidth: appWindow.width
        fsScale: appWindow.isFullScreen() && PlaylistSettings.bigFontFullscreen ? 1.36 : 1
    }

    Playlist {
        id: playlist

        property bool isReady: false

        m_mpv: mpv
        enabled: !appWindow.libraryOpen
        height: mpv.height
        mainWindowWidth: appWindow.width
        fsScale: appWindow.isFullScreen() && PlaylistSettings.bigFontFullscreen ? 1.36 : 1

        Component.onCompleted: {
            isReady = true
            appWindow.initPlaylist()
        }
    }

    Footer {
        id: footerItem

        anchors.bottom: appWindow.contentItem.bottom
        enabled: !appWindow.libraryOpen

        m_mpv: mpv
        playlistsManager: playlist.manager
        m_menuBarLoader: menuBarLoader
        m_header: headerItem
    }

    // Back button over the video, for when the header is hidden (e.g. fullscreen).
    // Like the play bar it is hover only: it shows while the mouse is at the top of the screen,
    // moving the mouse elsewhere doesn't bring it up.
    Button {
        id: floatingBackButton

        property bool mouseActive: false

        x: Kirigami.Units.largeSpacing
        y: Kirigami.Units.largeSpacing
        z: 40
        text: appWindow.libraryBackText
        icon.name: "go-previous"
        focusPolicy: Qt.NoFocus
        visible: opacity > 0
        opacity: !appWindow.libraryOpen && !headerItem.visible && (mouseActive || hovered) ? 1 : 0
        // a single click, like the library's Back buttons
        onClicked: appWindow.backFromPlayer()

        Behavior on opacity {
            NumberAnimation { duration: Kirigami.Units.shortDuration }
        }

        Timer {
            id: floatingBackButtonTimer

            interval: 600
            onTriggered: floatingBackButton.mouseActive = false
        }

        Connections {
            target: mpv
            function onMousePositionChanged(x, y) {
                if (y < floatingBackButton.height + Kirigami.Units.largeSpacing * 4) {
                    floatingBackButtonTimer.stop()
                    floatingBackButton.mouseActive = true
                } else if (floatingBackButton.mouseActive && !floatingBackButtonTimer.running) {
                    floatingBackButtonTimer.start()
                }
            }
        }
    }

    // "Skip Intro" / "Next Episode" in the bottom right of the video, above the play bar.
    // Where that shows over the video (full screen, or the floating bar) its room is always
    // kept free, also while it is hidden: the button must not move when the bar comes and goes,
    // or it gets away from the mouse.
    SkipButton {
        id: skipButton

        readonly property int margin: Kirigami.Units.gridUnit * 2
        readonly property bool barOverVideo: appWindow.isFullScreen() || footerItem.isFloating

        m_mpv: mpv
        x: mpv.x + mpv.width - width - margin
        y: mpv.y + mpv.height - height - margin - (barOverVideo ? footerItem.height : 0)
        z: 45
        enabled: !appWindow.libraryOpen

        onSkipTo: function(seconds) {
            mpv.command(["seek", seconds, "absolute"])
        }
        // a next episode in the library's order
        hasNextEpisode: !!libraryView.adjacentEpisode(mpv.currentUrl.toString(), 1)
        movie: appWindow.playingMovie !== null
        movieCategory: appWindow.playingMovie !== null ? appWindow.playingMovie.category : ""
        playsOn: PlaylistSettings.playbackBehavior !== "StopAfterItem"
        busy: markIntroPanel.active || ((settingsLoader.item as Window)?.visible ?? false)

        onSkipCredits: function(creditsEnd) {
            // the credits were reached: the episode counts as watched before the next one starts
            mpv.rememberProgressNow()
            const next = libraryView.adjacentEpisode(mpv.currentUrl.toString(), 1)
            if (next) {
                // "Next Episode"
                appWindow.openFile(next, RecentFilesModel.OpenedFrom.Playlist)
            } else {
                // "Back to show": the last episode, back to the show's page
                appWindow.showLibrary()
            }
        }
    }

    LibraryView {
        id: libraryView

        // with a TV connected the library is in its own window, on the main monitor
        parent: appWindow.tvMode ? libraryWindow.contentItem : appWindow.contentItem
        anchors.fill: parent
        z: 50
        // (its F for full screen only in its own window: see LibraryView)
        fullScreenKeyF: appWindow.tvMode
        visible: appWindow.tvMode || appWindow.libraryOpen
        // what the TV plays: it glows in the library
        nowPlayingUrl: appWindow.tvPlaying ? mpv.currentUrl.toString() : ""
        videoPlaying: mpv.playbackState === MpvItem.PlaybackState.Playing
        // (paused in the middle it still glows)
        nowPlayingEnded: mpv.playbackState === MpvItem.PlaybackState.Stopped
                         || (mpv.playbackState === MpvItem.PlaybackState.Paused && mpv.atEnd)
        onPlayRequested: function(path) {
            appWindow.playFromLibrary(path)
        }
        // a movie's page: where it stopped, and playing it from the beginning instead
        positionOf: path => PlaybackSettings.restoreFilePosition ? mpv.savedPositionOf(path) : 0
        onPlayFromStartRequested: function(path) {
            mpv.forgetPositionOf(path)
            appWindow.playFromLibrary(path)
        }
        onSettingsRequested: HarunaApp.actions.configureAction.trigger()
        fullScreen: appWindow.libraryFullScreen
        onFullScreenToggleRequested: appWindow.toggleLibraryFullScreen()
        onBackToPlayerRequested: {
            appWindow.libraryOpen = false
            mpv.focus = true
            // (what was playing plays on, what was paused stays paused)
            mpv.pause = appWindow.pausedBeforeElegance
        }
        onMarkIntroRequested: function(path) {
            appWindow.playFromLibrary(path)
            markIntroPanel.begin(path, "intro")
        }
        onMarkCreditsRequested: function(path) {
            appWindow.playFromLibrary(path)
            markIntroPanel.begin(path, "credits")
        }
    }

    // The library's own window, on the main monitor, while there is a TV to play on.
    ApplicationWindow {
        id: libraryWindow

        function showOnMonitor() : void {
            if (appWindow.monitorScreen !== null) {
                libraryWindow.screen = appWindow.monitorScreen
                libraryWindow.x = appWindow.monitorScreen.virtualX
                libraryWindow.y = appWindow.monitorScreen.virtualY
            }
            if (LibrarySettings.libraryFullScreen) {
                libraryWindow.showFullScreen()
            } else {
                libraryWindow.showMaximized()
            }
        }

        // (a window of its own, not one that belongs to the player's)
        transientParent: null
        visible: false
        title: KI18n.i18nc("@title:window", "Library")
        width: 1000
        height: 600
        minimumWidth: 400
        minimumHeight: 200
        color: Kirigami.Theme.backgroundColor

        // closing the library closes Haruna
        onClosing: {
            mpv.rememberProgressNow()
            Qt.quit()
        }
    }

    // "Mark intro…": shown at the top of the video while marking
    MarkIntroPanel {
        id: markIntroPanel

        m_mpv: mpv
        x: mpv.x + (mpv.width - width) / 2
        y: mpv.y + Kirigami.Units.gridUnit * 2
        z: 46
        enabled: !appWindow.libraryOpen

        onSaved: function(episode, mode, start, end) {
            const season = libraryView.seasonOf(episode)
            if (!season) {
                return
            }
            if (mode === "credits") {
                IntroStore.setManualCredits(season.episodes, season.name, episode, start)
            } else {
                IntroStore.setManualIntro(season.episodes, season.name, episode, start, end)
            }
        }
    }

    // leaving the player ends marking
    onLibraryOpenChanged: {
        if (appWindow.libraryOpen) {
            markIntroPanel.cancel()
        }
    }

    // the analysis of the rest of the library waits while a video is playing
    Binding {
        target: IntroStore
        property: "playbackActive"
        value: !appWindow.libraryOpen && !mpv.pause && mpv.duration > 0
    }

    Actions {
        id: actions

        m_mpv: mpv
        playlistsManager: playlist.manager
        m_mpvContextMenuLoader: mpvContextMenuLoader
        m_footer: footerItem
        m_openUrlPopup: openUrlPopup

        onOpenDonateWindow: libraryView.openDonate()
        onOpenFileDialog: {
            const item = fileDialogComponent.createObject(appWindow)
            const fileDialog = item as FileDialog
            fileDialog.open()
        }
        onOpenFolderDialog: {
            const item = folderDialogComponent.createObject(appWindow)
            const folderDialog = item as FolderDialog
            folderDialog.open()
        }
        onOpenSubtitleDialog: {
            const item = subtitlesFileDialogComponent.createObject(appWindow)
            const subtitlesFileDialog = item as FileDialog
            subtitlesFileDialog.open()
        }
    }

    MpvContextMenu {
        id: mpvContextMenuLoader

        m_mpv: mpv
    }

    SettingsWindow {
        id: settingsLoader

        m_mpv: mpv
    }

    YouTube {
        id: youtube
    }

    InputPopup {
        id: openUrlPopup

        x: 10
        y: 10
        width: Math.min(appWindow.width * 0.9, 600)
        lastText: GeneralSettings.lastUrl
        buttonText: KI18n.i18nc("@action:button", "Open")
        warningText: youtube.hasYoutubeDl()
                     ? ""
                     : KI18n.i18nc("@info", "Neither <a href=\"https://github.com/yt-dlp/yt-dlp\">yt-dlp</a> nor <a href=\"https://github.com/ytdl-org/youtube-dl\">youtube-dl</a> was found.")

        onSubmitted: function(url) {
            appWindow.openFile(youtube.normalizeUrl(url), RecentFilesModel.OpenedFrom.OpenAction)

            GeneralSettings.lastUrl = url
            GeneralSettings.save()
        }
    }

    Component {
        id: messageBoxComponent

        Kirigami.InlineMessage {
            id: messageBox

            width: Math.min(Kirigami.Units.gridUnit * 50, appWindow.width * 0.8)
            anchors.centerIn: parent

            type: Kirigami.MessageType.Error
            showCloseButton: true

            onVisibleChanged: {
                if (!visible) {
                    destroy()
                }
            }
        }
    }

    Component {
        id: fileDialogComponent

        FileDialog {
            title: KI18n.i18nc("@title:window", "Select File")
            currentFolder: GeneralSettings.fileDialogLastLocation
            fileMode: FileDialog.OpenFile

            onAccepted: {
                appWindow.openFile(selectedFile, RecentFilesModel.OpenedFrom.OpenAction)
                mpv.focus = true

                GeneralSettings.fileDialogLastLocation = PathUtils.parentUrl(selectedFile)
                GeneralSettings.save()
                destroy()
            }
            onRejected: {
                mpv.focus = true
                destroy()
            }
            onVisibleChanged: {
                HarunaApp.actionsEnabled = !visible
            }
        }
    }

    Component {
        id: subtitlesFileDialogComponent

        FileDialog {
            title: KI18n.i18nc("@title:window", "Select Subtitles File")
            currentFolder: PathUtils.parentUrl(mpv.currentUrl)
            fileMode: FileDialog.OpenFile
            nameFilters: ["Subtitles (*.srt *.ssa *.ass *.sub)"]

            onAccepted: {
                if (appWindow.acceptedSubtitleTypes.includes(MiscUtils.mimeType(selectedFile))) {
                    mpv.addSubtitles(selectedFile)
                }
                destroy()
            }
            onRejected: {
                mpv.focus = true
                destroy()
            }
            onVisibleChanged: {
                HarunaApp.actionsEnabled = !visible
            }
        }
    }

    Component {
        id: folderDialogComponent

        FolderDialog {
            currentFolder: GeneralSettings.fileDialogLastLocation
            onAccepted: {
                playlist.manager.visiblePlaylist.addFilesAndFolders([selectedFolder], PlaylistModel.Clear)
                GeneralSettings.fileDialogLastLocation = PathUtils.parentUrl(selectedFolder)
                GeneralSettings.save()
                destroy()
            }
            onRejected: {
                mpv.focus = true
                destroy()
            }
            onVisibleChanged: {
                HarunaApp.actionsEnabled = !visible
            }
        }
    }

    Connections {
        target: actions
        function onTogglePlaylist() {
            if (playlist.state === "visible") {
                playlist.state = "hidden"
            } else {
                playlist.state = "visible"
            }
        }
        function onToggleTranscript() {
            transcript.toggle()
        }
        function onOpenSettingsWindow(page) {
            settingsLoader.openSettingPage(page)
        }
    }

    Connections {
        target: mpv
        function onCurrentUrlChanged() {
            // a file opened any other way (open dialog, drag & drop, another app) shows the player
            if (mpv.currentUrl.toString() !== "") {
                appWindow.libraryOpen = false
                appWindow.showOnTv()
            }
        }
        function onPauseChanged() {
            // nothing plays behind the library
            if (appWindow.libraryOpen && !mpv.pause) {
                mpv.pause = true
            }
        }
        function onOpenPlaylist() {
            playlist.state = "visible"
        }
        function onClosePlaylist() {
            playlist.state = "hidden"
        }
    }

    Connections {
        id: miscUtilsOnErrorConnection
        target: MiscUtils
        function onError(message) {
            if (appWindow.errorBox === null) {
                appWindow.errorBox = messageBoxComponent.createObject(appWindow)
            }
            appWindow.errorBox.visible = true
            appWindow.errorBox.text = message
        }
    }

    Connections {
        target: OsdUtils
        function onMessageReceived(message, context) {
            osd.message(message)
        }
    }

    Connections {
        target: Models.customCommandsModel
        function onRunCommandRequested(command) {
            mpv.userCommand(command)
        }
    }

    Connections {
        target: HarunaApp
        function onQmlApplicationMouseLeave() {
            if (PlaylistSettings.canToggleWithMouse && (appWindow.isFullScreen() || appWindow.isMaximized())) {
                playlist.state = "hidden"
            }
            appWindow.containsMouse = false
        }
        function onQmlApplicationMouseEnter() {
            appWindow.containsMouse = true
        }
        function onOpenUrl(url) {
            if (GeneralSettings.appendVideoToSingleInstance) {
                let behavior = GeneralSettings.playNewFileInSingleInstance
                    ? PlaylistModel.AppendAndPlay
                    : PlaylistModel.Append

                playlist.manager.defaultPlaylist.addItem(url.toString(), behavior)
                return
            }

            appWindow.openFile(url, RecentFilesModel.OpenedFrom.ExternalApp)
        }
        function onOpenRecentFile(url) {
            appWindow.openFile(url, RecentFilesModel.OpenedFrom.Other)
        }
    }

    Connections {
        target: GeneralSettings
        function onMaxRecentFilesChanged() {
            Models.recentFilesModel.getItems()
        }
        function onResizeWindowToVideoChanged() {
            appWindow.resizeWindow()
        }
        function onColorSchemeChanged() {
            HarunaApp.activateColorScheme(GeneralSettings.colorScheme)
        }
    }
    Connections {
        target: OsdSettings
        function onOsdFontSizeChanged() {
            OsdUtils.message("Test osd font size", OsdUtils.Context.None)
        }
    }
    Connections {
        target: AudioSettings
        function onPreferredTrackChanged() {
            mpv.audioId = AudioSettings.preferredTrack
        }
        function onPreferredLanguageChanged() {
            mpv.setProperty(MpvProperties.AudioLanguage, AudioSettings.preferredLanguage.replace(/\s+/g, ''))
        }
        function onReplayGainChanged() {
            mpv.setProperty(MpvProperties.ReplayGain, AudioSettings.replayGain)
        }
        function onReplayGainPreampChanged() {
            mpv.setProperty(MpvProperties.ReplayGainPreamp, AudioSettings.replayGainPreamp)
        }
        function onReplayGainPreventClipChanged() {
            mpv.setProperty(MpvProperties.ReplayGainClip, !AudioSettings.replayGainPreventClip)
        }
        function onReplayGainFallbackChanged() {
            mpv.setProperty(MpvProperties.ReplayGainFallback, AudioSettings.replayGainFallback)
        }
    }
    Connections {
        target: PlaybackSettings
        function onYtdlFormatChanged() {
            mpv.setProperty(MpvProperties.YtdlFormat, PlaybackSettings.ytdlFormat)
        }
        function onHWDecodingChanged() {
            mpv.setProperty(MpvProperties.HardwareDecoding, PlaybackSettings.hWDecoding)
        }
    }
    Connections {
        target: SubtitlesSettings
        function onAutoSelectSubtitlesChanged() {
            mpv.selectSubtitleTrack()
        }
        function onPreferredLanguageChanged() {
            mpv.setProperty(MpvProperties.SubtitleLanguage, SubtitlesSettings.preferredLanguage.replace(/\s+/g, ''))
        }
        function onPreferredTrackChanged() {
            mpv.subtitleId = SubtitlesSettings.preferredTrack
        }
        function onAllowOnBlackBordersChanged() {
            mpv.setProperty(MpvProperties.SubtitleUseMargins, SubtitlesSettings.allowOnBlackBorders ? "yes" : "no")
            mpv.setProperty(MpvProperties.SubtitleAssForceMargins, SubtitlesSettings.allowOnBlackBorders ? "yes" : "no")
        }
        function onFontFamilyChanged() {
            mpv.setProperty(MpvProperties.SubtitleFont, SubtitlesSettings.fontFamily)
        }
        function onFontSizeChanged() {
            mpv.setProperty(MpvProperties.SubtitleFontSize, SubtitlesSettings.fontSize)
        }
        function onIsBoldChanged() {
            mpv.setProperty(MpvProperties.SubtitleBold, SubtitlesSettings.isBold)
        }
        function onIsItalicChanged() {
            mpv.setProperty(MpvProperties.SubtitleItalic, SubtitlesSettings.isItalic)
        }
        function onFontColorChanged() {
            mpv.setProperty(MpvProperties.SubtitleColor, SubtitlesSettings.fontColor)
        }
        function onShadowColorChanged() {
            mpv.setProperty(MpvProperties.SubtitleShadowColor, SubtitlesSettings.shadowColor)
        }
        function onShadowOffsetChanged() {
            mpv.setProperty(MpvProperties.SubtitleShadowOffset, SubtitlesSettings.shadowOffset)
        }
        function onBorderColorChanged() {
            mpv.setProperty(MpvProperties.SubtitleBorderColor, SubtitlesSettings.borderColor)
        }
        function onBorderSizeChanged() {
            mpv.setProperty(MpvProperties.SubtitleBorderSize, SubtitlesSettings.borderSize)
        }
        function onBorderStyleChanged() {
            mpv.setProperty(MpvProperties.SubtitleBorderStyle, SubtitlesSettings.borderStyle)
        }
    }
    Connections {
        target: VideoSettings
        function onScreenshotTemplateChanged() {
            mpv.setProperty(MpvProperties.ScreenshotTemplate, VideoSettings.screenshotTemplate)
        }
        function onScreenshotFormatChanged() {
            mpv.setProperty(MpvProperties.ScreenshotFormat, VideoSettings.screenshotFormat)
        }
    }
}
