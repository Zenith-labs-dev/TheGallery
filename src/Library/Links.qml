/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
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
    readonly property string defaultDonation: "https://zenith-labs-dev.github.io"
    readonly property string donation: root.safe(LibrarySettings.donationLink) !== "" ? root.safe(LibrarySettings.donationLink)
                                                                                      : root.defaultDonation

    // the address if it may be opened, else empty
    function safe(address: string) : string {
        const text = address.trim()
        return text.startsWith("https://") && text.length > 8 && text.length <= 500 && !/\s/.test(text) ? text : ""
    }

    function open(address: string) : void {
        const text = root.safe(address)
        if (text !== "") {
            Qt.openUrlExternally(text)
        }
    }
}
