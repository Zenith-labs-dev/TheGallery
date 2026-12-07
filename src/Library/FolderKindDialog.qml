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

// A folder was added to the library and neither its name nor what is in it says whether it
// holds shows or movies: this asks. Nothing is added before one of the two is chosen.
Dialog {
    id: root

    // who asked for the folder ("library", "settings"): only their question is shown here
    required property string asker
    property string path: ""

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent ? parent.width - Kirigami.Units.gridUnit * 2 : implicitWidth, Kirigami.Units.gridUnit * 28)
    modal: true
    title: "Shows or movies?"
    closePolicy: Popup.CloseOnEscape

    Connections {
        target: Libraries
        function onKindNeeded(path, name, asker) {
            if (asker === root.asker) {
                root.path = path
                nameField.text = name
                root.open()
            }
        }
    }

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Label {
            text: "The Gallery can't tell what is in this folder:\n%1".arg(root.path)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }

        Label {
            text: "Shows: one folder per show, with its episodes or season folders in it.\nMovies: single video files, loose or sorted into folders."
            wrapMode: Text.Wrap
            opacity: 0.7
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true

            Label {
                text: "Name on its card:"
            }

            TextField {
                id: nameField

                Layout.fillWidth: true
            }
        }
    }

    footer: DialogButtonBox {
        Button {
            text: "Shows"
            DialogButtonBox.buttonRole: DialogButtonBox.ActionRole
            onClicked: {
                Libraries.addFolderAs(root.path, nameField.text, false)
                root.close()
            }
        }

        Button {
            text: "Movies"
            DialogButtonBox.buttonRole: DialogButtonBox.ActionRole
            onClicked: {
                Libraries.addFolderAs(root.path, nameField.text, true)
                root.close()
            }
        }

        Button {
            text: "Cancel"
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            onClicked: root.close()
        }
    }
}
