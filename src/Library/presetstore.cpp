/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "presetstore.h"

#include "library.h"
#include "posterstore.h"

#include <algorithm>

#include <QBuffer>
#include <QCryptographicHash>
#include <QDate>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>

#include <KZip>

using namespace Qt::StringLiterals;

namespace
{
// a pack is small: a picture per season
constexpr qint64 MAX_ZIP_SIZE = 150 * 1024 * 1024;
constexpr qint64 MAX_PICTURE_SIZE = 20 * 1024 * 1024;
constexpr qint64 MAX_INFO_SIZE = 1024 * 1024;
constexpr qint64 MAX_INDEX_SIZE = 4 * 1024 * 1024;
constexpr int MAX_PICTURES = 400;
constexpr int MAX_PICTURE_SIDE = 8192;

// "png", "jpg" or "webp" if data is such a picture of a sensible size, else empty
QString pictureFormat(const QByteArray &data)
{
    QBuffer buffer;
    buffer.setData(data);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setDecideFormatFromContent(true);
    if (!reader.canRead()) {
        return {};
    }
    const auto format = QString::fromLatin1(reader.format()).toLower();
    const auto size = reader.size();
    if (!size.isValid() || size.width() < 8 || size.height() < 8 || size.width() > MAX_PICTURE_SIDE || size.height() > MAX_PICTURE_SIDE) {
        return {};
    }
    if (format == u"png"_s || format == u"webp"_s) {
        return format;
    }
    if (format == u"jpeg"_s || format == u"jpg"_s) {
        return u"jpg"_s;
    }
    return {};
}

// a name that is safe as a file name everywhere
QString fileSafe(const QString &name)
{
    QString safe = name;
    static const QRegularExpression unsafe(u"[\\\\/:*?\"<>|\\x00-\\x1f]"_s);
    safe.replace(unsafe, u" "_s);
    safe = safe.simplified();
    while (safe.endsWith(u'.')) {
        safe.chop(1);
    }
    return safe.left(80).trimmed();
}

QString slug(const QString &name)
{
    QString out;
    for (const QChar c : name.toLower()) {
        if (c.isLetterOrNumber()) {
            out.append(c);
        } else if (!out.isEmpty() && !out.endsWith(u'-')) {
            out.append(u'-');
        }
    }
    while (out.endsWith(u'-')) {
        out.chop(1);
    }
    return out.left(40);
}

// the number of a season from what the library knows of it
int seasonNumber(const QVariantMap &season)
{
    if (season.contains(u"number"_s)) {
        return season.value(u"number"_s).toInt();
    }
    // a library saved before the number was part of it
    static const QRegularExpression pattern(u"^(?:Season|Series|S)\\s*0*(\\d+)\\b"_s, QRegularExpression::CaseInsensitiveOption);
    const auto match = pattern.match(season.value(u"name"_s).toString());
    return match.hasMatch() ? match.captured(1).toInt() : -1;
}

QString seasonLabel(int number)
{
    return u"Season %1"_s.arg(number);
}
}

PresetStore *PresetStore::instance()
{
    static PresetStore store;
    return &store;
}

PresetStore *PresetStore::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

PresetStore::PresetStore()
    : QObject{nullptr}
    , m_network{new QNetworkAccessManager(this)}
{
    load();
}

QString PresetStore::dataDir()
{
    // the app's own data folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/haruna/presets"_s;
}

QString PresetStore::exportFolder() const
{
    return QDir::homePath() + u"/Haruna Presets"_s;
}

int PresetStore::revision() const
{
    return m_revision;
}

void PresetStore::bump()
{
    ++m_revision;
    Q_EMIT changed();
}

void PresetStore::load()
{
    QFile file(dataDir() + u"/presets.json"_s);
    if (file.open(QIODevice::ReadOnly)) {
        const auto root = QJsonDocument::fromJson(file.readAll()).object();
        m_packs = root.value(u"packs"_s).toObject();
        m_use = root.value(u"use"_s).toObject();
    }
}

void PresetStore::save() const
{
    QDir().mkpath(dataDir());
    QSaveFile file(dataDir() + u"/presets.json"_s);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonObject{{u"packs"_s, m_packs}, {u"use"_s, m_use}}).toJson());
        file.commit();
    }
}

QString PresetStore::normalized(const QString &name)
{
    const auto letters = [](const QString &text) {
        QString out;
        for (const QChar c : text.toLower()) {
            if (c.isLetterOrNumber()) {
                out.append(c);
            }
        }
        return out;
    };
    // without years, tags and brackets; a name that is nothing but those stays as it is
    const auto cleaned = letters(PosterStore::cleanName(name));
    return cleaned.isEmpty() ? letters(name) : cleaned;
}

bool PresetStore::matches(const QJsonObject &pack, const QString &name) const
{
    const auto wanted = normalized(name);
    if (wanted.isEmpty()) {
        return false;
    }
    if (normalized(pack.value(u"show"_s).toString()) == wanted) {
        return true;
    }
    const auto aliases = pack.value(u"aliases"_s).toArray();
    for (const auto &alias : aliases) {
        if (normalized(alias.toString()) == wanted) {
            return true;
        }
    }
    return false;
}

