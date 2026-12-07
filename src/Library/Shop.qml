/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma Singleton

import QtQuick

import org.kde.haruna.settings

// The links to Amazon: all of them are made here, so the Amazon Associates tag is in one place.
QtObject {
    id: root

    // THE TAG: put the Amazon Associates tag between the quotes ("yourname-20"). The one typed
    // in Settings > General ("Amazon Associates tag") is used instead when there is one.
    // Empty: the links work the same, just without a tag.
    readonly property string defaultTag: ""

    readonly property string tag: LibrarySettings.amazonTag.trim() !== "" ? LibrarySettings.amazonTag.trim() : root.defaultTag
    // has to be shown wherever one of these links is
    readonly property string disclosure: "As an Amazon Associate I earn from qualifying purchases."

    // the address of an Amazon search for words
    function search(words: string) : string {
        const address = "https://www.amazon.com/s?k=" + encodeURIComponent(words.trim().replace(/\s+/g, " "))
        return root.tag !== "" ? address + "&tag=" + encodeURIComponent(root.tag) : address
    }

    // what was typed, as a movie or as a whole show, on Blu-ray
    function findOnBluRay(text: string, movie: bool) : string {
        return root.search(text.trim() + (movie ? " Blu-ray" : " complete series Blu-ray"))
    }

    // "movies on Blu-ray", "anime on Blu-ray", "cartoons on Blu-ray", "TV series on Blu-ray":
    // what there is to browse for a category, by what it holds and what it is called
    function browseWords(category: string, movies: bool) : string {
        const name = category.toLowerCase()
        if (movies) {
            return "movies on Blu-ray"
        }
        if (name.indexOf("anime") >= 0) {
            return "anime on Blu-ray"
        }
        if (name.indexOf("cartoon") >= 0 || name.indexOf("animat") >= 0) {
            return "cartoons on Blu-ray"
        }
        return "TV series on Blu-ray"
    }

    // what the "Get more" button of the top bar says on a category's pages: "Find more
    // movies" for a category of movies, "Find more anime" / "Find more cartoons" for the
    // ones called that, "Find more shows" for every other
    function findLabel(category: string, movies: bool) : string {
        const name = category.toLowerCase()
        if (movies) {
            return "Find more movies"
        }
        if (name.indexOf("anime") >= 0) {
            return "Find more anime"
        }
        if (name.indexOf("cartoon") >= 0) {
            return "Find more cartoons"
        }
        return "Find more shows"
    }

    function browse(category: string, movies: bool) : string {
        return root.search(root.browseWords(category, movies))
    }

    readonly property string bluRayDrive: root.search("external USB Blu-ray drive")
    readonly property string makeMkv: "https://www.makemkv.com"

    // only ever a web page, and only when something was clicked
    function open(address: string) : void {
        if (address.startsWith("https://")) {
            Qt.openUrlExternally(address)
        }
    }
}
