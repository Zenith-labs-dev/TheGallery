/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import org.kde.ki18n
import org.kde.kirigami as Kirigami

import org.kde.haruna
import org.kde.haruna.library

// "Skip Intro" / "Next Episode" button over the video ("Back to show" on a show's last episode).
//
// The intro and the credits are found from the chapters stored in the video file (the same
// ones that are marked on the seek bar): a chapter named like an intro ("Intro", "Opening",
// "OP") in the first half, and one named like the credits ("Credits", "Ending", "ED", "Outro")
// in the second half. The button shows for as long as the playback position is inside such a
// chapter, also after seeking into the middle of it, whether the play bar is showing or not.
//
// "Next Episode" counts down when it appears and then plays the next episode by itself. The
// countdown waits while the video is paused, a menu is open or busy is set; seeking back ends it,
// and the "×" next to it (or Esc) ends it for the rest of the episode. The button stays.
Button {
    id: root

    required property MpvVideo m_mpv

    // { start, end } in seconds, null if the file has none
    property var intro: null
    property var credits: null

    readonly property real position: root.m_mpv.position
    readonly property bool inIntro: !movie && intro !== null && position >= intro.start && position < intro.end - 1
    readonly property bool inCredits: credits !== null && position >= credits.start && position < credits.end - 1

    // jump to this position (the end of the intro)
    signal skipTo(real seconds)
    // the credits were skipped: go to the next episode, creditsEnd is where they end in this one
    signal skipCredits(real creditsEnd)

    // false on the last episode of a show: the button then leads back to the show's page
    property bool hasNextEpisode: true
    // The playing file is a movie of the library's folder movieCategory ("Movies"): no
    // "Skip Intro", and at its credits "Back to Movies".
    property bool movie: false
    property string movieCategory: ""

    // the countdown of "Next Episode"
    readonly property real countdownSeconds: 6
    // seconds left, 0 when it isn't counting
    property real countdown: 0
    readonly property bool counting: countdown > 0
    // it was ended with "×" or Esc: not again in this episode
    property bool countdownCancelled: false
    // something else is being done (marking the credits, the settings are open): the countdown waits
    property bool busy: false
    // false when playback is to stop after this episode: the button is there, but doesn't count
    property bool playsOn: true
    readonly property bool nextOffered: inCredits && hasNextEpisode && !movie
    // the ranges are being looked up again, they are gone for a moment
    property bool findingRanges: false
    property real lastPosition: 0

    function cancelCountdown() : void {
        root.countdownCancelled = true
        root.countdown = 0
    }

    function updateCountdown() : void {
        root.countdown = root.nextOffered && root.playsOn && !root.countdownCancelled ? root.countdownSeconds : 0
    }

    onNextOfferedChanged: {
        if (!root.findingRanges) {
            root.updateCountdown()
        }
    }

    // (chosen while it counts)
    onPlaysOnChanged: {
        if (!root.playsOn) {
            root.countdown = 0
        }
    }

    onPositionChanged: {
        // seeking back: the credits are being watched
        if (root.counting && root.position < root.lastPosition - 0.5) {
            root.countdown = 0
        }
        root.lastPosition = root.position
    }

    Timer {
        id: countdownTimer

        property double lastTick: 0

        interval: 50
        repeat: true
        running: root.counting
        onRunningChanged: lastTick = Date.now()
        onTriggered: {
            const now = Date.now()
            // (a moment in which the app was held up doesn't count)
            const elapsed = Math.max(0, Math.min(0.25, (now - lastTick) / 1000))
            lastTick = now
            if (!root.enabled || root.busy || root.m_mpv.playbackState !== MpvItem.PlaybackState.Playing
                    || HarunaApp.isPopupOpen(root.Overlay.overlay)) {
                return
            }
            if (root.countdown > elapsed) {
                root.countdown -= elapsed
            } else {
                root.click()
            }
        }
    }

    // What the chapter names don't give is taken from the comparison of the season's audio
    // (or the intro marked by hand), see IntroStore.
    function useAudioRanges() : void {
        const url = root.m_mpv.currentUrl.toString()
        if (!url.startsWith("file://")) {
            return
        }
        const ranges = IntroStore.rangesFor(decodeURIComponent(url.substring(7)))
        if (root.intro === null && ranges.intro) {
            root.intro = {start: ranges.intro.start, end: ranges.intro.end}
        }
        // also instead of the file's credits chapter when that was marked by hand, or is wrong
        if (ranges.credits && (root.credits === null || ranges.creditsOverridesChapter)) {
            const end = Math.min(ranges.credits.end, root.m_mpv.duration > 0 ? root.m_mpv.duration : ranges.credits.end)
            root.credits = {start: ranges.credits.start, end: end}
        }
    }

    function findRanges() : void {
        const wasOffered = root.nextOffered
        root.findingRanges = true
        root.intro = null
        root.credits = null
        root.findChapterRanges()
        root.useAudioRanges()
        root.findingRanges = false
        if (root.nextOffered !== wasOffered) {
            root.updateCountdown()
        }
    }

    function findChapterRanges() : void {
        const duration = root.m_mpv.duration
        if (duration <= 0 || root.m_mpv.chaptersModel.rowCount === 0) {
            return
        }
        const chapters = root.m_mpv.getProperty(MpvProperties.ChapterList)
        if (!chapters || chapters.length === 0) {
            return
        }
        const introName = /\b(intro(duction)?|opening|op\s*\d*)\b/i
        const creditsName = /\b(credits?|ending|ed\s*\d*|outro|closing)\b/i
        for (let i = 0; i < chapters.length; i++) {
            const title = chapters[i].title ?? ""
            const start = chapters[i].time
            const end = i + 1 < chapters.length ? chapters[i + 1].time : duration
            if (end - start < 5) {
                continue
            }
            if (introName.test(title)) {
                // an intro is in the first half and a few minutes at most
                if (root.intro === null && start < duration * 0.5 && end - start <= 300) {
                    root.intro = {start: start, end: end}
                }
            } else if (creditsName.test(title)) {
                if (root.credits === null && start >= duration * 0.5) {
                    root.credits = {start: start, end: end}
                }
            }
        }
    }

    visible: opacity > 0
    opacity: root.inIntro || root.inCredits ? 1 : 0
    focusPolicy: Qt.NoFocus
    text: root.inCredits
          ? (root.movie
             ? KI18n.i18nc("@action:button shown when the end credits of a movie start: go back to the movies; %1 is the name of the folder of movies", "Back to %1", root.movieCategory)
             : root.counting
             ? KI18n.i18nc("@action:button counts down the seconds until the next episode plays by itself", "Next episode in %1…", Math.ceil(root.countdown))
             : root.hasNextEpisode
             ? KI18n.i18nc("@action:button shown when the end credits start: play the next episode", "Next Episode")
             : KI18n.i18nc("@action:button shown when the end credits of a show's last episode start: go back to the show's page", "Back to show"))
          : KI18n.i18nc("@action:button jump to the end of the intro", "Skip Intro")
    padding: Kirigami.Units.largeSpacing
    leftPadding: Kirigami.Units.gridUnit
    rightPadding: Kirigami.Units.gridUnit

    contentItem: Label {
        text: root.text
        color: "#ffffff"
        font.bold: true
        // (digits of the same width: the button keeps its size while it counts)
        font.features: {"tnum": 1}
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    // Gallery Dark panel with a light outline, so it reads on any picture
    background: Rectangle {
        color: Qt.alpha("#0f0f0f", root.down ? 1.0 : 0.85)
        radius: Kirigami.Units.cornerRadius
        border.width: 2
        border.color: root.hovered ? "#ffffff" : "#787878"

        // fills up while it counts down
        Rectangle {
            x: parent.border.width
            y: parent.border.width
            width: (parent.width - 2 * x) * (1 - root.countdown / root.countdownSeconds)
            height: parent.height - 2 * y
            radius: Math.max(0, parent.radius - parent.border.width)
            color: "#5a5a5a"
            visible: root.counting
        }
    }

    // "×": the credits play on, the button stays where it is
    Button {
        id: cancelButton

        // how far it was from the right edge when it was clicked
        property real clickedOffset: 0

        x: secondClickTimer.running ? parent.width - clickedOffset : -width - Kirigami.Units.smallSpacing
        width: height
        height: parent.height
        // It stays there unseen for the second click of a double-click, which would otherwise
        // be one on the video.
        visible: root.counting || secondClickTimer.running
        opacity: root.counting ? 1 : 0
        focusPolicy: Qt.NoFocus
        text: KI18n.i18nc("@info:tooltip don't play the next episode by itself", "Watch credits")

        ToolTip.text: text
        ToolTip.visible: hovered && root.counting
        ToolTip.delay: Kirigami.Units.toolTipDelay

        contentItem: Label {
            text: "×"
            color: "#ffffff"
            font.bold: true
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.4
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            color: Qt.alpha("#0f0f0f", cancelButton.down ? 1.0 : 0.85)
            radius: Kirigami.Units.cornerRadius
            border.width: 2
            border.color: cancelButton.hovered ? "#ffffff" : "#787878"
        }

        onClicked: {
            if (root.counting) {
                clickedOffset = parent.width - x
                secondClickTimer.restart()
                root.cancelCountdown()
            }
        }

        Timer {
            id: secondClickTimer

            interval: Application.styleHints.mouseDoubleClickInterval
        }
    }

    onClicked: {
        root.countdown = 0
        if (root.inCredits) {
            root.skipCredits(root.credits.end)
        } else if (root.inIntro) {
            root.skipTo(root.intro.end)
        }
    }

    Behavior on opacity {
        NumberAnimation { duration: Kirigami.Units.shortDuration }
    }

    // the chapters of a file are known a moment after it is loaded
    Timer {
        id: findTimer

        interval: 300
        onTriggered: root.findRanges()
    }

    Connections {
        target: root.m_mpv
        function onFileStarted() {
            root.intro = null
            root.credits = null
            root.countdown = 0
            root.countdownCancelled = false
        }
        // another file, or this one is at its end (which plays the next one itself)
        function onCurrentUrlChanged() {
            root.countdown = 0
        }
        function onEofReached() {
            root.countdown = 0
        }
        function onFinishedLoadingChanged() {
            findTimer.restart()
        }
        function onDurationChanged() {
            findTimer.restart()
        }
    }

    // a season finished being analysed, or an intro was marked by hand
    Connections {
        target: IntroStore
        function onChanged() {
            root.findRanges()
        }
    }

    Connections {
        target: root.m_mpv.chaptersModel
        function onRowCountChanged() {
            findTimer.restart()
        }
    }
}