QStringList PresetStore::packsFor(const QString &name) const
{
    QStringList ids;
    for (auto it = m_packs.begin(); it != m_packs.end(); ++it) {
        if (matches(it.value().toObject(), name)) {
            ids.append(it.key());
        }
    }
    // the same order every time: by creator, then the newest version first
    std::sort(ids.begin(), ids.end(), [this](const QString &a, const QString &b) {
        const auto packA = m_packs.value(a).toObject();
        const auto packB = m_packs.value(b).toObject();
        const int byCreator = packA.value(u"creator"_s).toString().localeAwareCompare(packB.value(u"creator"_s).toString());
        if (byCreator != 0) {
            return byCreator < 0;
        }
        if (packA.value(u"version"_s).toInt() != packB.value(u"version"_s).toInt()) {
            return packA.value(u"version"_s).toInt() > packB.value(u"version"_s).toInt();
        }
        return a < b;
    });
    return ids;
}

QString PresetStore::credit(const QString &name, const QString &show, const QString &creator)
{
    const auto shownName = name.isEmpty() ? show : name;
    return creator.isEmpty() ? shownName : u"%1 — by %2"_s.arg(shownName, creator);
}

QString PresetStore::safeTip(const QString &link)
{
    const auto text = link.trimmed();
    if (text.size() > 500 || !text.startsWith(u"https://"_s)) {
        return {};
    }
    const QUrl url(text, QUrl::StrictMode);
    if (!url.isValid() || url.scheme() != u"https"_s || url.host().isEmpty() || !url.userInfo().isEmpty()) {
        return {};
    }
    return url.toString(QUrl::FullyEncoded);
}

bool PresetStore::openTip(const QString &link)
{
    const auto safe = safeTip(link);
    return !safe.isEmpty() && QDesktopServices::openUrl(QUrl(safe));
}

QVariantMap PresetStore::stateFor(const QString &path, const QString &name) const
{
    const auto ids = packsFor(name);
    QVariantList packs;
    for (const auto &id : ids) {
        const auto pack = m_packs.value(id).toObject();
        const auto creator = pack.value(u"creator"_s).toString();
        const auto title = credit(pack.value(u"name"_s).toString(), pack.value(u"show"_s).toString(), creator);
        packs.append(QVariantMap{
            {u"id"_s, id},
            {u"label"_s, u"%1 · v%2"_s.arg(title).arg(pack.value(u"version"_s).toInt())},
            {u"title"_s, title},
            {u"name"_s, pack.value(u"name"_s).toString()},
            {u"tip"_s, safeTip(pack.value(u"tip"_s).toString())},
            {u"creator"_s, creator},
            {u"date"_s, pack.value(u"date"_s).toString()},
            {u"version"_s, pack.value(u"version"_s).toInt()},
        });
    }
    const auto use = m_use.value(path).toObject();
    auto picked = use.value(u"pack"_s).toString();
    if (!ids.contains(picked)) {
        picked = ids.isEmpty() ? QString{} : ids.first();
    }
    return QVariantMap{
        {u"packs"_s, packs},
        {u"pack"_s, picked},
        {u"on"_s, !ids.isEmpty() && use.value(u"on"_s).toBool() && ids.contains(use.value(u"pack"_s).toString())},
    };
}

void PresetStore::setOn(const QString &path, const QString &name, bool on)
{
    const auto state = stateFor(path, name);
    const auto picked = state.value(u"pack"_s).toString();
    if (picked.isEmpty()) {
        return;
    }
    m_use.insert(path, QJsonObject{{u"pack"_s, picked}, {u"on"_s, on}});
    save();
    bump();
}

void PresetStore::choose(const QString &path, const QString &packId)
{
    if (!m_packs.contains(packId)) {
        return;
    }
    auto use = m_use.value(path).toObject();
    use.insert(u"pack"_s, packId);
    if (!use.contains(u"on"_s)) {
        use.insert(u"on"_s, false);
    }
    m_use.insert(path, use);
    save();
    bump();
}

QUrl PresetStore::fileUrl(const QString &packId, const QString &file) const
{
    if (file.isEmpty()) {
        return {};
    }
    const auto path = u"%1/packs/%2/%3"_s.arg(dataDir(), packId, file);
    return QFile::exists(path) ? QUrl::fromLocalFile(path) : QUrl{};
}

QString PresetStore::showIcon(const QString &path) const
{
    const auto use = m_use.value(path).toObject();
    if (!use.value(u"on"_s).toBool()) {
        return {};
    }
    const auto id = use.value(u"pack"_s).toString();
    return fileUrl(id, m_packs.value(id).toObject().value(u"showIcon"_s).toString()).toString();
}

QVariantMap PresetStore::seasonIcon(const QString &path, int number, const QString &seasonName) const
{
    const auto use = m_use.value(path).toObject();
    if (!use.value(u"on"_s).toBool()) {
        return {};
    }
    const auto id = use.value(u"pack"_s).toString();
    const auto pack = m_packs.value(id).toObject();
    QJsonObject found;
    if (number >= 0) {
        const auto seasons = pack.value(u"seasons"_s).toArray();
        for (const auto &season : seasons) {
            if (season.toObject().value(u"number"_s).toInt(-1) == number) {
                found = season.toObject();
                break;
            }
        }
    } else {
        const auto wanted = normalized(seasonName);
        const auto others = pack.value(u"others"_s).toArray();
        for (const auto &other : others) {
            if (!wanted.isEmpty() && normalized(other.toObject().value(u"name"_s).toString()) == wanted) {
                found = other.toObject();
                break;
            }
        }
    }
    const auto url = fileUrl(id, found.value(u"file"_s).toString());
    if (!url.isValid()) {
        return {};
    }
    return QVariantMap{
        {u"icon"_s, url.toString()},
        {u"tab"_s, found.value(u"tab"_s).toObject().toVariantMap()},
    };
}

