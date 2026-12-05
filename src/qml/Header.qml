/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQml

import org.kde.ki18n
import org.kde.kirigami as Kirigami

import org.kde.haruna
import org.kde.haruna.library
import org.kde.haruna.settings

ToolBar {
    id: root

    required property MpvVideo m_mpv
    required property MenuBarLoader m_menuBarLoader

    property bool isSmallSize: width < 600
    property int buttonSize: isSmallSize ? Kirigami.Units.iconSizes.small : Kirigami.Units.iconSizes.smallMedium

    position: ToolBar.Header
    state: {
        const mainWindow = Window.window as Main
        // The header only has the Back button now (and the menu button when the menu bar is
        // hidden): with neither to show, e.g. in the library, an empty bar would be left over.
        const hasContent = !mainWindow.libraryOpen || !root.m_menuBarLoader.visible
        if (!mainWindow.isFullScreen() && GeneralSettings.showHeader && hasContent) {
            return "visible"
        } else {
            return "hidden"
        }
    }

    onVisibleChanged: {
        const mainWindow = Window.window as Main
        mainWindow.resizeWindow()
    }

    RowLayout {
        id: headerRow

        width: parent.width

        ToolButton {
            text: (root.Window.window as Main).libraryBackText
            icon.name: "go-previous"
            icon.width: Tuning.values.backButtonSize
            icon.height: Tuning.values.backButtonSize
            // the style's own padding until it is changed in the tuning panel
            padding: Tuning.isSet("backButtonPadding") ? Tuning.values.backButtonPadding : undefined
            focusPolicy: Qt.NoFocus
            visible: !(root.Window.window as Main).libraryOpen
            display: root.isSmallSize ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon

            // a single click, like the library's Back buttons
            onClicked: (root.Window.window as Main).backFromPlayer()
        }

        HamburgerMenu {
            m_mpv: root.m_mpv
            m_menuBarLoader: root.m_menuBarLoader

            position: HamburgerMenu.Position.Header
            visible: !root.m_menuBarLoader.visible || root.m_menuBarLoader.isShowAnimationRunning

            icon.width: root.buttonSize
            icon.height: root.buttonSize
        }

        Item {
            id: eleganceAnchor

            implicitWidth: 0
            implicitHeight: 1

            EleganceButton {
                id: eleganceMeasure

                visible: false
            }
        }

        // (in the library, its own bar has this button: this one is where that one is on the
        // library's first page, as far as there is room)
        EleganceButton {
            readonly property real room: headerRow.width - eleganceAnchor.x - headerRow.spacing

            visible: !(root.Window.window as Main).libraryOpen
            compact: room < eleganceMeasure.implicitWidth + Kirigami.Units.largeSpacing
            Layout.leftMargin: Math.max(0, Math.min((root.Window.window as Main).eleganceSpotX - eleganceAnchor.x - headerRow.spacing,
                                                    room - implicitWidth))
            onClicked: (root.Window.window as Main).openEleganceFromPlayer()
        }

        Item {
            Layout.fillWidth: true
        }
    }


    states: [
        State {
            name: "hidden"
            PropertyChanges {
                root.height: 0
                root.opacity: 0
                root.visible: false
            }
        },
        State {
            name : "visible"
            PropertyChanges {
                root.height: root.implicitHeight
                root.opacity: 1
                root.visible: true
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
                        target: root
                        property: "opacity"
                        duration: Kirigami.Units.veryShortDuration
                        easing.type: Easing.Linear
                    }
                    NumberAnimation {
                        target: root
                        property: "height"
                        duration: Kirigami.Units.veryShortDuration
                        easing.type: Easing.Linear
                    }
                }
                PropertyAction {
                    target: root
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
                    target: root
                    property: "visible"
                    value: true
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: root
                        property: "height"
                        duration: Kirigami.Units.veryShortDuration
                        easing.type: Easing.Linear
                    }
                    NumberAnimation {
                        target: root
                        property: "opacity"
                        duration: Kirigami.Units.veryShortDuration
                        easing.type: Easing.Linear
                    }
                }
            }
        }
    ]
}
