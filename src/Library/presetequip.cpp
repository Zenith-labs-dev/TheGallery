/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "presetequip.h"

#include <QCollator>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTextStream>
#include <QThreadPool>

using namespace Qt::StringLiterals;

namespace
{
const QStringList VIDEO_EXTENSIONS = {u"mkv"_s,  u"mp4"_s, u"avi"_s, u"m4v"_s,  u"mov"_s, u"wmv"_s, u"webm"_s, u"mpg"_s,
                                      u"mpeg"_s, u"ts"_s,  u"m2ts"_s, u"flv"_s, u"ogm"_s, u"ogv"_s, u"divx"_s, u"3gp"_s};
constexpr int MAX_SOURCE_FILES = 20000;

bool isVideo(const QFileInfo &file)
{
    return VIDEO_EXTENSIONS.contains(file.suffix().toLower());
}

struct Episode {
    int season{-1};
    int episode{-1};
    int absolute{-1};
};

// name: a file name without its extension
Episode parseEpisode(const QString &name)
{
    Episode result;
    // S12E03, s12.e03, S12 - E03, 12x03, "Season 12 Episode 3"
    static const QRegularExpression seasonEpisode(u"(?<![A-Za-z0-9])S(\\d{1,2})[ ._-]*E(?:P)?(\\d{1,4})(?!\\d)"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression crossed(u"(?<![A-Za-z0-9])(\\d{1,2})x(\\d{2,4})(?![A-Za-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression worded(u"Season[ ._-]*(\\d{1,2})[ ._,-]*(?:Episode|Ep)[ ._-]*(\\d{1,4})"_s, QRegularExpression::CaseInsensitiveOption);
    for (const auto *pattern : {&seasonEpisode, &worded, &crossed}) {
        const auto match = pattern->match(name);
        if (match.hasMatch()) {
            result.season = match.captured(1).toInt();
            result.episode = match.captured(2).toInt();
            return result;
        }
    }

    // An overall number: what is left once everything that is a number but not an episode
    // is taken out (tags in brackets, resolutions, codecs, years, checksums, versions).
    QString text = name;
    static const QRegularExpression brackets(u"\\[[^\\]]*\\]|\\([^)]*\\)|\\{[^}]*\\}"_s);
    text.replace(brackets, u" "_s);
    static const QRegularExpression noise(
        u"\\b(\\d{3,4}[pi]|\\d{3,4}x\\d{3,4}|[xh][ .]?26[45]|hevc|avc|av1|10[ -]?bit|8[ -]?bit|hi10p?|aac(\\d\\.\\d)?|ac3|e?ac-?3|dts|flac|opus|"
        u"mp3|ddp?\\d\\.\\d|\\d\\.\\d(ch)?|4k|uhd|hdr\\d*|bd|blu-?ray|web-?dl|web-?rip|hdtv|dvd(rip)?|(19|20)\\d{2})\\b"_s,
        QRegularExpression::CaseInsensitiveOption);
    text.replace(noise, u" "_s);
    // "Episode 215", "Ep 215", "E215", "#215"
    static const QRegularExpression marked(u"(?:Episode|Ep\\.?|E|#)[ ._-]*(\\d{1,4})(?:v\\d)?(?![A-Za-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    auto match = marked.match(text);
    if (match.hasMatch()) {
        result.absolute = match.captured(1).toInt();
        return result;
    }
    // a number standing on its own: "Bleach - 215", "Bleach 215 - The Title", "215. Title"; the last such one
    static const QRegularExpression alone(u"(?<![A-Za-z0-9])(\\d{1,4})(?:v\\d)?(?![A-Za-z0-9])"_s);
    auto it = alone.globalMatch(text);
    // a leading number is the episode when the name starts with it ("215 - Title")
    static const QRegularExpression leading(u"^\\s*(\\d{1,4})(?:v\\d)?\\s*[-._ ]"_s);
    match = leading.match(text);
    if (match.hasMatch()) {
        result.absolute = match.captured(1).toInt();
        return result;
    }
    int last = -1;
    while (it.hasNext()) {
        last = it.next().captured(1).toInt();
    }
    result.absolute = last;
    return result;
}

// "Season 3", "Season 03", "S03", "Series 3", "Season 17 [Something]": 3, 3, 3, 3, 17; -1 for any other folder
int seasonOfFolder(const QString &name)
{
    static const QRegularExpression pattern(u"^\\s*(?:Season|Series|S)[ ._-]*0*(\\d{1,4})(?!\\d)"_s, QRegularExpression::CaseInsensitiveOption);
    const auto match = pattern.match(name);
    return match.hasMatch() ? match.captured(1).toInt() : -1;
}

// a folder name of the preset that is safe to create: one plain name, nothing that leads elsewhere
QString safeFolderName(const QString &name)
{
    QString safe = name.simplified();
    static const QRegularExpression unsafe(u"[\\\\/:*?\"<>|\\x00-\\x1f]"_s);
    safe.replace(unsafe, u" "_s);
    safe = safe.simplified();
    while (safe.endsWith(u'.') || safe.endsWith(u' ')) {
        safe.chop(1);
    }
    if (safe.isEmpty() || safe == u"."_s || safe == u".."_s || safe.startsWith(u'.')) {
        return {};
    }
    return safe.left(120);
}

bool isInside(const QString &path, const QString &folder)
{
    const auto cleanPath = QDir::cleanPath(path);
    const auto cleanFolder = QDir::cleanPath(folder);
    return cleanPath.startsWith(cleanFolder + u'/');
}

// The show folder that may be written to: an existing folder inside one of the library
// folders (not a library folder itself). Returns why not, empty if it is fine.
QString sizeText(double bytes);

QString targetProblem(const QString &targetDir, const QStringList &libraryFolders)
{
    const QFileInfo target(targetDir);
    if (targetDir.isEmpty() || !target.isAbsolute() || !target.isDir()) {
        return u"The target show folder does not exist."_s;
    }
    const auto canonical = target.canonicalFilePath();
    for (const auto &folder : libraryFolders) {
        const auto libraryFolder = QFileInfo(folder).canonicalFilePath();
        if (!libraryFolder.isEmpty() && isInside(canonical, libraryFolder)) {
            return {};
        }
    }
    return u"The target has to be a show folder inside one of your library folders."_s;
}

// Why nothing can be copied into the show folder at targetPath (into its season folders
// named in folders, where they exist), or empty. Asked before anything is written, so that a
// folder that is read-only or too full is found out at once and not halfway.
QString writeProblem(const QString &targetPath, const QStringList &folders, double bytes)
{
    const QStorageInfo storage(targetPath);
    if (!QFileInfo(targetPath).isWritable() || (storage.isValid() && storage.isReadOnly())) {
        return u"This folder is read-only for The Gallery, so nothing was copied."_s;
    }
    for (const auto &folder : folders) {
        const QFileInfo info(u"%1/%2"_s.arg(targetPath, folder));
        if (info.exists() && !info.isWritable()) {
            return u"The folder \"%1\" is read-only for The Gallery, so nothing was copied."_s.arg(folder);
        }
    }
    // (a little room is kept free)
    if (storage.isValid() && bytes + 64.0 * 1024 * 1024 > double(storage.bytesAvailable())) {
        return u"There is not enough free space (%1 needed, %2 free), so nothing was copied."_s.arg(sizeText(bytes), sizeText(double(storage.bytesAvailable())));
    }
    return {};
}

QString sizeText(double bytes)
{
    if (bytes >= 1024.0 * 1024 * 1024) {
        return u"%1 GB"_s.arg(bytes / (1024.0 * 1024 * 1024), 0, 'f', 1);
    }
    if (bytes >= 1024.0 * 1024) {
        return u"%1 MB"_s.arg(bytes / (1024.0 * 1024), 0, 'f', 1);
    }
    return u"%1 KB"_s.arg(bytes / 1024.0, 0, 'f', 1);
}
}

PresetEquip *PresetEquip::instance()
{
    static PresetEquip equip;
    return &equip;
}

PresetEquip *PresetEquip::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

PresetEquip::PresetEquip()
    : QObject{nullptr}
{
}

bool PresetEquip::copying() const
{
    return m_copying;
}

QVariantList PresetEquip::seasonRanges(const QVariantMap &title)
{
    QVariantList ranges;
    const auto titlePath = title.value(u"path"_s).toString();
    int previousLast = 0;
    bool chainKnown = true;
    const auto seasons = title.value(u"seasons"_s).toList();
    for (const auto &entry : seasons) {
        const auto season = entry.toMap();
        const auto path = season.value(u"path"_s).toString();
        if (path.isEmpty() || path == titlePath) {
            continue;
        }
        const int number = season.contains(u"number"_s) ? season.value(u"number"_s).toInt() : seasonOfFolder(QFileInfo(path).fileName());
        const auto episodes = season.value(u"episodes"_s).toList();
        int lowest = 0;
        int highest = 0;
        bool local = false;
        // the season number the files carry, if they all carry the same one (-1: none, -2: several)
        int fileSeason = -1;
        for (const auto &episodeEntry : episodes) {
            const auto parsed = parseEpisode(episodeEntry.toMap().value(u"name"_s).toString());
            const int value = parsed.season >= 0 ? parsed.episode : parsed.absolute;
            local = local || parsed.season >= 0;
            if (parsed.season >= 0 && fileSeason != -2) {
                fileSeason = fileSeason == -1 || fileSeason == parsed.season ? parsed.season : -2;
            } else if (parsed.season < 0 && fileSeason >= 0) {
                fileSeason = -2;
            }
            if (value > 0) {
                lowest = lowest == 0 ? value : std::min(lowest, value);
                highest = std::max(highest, value);
            }
        }
        int first = 0;
        int last = 0;
        if (number >= 0 && highest > 0) {
            // numbered within the season (S02E01, or starting again at 1): after the season before
            // (but S02 Ep26 after S01 Ep25 goes on counting through the show: overall numbers)
            const bool goesOn = previousLast > 0 && lowest == previousLast + 1 && lowest > 1;
            if (!goesOn && (local || (previousLast > 0 && lowest <= previousLast))) {
                if (chainKnown) {
                    first = previousLast + 1;
                    // (files that go on counting from another season's: S17E14 to S17E26 are 13)
                    last = previousLast + (fileSeason >= 0 && fileSeason != number ? highest - lowest + 1 : highest);
                }
            } else {
                first = lowest;
                last = highest;
            }
        }
        if (number >= 0) {
            chainKnown = last > 0;
            previousLast = last;
        }
        ranges.append(QVariantMap{
            {u"number"_s, number},
            {u"folder"_s, QFileInfo(path).fileName()},
            {u"name"_s, season.value(u"name"_s).toString()},
            {u"first"_s, first},
            {u"last"_s, last},
            {u"count"_s, int(episodes.size())},
            {u"fileSeason"_s, fileSeason},
            {u"fileFirst"_s, lowest},
            {u"fileLast"_s, highest},
        });
    }
    // files that carry another season's number (S17E14 in "Season 18"): each season those
    // files are spread over gets its share of them, the season of that number too
    QSet<int> spreadSeasons;
    for (const auto &entry : std::as_const(ranges)) {
        const auto range = entry.toMap();
        const int fileSeason = range.value(u"fileSeason"_s).toInt();
        if (fileSeason >= 0 && range.value(u"number"_s).toInt() >= 0 && fileSeason != range.value(u"number"_s).toInt()) {
            spreadSeasons.insert(fileSeason);
        }
    }
    for (auto &entry : ranges) {
        auto range = entry.toMap();
        const int fileSeason = range.value(u"fileSeason"_s).toInt();
        if (fileSeason >= 0 && spreadSeasons.contains(fileSeason) && range.value(u"number"_s).toInt() >= 0 && range.value(u"fileFirst"_s).toInt() > 0) {
            range.insert(u"namedSeason"_s, fileSeason);
            range.insert(u"namedFirst"_s, range.value(u"fileFirst"_s));
            range.insert(u"namedLast"_s, range.value(u"fileLast"_s));
            entry = range;
        }
    }
    return ranges;
}

QVariantMap PresetEquip::plan(const QString &sourceDir, const QString &targetDir, const QVariantList &seasons, int onlySeason,
                              const QStringList &libraryFolders) const
{
    const auto fail = [](const QString &error) {
        return QVariantMap{{u"ok"_s, false}, {u"error"_s, error}};
    };
    const QFileInfo source(sourceDir);
    if (sourceDir.isEmpty() || !source.isAbsolute() || !source.isDir()) {
        return fail(u"The source folder does not exist."_s);
    }
    const auto problem = targetProblem(targetDir, libraryFolders);
    if (!problem.isEmpty()) {
        return fail(problem);
    }
    const auto sourcePath = source.canonicalFilePath();
    const auto targetPath = QFileInfo(targetDir).canonicalFilePath();
    if (sourcePath == targetPath || isInside(sourcePath, targetPath) || isInside(targetPath, sourcePath)) {
        return fail(u"The source and the target folder must not be inside each other."_s);
    }

    // the preset's seasons
    struct Season {
        int number{-1};
        QString folder;
        int first{0};
        int last{0};
        // files named S<namedSeason>E<namedFirst..namedLast> are this season's; -1: no such rule
        int namedSeason{-1};
        int namedFirst{0};
        int namedLast{0};
    };
    QList<Season> presetSeasons;
    for (const auto &entry : seasons) {
        const auto season = entry.toMap();
        Season item;
        item.number = season.value(u"number"_s).toInt();
        item.folder = safeFolderName(season.value(u"folder"_s).toString());
        item.first = season.value(u"first"_s).toInt();
        item.last = season.value(u"last"_s).toInt();
        if (season.contains(u"namedSeason"_s) && season.value(u"namedSeason"_s).toInt() >= 0 && season.value(u"namedFirst"_s).toInt() > 0) {
            item.namedSeason = season.value(u"namedSeason"_s).toInt();
            item.namedFirst = season.value(u"namedFirst"_s).toInt();
            item.namedLast = season.value(u"namedLast"_s).toInt();
        }
        if (item.number >= 0 && !item.folder.isEmpty()) {
            presetSeasons.append(item);
        }
    }
    if (presetSeasons.isEmpty()) {
        return fail(u"This preset has no list of seasons and episodes."_s);
    }

    // the season folders the show already has, by number: such a folder is used whatever it is called
    QHash<int, QString> existingFolders;
    const auto subFolders = QDir(targetPath).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const auto &folder : subFolders) {
        const int number = seasonOfFolder(folder.fileName());
        if (number >= 0 && !existingFolders.contains(number)) {
            existingFolders.insert(number, folder.fileName());
        }
    }

    // the ones of them that files would be copied into
    QStringList usedFolders;

    QFileInfoList videos;
    int otherFiles = 0;
    QDirIterator it(sourcePath, QDir::Files | QDir::Readable, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QFileInfo file(it.next());
        if (!isVideo(file)) {
            ++otherFiles;
            continue;
        }
        videos.append(file);
        if (videos.size() > MAX_SOURCE_FILES) {
            return fail(u"There are too many files in the source folder."_s);
        }
    }
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(videos.begin(), videos.end(), [&collator](const QFileInfo &a, const QFileInfo &b) {
        return collator.compare(a.absoluteFilePath(), b.absoluteFilePath()) < 0;
    });

    QVariantList items;
    QStringList newFolders;
    QSet<QString> plannedTargets;
    double copyBytes = 0;
    int copyCount = 0;
    int presentCount = 0;
    int unplacedCount = 0;
    int otherSeasonCount = 0;
    const QDir sourceRoot(sourcePath);
    for (const auto &file : std::as_const(videos)) {
        const auto parsed = parseEpisode(file.completeBaseName());
        const Season *season = nullptr;
        QString note;
        if (parsed.season >= 0) {
            // a season number the preset spreads over several seasons (S17E01 to S17E40 over
            // seasons 17 to 19): the season whose share of those episodes it is in
            bool spread = false;
            for (const auto &candidate : std::as_const(presetSeasons)) {
                if (candidate.namedSeason != parsed.season) {
                    continue;
                }
                spread = true;
                if (parsed.episode >= candidate.namedFirst && parsed.episode <= candidate.namedLast) {
                    season = &candidate;
                    break;
                }
            }
            if (!season && spread) {
                note = u"Episode %1 of season %2 is in none of the preset's seasons"_s.arg(parsed.episode).arg(parsed.season);
            } else if (!season) {
                for (const auto &candidate : std::as_const(presetSeasons)) {
                    if (candidate.number == parsed.season) {
                        season = &candidate;
                    }
                }
                if (!season) {
                    note = u"Season %1 is not in the preset"_s.arg(parsed.season);
                }
            }
        } else if (parsed.absolute > 0) {
            for (const auto &candidate : std::as_const(presetSeasons)) {
                if (candidate.first > 0 && parsed.absolute >= candidate.first && parsed.absolute <= candidate.last) {
                    season = &candidate;
                    break;
                }
            }
            if (!season) {
                note = u"Episode %1 is in none of the preset's seasons"_s.arg(parsed.absolute);
            }
        } else {
            note = u"No episode number in the name"_s;
        }
        if (season && onlySeason >= 0 && season->number != onlySeason) {
            ++otherSeasonCount;
            continue; // not the season that was asked for
        }

        QVariantMap item{
            {u"name"_s, sourceRoot.relativeFilePath(file.absoluteFilePath())},
            {u"source"_s, file.absoluteFilePath()},
            {u"size"_s, double(file.size())},
            {u"season"_s, season ? season->number : -1},
        };
        if (!season) {
            item.insert(u"status"_s, u"unplaced"_s);
            item.insert(u"note"_s, note);
            ++unplacedCount;
            items.append(item);
            continue;
        }
        const bool folderExists = existingFolders.contains(season->number);
        const auto folder = folderExists ? existingFolders.value(season->number) : season->folder;
        const auto target = u"%1/%2/%3"_s.arg(targetPath, folder, file.fileName());
        item.insert(u"folder"_s, folder);
        item.insert(u"target"_s, target);
        item.insert(u"episode"_s, parsed.season >= 0 ? u"S%1E%2"_s.arg(parsed.season, 2, 10, QLatin1Char('0')).arg(parsed.episode, 2, 10, QLatin1Char('0'))
                                                       : QString::number(parsed.absolute));
        const QFileInfo existing(target);
        if (existing.exists()) {
            if (existing.isFile() && existing.size() == file.size()) {
                item.insert(u"status"_s, u"present"_s);
                item.insert(u"note"_s, u"Already there"_s);
                ++presentCount;
            } else {
                item.insert(u"status"_s, u"conflict"_s);
                item.insert(u"note"_s, u"A different file with this name is there: left alone"_s);
                ++unplacedCount;
            }
        } else if (plannedTargets.contains(target.toLower())) {
            item.insert(u"status"_s, u"conflict"_s);
            item.insert(u"note"_s, u"Another file of the source has the same name"_s);
            ++unplacedCount;
        } else {
            plannedTargets.insert(target.toLower());
            item.insert(u"status"_s, u"copy"_s);
            item.insert(u"note"_s, folderExists ? QString{} : u"New folder"_s);
            copyBytes += file.size();
            ++copyCount;
            if (!folderExists && !newFolders.contains(folder)) {
                newFolders.append(folder);
            }
            if (folderExists && !usedFolders.contains(folder)) {
                usedFolders.append(folder);
            }
        }
        items.append(item);
    }

    QStringList readOnlyFolders;
    for (const auto &folder : std::as_const(usedFolders)) {
        if (!QFileInfo(u"%1/%2"_s.arg(targetPath, folder)).isWritable()) {
            readOnlyFolders.append(folder);
        }
    }

    const QStorageInfo storage(targetPath);
    const double freeBytes = storage.isValid() ? double(storage.bytesAvailable()) : -1;
    // a little room is kept free
    const bool enoughSpace = freeBytes < 0 || copyBytes + 64.0 * 1024 * 1024 <= freeBytes;
    return QVariantMap{
        {u"ok"_s, true},
        {u"items"_s, items},
        {u"copyCount"_s, copyCount},
        {u"copyBytes"_s, copyBytes},
        {u"copyText"_s, sizeText(copyBytes)},
        {u"presentCount"_s, presentCount},
        {u"unplacedCount"_s, unplacedCount},
        {u"otherSeasonCount"_s, otherSeasonCount},
        {u"otherFiles"_s, otherFiles},
        {u"newFolders"_s, newFolders},
        {u"freeBytes"_s, freeBytes},
        {u"freeText"_s, freeBytes < 0 ? u"unknown"_s : sizeText(freeBytes)},
        {u"enoughSpace"_s, enoughSpace},
        {u"writable"_s, QFileInfo(targetPath).isWritable() && !(storage.isValid() && storage.isReadOnly()) && readOnlyFolders.isEmpty()},
        {u"readOnlyFolders"_s, readOnlyFolders},
    };
}

void PresetEquip::cancel()
{
    m_cancel = true;
}

void PresetEquip::copy(const QVariantMap &plan, const QString &targetDir, const QStringList &libraryFolders)
{
    if (m_copying) {
        return;
    }
    // (checked again here: the plan comes back from the page)
    if (!targetProblem(targetDir, libraryFolders).isEmpty()) {
        Q_EMIT finished(QVariantMap{{u"copied"_s, 0}, {u"failed"_s, 0}, {u"problems"_s, QStringList{targetProblem(targetDir, libraryFolders)}}});
        return;
    }
    const auto targetPath = QFileInfo(targetDir).canonicalFilePath();

    struct Job {
        QString source;
        QString folder;
        QString fileName;
        qint64 size{0};
    };
    QList<Job> jobs;
    double totalBytes = 0;
    const auto items = plan.value(u"items"_s).toList();
    for (const auto &entry : items) {
        const auto item = entry.toMap();
        if (item.value(u"status"_s).toString() != u"copy"_s) {
            continue;
        }
        Job job;
        job.source = item.value(u"source"_s).toString();
        job.folder = safeFolderName(item.value(u"folder"_s).toString());
        job.fileName = QFileInfo(job.source).fileName();
        job.size = QFileInfo(job.source).size();
        // only a video, into a folder directly inside the show's folder
        if (job.folder.isEmpty() || job.fileName.isEmpty() || !isVideo(QFileInfo(job.source))) {
            continue;
        }
        totalBytes += job.size;
        jobs.append(job);
    }

    // read-only, or not enough room for all of it: nothing is copied at all
    QStringList folders;
    for (const auto &job : std::as_const(jobs)) {
        if (!folders.contains(job.folder)) {
            folders.append(job.folder);
        }
    }
    const auto blocked = writeProblem(targetPath, folders, totalBytes);
    if (!blocked.isEmpty()) {
        Q_EMIT finished(QVariantMap{{u"copied"_s, 0}, {u"skipped"_s, 0}, {u"failed"_s, 0}, {u"total"_s, int(jobs.size())},
                                    {u"nothing"_s, true}, {u"problems"_s, QStringList{blocked}}});
        return;
    }

    const auto logDir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/presets/equip-logs"_s;
    QDir().mkpath(logDir);
    const auto logPath = u"%1/equip-%2.log"_s.arg(logDir, QDateTime::currentDateTime().toString(u"yyyy-MM-dd_HH-mm-ss"_s));

    m_cancel = false;
    m_copying = true;
    Q_EMIT copyingChanged();

    QPointer<PresetEquip> self(this);
    QThreadPool::globalInstance()->start([self, jobs, targetPath, totalBytes, logPath]() {
        QFile logFile(logPath);
        logFile.open(QIODevice::WriteOnly | QIODevice::Text);
        QTextStream log(&logFile);
        const auto stamp = []() {
            return QDateTime::currentDateTime().toString(u"HH:mm:ss"_s);
        };
        log << "Equip into " << targetPath << "\n" << jobs.size() << " files to copy, " << sizeText(totalBytes) << "\n\n";

        int copied = 0;
        int skipped = 0;
        int failed = 0;
        bool cancelled = false;
        double doneBytes = 0;
        double copiedBytes = 0;
        QStringList problems;
        QStringList skippedNames;
        const auto report = [&](int index, const QString &current) {
            if (self) {
                QMetaObject::invokeMethod(self, [self, index, total = int(jobs.size()), doneBytes, totalBytes, current]() {
                    Q_EMIT self->progress(index, total, doneBytes, totalBytes, current);
                }, Qt::QueuedConnection);
            }
        };

        for (int index = 0; index < jobs.size(); ++index) {
            if (!self || self->m_cancel) {
                cancelled = true;
                log << stamp() << "  CANCELLED: " << (jobs.size() - index) << " files were not copied\n";
                break;
            }
            const auto &job = jobs.at(index);
            const auto folderPath = u"%1/%2"_s.arg(targetPath, job.folder);
            const auto target = u"%1/%2"_s.arg(folderPath, job.fileName);
            report(index, job.fileName);

            // the season folder: created if it is missing, directly inside the show's folder
            if (!QFileInfo(folderPath).isDir()) {
                if (QFileInfo::exists(folderPath) || !QDir(targetPath).mkdir(job.folder)) {
                    ++failed;
                    problems.append(u"Could not create the folder %1"_s.arg(job.folder));
                    log << stamp() << "  FAILED   could not create folder " << folderPath << "\n";
                    doneBytes += job.size;
                    continue;
                }
                log << stamp() << "  FOLDER   created " << folderPath << "\n";
            }
            // never over a file that is there
            if (QFileInfo::exists(target)) {
                ++skipped;
                skippedNames.append(job.fileName);
                log << stamp() << "  SKIPPED  already there: " << target << "\n";
                doneBytes += job.size;
                continue;
            }
            QFile in(job.source);
            QFile out(target);
            if (!in.open(QIODevice::ReadOnly)) {
                ++failed;
                problems.append(u"Could not read %1"_s.arg(job.fileName));
                log << stamp() << "  FAILED   could not read " << job.source << "\n";
                doneBytes += job.size;
                continue;
            }
            // NewOnly: fails if a file of this name exists, nothing is ever overwritten
            if (!out.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
                ++failed;
                problems.append(u"Could not write %1 (%2)"_s.arg(job.fileName, out.errorString()));
                log << stamp() << "  FAILED   could not create " << target << ": " << out.errorString() << "\n";
                doneBytes += job.size;
                continue;
            }
            bool ok = true;
            qint64 written = 0;
            QByteArray buffer(4 * 1024 * 1024, Qt::Uninitialized);
            int sinceReport = 0;
            while (true) {
                const qint64 got = in.read(buffer.data(), buffer.size());
                if (got < 0) {
                    ok = false;
                    break;
                }
                if (got == 0) {
                    break;
                }
                if (out.write(buffer.constData(), got) != got) {
                    ok = false;
                    break;
                }
                written += got;
                doneBytes += got;
                if (++sinceReport >= 8) {
                    sinceReport = 0;
                    report(index, job.fileName);
                }
            }
            ok = ok && out.flush();
            out.close();
            in.close();
            // the copy is checked: as large as the original
            const qint64 result = QFileInfo(target).size();
            if (!ok || result != job.size || written != job.size) {
                ++failed;
                problems.append(u"%1 was not copied completely. The incomplete copy was left in \"%2\": check it and remove it yourself."_s.arg(job.fileName, job.folder));
                log << stamp() << "  FAILED   incomplete copy (" << result << " of " << job.size << " bytes), left as it is: " << target << "\n";
                doneBytes += job.size - written;
                continue;
            }
            ++copied;
            copiedBytes += job.size;
            log << stamp() << "  COPIED   " << job.source << "  ->  " << target << "  (" << job.size << " bytes, size checked)\n";
        }
        log << "\nCopied " << copied << ", skipped " << skipped << ", failed " << failed << (cancelled ? ", cancelled" : "") << "\n";
        log.flush();
        logFile.close();

        if (self) {
            QMetaObject::invokeMethod(self, [=]() {
                self->m_copying = false;
                Q_EMIT self->copyingChanged();
                Q_EMIT self->finished(QVariantMap{
                    {u"copied"_s, copied},
                    {u"skipped"_s, skipped},
                    {u"failed"_s, failed},
                    {u"cancelled"_s, cancelled},
                    {u"total"_s, int(jobs.size())},
                    {u"bytesText"_s, sizeText(copiedBytes)},
                    {u"log"_s, logPath},
                    {u"problems"_s, problems},
                    {u"skippedNames"_s, skippedNames},
                });
            }, Qt::QueuedConnection);
        }
    });
}
