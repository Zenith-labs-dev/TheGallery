/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "library.h"
#include "hiddenstore.h"
#include "seasonorder.h"
#include "libraries.h"
#include "posterstore.h"

#include <algorithm>
#include <atomic>
#include <memory>
#include <numeric>

#include <QCollator>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QHash>
#include <QFile>
#include <QFileInfo>
#include <QCursor>
#include <QGuiApplication>
#include <QImage>
#include <QQueue>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QThread>
#include <QThreadPool>
#include <QUrl>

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

// as the file manager shows a folder: its folders first, then its files
QFileInfoList foldersFirst(const QString &path)
{
    return listDir(path, QDir::Dirs) + listDir(path, QDir::Files);
}

// title (a show, movie, collection or genre) without what was removed from the library;
// an empty map when nothing of it is left
QVariantMap visibleTitle(QVariantMap title, const QSet<QString> &hidden)
{
    const auto path = title.value(u"path"_s).toString();
    if (hidden.contains(path)) {
        return {};
    }
    if (title.value(u"genre"_s).toBool()) {
        QVariantList titles;
        int movieCount = 0;
        const auto all = title.value(u"titles"_s).toList();
        for (const auto &entry : all) {
            const auto visible = visibleTitle(entry.toMap(), hidden);
            if (visible.isEmpty()) {
                continue;
            }
            movieCount += visible.value(u"collection"_s).toBool() ? visible.value(u"movies"_s).toList().size() : 1;
            titles.append(visible);
        }
        // (a folder that has nothing left in it stays, as an empty folder)
        title[u"titles"_s] = titles;
        title[u"movieCount"_s] = movieCount;
        title[u"episodeCount"_s] = movieCount;
        title[u"firstVideo"_s] = titles.isEmpty() ? QVariant(QString{}) : titles.first().toMap().value(u"firstVideo"_s);
        return title;
    }
    if (title.value(u"collection"_s).toBool()) {
        QVariantList movies;
        const auto all = title.value(u"movies"_s).toList();
        for (const auto &movie : all) {
            if (!hidden.contains(movie.toMap().value(u"path"_s).toString())) {
                movies.append(movie);
            }
        }
        title[u"movies"_s] = movies;
    }

    QVariantList seasons;
    int episodeCount = 0;
    QString firstVideo;
    const auto allSeasons = title.value(u"seasons"_s).toList();
    for (const auto &entry : allSeasons) {
        auto season = entry.toMap();
        if (hidden.contains(HiddenStore::seasonKey(path, season.value(u"path"_s).toString(), season.value(u"name"_s).toString()))) {
            continue;
        }
        QVariantList episodes;
        const auto allEpisodes = season.value(u"episodes"_s).toList();
        for (const auto &episode : allEpisodes) {
            if (!hidden.contains(episode.toMap().value(u"path"_s).toString())) {
                episodes.append(episode);
            }
        }
        if (firstVideo.isEmpty() && !episodes.isEmpty()) {
            firstVideo = episodes.first().toMap().value(u"path"_s).toString();
        }
        episodeCount += episodes.size();
        season[u"episodes"_s] = episodes;
        seasons.append(season);
    }
    // the order the user dragged the season folders into: those first, as they were put; a
    // season that came later follows at the end, one that is gone is simply not there
    const auto order = SeasonOrder::instance()->orderFor(path);
    if (!order.isEmpty()) {
        const auto placeOf = [&order, &path](const QVariant &entry) {
            const auto season = entry.toMap();
            const int place = order.indexOf(HiddenStore::seasonKey(path, season.value(u"path"_s).toString(), season.value(u"name"_s).toString()));
            return place < 0 ? int(order.size()) : place;
        };
        std::stable_sort(seasons.begin(), seasons.end(), [&placeOf](const QVariant &a, const QVariant &b) {
            return placeOf(a) < placeOf(b);
        });
    }
    title[u"seasons"_s] = seasons;
    title[u"episodeCount"_s] = episodeCount;
    title[u"firstVideo"_s] = firstVideo;
    return title;
}

// The episode's number in the name of its file (without the extension), with the season
// where the name says it: "S03E01", "S01 Ep 01", "3x01", "S3: Episode 1", "Episode 1",
// "Ep 1", "E01", or a number the name starts with ("01 - Name"); failing all of those, a
// number set off by separators ("Show - 03", "Show_06_"). Episode -1 if it has
// none, season 0 if it says none. What is in square brackets (a release group, a video's
// id) is not looked at.
struct EpisodeNumber {
    int season = 0;
    int episode = -1;
    // only found as a number set off by separators, the name does not say "episode"
    bool loose = false;
};