QVariantList PresetStore::seasonsOf(const QString &packId) const
{
    QVariantList result;
    const auto seasons = m_packs.value(packId).toObject().value(u"seasons"_s).toArray();
    for (const auto &entry : seasons) {
        const auto season = entry.toObject();
        const int number = season.value(u"number"_s).toInt(-1);
        auto folder = season.value(u"folder"_s).toString();
        if (folder.isEmpty()) {
            folder = seasonLabel(number);
        }
        result.append(QVariantMap{
            {u"number"_s, number},
            {u"folder"_s, folder},
            {u"first"_s, season.value(u"first"_s).toInt()},
            {u"last"_s, season.value(u"last"_s).toInt()},
        });
    }
    return result;
}

void PresetStore::fetchSeasonCounts(const QString &showName)
{
    const auto query = PosterStore::cleanName(showName);
    QUrl url(u"https://api.tvmaze.com/singlesearch/shows"_s);
    url.setQuery(u"q=%1&embed=episodes"_s.arg(QString::fromLatin1(QUrl::toPercentEncoding(query))));
    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    auto *reply = m_network->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, showName]() {
        reply->deleteLater();
        QVariantList counts;
        if (reply->error() == QNetworkReply::NoError) {
            const auto show = QJsonDocument::fromJson(reply->readAll()).object();
            // only for a show of the same name
            if (normalized(show.value(u"name"_s).toString()) == normalized(showName)) {
                QMap<int, int> bySeason;
                const auto episodes = show.value(u"_embedded"_s).toObject().value(u"episodes"_s).toArray();
                for (const auto &entry : episodes) {
                    const auto episode = entry.toObject();
                    // specials have no number
                    if (episode.value(u"number"_s).isDouble() && episode.value(u"type"_s).toString(u"regular"_s) == u"regular"_s) {
                        ++bySeason[episode.value(u"season"_s).toInt()];
                    }
                }
                for (auto it = bySeason.begin(); it != bySeason.end(); ++it) {
                    counts.append(QVariantMap{{u"number"_s, it.key()}, {u"count"_s, it.value()}});
                }
            }
        }
        Q_EMIT seasonCountsReady(showName, counts);
    });
}

