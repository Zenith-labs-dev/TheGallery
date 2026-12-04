/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "tuningstore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

TuningStore::TuningStore(QObject *parent)
    : QObject{parent}
{
}

QString TuningStore::overridesFile()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/haruna/tuning.json"_s;
}

QVariantMap TuningStore::lockedDefaults() const
{
    QFile file(u":/haruna/tuning-defaults.json"_s);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
}

QVariantMap TuningStore::loadOverrides() const
{
    QFile file(overridesFile());
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
}

void TuningStore::saveOverrides(const QVariantMap &overrides) const
{
    QDir().mkpath(QFileInfo(overridesFile()).absolutePath());
    QSaveFile file(overridesFile());
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonObject::fromVariantMap(overrides)).toJson(QJsonDocument::Indented));
        file.commit();
    }
}

QString TuningStore::lockIn(const QVariantMap &values) const
{
    // the launch script tells where the source folder is
    const auto sourceDir = qEnvironmentVariable("HARUNA_SOURCE_DIR");
    if (sourceDir.isEmpty()) {
        return {};
    }
    const auto path = sourceDir + u"/src/Library/tuning-defaults.json"_s;
    if (!QFileInfo::exists(path)) {
        return {};
    }
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        return {};
    }
    file.write(QJsonDocument(QJsonObject::fromVariantMap(values)).toJson(QJsonDocument::Indented));
    return file.commit() ? path : QString{};
}

#include "moc_tuningstore.cpp"
