/*
 * SPDX-FileCopyrightText: 2024 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.kde.ki18n

import org.kde.kirigami as Kirigami
import org.kde.haruna
import org.kde.haruna.library
import org.kde.haruna.playlist
import org.kde.haruna.settings

// The play bar, laid out like VLC's:
//   elapsed time | seek bar over the full width | total time
//   play/pause, previous, stop, next | show name and episode | volume, full screen
Item {
    id: root

    required property MpvVideo m_mpv
    required property PlaylistsManager playlistsManager
    required property MenuBarLoader m_menuBarLoader
    required property Header m_header

    property alias progressBar: progressBar
    property string footerState: isFloating ? "hidden" : "visible"
    property bool isFloating: GeneralSettings.footerStyle === "floating"
    property bool isSmallSize: width < 600
    property int buttonSize: isSmallSize ? 16 : Tuning.values.barButtonSize
    // { show, episode } when the playing file is an episode of the library's open show, else null
    readonly property var episodeInfo: (Window.window as Main).libraryEpisodeInfo(root.m_mpv.currentUrl.toString())

    implicitWidth: Window.window.contentItem.width
    implicitHeight: root.isFloating
                    ? footer.height + Kirigami.Units.largeSpacing * (root.isSmallSize ? 1 : 2)
                    : footer.height

    ToolBar {
        id: footer

        x: (root.width - width) / 2
        width: root.isFloating
               ? Math.min(Window.window.contentItem.width - Kirigami.Units.largeSpacing * (root.isSmallSize ? 2 : 4), 900)
               : root.width

        state: root.footerState
        // the space above and below
        topPadding: Math.max(0, Kirigami.Units.mediumSpacing + Tuning.values.barExtraHeight / 2)
        bottomPadding: Math.max(0, Kirigami.Units.smallSpacing + Tuning.values.barExtraHeight / 2)
        leftPadding: Tuning.values.barSidePadding
        rightPadding: Tuning.values.barSidePadding
        position: ToolBar.Footer
        hoverEnabled: true
        background: Rectangle {
            // Gallery Dark: "bottom panel"; solid, as in Haruna's original footer
            color: Qt.alpha("#0f0f0f", root.isFloating ? 0.8 : 1.0)
            radius: root.isFloating ? Kirigami.Units.cornerRadius : 0
        }

        HoverHandler {
            id: footerHover
        }

        Connections {
            target: HarunaApp
            function onQmlApplicationMouseLeave() {
                if (root.isFloating) {
                    hideFooterTimer.start()
                }
            }
        }

        Connections {
            target: root.m_mpv
            function onMousePositionChanged(x, y) {
                Qt.callLater(footer.setState)
            }
        }

        Timer {
            interval: 50
            running: !root.isFloating
            repeat: true
            onTriggered: {
                Qt.callLater(footer.staticState)
            }
        }

        Timer {
            id: hideFooterTimer

            running: false
            repeat: false
            interval: 1000
            onTriggered: {
                if (footer.hovered || footerHover.hovered || progressBar.chaptersPopupIsOpen) {
                    return
                }

                root.footerState = "hidden"
            }
        }

        ColumnLayout {
            spacing: 0
            anchors.fill: parent

            // seek bar over the full width, elapsed time on the left, total time on the right
            RowLayout {
                spacing: Kirigami.Units.largeSpacing

                Label {
                    text: root.m_mpv.formattedPosition
                    // Gallery Dark: "bottom title"
                    color: "#e1e1e1"
                    font.pointSize: 9
                    horizontalAlignment: Text.AlignRight

                    Layout.minimumWidth: timeMetrics.width
                }

                HProgressBar {
                    id: progressBar

                    m_mpv: root.m_mpv

                    Layout.fillWidth: true
                    Layout.preferredHeight: 22
                }

                LabelWithTooltip {
                    text: root.m_mpv.formattedDuration
                    color: "#e1e1e1"
                    font.pointSize: 9
                    toolTipText: KI18n.i18nc("@info:tooltip", "Remaining: %1", root.m_mpv.formattedRemaining)
                    alwaysShowToolTip: true
                    horizontalAlignment: Text.AlignLeft

                    Layout.minimumWidth: timeMetrics.width
                }

                TextMetrics {
                    id: timeMetrics

                    font.pointSize: 9
                    text: root.m_mpv.duration >= 3600 ? "0:00:00" : "00:00"
                }
            }

            // buttons on the left, title in the middle, volume and full screen on the right
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: leftButtons.height

                Row {
                    id: leftButtons

                    anchors.left: parent.left
                    spacing: Tuning.values.barButtonGap

                    PlayBarButton {
                        kind: root.m_mpv.pause ? "play" : "pause"
                        iconSize: root.buttonSize + 4
                        enabled: root.m_mpv.duration !== 0
                        toolTipText: root.m_mpv.pause
                                     ? KI18n.i18nc("@info:tooltip", "Play")
                                     : KI18n.i18nc("@info:tooltip", "Pause")
                        onClicked: HarunaApp.actions.playPauseAction.trigger()
                    }

                    PlayBarButton {
                        kind: "previous"
                        iconSize: root.buttonSize
                        toolTipText: KI18n.i18nc("@info:tooltip", "Previous episode")
                        onClicked: HarunaApp.actions.playPreviousAction.trigger()
                    }

                    PlayBarButton {
                        kind: "stop"
                        iconSize: root.buttonSize
                        enabled: root.m_mpv.duration !== 0
                        toolTipText: KI18n.i18nc("@info:tooltip", "Stop")
                        onClicked: HarunaApp.actions.stopAction.trigger()
                    }

                    PlayBarButton {
                        kind: "next"
                        iconSize: root.buttonSize
                        toolTipText: KI18n.i18nc("@info:tooltip", "Next episode")
                        onClicked: HarunaApp.actions.playNextAction.trigger()
                    }
                }

                // show name and episode title
                Row {
                    id: titleRow

                    readonly property int available: parent.width - 2 * Math.max(leftButtons.width, rightButtons.width)
                                                     - Kirigami.Units.gridUnit * 2

                    anchors.centerIn: parent
                    spacing: Kirigami.Units.largeSpacing
                    visible: !root.isSmallSize && available > Kirigami.Units.gridUnit * 6

                    Label {
                        id: showLabel

                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.episodeInfo !== null
                        text: root.episodeInfo ? root.episodeInfo.show : ""
                        textFormat: Text.PlainText
                        // Gallery Dark: "track artist"
                        color: "#ffffff"
                        font.bold: true
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, titleRow.available * 0.45)
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.episodeInfo ? root.episodeInfo.episode : root.m_mpv.mediaTitle
                        textFormat: Text.PlainText
                        // Gallery Dark: "extra info"
                        color: "#c8c8c8"
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth,
                                        titleRow.available - (showLabel.visible ? showLabel.width + titleRow.spacing : 0))
                    }
                }

                Row {
                    id: rightButtons

                    anchors.right: parent.right
                    spacing: Tuning.values.barButtonGap

                    // playback speed: shows the current speed, a click opens the list of speeds above it
                    Item {
                        id: speedButton

                        readonly property var speeds: [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

                        // 1 -> "1×", 1.25 -> "1.25×", 1.1 (from the [ and ] keys) -> "1.1×"
                        function label(speed: real) : string {
                            return "%1×".arg(Number(speed.toFixed(2)))
                        }

                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(speedLabel.implicitWidth + Kirigami.Units.largeSpacing * 2, Tuning.values.speedBoxWidth)
                        height: speedLabel.implicitHeight + Kirigami.Units.smallSpacing * 2

                        Rectangle {
                            anchors.fill: parent
                            radius: Kirigami.Units.cornerRadius
                            // Gallery Dark: "menu highlight" on hover, "seek bar" outline
                            color: speedMouseArea.containsMouse || speedPopup.visible ? "#282828" : "transparent"
                            border.width: 1
                            border.color: "#505050"
                        }

                        Label {
                            id: speedLabel

                            anchors.centerIn: parent
                            text: speedButton.label(root.m_mpv.playbackSpeed)
                            color: speedMouseArea.containsMouse || speedPopup.visible ? "#ffffff" : "#e1e1e1"
                            font.pointSize: 9
                            font.bold: true
                        }

                        MouseArea {
                            id: speedMouseArea

                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: speedPopup.visible ? speedPopup.close() : speedPopup.open()
                        }

                        ToolTip.text: KI18n.i18nc("@info:tooltip", "Playback speed")
                        ToolTip.visible: speedMouseArea.containsMouse && !speedPopup.visible
                        ToolTip.delay: Kirigami.Units.toolTipDelay

                        Popup {
                            id: speedPopup

                            // right above the button
                            x: Math.round((speedButton.width - width) / 2)
                            y: -height - Kirigami.Units.smallSpacing
                            padding: Kirigami.Units.smallSpacing
                            // modal without dimming: a click outside only closes the list, it doesn't
                            // also reach the video (which would pause it) or another button
                            modal: true
                            dim: false
                            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                            focus: false

                            // Gallery Dark: "menu background"
                            background: Rectangle {
                                color: "#0f0f0f"
                                radius: Kirigami.Units.cornerRadius
                                border.width: 1
                                border.color: "#2d2d2d"
                            }

                            contentItem: Column {
                                spacing: 0

                                Repeater {
                                    model: speedButton.speeds

                                    Rectangle {
                                        id: speedItem

                                        required property real modelData
                                        readonly property bool current: Math.abs(root.m_mpv.playbackSpeed - modelData) < 0.005

                                        width: Kirigami.Units.gridUnit * 5
                                        height: speedItemLabel.implicitHeight + Kirigami.Units.smallSpacing * 2
                                        radius: Kirigami.Units.cornerRadius
                                        // Gallery Dark: "menu highlight"
                                        color: speedItemMouseArea.containsMouse ? "#282828" : "transparent"

                                        // the tick of the current speed
                                        Label {
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: Kirigami.Units.smallSpacing * 2
                                            text: "✓"
                                            color: "#ffffff"
                                            visible: speedItem.current
                                        }

                                        Label {
                                            id: speedItemLabel

                                            anchors.verticalCenter: parent.verticalCenter
                                            x: Kirigami.Units.gridUnit * 1.6
                                            text: speedButton.label(speedItem.modelData)
                                            // Gallery Dark: "menu text"
                                            color: speedItem.current || speedItemMouseArea.containsMouse ? "#ffffff" : "#e6e6e6"
                                            font.bold: speedItem.current
                                        }

                                        MouseArea {
                                            id: speedItemMouseArea

                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                root.m_mpv.setPlaybackSpeed(speedItem.modelData)
                                                speedPopup.close()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        width: Kirigami.Units.smallSpacing
                        height: 1
                    }

                    PlayBarButton {
                        kind: root.m_mpv.mute || root.m_mpv.volume === 0 ? "muted" : "volume"
                        iconSize: root.buttonSize
                        toolTipText: HarunaApp.actions.muteAction.text
                        onClicked: HarunaApp.actions.muteAction.trigger()
                    }

                    VolumeSlider {
                        id: volumeSlider

                        m_mpv: root.m_mpv
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.isSmallSize ? 70 : 120
                    }

                    Item {
                        width: Kirigami.Units.smallSpacing
                        height: 1
                    }

                    PlayBarButton {
                        kind: (root.Window.window as Main).isFullScreen() ? "restore" : "fullscreen"
                        iconSize: root.buttonSize
                        toolTipText: HarunaApp.actions.toggleFullscreenAction.text
                        onClicked: HarunaApp.actions.toggleFullscreenAction.trigger()
                    }
                }
            }
        }

        function setState() : void {
            if (root.isFloating) {
                floatingState()
            } else {
                staticState()
            }
        }

        function floatingState() {
            if (GeneralSettings.floatingFooterTrigger === "EveryMouseMovement") {
                hideFooterTimer.stop()
                root.footerState = "visible"
                if (root.m_mpv.mouseY < root.m_mpv.height - footer.height * 2) {
                    hideFooterTimer.restart()
                }
            } else {
                if (root.m_mpv.mouseY > root.m_mpv.height - footer.height * 2) {
                    const mainWindow = root.Window.window as Main
                    if (mainWindow.containsMouse) {
                        hideFooterTimer.stop()
                        root.footerState = "visible"
                    }
                } else {
                    hideFooterTimer.start()
                }
            }
        }

        // Always there in a window. In full screen it is hidden and only shown while the mouse is
        // where the bar sits: within the bar's own height from the bottom edge (Haruna's original
        // rule used twice that), or over the bar once it is up.
        function staticState() {
            const mainWindow = Window.window as Main
            const overBar = root.m_mpv.mouseY > root.m_mpv.height - footer.height || footerHover.hovered
            // the list of speeds is part of the bar: the bar stays while it is open
            if (!mainWindow.isFullScreen() || (overBar && mainWindow.containsMouse) || speedPopup.visible) {
                root.footerState = "visible"
            } else {
                root.footerState = "hidden"
            }
        }

        states: [
            State {
                name: "hidden"
                PropertyChanges {
                    footer.y: root.height
                    footer.visible: false
                }
            },
            State {
                name : "visible"
                PropertyChanges {
                    footer.y: 0
                    footer.visible: true
                }
            }
        ]

        transitions: [
            Transition {
                from: "visible"
                to: "hidden"

                SequentialAnimation {
                    ParallelAnimation {
                        NumberAnimation {
                            target: footer
                            property: "y"
                            duration: Kirigami.Units.shortDuration
                            easing.type: Easing.Linear
                        }
                    }
                    PropertyAction {
                        target: footer
                        property: "visible"
                        value: false
                    }
                }
            },
            Transition {
                from: "hidden"
                to: "visible"

                SequentialAnimation {
                    PropertyAction {
                        target: footer
                        property: "visible"
                        value: true
                    }
                    ParallelAnimation {
                        NumberAnimation {
                            target: footer
                            property: "y"
                            duration: Kirigami.Units.shortDuration
                            easing.type: Easing.Linear
                        }
                    }
                }
            }
        ]
    }
}