QVariantMap PresetStore::exportPreset(const QVariantMap &show, const QString &creator, const QString &tipLink)
{
    const auto fail = [](const QString &error) {
        return QVariantMap{{u"ok"_s, false}, {u"error"_s, error}};
    };
    const auto name = show.value(u"name"_s).toString().trimmed();
    if (name.isEmpty()) {
        return fail(u"The show has no name."_s);
    }

    // the pictures, read from the app's own copies of them
    const auto readPicture = [](const QString &url, QByteArray &data, QString &format) {
        const auto path = QUrl(url).toLocalFile();
        if (path.isEmpty()) {
            return false;
        }
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly) || file.size() > MAX_PICTURE_SIZE) {
            return false;
        }
        data = file.readAll();
        format = pictureFormat(data);
        return !format.isEmpty();
    };

    QList<QPair<QString, QByteArray>> files;
    QJsonObject info{{u"haruna-preset"_s, 1}, {u"show"_s, name}};

    QStringList aliases;
    QSet<QString> seenAliases{normalized(name)};
    const auto givenAliases = show.value(u"aliases"_s).toStringList();
    for (const auto &alias : givenAliases) {
        const auto key = normalized(alias);
        if (!key.isEmpty() && !seenAliases.contains(key)) {
            seenAliases.insert(key);
            aliases.append(alias.trimmed());
        }
    }
    info.insert(u"aliases"_s, QJsonArray::fromStringList(aliases));
    // what the preset is called, who made it and where they can be tipped: these travel with the pack
    const auto presetName = show.value(u"presetName"_s).toString().simplified().left(120);
    if (!presetName.isEmpty() && presetName != name) {
        info.insert(u"name"_s, presetName);
    }
    info.insert(u"creator"_s, creator.trimmed());
    const auto tip = safeTip(tipLink);
    if (!tip.isEmpty()) {
        info.insert(u"tip"_s, tip);
    }
    // its two looks: Labelled (gold "SE 01" on the folder tabs), the one it is meant to be seen in, and Plain
    info.insert(u"looks"_s, QJsonArray{u"labelled"_s, u"plain"_s});
    info.insert(u"look"_s, u"labelled"_s);
    info.insert(u"labelStyle"_s, u"se"_s);
    info.insert(u"date"_s, QDate::currentDate().toString(Qt::ISODate));

    QByteArray data;
    QString format;
    int count = 0;
    if (readPicture(show.value(u"showIcon"_s).toString(), data, format)) {
        const auto file = u"show.%1"_s.arg(format);
        files.append({file, data});
        info.insert(u"showIcon"_s, file);
        ++count;
    }
    QJsonArray seasons;
    QJsonArray others;
    int ranges = 0;
    QSet<int> seenNumbers;
    QSet<QString> seenNames;
    const auto givenSeasons = show.value(u"seasons"_s).toList();
    for (const auto &entry : givenSeasons) {
        const auto season = entry.toMap();
        const bool hasPicture = readPicture(season.value(u"icon"_s).toString(), data, format);
        const int number = season.value(u"number"_s).toInt();
        if (number >= 0) {
            if (seenNumbers.contains(number)) {
                continue;
            }
            seenNumbers.insert(number);
            // the season's folder name and its episodes, for equipping a show with the preset
            QJsonObject item{{u"number"_s, number}};
            const auto folder = season.value(u"folder"_s).toString().simplified();
            if (!folder.isEmpty()) {
                item.insert(u"folder"_s, folder);
            }
            const int first = season.value(u"first"_s).toInt();
            const int last = season.value(u"last"_s).toInt();
            if (first > 0 && last >= first) {
                item.insert(u"episodes"_s, QJsonArray{first, last});
                ++ranges;
            }
            if (hasPicture) {
                const auto file = u"seasons/%1.%2"_s.arg(number, 2, 10, QLatin1Char('0')).arg(format);
                files.append({file, data});
                item.insert(u"icon"_s, file);
            } else {
                --count; // a drawn folder: no picture to share
            }
            seasons.append(item);
        } else {
            if (!hasPicture) {
                continue;
            }
            const auto seasonName = season.value(u"name"_s).toString().trimmed();
            const auto key = normalized(seasonName);
            if (key.isEmpty() || seenNames.contains(key)) {
                continue;
            }
            seenNames.insert(key);
            auto base = slug(seasonName);
            if (base.isEmpty()) {
                base = u"folder-%1"_s.arg(others.size() + 1);
            }
            const auto file = u"other/%1.%2"_s.arg(base, format);
            files.append({file, data});
            others.append(QJsonObject{{u"name"_s, seasonName}, {u"icon"_s, file}});
        }
        ++count;
    }
    if (count == 0 && ranges == 0) {
        return fail(u"This show has no poster, no season icons and no episodes yet, so there is nothing to save."_s);
    }
    info.insert(u"seasons"_s, seasons);
    info.insert(u"others"_s, others);

    // "<Name> - <creator> - v<N>.zip": a pack saved earlier is never overwritten
    const QDir folder(exportFolder());
    if (!QDir().mkpath(folder.absolutePath())) {
        return fail(u"Could not create the folder %1."_s.arg(folder.absolutePath()));
    }
    auto base = fileSafe(presetName.isEmpty() ? name : presetName);
    if (base.isEmpty()) {
        base = fileSafe(name);
    }
    const auto safeCreator = fileSafe(creator);
    if (!safeCreator.isEmpty()) {
        base += u" - "_s + safeCreator;
    }
    // one more than the newest preset of this show: of those added here and of those saved in the folder
    int version = 1;
    const auto addedPacks = packsFor(name);
    for (const auto &id : addedPacks) {
        version = std::max(version, m_packs.value(id).toObject().value(u"version"_s).toInt() + 1);
    }
    const auto savedZips = folder.entryInfoList({u"*.zip"_s}, QDir::Files);
    for (const auto &savedZip : savedZips) {
        QFile file(savedZip.absoluteFilePath());
        Pack saved;
        QString ignored;
        if (savedZip.size() <= MAX_ZIP_SIZE && file.open(QIODevice::ReadOnly) && readPack(file.readAll(), saved, ignored)
            && normalized(saved.show) == normalized(name)) {
            version = std::max(version, saved.version + 1);
        }
    }
    while (folder.exists(u"%1 - v%2.zip"_s.arg(base).arg(version))) {
        ++version;
    }
    info.insert(u"version"_s, version);
    const auto zipPath = folder.absoluteFilePath(u"%1 - v%2.zip"_s.arg(base).arg(version));

    KZip zip(zipPath);
    if (!zip.open(QIODevice::WriteOnly)) {
        return fail(u"Could not write %1."_s.arg(zipPath));
    }
    bool written = zip.writeFile(u"preset.json"_s, QJsonDocument(info).toJson());
    for (const auto &file : std::as_const(files)) {
        written = written && zip.writeFile(file.first, file.second);
    }
    if (!zip.close() || !written) {
        QFile::remove(zipPath);
        return fail(u"Could not write %1."_s.arg(zipPath));
    }
    // the pack is added here too, so that the show can use it and be equipped with it right away
    QFile saved(zipPath);
    Pack pack;
    QString error;
    if (saved.open(QIODevice::ReadOnly) && readPack(saved.readAll(), pack, error)) {
        install(pack, error);
    }
    return QVariantMap{{u"ok"_s, true}, {u"file"_s, zipPath}, {u"count"_s, count}, {u"ranges"_s, ranges}, {u"version"_s, version}};
}

