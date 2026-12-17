/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtQuick

// Keeps the pictures at the top of some sections' pages read, so that a page that is opened has
// them at once: an Image asks for a picture that another one already has (the same file, the same
// size) and gets that one, without reading it again. Nothing of this is ever drawn.
// They are read one after the other, by the thread that reads all of the app's pictures (it is
// the one with the lowest priority): never more than one of them is in front of a picture that
// is really wanted.
Item {
    id: root

    // one more may be read now
    property bool go: false
    // (the Image that is being read)
    property Image reading: null
    // all of them are there
    property bool done: true

    visible: false

    // What is to be kept: [{ path (the section), pictures: [{ url, width, height, crop }] }], the
    // ones to be read first in front (url "": a tile without a picture). What is kept already stays as it is.
    function keep(sections: var) : void {
        for (let i = list.count - 1; i >= 0; --i) {
            if (!sections.some(section => section.path === list.get(i).path)) {
                list.remove(i)
            }
        }
        sections.forEach((section, index) => {
            const text = JSON.stringify(section.pictures)
            let at = -1
            for (let i = 0; i < list.count; ++i) {
                if (list.get(i).path === section.path) {
                    at = i
                }
            }
            if (at < 0) {
                list.insert(Math.min(index, list.count), { path: section.path, pictures: text })
                return
            }
            if (list.get(at).pictures !== text) {
                list.setProperty(at, "pictures", text)
            }
            if (at !== index) {
                list.move(at, index, 1)
            }
        })
        root.done = false
        root.next()
    }

    function clear() : void {
        list.clear()
        root.done = true
    }

    function next() : void {
        if (!root.go || root.done || root.reading !== null) {
            return
        }
        for (let i = 0; i < sections.count; ++i) {
            const pictures = sections.itemAt(i)?.images
            for (let j = 0; j < (pictures?.count ?? 0); ++j) {
                const picture = pictures.itemAt(j)
                if (picture.url !== "" && picture.source.toString() === "") {
                    root.reading = picture
                    picture.source = picture.url
                    if (picture.status !== Image.Loading) {
                        // (another Image had it, or it can't be read)
                        root.reading = null
                        Qt.callLater(root.next)
                    }
                    return
                }
            }
        }
        root.done = true
    }

    onGoChanged: next()

    ListModel {
        id: list
    }

    Repeater {
        id: sections

        model: list

        Item {
            id: section

            required property string path
            required property string pictures
            readonly property alias images: images

            // (picture by picture: where one of them is another one now, the others stay)
            onPicturesChanged: update()
            Component.onCompleted: update()
            function update() : void {
                const now = JSON.parse(section.pictures).map(picture => JSON.stringify(picture))
                while (rows.count > now.length) {
                    rows.remove(rows.count - 1)
                }
                now.forEach((what, index) => {
                    if (index >= rows.count) {
                        rows.append({ what: what })
                    } else if (rows.get(index).what !== what) {
                        rows.set(index, { what: what })
                    }
                })
            }

            ListModel {
                id: rows
            }

            Repeater {
                id: images

                model: rows

                Image {
                    id: image

                    required property string what
                    readonly property var picture: JSON.parse(what)
                    readonly property string url: picture.url

                    onWhatChanged: {
                        source = ""
                        if (root.reading === image) {
                            root.reading = null
                        }
                    }
                    // (as the tiles ask for them, see PosterTile and SeasonTile)
                    sourceSize.width: picture.width
                    sourceSize.height: picture.height
                    fillMode: picture.crop ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    asynchronous: true
                    onStatusChanged: {
                        if (root.reading === image && status !== Image.Loading) {
                            root.reading = null
                            Qt.callLater(root.next)
                        }
                    }
                    Component.onDestruction: {
                        if (root.reading === image) {
                            root.reading = null
                            Qt.callLater(root.next)
                        }
                    }
                }
            }
        }
    }
}
