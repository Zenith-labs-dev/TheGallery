/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef FOLDERNAMES_H
#define FOLDERNAMES_H

#include <QString>

/**
 * The app's own folders in the user's home folder, which had "Haruna" in their name when the
 * app was called that.
 */
namespace FolderNames
{
// They get their new name: "Haruna
// Presets" becomes "Gallery Presets", and "Haruna screenshots" (in Pictures) "Gallery
// screenshots". A folder is renamed, with all that is in it, and only when there is none of
// the new name yet; nothing is copied or deleted. One that cannot be renamed stays as it is
// and is used under its old name (see presetsFolder and screenshotsFolder).
void renameOldFolders();

// The folder of the icon presets, and the one screenshots are saved to: the one of the new
// name, or the one of the old name when only that is there.
QString presetsFolder();
QString screenshotsFolder();
}

#endif // FOLDERNAMES_H