bool PresetStore::readPack(const QByteArray &zipData, Pack &pack, QString &error)
{
    if (zipData.size() > MAX_ZIP_SIZE) {
        error = u"The file is too large to be an icon preset."_s;
        return false;
    }
    QBuffer buffer;
    buffer.setData(zipData);
    KZip zip(&buffer);
    if (!zip.open(QIODevice::ReadOnly)) {
        error = u"This is not a .zip file that can be read."_s;
        return false;
    }
    // Only the files the info file names are read, each by its exact name in the pack;
    // nothing is unpacked to a name that comes from the .zip.
    const auto read = [&zip](const QString &name, qint64 limit, QByteArray &data) {
        if (name.isEmpty() || name.startsWith(u'/') || name.contains(u'\\') || name.split(u'/').contains(u".."_s)) {
            return false;
        }
        const auto *entry = zip.directory()->entry(name);
        if (!entry || !entry->isFile()) {
            return false;
        }
        const auto *file = static_cast<const KArchiveFile *>(entry);
        if (file->size() <= 0 || file->size() > limit) {
            return false;
        }
        data = file->data();
        return data.size() == file->size();
    };

    QByteArray infoData;
    if (!read(u"preset.json"_s, MAX_INFO_SIZE, infoData)) {
        error = u"This .zip is not an icon preset: it has no preset.json."_s;
        return false;
    }
    QJsonParseError parseError;
    const auto document = QJsonDocument::fromJson(infoData, &parseError);
    const auto info = document.object();
    if (parseError.error != QJsonParseError::NoError || !document.isObject() || info.value(u"haruna-preset"_s).toInt() < 1) {
        error = u"This .zip is not an icon preset: its preset.json can't be read."_s;
        return false;
    }
    if (info.value(u"haruna-preset"_s).toInt() > 1) {
        error = u"This preset was made with a newer version of Haruna."_s;
        return false;
    }
    pack.show = info.value(u"show"_s).toString().simplified().left(200);
    if (normalized(pack.show).isEmpty()) {
        error = u"The preset does not say which show it is for."_s;
        return false;
    }
    const auto aliases = info.value(u"aliases"_s).toArray();
    for (const auto &alias : aliases) {
        const auto text = alias.toString().simplified().left(200);
        if (!text.isEmpty() && pack.aliases.size() < 50) {
            pack.aliases.append(text);
        }
    }
    pack.creator = info.value(u"creator"_s).toString().simplified().left(100);
    pack.name = info.value(u"name"_s).toString().simplified().left(120);
    // (a link that is not a proper https:// address is dropped)
    pack.tip = safeTip(info.value(u"tip"_s).toString());
    const auto look = info.value(u"look"_s).toString();
    pack.look = look == u"plain"_s || look == u"labelled"_s ? look : QString{};
    pack.date = info.value(u"date"_s).toString().simplified().left(20);
    pack.version = std::max(1, info.value(u"version"_s).toInt(1));

    int pictures = 0;
    QString badPicture;
    const auto take = [&](const QString &name) {
        if (pack.data.contains(name)) {
            return true;
        }
        QByteArray data;
        if (++pictures > MAX_PICTURES || !read(name, MAX_PICTURE_SIZE, data)) {
            badPicture = name;
            return false;
        }
        const auto format = pictureFormat(data);
        if (format.isEmpty()) {
            badPicture = name;
            return false;
        }
        pack.data.insert(name, data);
        pack.formats.insert(name, format);
        return true;
    };

    const auto showIcon = info.value(u"showIcon"_s).toString();
    if (!showIcon.isEmpty()) {
        if (!take(showIcon)) {
            error = u"A picture of the preset is missing or is not a picture: %1"_s.arg(badPicture.left(100));
            return false;
        }
        pack.showIcon = showIcon;
    }
    const auto seasons = info.value(u"seasons"_s).toArray();
    for (const auto &entry : seasons) {
        const auto season = entry.toObject();
        const int number = season.value(u"number"_s).toInt(-1);
        const auto icon = season.value(u"icon"_s).toString();
        if (number < 0 || number > 9999 || pack.seasonInfo.contains(number)) {
            continue;
        }
        Pack::SeasonInfo seasonInfo;
        seasonInfo.folder = season.value(u"folder"_s).toString().simplified().left(120);
        const auto episodes = season.value(u"episodes"_s).toArray();
        if (episodes.size() == 2 && episodes.at(0).toInt() > 0 && episodes.at(1).toInt() >= episodes.at(0).toInt() && episodes.at(1).toInt() < 100000) {
            seasonInfo.first = episodes.at(0).toInt();
            seasonInfo.last = episodes.at(1).toInt();
        }
        pack.seasonInfo.insert(number, seasonInfo);
        if (icon.isEmpty()) {
            continue; // a season without a picture
        }
        if (!take(icon)) {
            error = u"A picture of the preset is missing or is not a picture: %1"_s.arg(badPicture.left(100));
            return false;
        }
        pack.seasons.insert(number, icon);
    }
    const auto others = info.value(u"others"_s).toArray();
    for (const auto &entry : others) {
        const auto other = entry.toObject();
        const auto name = other.value(u"name"_s).toString().simplified().left(200);
        if (normalized(name).isEmpty()) {
            continue;
        }
        if (!take(other.value(u"icon"_s).toString())) {
            error = u"A picture of the preset is missing or is not a picture: %1"_s.arg(badPicture.left(100));
            return false;
        }
        pack.others.append({name, other.value(u"icon"_s).toString()});
    }
    bool hasEpisodes = false;
    for (const auto &seasonInfo : std::as_const(pack.seasonInfo)) {
        hasEpisodes = hasEpisodes || seasonInfo.first > 0;
    }
    if (pack.data.isEmpty() && !hasEpisodes) {
        error = u"The preset has no pictures and no list of episodes in it."_s;
        return false;
    }
    // the same pack always gets the same id: adding it twice changes nothing
    pack.id = QString::fromLatin1(QCryptographicHash::hash(zipData, QCryptographicHash::Sha1).toHex().left(16));
    return true;
}