EpisodeNumber episodeNumberOfFile(const QString &baseName)
{
    static const QRegularExpression brackets(u"\\[[^\\]]*\\]"_s);
    static const QRegularExpression sxxeyy(u"(?<![a-z0-9])s(\\d{1,2})[ ._-]*e(?:p(?:isode)?)?[ ._#-]*(\\d{1,4})(?![a-z0-9])"_s,
                                           QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression nxnn(u"(?<![a-z0-9])(\\d{1,2})x(\\d{1,4})(?![a-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression episode(u"(?<![a-z0-9])episode[ ._#-]*(\\d{1,4})(?![a-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression ep(u"(?<![a-z0-9])ep[ ._#-]*(\\d{1,4})(?![a-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression e(u"(?<![a-z0-9])e(\\d{1,4})(?![a-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression leading(u"^\\s*(\\d{1,4})(?![a-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    auto name = baseName;
    name.remove(brackets);
    for (const auto &expression : {sxxeyy, nxnn}) {
        const auto match = expression.match(name);
        if (match.hasMatch()) {
            return {match.captured(1).toInt(), match.captured(2).toInt()};
        }
    }
    for (const auto &expression : {episode, ep, e, leading}) {
        const auto match = expression.match(name);
        if (match.hasMatch()) {
            return {0, match.captured(1).toInt()};
        }
    }
    // None of those: a number that is only set off by separators, "Show - 03 (1080p)",
    // "Show_-_03_(Dual_Audio)", "Show_06_(x265)", "Show 03". What is in parentheses is not
    // looked at either, nor a resolution, bit depth, codec, a number with a decimal point
    // (5.1) or a year. The number after a dash comes first, then one between underscores,
    // then the one the name ends with.
    static const QRegularExpression parentheses(u"\\([^)]*\\)"_s);
    static const QRegularExpression noise(u"(?<![a-z0-9])(?:\\d{3,4}[pi]|\\d{1,2}[ ._-]?bits?|[hx][ ._-]?26[45]|hevc|avc)(?![a-z0-9])"_s,
                                          QRegularExpression::CaseInsensitiveOption);
    // (sound: 5.1, 2.0)
    static const QRegularExpression decimal(u"(?<![0-9])\\d\\.\\d(?![0-9])"_s);
    static const QRegularExpression afterDash(u"-[ ._]*(\\d{1,4})(?![a-z0-9])"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression betweenUnderscores(u"_(\\d{1,4})(?=_)"_s);
    static const QRegularExpression atEnd(u"(?<![a-z0-9])(\\d{1,4})[ ._-]*$"_s, QRegularExpression::CaseInsensitiveOption);
    name.remove(parentheses);
    name.remove(noise);
    name.remove(decimal);
    for (const auto &expression : {afterDash, betweenUnderscores, atEnd}) {
        auto matches = expression.globalMatch(name);
        while (matches.hasNext()) {
            const auto text = matches.next().captured(1);
            const int number = text.toInt();
            // (a year is no episode)
            if (text.size() == 4 && number >= 1900 && number <= 2099) {
                continue;
            }
            return {0, number, true};
        }
    }
    return {};
}

// The videos of a folder as its episodes, in the order of the episode numbers in their
// names; the few without a number come first, by name. Where no more than half of the
// names have a number (videos that are no episodes, some of whose names start with a
// number), all are in the order of their names: "Episode 2" before "Episode 10". Never by a
// file's date.
QVariantList episodesIn(const QString &path)
{
    QVariantList episodes;
    QFileInfoList files;
    QList<EpisodeNumber> numbers;
    int numbered = 0;
    // where numbers are only set off by separators, a name without one comes after them, as
    // it does by name ("Show 1" ... "Show 4", "Show_ The Finale")
    bool loose = false;
    const auto all = listDir(path, QDir::Files);
    for (const auto &file : all) {
        if (isVideo(file)) {
            files.append(file);
            numbers.append(episodeNumberOfFile(file.completeBaseName()));
            numbered += numbers.last().episode >= 0 ? 1 : 0;
            loose = loose || numbers.last().loose;
        }
    }
    if (numbered * 2 > files.size()) {
        QList<int> order(files.size());
        std::iota(order.begin(), order.end(), 0);
        std::stable_sort(order.begin(), order.end(), [&numbers, loose](int a, int b) {
            const auto &first = numbers.at(a);
            const auto &second = numbers.at(b);
            if ((first.episode < 0) != (second.episode < 0)) {
                return loose ? second.episode < 0 : first.episode < 0;
            }
            return first.season != second.season ? first.season < second.season : first.episode < second.episode;
        });
        QFileInfoList sorted;
        for (const int index : std::as_const(order)) {
            sorted.append(files.at(index));
        }
        files = sorted;
    }
    for (const auto &file : std::as_const(files)) {
        episodes.append(QVariantMap{
            {u"name"_s, file.completeBaseName()},
            {u"path"_s, file.absoluteFilePath()},
        });
    }
    return episodes;
}

// The files of a folder that are not among its episodes, and why: "hidden" (the name starts with
// a dot), "unreadable", or "notVideo" (no video file ending). Pictures, subtitles, .nfo files
// and the file manager's own files (.directory, Thumbs.db, ...) are left out: they are no
// episodes. Only looked at, never changed.
QVariantList skippedIn(const QString &path)
{
    static const QStringList others = {u"jpg"_s, u"jpeg"_s, u"png"_s, u"webp"_s, u"gif"_s, u"bmp"_s, u"nfo"_s,
                                       u"srt"_s, u"ass"_s, u"ssa"_s, u"sub"_s, u"idx"_s, u"vtt"_s, u"sup"_s};
    static const QStringList fileManager = {u".directory"_s, u"thumbs.db"_s, u"desktop.ini"_s, u".ds_store"_s};
    QVariantList skipped;
    // (all of them: also the hidden and the unreadable ones, which listDir leaves out)
    auto entries = QDir(path).entryInfoList(QDir::Files | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot, QDir::NoSort);
    const auto collator = naturalCollator();
    std::sort(entries.begin(), entries.end(), [&collator](const QFileInfo &a, const QFileInfo &b) {
        return collator.compare(a.fileName(), b.fileName()) < 0;
    });
    for (const auto &file : std::as_const(entries)) {
        const auto name = file.fileName();
        if (fileManager.contains(name.toLower()) || others.contains(file.suffix().toLower())) {
            continue;
        }
        QString reason;
        if (name.startsWith(u'.')) {
            reason = u"hidden"_s;
        } else if (!file.isReadable()) {
            reason = u"unreadable"_s;
        } else if (!isVideo(file)) {
            reason = u"notVideo"_s;
        } else {
            continue;
        }
        skipped.append(QVariantMap{{u"name"_s, name}, {u"folder"_s, path}, {u"reason"_s, reason}});
    }
    return skipped;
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

// An icon picture saved without transparency has a white square around the icon (a ".webp"
// preview of a folder icon, say). Returns the picture with that white made transparent, a
// soft shadow in the white becoming a real, see-through shadow; a null image when the
// picture is transparent already or has no white around it.
QImage withoutWhiteSurround(const QString &filePath)
{
    QImage image(filePath);
    if (image.isNull() || image.width() < 8 || image.height() < 8) {
        return {};
    }
    const bool hadAlpha = image.hasAlphaChannel();
    image = image.convertToFormat(QImage::Format_ARGB32);
    const int w = image.width();
    const int h = image.height();
    const auto white = [](QRgb pixel) {
        return qAlpha(pixel) == 255 && qRed(pixel) >= 245 && qGreen(pixel) >= 245 && qBlue(pixel) >= 245;
    };
    if (hadAlpha) {
        // really transparent somewhere: nothing to do
        for (int y = 0; y < h; ++y) {
            const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
            for (int x = 0; x < w; ++x) {
                if (qAlpha(line[x]) < 255) {
                    return {};
                }
            }
        }
    }
    if (!white(image.pixel(0, 0)) || !white(image.pixel(w - 1, 0)) || !white(image.pixel(0, h - 1)) || !white(image.pixel(w - 1, h - 1))) {
        return {};
    }

    // the surround: white and light grey (the shadow drawn on the white), reached from the border
    const auto surround = [](QRgb pixel) {
        const int low = std::min({qRed(pixel), qGreen(pixel), qBlue(pixel)});
        const int high = std::max({qRed(pixel), qGreen(pixel), qBlue(pixel)});
        return low >= 150 && high - low <= 18;
    };
    QList<uchar> removed(w * h, 0);
    QQueue<QPoint> queue;
    const auto visit = [&](int x, int y) {
        if (x < 0 || y < 0 || x >= w || y >= h || removed[y * w + x] || !surround(image.pixel(x, y))) {
            return;
        }
        removed[y * w + x] = 1;
        queue.enqueue({x, y});
    };
    for (int x = 0; x < w; ++x) {
        visit(x, 0);
        visit(x, h - 1);
    }
    for (int y = 0; y < h; ++y) {
        visit(0, y);
        visit(w - 1, y);
    }
    while (!queue.isEmpty()) {
        const auto point = queue.dequeue();
        visit(point.x() + 1, point.y());
        visit(point.x() - 1, point.y());
        visit(point.x(), point.y() + 1);
        visit(point.x(), point.y() - 1);
    }

    QImage result = image;
    for (int y = 0; y < h; ++y) {
        auto *line = reinterpret_cast<QRgb *>(result.scanLine(y));
        for (int x = 0; x < w; ++x) {
            const QRgb pixel = image.pixel(x, y);
            if (removed[y * w + x]) {
                // white is nothing, grey is that much black shadow
                line[x] = qRgba(0, 0, 0, 255 - qGray(pixel));
                continue;
            }
            // the icon's edge, drawn blended into the white: taken out of the white again
            bool atEdge = false;
            for (int dy = -1; dy <= 1 && !atEdge; ++dy) {
                for (int dx = -1; dx <= 1; ++dx) {
                    const int nx = x + dx;
                    const int ny = y + dy;
                    if (nx >= 0 && ny >= 0 && nx < w && ny < h && removed[ny * w + nx]) {
                        atEdge = true;
                        break;
                    }
                }
            }
            if (!atEdge) {
                continue;
            }
            const int alpha = 255 - std::min({qRed(pixel), qGreen(pixel), qBlue(pixel)});
            if (alpha <= 0 || alpha >= 255) {
                continue;
            }
            const auto unmixed = [alpha](int value) {
                return std::clamp((value - (255 - alpha)) * 255 / alpha, 0, 255);
            };
            line[x] = qRgba(unmixed(qRed(pixel)), unmixed(qGreen(pixel)), unmixed(qBlue(pixel)), alpha);
        }
    }
    return result;
}

// The launch script copies the folders' custom icons (see below) while the app starts, not before:
// the scan reads those copies, so it waits until they are done (the script removes the marker when
// they are; one left over from a start that was cut short is not waited for).
void waitForFolderIcons()
{
    const QString marker = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/thegallery/folder-icons-syncing"_s;
    QElapsedTimer waited;
    waited.start();
    while (waited.elapsed() < 35000) {
        const QFileInfo info(marker);
        if (!info.exists() || info.lastModified().secsTo(QDateTime::currentDateTime()) > 35) {
            return;
        }
        QThread::msleep(50);
    }
}

// The custom icon the user gave a library folder in the file manager.
// The launch script copies those into the app's data folder (see haruna.sh), named after the md5 of the folder's path.
QString categoryIcon(const QString &folderPath)
{
    const auto key = QString::fromLatin1(QCryptographicHash::hash(folderPath.toUtf8(), QCryptographicHash::Md5).toHex());
    const QDir dir(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/category-icons"_s);
    const auto files = dir.entryInfoList({key + u".*"_s}, QDir::Files);
    if (files.isEmpty()) {
        return {};
    }
    auto file = files.first();
    // A picture with a white square around the icon is shown from a transparent copy of it,
    // made once and kept next to the icon copies (in the app's data folder).
    const QDir transparentDir(dir.absoluteFilePath(u"transparent"_s));
    const auto transparentName = u"%1-%2-%3.png"_s.arg(key).arg(file.lastModified().toSecsSinceEpoch()).arg(file.size());
    // "<key>-<time>-<size>.none": looked at before, it needs no transparent copy
    const auto checkedName = transparentName.chopped(4) + u".none"_s;
    if (!transparentDir.exists(transparentName) && !transparentDir.exists(checkedName)) {
        // copies of an earlier icon of this folder
        const auto old = transparentDir.entryList({key + u"-*"_s}, QDir::Files);
        for (const auto &name : old) {
            QFile::remove(transparentDir.absoluteFilePath(name));
        }
        QDir().mkpath(transparentDir.absolutePath());
        const auto image = withoutWhiteSurround(file.absoluteFilePath());
        if (image.isNull()) {
            QFile marker(transparentDir.absoluteFilePath(checkedName));
            marker.open(QIODevice::WriteOnly);
        } else {
            image.save(transparentDir.absoluteFilePath(transparentName), "PNG");
        }
    }
    if (transparentDir.exists(transparentName)) {
        file = QFileInfo(transparentDir.absoluteFilePath(transparentName));
    }
    // the modification time makes a changed icon a different url
    auto url = QUrl::fromLocalFile(file.absoluteFilePath());
    url.setQuery(u"t="_s + QString::number(file.lastModified().toSecsSinceEpoch()));
    return url.toString();
}

// Where the tab of a folder icon is, for the label that is drawn on it ("No. 3"): worked out
// from the picture's transparent areas, so it fits an icon of any size. All as fractions of the
// picture: the tab ("x", "y", "width") together with the plain strip of the same colour under
// it ("height" is tab + strip, "stripWidth" how wide the strip is from "x" on), and whether
// light text reads best on that colour. The picture is only read.
QVariantMap tabOfFolderIcon(const QString &iconUrl)
{
    QImage image(QUrl(iconUrl).toLocalFile());
    if (image.isNull() || image.width() < 16 || image.height() < 16) {
        return {};
    }
    if (image.width() > 512) {
        image = image.scaledToWidth(512, Qt::SmoothTransformation);
    }
    image = image.convertToFormat(QImage::Format_ARGB32);
    const int w = image.width();
    const int h = image.height();

    // the opaque part of each row
    QList<int> first(h, -1);
    QList<int> last(h, -1);
    int widest = 0;
    for (int y = 0; y < h; ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < w; ++x) {
            if (qAlpha(line[x]) >= 128) {
                if (first[y] < 0) {
                    first[y] = x;
                }
                last[y] = x;
            }
        }
        if (first[y] >= 0) {
            widest = std::max(widest, last[y] - first[y] + 1);
        }
    }
    if (widest < 8) {
        return {};
    }
    const auto span = [&](int y) {
        return first[y] < 0 ? 0 : last[y] - first[y] + 1;
    };
    int top = 0;
    while (top < h && span(top) < widest / 20) {
        ++top;
    }
    if (top >= h) {
        return {};
    }
    // the tab: the rows at the top that are clearly narrower than the folder
    int tabBottom = top;
    while (tabBottom < h && span(tabBottom) < widest * 3 / 4) {
        ++tabBottom;
    }
    int left = 0;
    int right = 0;
    if (tabBottom - top >= 2 && tabBottom - top <= h * 3 / 10 && tabBottom < h) {
        left = first[tabBottom - 1];
        right = last[tabBottom - 1];
    } else {
        // no tab sticking out: the top left corner of the picture is used as one
        tabBottom = top;
        left = first[top];
        right = left + span(top) * 45 / 100;
    }
    if (right - left < 4) {
        return {};
    }

    const int inset = std::max(1, (right - left) / 8);
    const auto rowColour = [&](int y, int from, int to, bool *plain) {
        long long r = 0, g = 0, b = 0;
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        const int count = to - from + 1;
        for (int x = from; x <= to; ++x) {
            r += qRed(line[x]);
            g += qGreen(line[x]);
            b += qBlue(line[x]);
        }
        const QRgb mean = qRgb(int(r / count), int(g / count), int(b / count));
        if (plain) {
            int off = 0;
            for (int x = from; x <= to; ++x) {
                if (std::abs(qRed(line[x]) - qRed(mean)) + std::abs(qGreen(line[x]) - qGreen(mean)) + std::abs(qBlue(line[x]) - qBlue(mean)) > 36) {
                    ++off;
                }
            }
            *plain = off * 20 <= count;
        }
        return mean;
    };
    const auto distance = [](QRgb a, QRgb b) {
        return std::abs(qRed(a) - qRed(b)) + std::abs(qGreen(a) - qGreen(b)) + std::abs(qBlue(a) - qBlue(b));
    };
    // the colour of the lip: the middle of the tab (or the first rows, without a tab)
    const int lipRow = tabBottom > top ? (top + tabBottom) / 2 : std::min(h - 1, top + 2);
    const QRgb lip = rowColour(lipRow, std::max(first[lipRow], left + inset), std::min(last[lipRow], right - inset), nullptr);

    // the strip: the rows under the tab that are plainly of that colour, up to where the artwork begins
    int stripBottom = tabBottom;
    const int stripEnd = std::min(h, top + h * 3 / 10);
    while (stripBottom < stripEnd && first[stripBottom] >= 0) {
        bool plain = false;
        const int from = std::max(first[stripBottom], left + inset);
        const int to = std::min(last[stripBottom], right - inset);
        if (to - from < 2 || distance(rowColour(stripBottom, from, to, &plain), lip) > 70 || !plain) {
            break;
        }
        ++stripBottom;
    }
    if (stripBottom - top < 2) {
        return {};
    }
    const int stripRow = std::max(tabBottom, stripBottom - 1);
    const int stripRight = stripBottom > tabBottom ? last[std::min(h - 1, stripRow)] : right;

    return QVariantMap{
        {u"x"_s, double(left) / w},
        {u"y"_s, double(top) / h},
        {u"width"_s, double(right - left + 1) / w},
        {u"height"_s, double(stripBottom - top) / h},
        {u"stripWidth"_s, double(std::max(right, stripRight) - left + 1) / w},
        {u"lightText"_s, qGray(lip) < 150},
    };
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
    if (nested.isEmpty()) {
        // an empty folder (nothing in it yet) is shown as a folder all the same
        return {SeasonEntry{seasonDisplayName(subFolder.fileName(), number), subFolder.absoluteFilePath(), number, {}}};
    }
    if (number < 0) {
        return nested;
    }
    // "Season 2/<release folder>/episodes": all of it is that season
    SeasonEntry season{seasonDisplayName(subFolder.fileName(), number), subFolder.absoluteFilePath(), number, {}};
    for (const auto &entry : std::as_const(nested)) {
        season.episodes.append(entry.episodes);
    }
    return {season};
}

QVariantMap scanTitle(const QFileInfo &folder)
{
    QList<SeasonEntry> entries;

    // episodes directly in the show folder
    const auto loose = episodesIn(folder.absoluteFilePath());
    if (!loose.isEmpty()) {
        entries.append(seasonsOfLooseEpisodes(folder.absoluteFilePath(), loose));
    }

    // the files that were passed over in the folders looked at, to say why a page is empty
    QVariantList skipped = skippedIn(folder.absoluteFilePath());

    const auto subFolders = listDir(folder.absoluteFilePath(), QDir::Dirs);
    for (const auto &subFolder : subFolders) {
        const auto found = seasonsOfSubFolder(subFolder);
        entries.append(found);
        skipped.append(skippedIn(subFolder.absoluteFilePath()));
        // (a folder without videos of its own: its sub folders were looked at too)
        const bool ownEpisodes = found.size() == 1 && found.first().path == subFolder.absoluteFilePath() && !found.first().episodes.isEmpty();
        if (!ownEpisodes) {
            const auto nested = listDir(subFolder.absoluteFilePath(), QDir::Dirs);
            for (const auto &folder : nested) {
                skipped.append(skippedIn(folder.absoluteFilePath()));
            }
        }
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
        if (firstVideo.isEmpty() && !entry.episodes.isEmpty()) {
            firstVideo = entry.episodes.first().toMap().value(u"path"_s).toString();
        }
        episodeCount += entry.episodes.size();
        const bool ownFolder = !entry.path.isEmpty() && entry.path != folder.absoluteFilePath();
        const auto icon = ownFolder ? categoryIcon(entry.path) : QString{};
        seasons.append(QVariantMap{
            {u"name"_s, entry.name},
            {u"path"_s, entry.path},
            // the custom icon the user gave the season's folder in the file manager, if any
            {u"icon"_s, icon},
            // where the tab of that icon is, for the "No. 3" label on it
            {u"tab"_s, icon.isEmpty() ? QVariantMap{} : tabOfFolderIcon(icon)},
            // -1: not a numbered season (Specials, Extras, ...)
            {u"number"_s, ownFolder ? entry.number : -1},
            {u"episodes"_s, entry.episodes},
        });
    }

    // (a folder without videos is a show all the same: every folder of the drive is shown)
    const auto poster = posterIn(folder.absoluteFilePath());
    return QVariantMap{
        {u"name"_s, folder.fileName()},
        {u"path"_s, folder.absoluteFilePath()},
        {u"poster"_s, poster.isEmpty() ? QString{} : QUrl::fromLocalFile(poster).toString()},
        {u"firstVideo"_s, firstVideo},
        // a folder is never played like a movie file, also when it has one video
        {u"isMovie"_s, false},
        {u"episodeCount"_s, episodeCount},
        {u"seasons"_s, seasons},
        {u"skipped"_s, skipped},
    };
}

// all videos in a folder and the folders in it, in natural order of their paths
void videosUnder(const QString &path, QFileInfoList &videos)
{
    const auto entries = foldersFirst(path);
    for (const auto &entry : entries) {
        if (entry.isDir()) {
            videosUnder(entry.absoluteFilePath(), videos);
        } else if (isVideo(entry)) {
            videos.append(entry);
        }
    }
}

// one movie: its poster and its watch data go by the file's path
QVariantMap movieTitle(const QFileInfo &file)
{
    const auto name = PosterStore::movieName(file.completeBaseName());
    const QVariantMap episode{{u"name"_s, name}, {u"path"_s, file.absoluteFilePath()}};
    return QVariantMap{
        {u"name"_s, name},
        {u"year"_s, PosterStore::movieYear(file.completeBaseName())},
        {u"path"_s, file.absoluteFilePath()},
        {u"poster"_s, QString{}},
        {u"firstVideo"_s, file.absoluteFilePath()},
        {u"isMovie"_s, true},
        {u"episodeCount"_s, 1},
        {u"seasons"_s, QVariantList{QVariantMap{{u"name"_s, QString{}}, {u"episodes"_s, QVariantList{episode}}}}},
    };
}

// The titles of a movies folder. Its layout: movies loose in it or sorted into folders by
// genre ("Action", "Comedy", ...). The genre folders are shown as folders, in the order of
// the drive, then the loose movies. A folder inside a genre folder with several movies is a
// collection ("Kill Bill", "The Matrix"), shown as a folder that opens to its movies.
QVariantList scanMovies(const QString &folderPath)
{
    const auto addFolder = [](QVariantList &titles, const QString &path, bool collections) {
        const auto entries = foldersFirst(path);
        for (const auto &entry : entries) {
            if (!entry.isDir()) {
                if (isVideo(entry)) {
                    titles.append(movieTitle(entry));
                }
                continue;
            }
            if (!collections) {
                continue;
            }
            QFileInfoList videos;
            videosUnder(entry.absoluteFilePath(), videos);
            // every folder is shown as a folder: with many movies, one, or none yet
            {
                QVariantList movies;
                QVariantList episodes;
                for (const auto &video : std::as_const(videos)) {
                    const auto movie = movieTitle(video);
                    movies.append(movie);
                    episodes.append(QVariantMap{{u"name"_s, movie.value(u"name"_s)}, {u"path"_s, video.absoluteFilePath()}});
                }
                titles.append(QVariantMap{
                    {u"name"_s, entry.fileName()},
                    {u"path"_s, entry.absoluteFilePath()},
                    {u"poster"_s, QString{}},
                    // the custom icon the user gave the folder in the file manager, if any
                    {u"icon"_s, categoryIcon(entry.absoluteFilePath())},
                    {u"firstVideo"_s, videos.isEmpty() ? QString{} : videos.first().absoluteFilePath()},
                    {u"isMovie"_s, false},
                    {u"collection"_s, true},
                    {u"movies"_s, movies},
                    {u"episodeCount"_s, static_cast<int>(videos.size())},
                    {u"seasons"_s, QVariantList{QVariantMap{{u"name"_s, QString{}}, {u"path"_s, entry.absoluteFilePath()}, {u"episodes"_s, episodes}}}},
                });
            }
        }
    };

    QVariantList titles;
    // the genre folders: their movies and collections
    const auto genres = listDir(folderPath, QDir::Dirs);
    for (const auto &genre : genres) {
        QVariantList inGenre;
        addFolder(inGenre, genre.absoluteFilePath(), true);
        int movieCount = 0;
        for (const auto &title : std::as_const(inGenre)) {
            const auto map = title.toMap();
            movieCount += map.value(u"collection"_s).toBool() ? map.value(u"movies"_s).toList().size() : 1;
        }
        titles.append(QVariantMap{
            {u"name"_s, genre.fileName()},
            {u"path"_s, genre.absoluteFilePath()},
            {u"poster"_s, QString{}},
            // the custom icon the user gave the folder in the file manager, if any
            {u"icon"_s, categoryIcon(genre.absoluteFilePath())},
            {u"firstVideo"_s, inGenre.isEmpty() ? QVariant(QString{}) : inGenre.first().toMap().value(u"firstVideo"_s)},
            {u"isMovie"_s, false},
            {u"genre"_s, true},
            {u"titles"_s, inGenre},
            {u"movieCount"_s, movieCount},
            {u"episodeCount"_s, movieCount},
            {u"seasons"_s, QVariantList{}},
        });
    }
    // then the movies loose in the movies folder
    addFolder(titles, folderPath, false);
    return titles;
}
}

// (asked for by every folder tile, and again by each of its neighbours' pages: looked up
// once per folder until the next scan; only ever called from the pages, on their thread)
static QHash<QString, QString> s_folderIcons;

QString Library::folderIcon(const QString &folderPath)
{
    const auto known = s_folderIcons.constFind(folderPath);
    if (known != s_folderIcons.constEnd()) {
        return known.value();
    }
    const auto icon = categoryIcon(folderPath);
    s_folderIcons.insert(folderPath, icon);
    return icon;
}

void Library::forgetFolderIcons()
{
    s_folderIcons.clear();
}

bool Library::onBattery()
{
    static QElapsedTimer asked;
    static bool answer = false;
    if (asked.isValid() && asked.elapsed() < 30000) {
        return answer;
    }
    asked.start();
    answer = false;
    const QDir supplies(u"/sys/class/power_supply"_s);
    const auto names = supplies.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const auto &name : names) {
        const auto read = [&supplies, &name](const QString &what) {
            QFile file(supplies.absoluteFilePath(name + u'/' + what));
            return file.open(QIODevice::ReadOnly) ? QString::fromLatin1(file.readAll()).trimmed() : QString{};
        };
        // (not the battery of a mouse or a keyboard)
        if (read(u"type"_s) == u"Battery"_s && read(u"scope"_s) != u"Device"_s && read(u"status"_s) == u"Discharging"_s) {
            answer = true;
            break;
        }
    }
    return answer;
}

// (bumped by each readAhead() and by stopReadAhead(): an older one stops reading)
static const auto s_readAhead = std::make_shared<std::atomic<int>>(0);

void Library::readAhead(const QString &file)
{
    const auto path = file.startsWith(u"file://"_s) ? QUrl(file).toLocalFile() : file;
    const auto generation = s_readAhead;
    const int mine = generation->fetch_add(1) + 1;
    auto *thread = QThread::create([path, generation, mine]() {
        QFile video(path);
        if (!video.open(QIODevice::ReadOnly)) {
            return;
        }
        constexpr qint64 chunkSize = 1024 * 1024;
        QByteArray chunk(chunkSize, Qt::Uninitialized);
        // the first 16 MB, with a pause after each: never in the way of what is playing
        for (int i = 0; i < 16 && generation->load() == mine; ++i) {
            if (video.read(chunk.data(), chunkSize) <= 0) {
                return;
            }
            QThread::msleep(40);
        }
        // (and the end: many files keep their index there)
        if (generation->load() == mine && video.size() > 17 * chunkSize && video.seek(video.size() - chunkSize)) {
            video.read(chunk.data(), chunkSize);
        }
    });
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    thread->start(QThread::IdlePriority);
}

void Library::stopReadAhead()
{
    s_readAhead->fetch_add(1);
}

QVariantMap Library::folderTab(const QString &iconUrl)
{
    return tabOfFolderIcon(iconUrl);
}

Library::Library(QObject *parent)
    : QObject{parent}
{
    // (first, so that it is done before anything else hears of the new scan)
    connect(this, &Library::categoriesChanged, this, &Library::forgetFolderIcons);
    loadCache();
    updateVisible();
    // another library was switched to, or its categories were changed
    connect(Libraries::instance(), &Libraries::foldersChanged, this, [this]() {
        m_categories.clear();
        m_missingFolders.clear();
        loadCache();
        updateVisible();
        Q_EMIT foldersChanged();
        Q_EMIT categoriesChanged();
        refresh();
    });
    // its drive was plugged in again
    connect(Libraries::instance(), &Libraries::reconnected, this, &Library::refresh);
    // removed from the library, or brought back
    connect(HiddenStore::instance(), &HiddenStore::changed, this, [this]() {
        updateVisible();
        Q_EMIT categoriesChanged();
    });
    // the season folders of a show were dragged into another order, or put back
    connect(SeasonOrder::instance(), &SeasonOrder::changed, this, [this]() {
        updateVisible();
        Q_EMIT categoriesChanged();
    });
    refresh();
}

QVariantList Library::categories() const
{
    return m_visibleCategories;
}

void Library::updateVisible()
{
    const auto hidden = HiddenStore::instance()->paths();
    if (hidden.isEmpty() && SeasonOrder::instance()->isEmpty()) {
        m_visibleCategories = m_categories;
        return;
    }
    QVariantList categories;
    for (const auto &entry : std::as_const(m_categories)) {
        auto category = entry.toMap();
        QVariantList titles;
        const auto all = category.value(u"titles"_s).toList();
        for (const auto &title : all) {
            const auto visible = visibleTitle(title.toMap(), hidden);
            if (!visible.isEmpty()) {
                titles.append(visible);
            }
        }
        category[u"titles"_s] = titles;
        categories.append(category);
    }
    m_visibleCategories = categories;
}

bool Library::scanning() const
{
    return m_scanning;
}

QStringList Library::folders() const
{
    return Libraries::instance()->currentFolderPaths();
}

QStringList Library::missingFolders() const
{
    return m_missingFolders;
}

int Library::titleCount() const
{
    int count = 0;
    for (const auto &category : m_visibleCategories) {
        count += category.toMap().value(u"titles"_s).toList().size();
    }
    return count;
}

void Library::setResizeCursor(bool shown)
{
    if (QGuiApplication::overrideCursor() != nullptr) {
        QGuiApplication::changeOverrideCursor(QCursor(shown ? Qt::SizeVerCursor : Qt::ArrowCursor));
    }
}

void Library::refresh()
{
    if (m_scanning) {
        m_rescanQueued = true;
        return;
    }
    auto *libraries = Libraries::instance();
    if (libraries->hasLibrary() && !libraries->connected()) {
        // the drive is not plugged in: what is known of it is kept as it is
        return;
    }
    m_scanning = true;
    Q_EMIT scanningChanged();

    const auto folders = libraries->currentFolders();
    const auto paths = libraries->currentFolderPaths();
    const auto prefix = libraries->settingsPrefix();
    const auto id = libraries->currentId();
    QPointer self(this);
    QThreadPool::globalInstance()->start([self, folders, paths, prefix, id]() {
        waitForFolderIcons();
        const auto result = scan(folders, prefix);
        QMetaObject::invokeMethod(qApp, [self, result, paths, id]() {
            if (!self) {
                return;
            }
            // (another library was switched to meanwhile: this is not its scan)
            if (id == Libraries::instance()->currentId() && paths == Libraries::instance()->currentFolderPaths()) {
                self->setResult(result);
            }
            // what was removed from the library and is gone from the drive by now is forgotten
            HiddenStore::instance()->dropMissing(paths);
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
    Libraries::instance()->addFolder(folder, u"library"_s);
}

void Library::removeFolder(const QString &folder)
{
    Libraries::instance()->removeFolder(folder);
}

Library::ScanResult Library::scan(const QList<Libraries::Folder> &folders, const QString &settingsPrefix)
{
    ScanResult result;
    for (const auto &spec : folders) {
        const auto folderPath = spec.path;
        const QFileInfo folder(folderPath);
        if (!folder.isDir()) {
            result.missingFolders.append(folderPath);
            continue;
        }

        // shows or movies: as chosen when the library was set up
        const bool movies = spec.movies;
        QVariantList titles = movies ? scanMovies(folder.absoluteFilePath()) : QVariantList{};
        const auto entries = movies ? QFileInfoList{} : foldersFirst(folder.absoluteFilePath());
        for (const auto &entry : entries) {
            if (entry.isDir()) {
                titles.append(scanTitle(entry));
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
            {u"name"_s, spec.name},
            // what the poster search knows it by, and its "shows per row" is kept under
            {u"hint"_s, Libraries::hint(spec)},
            {u"settingsKey"_s, QString(settingsPrefix + folder.fileName())},
            {u"path"_s, folder.absoluteFilePath()},
            // the path as configured: that is what the launch script names the icon copy after
            {u"icon"_s, categoryIcon(folderPath)},
            // a folder of movies instead of shows
            {u"movies"_s, movies},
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
    updateVisible();
    Q_EMIT categoriesChanged();
    saveCache();
}

QString Library::cacheFilePath()
{
    // the app's own cache folder, never the media folders
    return Libraries::instance()->cacheFile();
}

void Library::loadCache()
{
    QFile file(cacheFilePath());
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    const auto root = QJsonDocument::fromJson(file.readAll()).object();
    // a cache made for a different set of folders is useless
    if (root.value(u"folders"_s).toVariant().toStringList() != Libraries::instance()->currentFolderPaths()) {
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
    root.insert(u"folders"_s, QJsonArray::fromStringList(Libraries::instance()->currentFolderPaths()));
    root.insert(u"categories"_s, QJsonArray::fromVariantList(m_categories));
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
        file.commit();
    }
}

#include "moc_library.cpp"
