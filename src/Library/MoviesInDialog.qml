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

// "Getting your movies in": what is needed to turn discs into files the library can show.
// Nothing here is done by the app: it only points to a drive and to MakeMKV's own website.
Dialog {
    id: root

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent ? parent.width - Kirigami.Units.gridUnit * 2 : implicitWidth, Kirigami.Units.gridUnit * 30)
    modal: true
    title: "Getting your movies in"
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Label {
            text: "The Gallery plays files you own. To add movies from your discs, you need a computer drive that reads them and a program to save them as files."
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Button {
            text: "Get a Blu-ray drive"
            icon.name: "media-optical"
            onClicked: Shop.open(Shop.bluRayDrive)

            ToolTip.text: "Opens in the web browser:\n%1".arg(Shop.bluRayDrive)
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        // (only with a tag is that link an Associate's)
        Label {
            visible: Shop.tag !== ""
            text: Shop.disclosure
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            opacity: 0.6
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        Label {
            text: "The usual free program for saving a disc as a file is MakeMKV. Its website has the download and its own guide."
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Button {
            text: "MakeMKV's website"
            icon.name: "internet-services"
            onClicked: Shop.open(Shop.makeMkv)

            ToolTip.text: "Opens in the web browser:\n%1".arg(Shop.makeMkv)
            ToolTip.visible: hovered
            ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        Label {
            text: "Once the files are saved, put them in a folder and use “Add Folder…”."
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }

    footer: DialogButtonBox {
        Button {
            text: "Close"
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
        }
    }
}