QVariantMap PresetStore::describe(const Pack &pack, const QVariantList &categories)
{
    QVariantList shows;
    const QJsonObject names{{u"show"_s, pack.show}, {u"aliases"_s, QJsonArray::fromStringList(pack.aliases)}};
    for (const auto &categoryEntry : categories) {
        const auto category = categoryEntry.toMap();
        if (category.value(u"movies"_s).toBool()) {
            continue;
        }
        const auto titles = category.value(u"titles"_s).toList();
        for (const auto &titleEntry : titles) {
            const auto title = titleEntry.toMap();
            if (title.value(u"isMovie"_s).toBool() || !matches(names, title.value(u"name"_s).toString())) {
                continue;
            }
            const auto titlePath = title.value(u"path"_s).toString();
            QVariantList covered;
            QStringList bare;
            QSet<int> usedNumbers;
            QSet<QString> usedNames;
            const auto seasons = title.value(u"seasons"_s).toList();
            for (const auto &seasonEntry : seasons) {
                const auto season = seasonEntry.toMap();
                const auto seasonPath = season.value(u"path"_s).toString();
                if (seasonPath.isEmpty() || seasonPath == titlePath) {
                    continue; // episodes loose in the show's folder: no folder to give a picture
                }
                const auto folder = QFileInfo(seasonPath).fileName();
                const int number = seasonNumber(season);
                if (number >= 0 && pack.seasons.contains(number)) {
                    usedNumbers.insert(number);
                    covered.append(QVariantMap{{u"icon"_s, seasonLabel(number)}, {u"folder"_s, folder}});
                    continue;
                }
                bool found = false;
                if (number < 0) {
                    const auto wanted = normalized(season.value(u"name"_s).toString());
                    for (const auto &other : pack.others) {
                        if (!wanted.isEmpty() && normalized(other.first) == wanted) {
                            usedNames.insert(normalized(other.first));
                            covered.append(QVariantMap{{u"icon"_s, other.first}, {u"folder"_s, folder}});
                            found = true;
                            break;
                        }
                    }
                }
                if (!found) {
                    bare.append(folder);
                }
            }
            QStringList unused;
            for (auto it = pack.seasons.begin(); it != pack.seasons.end(); ++it) {
                if (!usedNumbers.contains(it.key())) {
                    unused.append(seasonLabel(it.key()));
                }
            }
            for (const auto &other : pack.others) {
                if (!usedNames.contains(normalized(other.first))) {
                    unused.append(other.first);
                }
            }
            shows.append(QVariantMap{
                {u"category"_s, category.value(u"name"_s).toString()},
                {u"name"_s, title.value(u"name"_s).toString()},
                {u"path"_s, titlePath},
                {u"showIcon"_s, !pack.showIcon.isEmpty()},
                {u"covered"_s, covered},
                {u"bare"_s, bare},
                {u"unused"_s, unused},
            });
        }
    }
    return QVariantMap{
        {u"ok"_s, true},
        {u"show"_s, pack.show},
        {u"creator"_s, pack.creator},
        {u"title"_s, credit(pack.name, pack.show, pack.creator)},
        {u"tip"_s, pack.tip},
        {u"looks"_s, !pack.look.isEmpty()},
        {u"date"_s, pack.date},
        {u"version"_s, pack.version},
        {u"count"_s, int(pack.data.size())},
        {u"episodeSeasons"_s, int(std::count_if(pack.seasonInfo.begin(), pack.seasonInfo.end(), [](const Pack::SeasonInfo &info) {
             return info.first > 0;
         }))},
        {u"seasonCount"_s, int(pack.seasons.size() + pack.others.size())},
        {u"known"_s, m_packs.contains(pack.id)},
        {u"shows"_s, shows},
    };
}

QVariantMap PresetStore::inspect(const QUrl &fileUrl, const QVariantList &categories)
{
    const auto fail = [](const QString &error) {
        return QVariantMap{{u"ok"_s, false}, {u"error"_s, error}};
    };
    const auto path = fileUrl.isLocalFile() ? fileUrl.toLocalFile() : fileUrl.toString();
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return fail(u"The file could not be opened."_s);
    }
    if (file.size() > MAX_ZIP_SIZE) {
        return fail(u"The file is too large to be an icon preset."_s);
    }
    Pack pack;
    QString error;
    if (!readPack(file.readAll(), pack, error)) {
        return fail(error);
    }
    auto result = describe(pack, categories);
    const auto token = QString::number(++m_tokens);
    m_pending.clear(); // one at a time
    m_pending.insert(token, pack);
    result.insert(u"token"_s, token);
    result.insert(u"file"_s, QFileInfo(path).fileName());
    return result;
}

