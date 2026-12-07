/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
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
import org.kde.haruna.utilities

// "Mark intro…" / "Mark credits…": while the episode plays, mark where its intro starts and
// ends, or where its credits start (buttons or the I key). Saved for the whole season.
Rectangle {
    id: root

    required property MpvVideo m_mpv

    // the episode being marked, empty when not marking
    property string episode: ""
    // "intro": a start and an end are marked; "credits": only where they start
    property string mode: "intro"
    property real introStart: -1
    property real introEnd: -1
    readonly property bool active: episode !== ""

    // end is -1 for credits
    signal saved(string episode, string mode, real start, real end)

    function begin(episode: string, mode: string) : void {
        root.introStart = -1
        root.introEnd = -1
        root.mode = mode
        root.episode = episode
    }

    function cancel() : void {
        root.episode = ""
    }

    // first press: the start, second press: the end
    function markNow() : void {
        const position = root.m_mpv.position
        if (root.mode === "credits") {
            // every press moves the start of the credits to now
            root.introStart = position
            return
        }
        if (root.introStart < 0 || (root.introEnd >= 0 && position < root.introStart)) {
            root.introStart = position
            root.introEnd = -1
        } else if (position > root.introStart + 3) {
            root.introEnd = position
        }
    }

    visible: active
    width: layout.implicitWidth + Kirigami.Units.gridUnit * 2
    height: layout.implicitHeight + Kirigami.Units.gridUnit
    radius: Kirigami.Units.cornerRadius
    // Gallery Dark panel
    color: Qt.alpha("#0f0f0f", 0.92)
    border.width: 1
    border.color: "#787878"

    Shortcut {
        sequence: "I"
        enabled: root.active
        context: Qt.ApplicationShortcut
        onActivated: root.markNow()
    }

    ColumnLayout {
        id: layout

        anchors.centerIn: parent
        spacing: Kirigami.Units.smallSpacing

        Label {
            text: root.mode === "credits"
                  ? KI18n.i18nc("@info", "Mark the credits: press I (or the button) when the credits start.")
                  : KI18n.i18nc("@info", "Mark the intro: press I (or the button) when it starts, and again when it ends.")
            color: "#ffffff"
            font.bold: true
            Layout.alignment: Qt.AlignHCenter
        }

        Label {
            text: {
                const start = root.introStart >= 0 ? MiscUtils.formatTime(root.introStart) : "–"
                if (root.mode === "credits") {
                    return KI18n.i18nc("@info %1 is a time", "Credits start: %1", start)
                }
                const end = root.introEnd >= 0 ? MiscUtils.formatTime(root.introEnd) : "–"
                return KI18n.i18nc("@info %1 and %2 are times", "Start: %1    End: %2", start, end)
            }
            color: "#c8c8c8"
            Layout.alignment: Qt.AlignHCenter
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Layout.alignment: Qt.AlignHCenter

            Button {
                text: root.mode === "credits"
                      ? KI18n.i18nc("@action:button", "Credits start here")
                      : root.introStart < 0 || root.introEnd >= 0
                        ? KI18n.i18nc("@action:button", "Intro starts here")
                        : KI18n.i18nc("@action:button", "Intro ends here")
                focusPolicy: Qt.NoFocus
                onClicked: root.markNow()
            }

            Button {
                text: KI18n.i18nc("@action:button", "Save for the season")
                focusPolicy: Qt.NoFocus
                enabled: root.mode === "credits"
                         ? root.introStart >= 0
                         : root.introStart >= 0 && root.introEnd > root.introStart
                onClicked: {
                    root.saved(root.episode, root.mode, root.introStart, root.mode === "credits" ? -1 : root.introEnd)
                    root.episode = ""
                }
            }

            Button {
                text: KI18n.i18nc("@action:button", "Cancel")
                focusPolicy: Qt.NoFocus
                onClicked: root.cancel()
            }
        }
    }
}
