/*
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "seasonorder.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QQmlEngine>
#include <QSaveFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

SeasonOrder *SeasonOrder::instance()
{
    static SeasonOrder store;
    return &store;
}

SeasonOrder *SeasonOrder::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

SeasonOrder::SeasonOrder()
    : QObject{nullptr}
{
    load();
}

QString SeasonOrder::filePath()
{
    // the app's own data folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/season-order.json"_s;
}

void SeasonOrder::load()
{
    QFile file(filePath());
    if (file.open(QIODevice::ReadOnly)) {
        m_orders = QJsonDocument::fromJson(file.readAll()).object();
    }
}

void SeasonOrder::save() const
{
    QDir().mkpath(QFileInfo(filePath()).absolutePath());
    QSaveFile file(filePath());
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(m_orders).toJson());
        file.commit();
    }
}

QVariantMap SeasonOrder::orders() const
{
    return m_orders.toVariantMap();
}

bool SeasonOrder::isEmpty() const
{
    return m_orders.isEmpty();
}

QStringList SeasonOrder::orderFor(const QString &showPath) const
{
    QStringList seasons;
    const auto saved = m_orders.value(showPath).toArray();
    for (const auto &season : saved) {
        seasons.append(season.toString());
    }
    return seasons;
}

void SeasonOrder::setOrder(const QString &showPath, const QStringList &seasons)
{
    if (showPath.isEmpty() || seasons.isEmpty() || orderFor(showPath) == seasons) {
        return;
    }
    m_orders.insert(showPath, QJsonArray::fromStringList(seasons));
    save();
    Q_EMIT changed();
}

void SeasonOrder::reset(const QString &showPath)
{
    if (!m_orders.contains(showPath)) {
        return;
    }
    m_orders.remove(showPath);
    save();
    Q_EMIT changed();
}