bool PresetStore::install(const Pack &pack, QString &error)
{
    const QDir dir(u"%1/packs/%2"_s.arg(dataDir(), pack.id));
    if (!QDir().mkpath(dir.absolutePath())) {
        error = u"Could not write to the app's data folder."_s;
        return false;
    }
    // every picture under a name of our own
    QHash<QString, QString> localNames;
    const auto store = [&](const QString &name, const QString &localBase) {
        if (name.isEmpty()) {
            return QString{};
        }
        if (localNames.contains(name)) {
            return localNames.value(name);
        }
        const auto local = u"%1.%2"_s.arg(localBase, pack.formats.value(name));
        QSaveFile file(dir.absoluteFilePath(local));
        if (!file.open(QIODevice::WriteOnly) || file.write(pack.data.value(name)) < 0 || !file.commit()) {
            return QString{};
        }
        localNames.insert(name, local);
        return local;
    };
    const auto tabOf = [&dir](const QString &local) {
        return QJsonObject::fromVariantMap(Library::folderTab(QUrl::fromLocalFile(dir.absoluteFilePath(local)).toString()));
    };

    QJsonObject entry{
        {u"show"_s, pack.show},
        {u"aliases"_s, QJsonArray::fromStringList(pack.aliases)},
        {u"creator"_s, pack.creator},
        {u"date"_s, pack.date},
        {u"version"_s, pack.version},
    };
    if (!pack.name.isEmpty()) {
        entry.insert(u"name"_s, pack.name);
    }
    if (!pack.tip.isEmpty()) {
        entry.insert(u"tip"_s, pack.tip);
    }
    if (!pack.look.isEmpty()) {
        entry.insert(u"look"_s, pack.look);
    }
    bool ok = true;
    if (!pack.showIcon.isEmpty()) {
        const auto local = store(pack.showIcon, u"show"_s);
        ok = ok && !local.isEmpty();
        entry.insert(u"showIcon"_s, local);
    }
    QJsonArray seasons;
    for (auto it = pack.seasonInfo.begin(); it != pack.seasonInfo.end(); ++it) {
        QJsonObject season{
            {u"number"_s, it.key()},
            {u"folder"_s, it.value().folder},
            {u"first"_s, it.value().first},
            {u"last"_s, it.value().last},
        };
        if (pack.seasons.contains(it.key())) {
            const auto local = store(pack.seasons.value(it.key()), u"season-%1"_s.arg(it.key()));
            ok = ok && !local.isEmpty();
            season.insert(u"file"_s, local);
            season.insert(u"tab"_s, tabOf(local));
        }
        seasons.append(season);
    }
    QJsonArray others;
    int index = 0;
    for (const auto &other : pack.others) {
        const auto local = store(other.second, u"other-%1"_s.arg(++index));
        ok = ok && !local.isEmpty();
        others.append(QJsonObject{{u"name"_s, other.first}, {u"file"_s, local}, {u"tab"_s, tabOf(local)}});
    }
    if (!ok) {
        error = u"Could not write to the app's data folder."_s;
        return false;
    }
    entry.insert(u"seasons"_s, seasons);
    entry.insert(u"others"_s, others);
    m_packs.insert(pack.id, entry);
    save();
    bump();
    return true;
}

QVariantMap PresetStore::add(const QString &token)
{
    if (!m_pending.contains(token)) {
        return QVariantMap{{u"ok"_s, false}, {u"error"_s, u"The preset has to be checked again."_s}};
    }
    const auto pack = m_pending.take(token);
    QString error;
    if (!install(pack, error)) {
        return QVariantMap{{u"ok"_s, false}, {u"error"_s, error}};
    }
    return QVariantMap{{u"ok"_s, true}};
}

void PresetStore::discard(const QString &token)
{
    m_pending.remove(token);
}

QUrl PresetStore::sourceBase(const QString &source, QString &error)
{
    auto text = source.trimmed();
    if (text.isEmpty()) {
        error = u"No address is set."_s;
        return {};
    }
    // a folder on this computer
    if (text.startsWith(u"~/"_s)) {
        text = QDir::homePath() + text.mid(1);
    }
    if (text.startsWith(u"file://"_s)) {
        text = QUrl(text).toLocalFile();
    }
    if (text.startsWith(u'/')) {
        if (!QFileInfo(text).isDir()) {
            error = u"The folder %1 does not exist."_s.arg(text);
            return {};
        }
        return QUrl::fromLocalFile(QDir(text).absolutePath() + u'/');
    }
    // https://github.com/owner/repository[.git][/tree/branch[/folder]] or owner/repository
    static const QRegularExpression pattern(
        u"^(?:https?://)?(?:www\\.)?(?:github\\.com/)?([A-Za-z0-9][A-Za-z0-9-]*)/([A-Za-z0-9._-]+?)(?:\\.git)?(?:/tree/([^/]+)(?:/(.+?))?)?/?$"_s);
    const auto match = pattern.match(text);
    if (!match.hasMatch() || (text.contains(u"://"_s) && !text.contains(u"github.com/"_s))) {
        error = u"This is not the address of a GitHub repository. It should look like https://github.com/name/repository"_s;
        return {};
    }
    const auto branch = match.captured(3).isEmpty() ? u"HEAD"_s : match.captured(3);
    QString path = u"/%1/%2/%3/"_s.arg(match.captured(1), match.captured(2), branch);
    if (!match.captured(4).isEmpty()) {
        path += match.captured(4) + u'/';
    }
    QUrl url;
    url.setScheme(u"https"_s);
    url.setHost(u"raw.githubusercontent.com"_s);
    url.setPath(path);
    return url;
}

QUrl PresetStore::resolved(const QUrl &base, const QString &relative)
{
    // a plain path inside the source, nothing that leads elsewhere
    if (relative.isEmpty() || relative.startsWith(u'/') || relative.contains(u'\\') || relative.contains(u"://"_s)
        || relative.contains(u'?') || relative.contains(u'#') || relative.split(u'/').contains(u".."_s)) {
        return {};
    }
    QUrl url = base;
    url.setPath(base.path() + relative);
    return url;
}

