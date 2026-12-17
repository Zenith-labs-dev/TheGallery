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

import org.kde.kirigami as Kirigami
import org.kde.kirigami.dialogs as KDialogs

// "Getting your shows & movies in": what is needed to turn discs into files the library can show.
// Nothing here is done by the app: it only points to a drive and to MakeMKV's own website.
Dialog {
    id: root

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent ? parent.width - Kirigami.Units.gridUnit * 2 : implicitWidth, Kirigami.Units.gridUnit * 30)
    modal: true
    title: "Getting your shows & movies in"
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    // a thin line between the title and the boxes
    readonly property bool titleDivider: true
    // (the outline of the steps, quieter)
    readonly property color titleDividerColor: Qt.alpha("#B8BCC2", 0.6)

    // the room inside a box, and inside a step's outline (with the line itself)
    readonly property int sectionPadding: 14
    readonly property int stepBoxRoom: stepBox ? 10 : 0

    // the style's own title, its "G" starting 4 px inside the left edge of the boxes and the line
    // (3: there is 1 px of empty room before a "G")
    header: KDialogs.DialogHeader {
        dialog: root
        leftPadding: root.leftPadding + 3
    }
    // (the line is as far from the title as from the boxes)
    topPadding: titleDivider ? 0 : Kirigami.Units.gridUnit

    // how the steps' descriptions stand out (all false: plain, as the rest of the window):
    // a thin silver grey outline around the number and the words
    readonly property bool stepBox: true
    // a gold bar down their left edge
    readonly property bool stepAccent: false
    // a highlighter's stroke behind their words, line by line, and how much of it shows (0 to 1)
    readonly property bool stepHighlight: false
    readonly property real stepHighlightOpacity: 0.30
    readonly property color stepHighlightColor: "#D4A84B"

    // a section: its text (and its button) in a soft grey box, all of them the same
    component Section: Control {
        default property alias content: column.data

        // (each side by itself: the style has its own otherwise)
        leftPadding: root.sectionPadding
        rightPadding: root.sectionPadding
        topPadding: root.sectionPadding
        bottomPadding: root.sectionPadding
        Layout.fillWidth: true

        background: Rectangle {
            // (the text's colour, hardly there: a little lighter than the window)
            color: Qt.alpha(Kirigami.Theme.textColor, 0.08)
            radius: 8
        }
        contentItem: ColumnLayout {
            id: column

            spacing: Kirigami.Units.largeSpacing
        }
    }

    // a step's description with its number before it, a bit bigger, on the first line:
    // the lines below start under the first one's words, not under the number
    component Step: Label {
        id: step

        required property int number

        // the room for the outline and the gap inside it, on all four sides
        readonly property int boxRoom: root.stepBoxRoom
        // the room for the bar and the gap after it
        readonly property int barRoom: root.stepAccent ? stepBar.width + 9 : 0

        // (white where the theme's text is light; a dark text on a light window stays as it is)
        color: (root.stepBox || root.stepAccent || root.stepHighlight) && Kirigami.ColorUtils.brightnessForColor(Kirigami.Theme.textColor) === Kirigami.ColorUtils.Light
               ? "white" : Kirigami.Theme.textColor
        topPadding: boxRoom
        bottomPadding: boxRoom
        rightPadding: boxRoom
        leftPadding: boxRoom + barRoom + stepNumber.implicitWidth + Kirigami.Units.smallSpacing * 2
        wrapMode: Text.Wrap
        Layout.fillWidth: true

        // where each line of the words is, kept as they are laid out (again when they rewrap)
        property var lines: []

        onLineLaidOut: line => {
            if (line.number === 0) {
                step.lines = []
            }
            step.lines.push({ x: line.x, y: line.y, width: line.implicitWidth, height: line.height })
            highlighter.requestPaint()
        }

        // the highlighter: under the words (not the number), a stroke as long as each line
        Canvas {
            id: highlighter

            // (a little past the words at each side)
            readonly property int reach: 3
            // (room around the label for the strokes' ends)
            readonly property int edge: 6

            z: -1
            visible: root.stepHighlight
            opacity: root.stepHighlightOpacity
            x: step.leftPadding - edge
            y: step.topPadding
            width: step.width - step.leftPadding - step.rightPadding + edge * 2
            height: step.height - step.topPadding - step.bottomPadding
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            onPaint: {
                const context = getContext("2d")
                context.reset()
                context.fillStyle = root.stepHighlightColor
                step.lines.forEach((line, index) => {
                    const left = edge + line.x - reach
                    const right = edge + line.x + line.width + reach
                    // (a hair between two lines, so that each is a stroke of its own)
                    const top = line.y + 0.5
                    const bottom = line.y + line.height - 0.5
                    // the ends lean a little, every other line the other way, as a hand would
                    const lean = index % 2 ? -1 : 1
                    const round = 3
                    context.beginPath()
                    context.moveTo(left + lean + round, top)
                    context.lineTo(right + lean - round, top)
                    context.quadraticCurveTo(right + lean, top, right + lean * 0.5, top + round)
                    context.lineTo(right - lean * 0.5, bottom - round)
                    context.quadraticCurveTo(right - lean, bottom, right - lean - round, bottom)
                    context.lineTo(left - lean + round, bottom)
                    context.quadraticCurveTo(left - lean, bottom, left - lean * 0.5, bottom - round)
                    context.lineTo(left + lean * 0.5, top + round)
                    context.quadraticCurveTo(left + lean, top, left + lean + round, top)
                    context.fill()
                })
            }
        }

        Rectangle {
            id: stepOutline

            visible: root.stepBox
            anchors.fill: parent
            color: "transparent"
            radius: 6
            border.width: 2
            // (a light silver grey: clear on the grey box, dimmer than the words)
            border.color: "#B8BCC2"
        }

        Rectangle {
            id: stepBar

            visible: root.stepAccent
            x: step.boxRoom
            y: step.boxRoom
            width: 3
            height: parent.height - step.boxRoom * 2
            radius: width / 2
            // (the gold of the show page's arrows)
            color: "#E0B65A"
        }

        Label {
            id: stepNumber

            text: "%1.".arg(step.number)
            color: step.color
            font.pointSize: step.font.pointSize * 1.3
            anchors.left: parent.left
            anchors.leftMargin: step.boxRoom + step.barRoom
            anchors.baseline: parent.baseline
        }
    }

    // a button that opens a website: all of its words underlined, as a link
    component LinkButton: Button {
        id: link

        // (the style underlines what has an "&" before it: here every letter, not just the
        // keyboard one. Alt and that letter still work)
        readonly property string underlined: text.replace(/./g, "&$&")

        // (the style counts each "&" in the width: as wide as with just the keyboard letter's)
        Layout.preferredWidth: implicitWidth - Math.ceil(underlinedMetrics.advanceWidth - usualMetrics.advanceWidth)

        TextMetrics {
            id: underlinedMetrics

            font: link.font
            text: link.underlined
        }

        TextMetrics {
            id: usualMetrics

            font: link.font
            text: "&" + link.text
        }

        Binding {
            target: link.background
            property: "text"
            value: link.underlined
        }
    }

    // (in a small window the sections scroll, between the title and the bottom row)
    height: Math.min(implicitHeight, parent ? parent.height - Kirigami.Units.gridUnit * 2 : implicitHeight)

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Rectangle {
            visible: root.titleDivider
            color: root.titleDividerColor
            implicitHeight: 1
            Layout.fillWidth: true
            Layout.bottomMargin: 14 - Kirigami.Units.largeSpacing
        }

        ScrollView {
            id: scroll

            contentWidth: availableWidth
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                width: scroll.availableWidth
                spacing: Kirigami.Units.largeSpacing

                Section {
                    Step {
                        number: 1
                        text: "The Gallery plays files you own. To add movies from your discs, you need a computer drive that reads them and a program to save them as files."
                    }

                    LinkButton {
                        text: "Get a Blu-ray drive"
                        icon.name: "media-optical"
                        onClicked: Shop.open(Shop.bluRayDrive)

                        ToolTip.text: "Opens in the web browser:\n%1".arg(Shop.bluRayDrive)
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }

                Kirigami.Separator {
                    Layout.fillWidth: true
                }

                Section {
                    Step {
                        number: 2
                        text: "The usual free program for saving a disc as a file is MakeMKV. Its website has the download and its own guide."
                    }

                    LinkButton {
                        text: "MakeMKV's website"
                        // "opens in the browser": our own light one, as the style draws the theme's dark on a
                        // dark window; on a light window the theme's is the one to see
                        readonly property bool lightIcon: Kirigami.ColorUtils.brightnessForColor(Kirigami.Theme.textColor) === Kirigami.ColorUtils.Light

                        icon.name: lightIcon ? "" : "external-link-symbolic"
                        icon.source: lightIcon ? Qt.resolvedUrl("icons/open-in-browser.svg") : ""
                        onClicked: Shop.open(Shop.makeMkv)

                        ToolTip.text: "Opens in the web browser:\n%1".arg(Shop.makeMkv)
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }

                Kirigami.Separator {
                    Layout.fillWidth: true
                }

                Section {
                    Step {
                        number: 3
                        text: "Once the files are saved, put them in a folder on your drive and use Add folder."
                    }
                }
            }
        }
    }

    footer: Item {
        implicitWidth: buttons.implicitWidth
        implicitHeight: Math.max(buttons.implicitHeight, disclosure.visible ? disclosure.implicitHeight + disclosure.anchors.bottomMargin : 0)

        DialogButtonBox {
            id: buttons

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            onRejected: root.reject()

            Button {
                id: closeButton

                text: "Close"
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            }
        }

        // Near the window's bottom edge, beside the button, under the left edge of the boxes
        // (only with a tag is the link to the drive an Associate's; always in view, plain to read)
        Label {
            id: disclosure

            visible: Shop.tag !== ""
            text: Shop.disclosure
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            font.italic: true
            wrapMode: Text.Wrap
            anchors.left: parent.left
            anchors.leftMargin: root.leftPadding
            anchors.right: parent.right
            anchors.rightMargin: closeButton.width + Kirigami.Units.largeSpacing * 2
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
        }
    }
}
