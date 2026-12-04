/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "library.h"

#include <algorithm>

#include <QCollator>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThreadPool>

#include "librarysettings.h"

using namespace Qt::StringLiterals;

namespace
{
const QStringList VIDEO_EXTENSIONS = {u"mkv"_s,  u"mp4"_s, u"avi"_s, u"m4v"_s,  u"mov"_s, u"wmv"_s, u"webm"_s, u"mpg"_s,
                                      u"mpeg"_s, u"ts"_s,  u"m2ts"_s, u"flv"_s, u"ogm"_s, u"ogv"_s, u"divx"_s, u"3gp"_s};
const QStringList IMAGE_EXTENSIONS = {u"jpg"_s, u"jpeg"_s, u"png"_s, u"webp"_s};
// in order of preference
const QStringList POSTER_NAMES = {u"poster"_s, u"cover"_s, u"folder"_s};

bool isVideo(const QFileInfo &fi)
{
    return VIDEO_EXTENSIONS.contains(fi.suffix().toLower());
}

QCollator naturalCollator()
{
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    return collator;
}

// Lists a directory (read-only), naturally sorted: "Episode 2" before "Episode 10"
QFileInfoList listDir(const QString &path, QDir::Filters filters)
{
    auto entries = QDir(path).entryInfoList(filters | QDir::NoDotAndDotDot | QDir::Readable, QDir::NoSort);
    const auto collator = naturalCollator();
    std::sort(entries.begin(), entries.end(), [&collator](const QFileInfo &a, const QFileInfo &b) {
        return collator.compare(a.fileName(), b.fileName()) < 0;
    });
    return entries;
}

QVariantList episodesIn(const QString &path)
{
    QVariantList episodes;
    const auto files = listDir(path, QDir::Files);
    for (const auto &file : files) {
        if (!isVideo(file)) {
            continue;
        }
        episodes.append(QVariantMap{
            {u"name"_s, file.completeBaseName()},
            {u"path"_s, file.absoluteFilePath()},
        });
    }
    return episodes;
}

QString posterIn(const QString &path)
{
    QString poster;
    int bestRank = POSTER_NAMES.size();
    const auto files = listDir(path, QDir::Files);
    for (const auto &file : files) {
        if (!IMAGE_EXTENSIONS.contains(file.suffix().toLower())) {
            continue;
        }
        const int rank = POSTER_NAMES.indexOf(file.completeBaseName().toLower());
        if (rank >= 0 && rank < bestRank) {
            bestRank = rank;
            poster = file.absoluteFilePath();
        }
    }
    return poster;
}

// The custom icon the user gave a library folder in the file manager.
// The launch script copies those into the app's data folder (see haruna.sh), named after the md5 of the folder's path.
QString categoryIcon(const QString &folderPath)
{
    const auto key = QString::fromLatin1(QCryptographicHash::hash(folderPath.toUtf8(), QCryptographicHash::Md5).toHex());
    const QDir dir(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/haruna/category-icons"_s);
    const auto files = dir.entryInfoList({key + u".*"_s}, QDir::Files);
    if (files.isEmpty()) {
        return {};
    }
    const auto &file = files.first();
    // the modification time makes a changed icon a different url
    auto url = QUrl::fromLocalFile(file.absoluteFilePath());
    url.setQuery(u"t="_s + QString::number(file.lastModified().toSecsSinceEpoch()));
    return url.toString();
}

// A season as found on disk, before it is turned into a map for QML
struct SeasonEntry {
    QString name;
    // the folder the season's custom icon (if any) belongs to
    QString path;
    // 0: episodes loose in the show folder, -1: not a numbered season (Clips, Specials, ...)
    int number{-1};
    QVariantList episodes;
};

// Season number in a folder name: "Season 1", "Season 01", "S1", "S01", "Series 2",
// "<Show> Season 2", "<Show> S01 1080p ...". -1 if there is none.
int seasonNumberOfFolder(const QString &name)
{
    static const QRegularExpression word(u"\\b(?:season|series)[ ._-]*(\\d{1,2})\\b"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression letter(u"(?:^|[ ._\\-\\[(])s(\\d{1,2})(?:$|[ ._\\-\\])])"_s, QRegularExpression::CaseInsensitiveOption);
    for (const auto &expression : {word, letter}) {
        const auto match = expression.match(name);
        if (match.hasMatch()) {
            return match.captured(1).toInt();
        }
    }
    return -1;
}

// Season number in an episode's file name: "S01E01", "s2ep5", "1x05", "Season 2 ...". -1 if there is none.
int seasonNumberOfFile(const QString &name)
{
    static const QRegularExpression sxxeyy(u"(?:^|[^a-z0-9])s(\\d{1,2})[ ._-]*e(?:p)?[ ._-]*\\d{1,3}"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression nxnn(u"(?<!\\d)(\\d{1,2})x(\\d{2,3})(?!\\d)"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression word(u"\\bseason[ ._-]*(\\d{1,2})\\b"_s, QRegularExpression::CaseInsensitiveOption);
    for (const auto &expression : {sxxeyy, nxnn, word}) {
        const auto match = expression.match(name);
        if (match.hasMatch()) {
            return match.captured(1).toInt();
        }
    }
    return -1;
}

// What a season folder is called on screen
QString seasonDisplayName(const QString &folderName, int number)
{
    const auto simplified = folderName.simplified();
    static const QRegularExpression plain(u"^(?:season|series)\\s*\\d+"_s, QRegularExpression::CaseInsensitiveOption);
    if (number < 0 || plain.match(simplified).hasMatch()) {
        // "Season 1", "Season 9 [New Blood]", "Clips": as the folder is named
        return simplified;
    }
    // "S01", "<Show> S01 1080p Webrip ...": just the season
    return u"Season %1"_s.arg(number);
}

// Episodes that sit loose in one folder: one season, unless their file names say they
// belong to several (S01E01 ... S02E05, 1x05 ...), then one season per number.
QList<SeasonEntry> seasonsOfLooseEpisodes(const QString &folderPath, const QVariantList &episodes)
{
    QMap<int, QVariantList> byNumber;
    for (const auto &episode : episodes) {
        byNumber[seasonNumberOfFile(episode.toMap().value(u"name"_s).toString())].append(episode);
    }
    QList<int> numbers = byNumber.keys();
    numbers.removeAll(-1);
    if (numbers.size() < 2) {
        return {SeasonEntry{QString{}, folderPath, 0, episodes}};
    }
    QList<SeasonEntry> seasons;
    for (int number : std::as_const(numbers)) {
        seasons.append(SeasonEntry{u"Season %1"_s.arg(number), QString{}, number, byNumber.value(number)});
    }
    if (byNumber.contains(-1)) {
        seasons.append(SeasonEntry{u"Other"_s, QString{}, -1, byNumber.value(-1)});
    }
    return seasons;
}

// The seasons inside a sub folder of a show. Usually the folder is the season. If it has no
// videos itself, its sub folders are looked at (one extra level of nesting): they belong to
// the season when the folder is named like one, otherwise each of them is a season.
// A folder that has videos is never searched deeper.
QList<SeasonEntry> seasonsOfSubFolder(const QFileInfo &subFolder)
{
    const int number = seasonNumberOfFolder(subFolder.fileName());
    const auto episodes = episodesIn(subFolder.absoluteFilePath());
    if (!episodes.isEmpty()) {
        return {SeasonEntry{seasonDisplayName(subFolder.fileName(), number), subFolder.absoluteFilePath(), number, episodes}};
    }

    QList<SeasonEntry> nested;
    const auto folders = listDir(subFolder.absoluteFilePath(), QDir::Dirs);
    for (const auto &folder : folders) {
        const auto nestedEpisodes = episodesIn(folder.absoluteFilePath());
        if (nestedEpisodes.isEmpty()) {
            continue;
        }
        const int nestedNumber = seasonNumberOfFolder(folder.fileName());
        nested.append(SeasonEntry{seasonDisplayName(folder.fileName(), nestedNumber), folder.absoluteFilePath(), nestedNumber, nestedEpisodes});
    }
    if (nested.isEmpty() || number < 0) {
        return nested;
    }
    // "Season 2/<release folder>/episodes": all of it is that season
    SeasonEntry season{seasonDisplayName(subFolder.fileName(), number), subFolder.absoluteFilePath(), number, {}};
    for (const auto &entry : std::as_const(nested)) {
        season.episodes.append(entry.episodes);
    }
    return {season};
}

// returns an empty map when the folder has no videos
QVariantMap scanTitle(const QFileInfo &folder)
{
    QList<SeasonEntry> entries;

    // episodes directly in the show folder
    const auto loose = episodesIn(folder.absoluteFilePath());
    if (!loose.isEmpty()) {
        entries.append(seasonsOfLooseEpisodes(folder.absoluteFilePath(), loose));
    }

    const auto subFolders = listDir(folder.absoluteFilePath(), QDir::Dirs);
    for (const auto &subFolder : subFolders) {
        entries.append(seasonsOfSubFolder(subFolder));
    }

    // loose episodes, then the numbered seasons in order, then any other folder (Clips, Specials, ...)
    std::stable_sort(entries.begin(), entries.end(), [](const SeasonEntry &a, const SeasonEntry &b) {
        const int rankA = a.number < 0 ? 1000 : a.number;
        const int rankB = b.number < 0 ? 1000 : b.number;
        return rankA < rankB;
    });

    QVariantList seasons;
    int episodeCount = 0;
    QString firstVideo;
    for (const auto &entry : std::as_const(entries)) {
        if (firstVideo.isEmpty()) {
            firstVideo = entry.episodes.first().toMap().value(u"path"_s).toString();
        }
        episodeCount += entry.episodes.size();
        const bool ownFolder = !entry.path.isEmpty() && entry.path != folder.absoluteFilePath();
        seasons.append(QVariantMap{
            {u"name"_s, entry.name},
            {u"path"_s, entry.path},
            // the custom icon the user gave the season's folder in the file manager, if any
            {u"icon"_s, ownFolder ? categoryIcon(entry.path) : QString{}},
            {u"episodes"_s, entry.episodes},
        });
    }

    if (episodeCount == 0) {
        return {};
    }

    const auto poster = posterIn(folder.absoluteFilePath());
    return QVariantMap{
        {u"name"_s, folder.fileName()},
        {u"path"_s, folder.absoluteFilePath()},
        {u"poster"_s, poster.isEmpty() ? QString{} : QUrl::fromLocalFile(poster).toString()},
        {u"firstVideo"_s, firstVideo},
        {u"isMovie"_s, episodeCount == 1},
        {u"episodeCount"_s, episodeCount},
        {u"seasons"_s, seasons},
    };
}
}

Library::Library(QObject *parent)
    : QObject{parent}
{
    loadCache();
    refresh();
}

QVariantList Library::categories() const
{
    return m_categories;
}

bool Library::scanning() const
{
    return m_scanning;
}

QStringList Library::folders() const
{
    return LibrarySettings::folders();
}

QStringList Library::missingFolders() const
{
    return m_missingFolders;
}

int Library::titleCount() const
{
    int count = 0;
    for (const auto &category : m_categories) {
        count += category.toMap().value(u"titles"_s).toList().size();
    }
    return count;
}

void Library::refresh()
{
    if (m_scanning) {
        m_rescanQueued = true;
        return;
    }
    m_scanning = true;
    Q_EMIT scanningChanged();

    const auto folders = LibrarySettings::folders();
    QPointer self(this);
    QThreadPool::globalInstance()->start([self, folders]() {
        const auto result = scan(folders);
        QMetaObject::invokeMethod(qApp, [self, result]() {
            if (!self) {
                return;
            }
            self->setResult(result);
            self->m_scanning = false;
            Q_EMIT self->scanningChanged();
            if (self->m_rescanQueued) {
                self->m_rescanQueued = false;
                self->refresh();
            }
        });
    });
}

void Library::addFolder(const QUrl &folder)
{
    const auto path = folder.toLocalFile();
    auto folders = LibrarySettings::folders();
    if (path.isEmpty() || folders.contains(path)) {
        return;
    }
    folders.append(path);
    LibrarySettings::setFolders(folders);
    LibrarySettings::self()->save();
    Q_EMIT foldersChanged();
    refresh();
}

void Library::removeFolder(const QString &folder)
{
    auto folders = LibrarySettings::folders();
    if (folders.removeAll(folder) == 0) {
        return;
    }
    LibrarySettings::setFolders(folders);
    LibrarySettings::self()->save();
    Q_EMIT foldersChanged();
    refresh();
}

Library::ScanResult Library::scan(const QStringList &folders)
{
    ScanResult result;
    for (const auto &folderPath : folders) {
        const QFileInfo folder(folderPath);
        if (!folder.isDir()) {
            result.missingFolders.append(folderPath);
            continue;
        }

        QVariantList titles;
        const auto entries = listDir(folder.absoluteFilePath(), QDir::Dirs | QDir::Files);
        for (const auto &entry : entries) {
            if (entry.isDir()) {
                const auto title = scanTitle(entry);
                if (!title.isEmpty()) {
                    titles.append(title);
                }
            } else if (isVideo(entry)) {
                // a video file directly in the library folder is a movie
                const QVariantMap episode{{u"name"_s, entry.completeBaseName()}, {u"path"_s, entry.absoluteFilePath()}};
                titles.append(QVariantMap{
                    {u"name"_s, entry.completeBaseName()},
                    {u"path"_s, entry.absoluteFilePath()},
                    {u"poster"_s, QString{}},
                    {u"firstVideo"_s, entry.absoluteFilePath()},
                    {u"isMovie"_s, true},
                    {u"episodeCount"_s, 1},
                    {u"seasons"_s, QVariantList{QVariantMap{{u"name"_s, QString{}}, {u"episodes"_s, QVariantList{episode}}}}},
                });
            }
        }

        result.categories.append(QVariantMap{
            {u"name"_s, folder.fileName()},
            {u"path"_s, folder.absoluteFilePath()},
            // the path as configured: that is what the launch script names the icon copy after
            {u"icon"_s, categoryIcon(folderPath)},
            {u"titles"_s, titles},
        });
    }
    return result;
}

void Library::setResult(const ScanResult &result)
{
    if (result.categories == m_categories && result.missingFolders == m_missingFolders) {
        return;
    }
    m_categories = result.categories;
    m_missingFolders = result.missingFolders;
    Q_EMIT categoriesChanged();
    saveCache();
}

QString Library::cacheFilePath()
{
    // the app's own cache folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/haruna/library.json"_s;
}

void Library::loadCache()
{
    QFile file(cacheFilePath());
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    const auto root = QJsonDocument::fromJson(file.readAll()).object();
    // a cache made for a different set of folders is useless
    if (root.value(u"folders"_s).toVariant().toStringList() != LibrarySettings::folders()) {
        return;
    }
    m_categories = root.value(u"categories"_s).toArray().toVariantList();
}

void Library::saveCache() const
{
    const auto path = cacheFilePath();
    if (!QDir().mkpath(QFileInfo(path).absolutePath())) {
        return;
    }
    QJsonObject root;
    root.insert(u"folders"_s, QJsonArray::fromStringList(LibrarySettings::folders()));
    root.insert(u"categories"_s, QJsonArray::fromVariantList(m_categories));
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
        file.commit();
    }
}

#include "moc_library.cpp"
