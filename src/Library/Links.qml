/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

pragma Singleton

import QtQuick

import org.kde.haruna.settings

// The app's own web addresses, each kept in one place. Only ever https://, and only opened
// when something was clicked.
QtObject {
    id: root

    // THE DONATION LINK: put the address between the quotes. The one typed in Settings >
    // General ("Donation link") is used instead when there is one.
    readonly property string defaultDonation: "https://ko-fi.com/zenithlabsdev"
    readonly property string donation: root.safe(LibrarySettings.donationLink) !== "" ? root.safe(LibrarySettings.donationLink)
                                                                                      : root.defaultDonation

    // THE PATREON LINK: put the address between the quotes. The one typed in Settings >
    // General ("Patreon link") is used instead when there is one. While both are empty there
    // is no "Patreon" button.
    readonly property string defaultPatreon: ""
    readonly property string patreon: root.safe(LibrarySettings.patreonLink) !== "" ? root.safe(LibrarySettings.patreonLink)
                                                                                    : root.safe(root.defaultPatreon)

    // the address as typed, with https:// put in front when it has none ("ko-fi.com/name"),
    // and http:// made https://; anything else that names another kind of address is left as it is
    function complete(address: string) : string {
        const text = address.trim()
        if (text === "") {
            return ""
        }
        if (/^https:\/\//i.test(text)) {
            return "https://" + text.slice(8)
        }
        if (/^http:\/\//i.test(text)) {
            return "https://" + text.slice(7)
        }
        return text.includes("://") ? text : "https://" + text
    }

    // the address if it may be opened, else empty
    function safe(address: string) : string {
        const text = root.complete(address)
        return text.startsWith("https://") && text.length > 8 && text.length <= 500 && !/\s/.test(text) ? text : ""
    }

    function open(address: string) : void {
        const text = root.safe(address)
        if (text !== "") {
            Qt.openUrlExternally(text)
        }
    }
}
