/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "foldernames.h"

#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>
#include <QStringList>

namespace
{
// the folder in base called name, or the first of the names of before that is there while
// that one is not
QString folderIn(const QString &base, const QString &name, const QStringList &before)
{
    const auto wanted = base + u'/' + name;
    if (QFileInfo::exists(wanted)) {
        return wanted;
    }
    for (const auto &old : before) {
        const auto path = base + u'/' + old;
        if (QFileInfo(path).isDir()) {
            return path;
        }
    }
    return wanted;
}

void renameIn(const QString &base, const QString &name, const QStringList &before)
{
    if (base.isEmpty()) {
        return;
    }
    const auto found = folderIn(base, name, before);
    const auto wanted = base + u'/' + name;
    if (found != wanted) {
        // (a move within the folder: all that is in it comes along, or nothing happens)
        QDir().rename(found, wanted);
    }
}

const QString PRESETS = QStringLiteral("Gallery Presets");
const QStringList PRESETS_BEFORE = {QStringLiteral("Haruna Presets"), QStringLiteral("The Gallery Presets")};
const QString SCREENSHOTS = QStringLiteral("Gallery screenshots");
const QStringList SCREENSHOTS_BEFORE = {QStringLiteral("Haruna screenshots")};
}

void FolderNames::renameOldFolders()
{
    // (not in a test setup that has its presets elsewhere, see PresetStore::exportFolder)
    if (qEnvironmentVariableIsEmpty("HARUNA_PRESETS_DIR")) {
        renameIn(QDir::homePath(), PRESETS, PRESETS_BEFORE);
    }
    renameIn(QStandardPaths::writableLocation(QStandardPaths::PicturesLocation), SCREENSHOTS, SCREENSHOTS_BEFORE);
}

QString FolderNames::presetsFolder()
{
    return folderIn(QDir::homePath(), PRESETS, PRESETS_BEFORE);
}

QString FolderNames::screenshotsFolder()
{
    return folderIn(QStandardPaths::writableLocation(QStandardPaths::PicturesLocation), SCREENSHOTS, SCREENSHOTS_BEFORE);
}
