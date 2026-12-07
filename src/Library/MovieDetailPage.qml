/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.kde.haruna.settings

// A movie's own page, opened from its poster: the poster large on the left, next to it what
// the movie is (year, runtime, genres, a short description), the button to play it and its
// main cast. Behind it the poster again, blurred and darkened.
// What is not known yet is filled in when it comes in (see MovieInfo).
Item {
    id: root

    // the file's path (what its poster and its information are kept under)
    required property string path
    required property string name
    // from the file's name, "" when it has none
    required property string fileYear
    required property string poster
    // how much of it was watched (0 to 1) and where playback stopped, in seconds
    property real progress: 0
    property real position: 0

    // (read again whenever something came in)
    readonly property int revision: MovieInfo.revision
    readonly property var info: root.revision >= 0 && root.path !== "" ? MovieInfo.infoFor(root.path) : ({})
    // the year it came out when that was looked up, else the one in the file's name
    readonly property string year: (root.info.year ?? "") !== "" ? root.info.year : root.fileYear
    // what the sources say, else how long the file is
    readonly property int minutes: (root.info.runtime ?? 0) > 0 ? root.info.runtime
                                   : Math.round((root.info.seconds ?? 0) / 60)
    readonly property var genres: root.info.genres ?? []
    readonly property var cast: root.info.cast ?? []
    readonly property string description: root.info.description ?? ""
    readonly property bool started: root.position > 5 && root.progress > 0 && root.progress < 1
    readonly property color accent: "#5ad2d2"

    signal playRequested()
    signal playFromStartRequested()
    signal contextMenuRequested()
    signal backRequested()

    function clock(seconds: real) : string {
        const whole = Math.max(0, Math.floor(seconds))
        const h = Math.floor(whole / 3600)
        const m = Math.floor((whole % 3600) / 60)
        const s = whole % 60
        const two = n => n < 10 ? "0" + n : "" + n
        return h > 0 ? "%1:%2:%3".arg(h).arg(two(m)).arg(two(s)) : "%1:%2".arg(m).arg(two(s))
    }

    function runtimeText(minutes: int) : string {
        if (minutes <= 0) {
            return ""
        }
        const h = Math.floor(minutes / 60)
        const m = minutes % 60
        return h > 0 ? (m > 0 ? "%1 h %2 min".arg(h).arg(m) : "%1 h".arg(h)) : "%1 min".arg(m)
    }

    // only ever a web page, and only when clicked
    function openLink(link: string) : void {
        if (link.startsWith("https://")) {
            Qt.openUrlExternally(link)
        }
    }

    // ---- behind it: the poster, blurred and darkened, over the backdrop ----
    Item {
        anchors.fill: parent
        clip: true

        // (the grid the page was opened from does not show through)
        Rectangle {
            anchors.fill: parent
            color: "#0b0b0c"
            opacity: wash.status === Image.Ready ? 1 : 0.94
        }

        Image {
            id: wash

            anchors.fill: parent
            source: root.poster
            sourceSize.width: 320
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }

        MultiEffect {
            anchors.fill: parent
            // (a little larger than the page, so the blur has no light edge)
            anchors.margins: -48
            source: wash
            visible: wash.status === Image.Ready
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            saturation: -0.15
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.62) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.82) }
            }
        }
    }

    // nothing under the page gets the mouse; a right-click anywhere is the movie's menu
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                root.contextMenuRequested()
            } else if (mouse.button === Qt.BackButton) {
                root.backRequested()
            }
        }
    }

    RowLayout {
        id: content

        readonly property real margin: Math.max(Kirigami.Units.gridUnit * 1.5, Math.min(root.width * 0.05, Kirigami.Units.gridUnit * 5))

        anchors.fill: parent
        anchors.margins: margin
        spacing: content.margin

        // ---- the poster, with how far it was watched under it ----
        ColumnLayout {
            Layout.alignment: Qt.AlignVCenter
            Layout.fillWidth: false
            spacing: Kirigami.Units.largeSpacing

            Kirigami.ShadowedImage {
                id: posterFrame

                // as tall as the page allows, never wider than a third of it
                readonly property real fitHeight: Math.min(content.height - Kirigami.Units.gridUnit * 1.5,
                                                           root.width * 0.34 * 1.5, Kirigami.Units.gridUnit * 34)

                Layout.preferredHeight: Math.round(fitHeight)
                Layout.preferredWidth: Math.round(fitHeight / 1.5)
                radius: 8
                color: "#121212"
                border.width: 1
                border.color: "#3c3c3c"
                shadow.size: 28
                shadow.yOffset: 6
                shadow.color: Qt.rgba(0, 0, 0, 0.8)
                source: root.poster
                sourceSize.width: 900
                asynchronous: true
                fillMode: Image.PreserveAspectCrop

                Label {
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing
                    visible: posterFrame.status !== Image.Ready
                    z: 1
                    text: root.name
                    textFormat: Text.PlainText
                    color: "#c8c8c8"
                    font.bold: true
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.6
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap
                }
            }

            Rectangle {
                Layout.preferredWidth: posterFrame.Layout.preferredWidth
                Layout.preferredHeight: 5
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.14)
                // (the room is kept, so the poster does not move when it is there)
                opacity: root.progress > 0 ? 1 : 0

                Rectangle {
                    width: Math.max(parent.height, Math.round(parent.width * root.progress))
                    height: parent.height
                    radius: parent.radius
                    color: root.accent
                }
            }
        }

        // ---- what it is ----
        Flickable {
            id: details

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.alignment: Qt.AlignVCenter
            contentWidth: width
            contentHeight: column.implicitHeight
            // in the middle while it fits, else from the top and it scrolls
            topMargin: Math.max(0, Math.round((height - contentHeight) / 2))
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ScrollBar.vertical: ScrollBar {
                policy: details.contentHeight > details.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            }

            ColumnLayout {
                id: column

                // (room for the scroll bar)
                width: Math.min(details.width - Kirigami.Units.gridUnit * 1.5, Kirigami.Units.gridUnit * 46)
                spacing: Kirigami.Units.largeSpacing

                Label {
                    text: root.name
                    textFormat: Text.PlainText
                    color: "#ffffff"
                    font.bold: true
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 2.6
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                // 1998  ·  1 h 58 min  ·  Comedy, Drama
                Label {
                    readonly property var parts: [root.year, root.runtimeText(root.minutes), root.genres.join(", ")].filter(part => part !== "")

                    visible: parts.length > 0
                    text: parts.join("   ·   ")
                    textFormat: Text.PlainText
                    color: "#c4c7c9"
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.25
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }

                Label {
                    visible: root.description !== ""
                    text: root.description
                    textFormat: Text.PlainText
                    color: "#e2e4e5"
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                    lineHeight: 1.25
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.smallSpacing
                }

                // Text from Wikipedia is under CC BY-SA: it names its source and links to the
                // movie's article. Only for a description that came from there.
                Label {
                    id: wikipediaLink

                    readonly property string page: root.info.page ?? ""

                    visible: root.description !== "" && root.info.source === "Wikipedia" && page.startsWith("https://")
                    text: "from Wikipedia"
                    textFormat: Text.PlainText
                    color: "#e2e4e5"
                    opacity: wikipediaHover.hovered ? 0.85 : 0.45
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                    font.underline: wikipediaHover.hovered
                    Accessible.role: Accessible.Link
                    Accessible.name: "From Wikipedia: open this movie's article in the web browser"

                    HoverHandler {
                        id: wikipediaHover

                        cursorShape: Qt.PointingHandCursor
                    }

                    TapHandler {
                        onTapped: root.openLink(wikipediaLink.page)
                    }

                    ToolTip.text: "Open this movie's Wikipedia article in the web browser"
                    ToolTip.visible: wikipediaHover.hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                }

                RowLayout {
                    visible: root.info.state === "loading" && root.description === ""
                    spacing: Kirigami.Units.smallSpacing

                    BusyIndicator {
                        running: parent.visible
                        implicitWidth: Kirigami.Units.gridUnit * 1.4
                        implicitHeight: Kirigami.Units.gridUnit * 1.4
                    }

                    Label {
                        text: "Looking it up…"
                        color: "#9a9d9f"
                    }
                }

                // ---- play ----
                RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    Layout.topMargin: Kirigami.Units.largeSpacing

                    Button {
                        id: playButton

                        text: root.started ? "Resume from %1".arg(root.clock(root.position)) : "Play"
                        icon.name: "media-playback-start"
                        icon.color: "#0b1414"
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.35
                        leftPadding: Kirigami.Units.gridUnit * 1.4
                        rightPadding: Kirigami.Units.gridUnit * 1.6
                        topPadding: Kirigami.Units.largeSpacing * 1.3
                        bottomPadding: Kirigami.Units.largeSpacing * 1.3
                        onClicked: root.playRequested()

                        contentItem: RowLayout {
                            spacing: Kirigami.Units.smallSpacing * 2

                            Kirigami.Icon {
                                source: "media-playback-start"
                                color: "#0b1414"
                                isMask: true
                                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                                implicitHeight: Kirigami.Units.iconSizes.smallMedium
                            }

                            Label {
                                text: playButton.text
                                color: "#0b1414"
                                font: playButton.font
                            }
                        }

                        background: Rectangle {
                            radius: 6
                            color: playButton.down ? Qt.darker(root.accent, 1.25)
                                                   : (playButton.hovered ? Qt.lighter(root.accent, 1.15) : root.accent)
                            border.width: playButton.activeFocus ? 2 : 0
                            border.color: "#ffffff"
                        }
                    }

                    Button {
                        visible: root.started
                        text: "Play from start"
                        icon.name: "media-skip-backward"
                        onClicked: root.playFromStartRequested()
                    }

                    Button {
                        visible: (root.info.imdb ?? "") !== ""
                        text: "IMDb"
                        icon.name: "internet-services"
                        flat: true
                        onClicked: root.openLink(root.info.imdb)

                        ToolTip.text: "Open this movie's IMDb page in the web browser"
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }

                // ---- cast: folds away under its heading (remembered, for every movie) ----
                Item {
                    id: castHeading

                    visible: root.cast.length > 0
                    implicitWidth: headingRow.implicitWidth
                    implicitHeight: headingRow.implicitHeight
                    Layout.topMargin: Kirigami.Units.gridUnit

                    Row {
                        id: headingRow

                        spacing: Kirigami.Units.smallSpacing

                        // points down when the cast is open, right when it is folded
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Kirigami.Units.iconSizes.small
                            height: Kirigami.Units.iconSizes.small
                            source: "arrow-right"
                            isMask: true
                            color: headingMouse.containsMouse ? "#ffffff" : "#c4c7c9"
                            rotation: LibrarySettings.movieCastFolded ? 0 : 90

                            Behavior on rotation {
                                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                            }
                        }

                        Label {
                            text: "Cast"
                            color: headingMouse.containsMouse || !LibrarySettings.movieCastFolded ? "#ffffff" : "#c4c7c9"
                            font.bold: true
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
                        }
                    }

                    MouseArea {
                        id: headingMouse

                        anchors.fill: parent
                        anchors.margins: -Kirigami.Units.smallSpacing
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton
                        onClicked: {
                            LibrarySettings.movieCastFolded = !LibrarySettings.movieCastFolded
                            LibrarySettings.save()
                        }
                    }
                }

                // The room of the cast is kept when it is folded, so nothing else on the page
                // moves; the row wipes upwards to its heading inside it while it fades away.
                Item {
                    visible: root.cast.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: castRow.implicitHeight

                    Item {
                        id: castSlide

                        width: parent.width
                        height: LibrarySettings.movieCastFolded ? 0 : castRow.implicitHeight
                        opacity: LibrarySettings.movieCastFolded ? 0 : 1
                        visible: height > 0
                        clip: true

                        // (a movie that opens folded is folded at once: only a click is animated)
                        Behavior on height {
                            enabled: root.visible
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }
                        Behavior on opacity {
                            enabled: root.visible
                            NumberAnimation { duration: 200 }
                        }

                Flow {
                    id: castRow

                    readonly property real photoSize: Kirigami.Units.gridUnit * 4.2
                    readonly property real cellWidth: Kirigami.Units.gridUnit * 6.4

                    width: parent.width
                    spacing: Kirigami.Units.largeSpacing

                    Repeater {
                        model: root.cast

                        Item {
                            id: member

                            required property var modelData

                            width: castRow.cellWidth
                            height: memberColumn.implicitHeight

                            Column {
                                id: memberColumn

                                width: parent.width
                                spacing: Kirigami.Units.smallSpacing

                                // the round photo (their initials until there is one)
                                Item {
                                    width: castRow.photoSize
                                    height: castRow.photoSize
                                    anchors.horizontalCenter: parent.horizontalCenter

                                    Rectangle {
                                        id: disc

                                        anchors.fill: parent
                                        radius: width / 2
                                        color: "#1d2224"

                                        Label {
                                            anchors.centerIn: parent
                                            visible: photo.status !== Image.Ready
                                            text: member.modelData.name.split(/\s+/).map(word => word.charAt(0)).slice(0, 2).join("").toUpperCase()
                                            color: "#8d9294"
                                            font.bold: true
                                            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.4
                                        }
                                    }

                                    Image {
                                        id: photo

                                        anchors.fill: parent
                                        source: member.modelData.photo
                                        sourceSize.width: 240
                                        // (faces are in the upper part of a portrait)
                                        fillMode: Image.PreserveAspectCrop
                                        verticalAlignment: Image.AlignTop
                                        asynchronous: true
                                        visible: false
                                    }

                                    Rectangle {
                                        id: roundMask

                                        anchors.fill: parent
                                        radius: width / 2
                                        visible: false
                                        layer.enabled: true
                                    }

                                    MultiEffect {
                                        anchors.fill: parent
                                        source: photo
                                        visible: photo.status === Image.Ready
                                        maskEnabled: true
                                        maskSource: roundMask
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: width / 2
                                        color: "transparent"
                                        border.width: memberMouse.containsMouse ? 2 : 1
                                        border.color: memberMouse.containsMouse ? "#ffffff" : "#3c3c3c"
                                    }
                                }

                                Label {
                                    width: parent.width
                                    text: member.modelData.name
                                    textFormat: Text.PlainText
                                    color: memberMouse.containsMouse ? "#ffffff" : "#e2e4e5"
                                    font.bold: true
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }

                                Label {
                                    width: parent.width
                                    visible: text !== ""
                                    text: member.modelData.character
                                    textFormat: Text.PlainText
                                    color: "#9a9d9f"
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: memberMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton
                                onClicked: root.openLink(member.modelData.link)

                                ToolTip.text: member.modelData.link.indexOf("imdb.com") >= 0
                                              ? "Open %1's IMDb page in the web browser".arg(member.modelData.name)
                                              : "Open %1's page in the web browser".arg(member.modelData.name)
                                ToolTip.visible: containsMouse
                                ToolTip.delay: Kirigami.Units.toolTipDelay
                            }
                        }
                    }
                }
                    }
                }
            }
        }
    }
}
