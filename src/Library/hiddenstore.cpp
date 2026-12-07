/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "hiddenstore.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlEngine>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

HiddenStore *HiddenStore::instance()
{
    static HiddenStore store;
    return &store;
}

HiddenStore *HiddenStore::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

HiddenStore::HiddenStore()
    : QObject{nullptr}
{
    load();
}

QString HiddenStore::filePath()
{
    // the app's own data folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/removed-items.json"_s;
}

void HiddenStore::load()
{
    QFile file(filePath());
    if (file.open(QIODevice::ReadOnly)) {
        m_items = QJsonDocument::fromJson(file.readAll()).array();
    }
}

void HiddenStore::save() const
{
    QDir().mkpath(QFileInfo(filePath()).absolutePath());
    QSaveFile file(filePath());
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(m_items).toJson());
        file.commit();
    }
}

QVariantList HiddenStore::items() const
{
    return m_items.toVariantList();
}

QSet<QString> HiddenStore::paths() const
{
    QSet<QString> paths;
    for (const auto &item : m_items) {
        paths.insert(item.toObject().value(u"path"_s).toString());
    }
    return paths;
}

void HiddenStore::hide(const QString &path, const QString &name, const QString &kind, const QString &where)
{
    if (path.isEmpty() || paths().contains(path)) {
        return;
    }
    m_items.append(QJsonObject{{u"path"_s, path}, {u"name"_s, name}, {u"kind"_s, kind}, {u"where"_s, where}});
    save();
    Q_EMIT changed();
}

void HiddenStore::restore(const QString &path)
{
    for (int i = 0; i < m_items.size(); ++i) {
        if (m_items.at(i).toObject().value(u"path"_s).toString() == path) {
            m_items.removeAt(i);
            save();
            Q_EMIT changed();
            return;
        }
    }
}

void HiddenStore::dropMissing(const QStringList &libraryFolders)
{
    QStringList present;
    for (const auto &folder : libraryFolders) {
        if (QFileInfo(folder).isDir()) {
            present.append(folder.endsWith(u'/') ? folder : folder + u'/');
        }
    }
    bool dropped = false;
    for (int i = m_items.size() - 1; i >= 0; --i) {
        auto path = m_items.at(i).toObject().value(u"path"_s).toString();
        // a season without a folder of its own: "<show folder>//<season name>"
        path = path.section(u"//"_s, 0, 0);
        const bool inLibrary = std::any_of(present.cbegin(), present.cend(), [&path](const QString &folder) {
            return path.startsWith(folder);
        });
        if (inLibrary && !QFileInfo::exists(path)) {
            m_items.removeAt(i);
            dropped = true;
        }
    }
    if (dropped) {
        save();
        Q_EMIT changed();
    }
}

QString HiddenStore::seasonKey(const QString &titlePath, const QString &seasonPath, const QString &seasonName)
{
    if (!seasonPath.isEmpty() && seasonPath != titlePath) {
        return seasonPath;
    }
    return titlePath + u"//"_s + seasonName;
}
