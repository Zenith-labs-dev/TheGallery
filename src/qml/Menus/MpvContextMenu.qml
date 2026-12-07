/*
 * SPDX-FileCopyrightText: 2022 George Florea Bănuș <georgefb899@gmail.com>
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

// The right-click menu of the video, after VLC's (modules/gui/qt/menus.cpp), slimmed down:
// Audio (the tracks), Video (aspect ratio, crop), Subtitle (the tracks, Off).
Loader {
    id: root

    required property MpvVideo m_mpv

    // how wide the list of the tracks in model will be (check box, text, paddings)
    function trackMenuWidth(model: var) : real {
        let widest = 0
        for (let row = 0; row < model.rowCount; row++) {
            const text = model.data(model.index(row, 0), TracksModel.TextRole) ?? ""
            widest = Math.max(widest, fontMetrics.advanceWidth(text))
        }
        return Math.max(Kirigami.Units.gridUnit * 10, Math.min(root.maximumTrackMenuWidth, widest + Kirigami.Units.gridUnit * 5))
    }

    FontMetrics {
        id: fontMetrics

        font: Kirigami.Theme.defaultFont
    }
    // room kept for menus that don't know their width yet; a little more than they turn out to need
    readonly property int usualMenuWidth: Kirigami.Units.gridUnit * 13
    readonly property int usualSubMenuWidth: Kirigami.Units.gridUnit * 16
    // a track list is at most this wide, longer names are cut
    readonly property int maximumTrackMenuWidth: Kirigami.Units.gridUnit * 24

    // the choices made in the Aspect Ratio and Crop sub menus, they stay until changed
    property string aspectRatio: ""
    property string cropRatio: ""

    function open() : void {
        if (!root.active) {
            root.active = true
            root.loaded.connect(function() {
                root.open()
            })
            return
        }

        const contextMenu = root.item as Menu
        const position = root.menuPosition(contextMenu)
        contextMenu.popup(position.x, position.y)
    }

    function close() : void {
        root.active = false
    }

    // Where the menu opens: at the mouse, but moved left as far as needed for its sub menus
    // (two levels of them) to open to the right of it, each touching its parent's right edge.
    // A sub menu that doesn't fit there is flipped over to the left by Qt, on top of the menus
    // before it; with the room reserved here that only happens when the window is too narrow
    // for the whole cascade.
    function menuPosition(menu: Menu) : point {
        const mouse = root.parent.mapFromItem(root.m_mpv, root.m_mpv.mouseX, root.m_mpv.mouseY)
        const window = root.Window.window
        const margin = Kirigami.Units.smallSpacing
        const widestSubMenu = function(parentMenu) {
            let widest = 0
            for (let i = 0; i < parentMenu.count; i++) {
                const subMenu = parentMenu.menuAt(i)
                if (subMenu) {
                    // a track list has the fixed width worked out from its texts; an ordinary sub menu
                    // may not know its width before it was shown, so room for a usual one is kept
                    const width = subMenu.model !== undefined
                                ? root.trackMenuWidth(subMenu.model)
                                : Math.max(subMenu.width, subMenu.implicitWidth, root.usualSubMenuWidth)
                    widest = Math.max(widest, width + widestSubMenu(subMenu))
                }
            }
            return widest
        }
        // the menu itself doesn't know its width before it was shown either
        const cascadeWidth = Math.max(menu.width, menu.implicitWidth, root.usualMenuWidth) + widestSubMenu(menu)
        const x = Math.max(margin, Math.min(mouse.x, window.width - cascadeWidth - margin))
        return Qt.point(x, mouse.y)
    }

    // "" is the video's own shape
    function setAspectRatio(ratio: string) : void {
        root.aspectRatio = ratio
        root.m_mpv.setProperty("video-aspect-override", ratio === "" ? "-1" : ratio)
    }

    // cuts the picture to ratio around its centre, "" is the whole picture
    function setCropRatio(ratio: string) : void {
        root.cropRatio = ratio
        const width = root.m_mpv.getProperty("width")
        const height = root.m_mpv.getProperty("height")
        if (ratio === "" || !width || !height) {
            root.m_mpv.setProperty("video-crop", "")
            return
        }
        const parts = ratio.split(":")
        const wanted = parseFloat(parts[0]) / parseFloat(parts[1])
        if (width / height > wanted) {
            const newWidth = Math.round(height * wanted)
            root.m_mpv.setProperty("video-crop", "%1x%2+%3+0".arg(newWidth).arg(height).arg(Math.round((width - newWidth) / 2)))
        } else {
            const newHeight = Math.round(width / wanted)
            root.m_mpv.setProperty("video-crop", "%1x%2+0+%3".arg(width).arg(newHeight).arg(Math.round((height - newHeight) / 2)))
        }
    }

    active: false
    asynchronous: true
    sourceComponent: Menu {

        onClosed: root.active = false

        // only the file's audio tracks, the one that is playing is ticked
        AudioTracksMenu {
            m_mpv: root.m_mpv
            title: KI18n.i18nc("@title:menu", "Audio")
            canTurnOff: false
            // choosing a track closes the whole menu, like any other menu item
            onChosen: root.close()
            // a fixed width that is known before the list is shown, see menuPosition()
            width: root.trackMenuWidth(model)
        }

        Menu {
            title: KI18n.i18nc("@title:menu", "Video")

            Menu {
                title: KI18n.i18nc("@title:menu", "Aspect Ratio")

                MenuItem {
                    text: KI18n.i18nc("@action:inmenu the video's own aspect ratio", "Default")
                    checkable: true
                    checked: root.aspectRatio === ""
                    onTriggered: root.setAspectRatio("")
                }
                MenuItem {
                    text: "16:9"
                    checkable: true
                    checked: root.aspectRatio === "16:9"
                    onTriggered: root.setAspectRatio("16:9")
                }
                MenuItem {
                    text: "4:3"
                    checkable: true
                    checked: root.aspectRatio === "4:3"
                    onTriggered: root.setAspectRatio("4:3")
                }
                MenuItem {
                    text: "1:1"
                    checkable: true
                    checked: root.aspectRatio === "1:1"
                    onTriggered: root.setAspectRatio("1:1")
                }
                MenuItem {
                    text: "16:10"
                    checkable: true
                    checked: root.aspectRatio === "16:10"
                    onTriggered: root.setAspectRatio("16:10")
                }
                MenuItem {
                    text: "2.21:1"
                    checkable: true
                    checked: root.aspectRatio === "2.21:1"
                    onTriggered: root.setAspectRatio("2.21:1")
                }
                MenuItem {
                    text: "2.35:1"
                    checkable: true
                    checked: root.aspectRatio === "2.35:1"
                    onTriggered: root.setAspectRatio("2.35:1")
                }
                MenuItem {
                    text: "2.39:1"
                    checkable: true
                    checked: root.aspectRatio === "2.39:1"
                    onTriggered: root.setAspectRatio("2.39:1")
                }
                MenuItem {
                    text: "5:4"
                    checkable: true
                    checked: root.aspectRatio === "5:4"
                    onTriggered: root.setAspectRatio("5:4")
                }
            }

            Menu {
                title: KI18n.i18nc("@title:menu", "Crop")

                MenuItem {
                    text: KI18n.i18nc("@action:inmenu no cropping", "Default")
                    checkable: true
                    checked: root.cropRatio === ""
                    onTriggered: root.setCropRatio("")
                }
                MenuItem {
                    text: "16:10"
                    checkable: true
                    checked: root.cropRatio === "16:10"
                    onTriggered: root.setCropRatio("16:10")
                }
                MenuItem {
                    text: "16:9"
                    checkable: true
                    checked: root.cropRatio === "16:9"
                    onTriggered: root.setCropRatio("16:9")
                }
                MenuItem {
                    text: "4:3"
                    checkable: true
                    checked: root.cropRatio === "4:3"
                    onTriggered: root.setCropRatio("4:3")
                }
                MenuItem {
                    text: "1.85:1"
                    checkable: true
                    checked: root.cropRatio === "1.85:1"
                    onTriggered: root.setCropRatio("1.85:1")
                }
                MenuItem {
                    text: "2.21:1"
                    checkable: true
                    checked: root.cropRatio === "2.21:1"
                    onTriggered: root.setCropRatio("2.21:1")
                }
                MenuItem {
                    text: "2.35:1"
                    checkable: true
                    checked: root.cropRatio === "2.35:1"
                    onTriggered: root.setCropRatio("2.35:1")
                }
                MenuItem {
                    text: "2.39:1"
                    checkable: true
                    checked: root.cropRatio === "2.39:1"
                    onTriggered: root.setCropRatio("2.39:1")
                }
                MenuItem {
                    text: "5:3"
                    checkable: true
                    checked: root.cropRatio === "5:3"
                    onTriggered: root.setCropRatio("5:3")
                }
                MenuItem {
                    text: "5:4"
                    checkable: true
                    checked: root.cropRatio === "5:4"
                    onTriggered: root.setCropRatio("5:4")
                }
                MenuItem {
                    text: "1:1"
                    checkable: true
                    checked: root.cropRatio === "1:1"
                    onTriggered: root.setCropRatio("1:1")
                }
            }
        }

        // only the file's subtitle tracks plus "Off", the current one is ticked
        SubtitleTracksMenu {
            m_mpv: root.m_mpv
            isPrimarySubtitleMenu: true
            title: KI18n.i18nc("@title:menu", "Subtitle")
            width: root.trackMenuWidth(model)
            onChosen: root.close()
        }
    }
}