void PresetStore::fetch(const QUrl &url, qint64 limit, const std::function<void(const QByteArray &, const QString &)> &callback)
{
    if (url.isLocalFile()) {
        QFile file(url.toLocalFile());
        if (!file.open(QIODevice::ReadOnly)) {
            callback({}, u"%1 was not found."_s.arg(url.fileName()));
        } else if (file.size() > limit) {
            callback({}, u"%1 is too large."_s.arg(url.fileName()));
        } else {
            callback(file.readAll(), {});
        }
        return;
    }
    if (url.scheme() != u"https"_s || url.host() != u"raw.githubusercontent.com"_s) {
        callback({}, u"Only GitHub repositories can be used as a source."_s);
        return;
    }
    QNetworkRequest request(url);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setTransferTimeout(30000);
    auto *reply = m_network->get(request);
    connect(reply, &QNetworkReply::downloadProgress, reply, [reply, limit](qint64 received, qint64 total) {
        if (received > limit || total > limit) {
            reply->setProperty("tooLarge", true);
            reply->abort();
        }
    });
    connect(reply, &QNetworkReply::finished, this, [reply, callback, url]() {
        reply->deleteLater();
        if (reply->property("tooLarge").toBool()) {
            callback({}, u"%1 is too large."_s.arg(url.fileName()));
        } else if (reply->error() == QNetworkReply::ContentNotFoundError) {
            callback({}, u"%1 was not found there."_s.arg(url.fileName()));
        } else if (reply->error() != QNetworkReply::NoError) {
            callback({}, u"Could not download %1: %2"_s.arg(url.fileName(), reply->errorString()));
        } else {
            callback(reply->readAll(), {});
        }
    });
}

void PresetStore::fetchIndex(const QString &source, const QVariantList &categories)
{
    QString error;
    const auto base = sourceBase(source, error);
    if (!base.isValid()) {
        Q_EMIT indexReady({}, error);
        return;
    }
    // the names of the shows of the library
    QSet<QString> showNames;
    for (const auto &categoryEntry : categories) {
        const auto category = categoryEntry.toMap();
        if (category.value(u"movies"_s).toBool()) {
            continue;
        }
        const auto titles = category.value(u"titles"_s).toList();
        for (const auto &title : titles) {
            showNames.insert(normalized(title.toMap().value(u"name"_s).toString()));
        }
    }
    showNames.remove(QString{});

    fetch(resolved(base, u"index.json"_s), MAX_INDEX_SIZE, [this, base, showNames](const QByteArray &data, const QString &fetchError) {
        if (!fetchError.isEmpty()) {
            Q_EMIT indexReady({}, fetchError);
            return;
        }
        const auto document = QJsonDocument::fromJson(data);
        if (!document.isObject() || document.object().value(u"haruna-presets"_s).toInt() != 1) {
            Q_EMIT indexReady({}, u"The index.json of this source is not a list of Haruna presets."_s);
            return;
        }
        QVariantList packs;
        const auto entries = document.object().value(u"packs"_s).toArray();
        for (const auto &value : entries) {
            const auto entry = value.toObject();
            const auto show = entry.value(u"show"_s).toString().simplified().left(200);
            const auto file = resolved(base, entry.value(u"file"_s).toString());
            if (normalized(show).isEmpty() || !file.isValid() || packs.size() >= 2000) {
                continue;
            }
            bool inLibrary = showNames.contains(normalized(show));
            const auto aliases = entry.value(u"aliases"_s).toArray();
            for (const auto &alias : aliases) {
                inLibrary = inLibrary || showNames.contains(normalized(alias.toString()));
            }
            QStringList previews;
            const auto previewEntries = entry.value(u"previews"_s).toArray();
            for (const auto &preview : previewEntries) {
                const auto url = resolved(base, preview.toString());
                if (url.isValid() && previews.size() < 8) {
                    previews.append(url.toString());
                }
            }
            const auto creator = entry.value(u"creator"_s).toString().simplified().left(100);
            const int version = std::max(1, entry.value(u"version"_s).toInt(1));
            bool added = false;
            for (auto it = m_packs.begin(); it != m_packs.end(); ++it) {
                const auto pack = it.value().toObject();
                added = added || (normalized(pack.value(u"show"_s).toString()) == normalized(show)
                                  && pack.value(u"creator"_s).toString() == creator && pack.value(u"version"_s).toInt() == version);
            }
            packs.append(QVariantMap{
                {u"show"_s, show},
                {u"creator"_s, creator},
                {u"title"_s, credit(entry.value(u"name"_s).toString().simplified().left(120), show, creator)},
                {u"tip"_s, safeTip(entry.value(u"tip"_s).toString())},
                {u"date"_s, entry.value(u"date"_s).toString().simplified().left(20)},
                {u"version"_s, version},
                {u"previews"_s, previews},
                {u"file"_s, file.toString()},
                {u"inLibrary"_s, inLibrary},
                {u"added"_s, added},
            });
        }
        Q_EMIT indexReady(packs, {});
    });
}

void PresetStore::get(const QString &fileUrl)
{
    const QUrl url(fileUrl);
    fetch(url, MAX_ZIP_SIZE, [this, fileUrl](const QByteArray &data, const QString &fetchError) {
        if (!fetchError.isEmpty()) {
            Q_EMIT getFinished(fileUrl, false, fetchError);
            return;
        }
        Pack pack;
        QString error;
        if (!readPack(data, pack, error) || !install(pack, error)) {
            Q_EMIT getFinished(fileUrl, false, error);
            return;
        }
        Q_EMIT getFinished(fileUrl, true, u"Added"_s);
    });
}
