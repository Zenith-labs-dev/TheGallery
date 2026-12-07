/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "libraries.h"
#include "posterstore.h"

#include <algorithm>

#include <sys/xattr.h>

#include <QCollator>
#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThreadPool>
#include <QUuid>

#include "librarysettings.h"

using namespace Qt::StringLiterals;

namespace
{
const QStringList VIDEO_EXTENSIONS = {u"mkv"_s,  u"mp4"_s, u"avi"_s, u"m4v"_s,  u"mov"_s, u"wmv"_s, u"webm"_s, u"mpg"_s,
                                      u"mpeg"_s, u"ts"_s,  u"m2ts"_s, u"flv"_s, u"ogm"_s, u"ogv"_s, u"divx"_s, u"3gp"_s};
// how many entries of a folder are looked at for the guess
constexpr int SAMPLE = 60;

struct Volume {
    QString mount;
    QString uuid;
    QString label;
};

// The mounted drives with their UUID and label, asked from UDisks (the sandbox cannot read
// them itself). ok is false when it could not be asked.
QList<Volume> volumes(bool *ok)
{
    *ok = false;
    QList<Volume> result;
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return result;
    }
    auto call = QDBusMessage::createMethodCall(u"org.freedesktop.UDisks2"_s,
                                               u"/org/freedesktop/UDisks2"_s,
                                               u"org.freedesktop.DBus.ObjectManager"_s,
                                               u"GetManagedObjects"_s);
    const auto reply = bus.call(call, QDBus::Block, 1500);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return result;
    }
    *ok = true;
    const auto objects = reply.arguments().constFirst().value<QDBusArgument>();
    objects.beginMap();
    while (!objects.atEnd()) {
        QDBusObjectPath path;
        QMap<QString, QVariantMap> interfaces;
        objects.beginMapEntry();
        objects >> path >> interfaces;
        objects.endMapEntry();
        const auto block = interfaces.value(u"org.freedesktop.UDisks2.Block"_s);
        const auto filesystem = interfaces.value(u"org.freedesktop.UDisks2.Filesystem"_s);
        if (block.isEmpty() || filesystem.isEmpty()) {
            continue;
        }
        QList<QByteArray> mountPoints;
        const auto points = filesystem.value(u"MountPoints"_s);
        if (points.canConvert<QDBusArgument>()) {
            points.value<QDBusArgument>() >> mountPoints;
        } else {
            mountPoints = points.value<QList<QByteArray>>();
        }
        for (auto point : std::as_const(mountPoints)) {
            while (point.endsWith('\0')) {
                point.chop(1);
            }
            if (!point.isEmpty()) {
                result.append({QString::fromUtf8(point), block.value(u"IdUUID"_s).toString(), block.value(u"IdLabel"_s).toString()});
            }
        }
    }
    objects.endMap();
    return result;
}

bool inside(const QString &path, const QString &folder)
{
    return path == folder || folder == u"/"_s || path.startsWith(folder + u'/');
}

// the drive a path is on: the longest mount point it is inside of
const Volume *volumeOf(const QList<Volume> &all, const QString &path)
{
    const Volume *best = nullptr;
    for (const auto &volume : all) {
        if (inside(path, volume.mount) && (!best || volume.mount.size() > best->mount.size())) {
            best = &volume;
        }
    }
    return best;
}

// path with the folder it is inside of replaced by another one
QString moved(const QString &path, const QString &from, const QString &to)
{
    if (path == from) {
        return to;
    }
    const auto rest = from == u"/"_s ? path.mid(1) : path.mid(from.size() + 1);
    return to == u"/"_s ? QString(u'/' + rest) : QString(to + u'/' + rest);
}

// A folder picked in the system's folder dialog can come as a path of the "document portal"
// (/run/user/<n>/doc/<id>/<name>) instead of where it really is. The real path is asked from
// the portal: that one is used, the library folders are only ever read through their own path.
QString realPath(const QString &path)
{
    static const QRegularExpression portalPath(u"^/run/user/\\d+/doc/([0-9a-f]+)/[^/]+(/.*)?$"_s);
    const auto match = portalPath.match(path);
    if (!match.hasMatch()) {
        return path;
    }
    const auto id = match.captured(1);
    QByteArray bytes;
    // (the portal's way of telling an app in a sandbox where a document really is)
    auto call = QDBusMessage::createMethodCall(u"org.freedesktop.portal.Documents"_s,
                                               u"/org/freedesktop/portal/documents"_s,
                                               u"org.freedesktop.portal.Documents"_s,
                                               u"GetHostPaths"_s);
    call << QStringList{id};
    const auto reply = QDBusConnection::sessionBus().call(call, QDBus::Block, 3000);
    if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
        const auto paths = reply.arguments().constFirst().value<QDBusArgument>();
        paths.beginMap();
        while (!paths.atEnd()) {
            QString key;
            QByteArray value;
            paths.beginMapEntry();
            paths >> key >> value;
            paths.endMapEntry();
            if (key == id) {
                bytes = value;
            }
        }
        paths.endMap();
    }
    if (bytes.isEmpty()) {
        // an older portal: it is written on the document itself
        const auto document = path.left(match.capturedStart(2) < 0 ? path.size() : match.capturedStart(2));
        char buffer[4096];
        const auto size = getxattr(QFile::encodeName(document).constData(), "user.document-portal.host-path", buffer, sizeof(buffer));
        if (size > 0) {
            bytes = QByteArray(buffer, size);
        }
    }
    while (bytes.endsWith('\0')) {
        bytes.chop(1);
    }
    const auto real = QString::fromUtf8(bytes);
    return real.isEmpty() ? path : real + match.captured(2);
}

QString clean(const QString &path)
{
    auto result = QDir::cleanPath(path);
    while (result.size() > 1 && result.endsWith(u'/')) {
        result.chop(1);
    }
    return result;
}

// What is mounted right now, to notice a drive that was plugged in or pulled out. Read from
// the system's list of mounts: the drives themselves are not touched for it.
QString mountedNow()
{
    QFile file(u"/proc/self/mountinfo"_s);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    QStringList points;
    const auto lines = file.readAll().split('\n');
    for (const auto &line : lines) {
        const auto fields = line.split(' ');
        if (fields.size() > 4) {
            points.append(QString::fromUtf8(fields.at(4)));
        }
    }
    points.sort();
    return points.join(u'\n');
}

// on a drive that is plugged in (and not a folder of the computer's own disk)
bool onRemovableDrive(const QString &path)
{
    return path.startsWith(u"/media/"_s) || path.startsWith(u"/run/media/"_s) || path.startsWith(u"/mnt/"_s);
}

QFileInfoList listed(const QString &path, QDir::Filters filters)
{
    auto entries = QDir(path).entryInfoList(filters | QDir::NoDotAndDotDot | QDir::Readable, QDir::NoSort);
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(entries.begin(), entries.end(), [&collator](const QFileInfo &a, const QFileInfo &b) {
        return collator.compare(a.fileName(), b.fileName()) < 0;
    });
    if (entries.size() > SAMPLE) {
        entries.resize(SAMPLE);
    }
    return entries;
}

bool isVideo(const QFileInfo &file)
{
    return VIDEO_EXTENSIONS.contains(file.suffix().toLower());
}

bool seasonFolder(const QString &name)
{
    static const QRegularExpression word(u"\\b(?:season|series)[ ._-]*\\d{1,2}\\b"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression letter(u"(?:^|[ ._\\-\\[(])s\\d{1,2}(?:$|[ ._\\-\\])])"_s, QRegularExpression::CaseInsensitiveOption);
    return word.match(name).hasMatch() || letter.match(name).hasMatch();
}

bool episodeFile(const QString &name)
{
    static const QRegularExpression sxxeyy(u"(?:^|[^a-z0-9])s\\d{1,2}[ ._-]*e(?:p)?[ ._-]*\\d{1,3}"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression nxnn(u"(?<!\\d)\\d{1,2}x\\d{2,3}(?!\\d)"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression word(u"\\b(?:episode|ep)[ ._-]*\\d{1,4}\\b"_s, QRegularExpression::CaseInsensitiveOption);
    return sxxeyy.match(name).hasMatch() || nxnn.match(name).hasMatch() || word.match(name).hasMatch();
}

// What is in a folder that may be a category: how many of its entries look like shows (season
// folders, S01E01 files, a row of episodes) and how many like movies (single video files).
struct Evidence {
    int shows{0};
    int movies{0};
};

// one folder inside a category: a show, a movie in its own folder, or a folder of movies
void weigh(const QFileInfo &folder, Evidence &evidence, int depth)
{
    const auto entries = listed(folder.absoluteFilePath(), QDir::Dirs | QDir::Files);
    int videos = 0;
    int episodes = 0;
    int withYear = 0;
    QFileInfoList folders;
    for (const auto &entry : entries) {
        if (entry.isDir()) {
            if (seasonFolder(entry.fileName())) {
                ++evidence.shows;
                return;
            }
            folders.append(entry);
        } else if (isVideo(entry)) {
            ++videos;
            episodes += episodeFile(entry.completeBaseName()) ? 1 : 0;
            withYear += PosterStore::movieYear(entry.completeBaseName()).isEmpty() ? 0 : 1;
        }
    }
    if (episodes > 0) {
        ++evidence.shows;
    } else if (videos > 0 && withYear * 2 >= videos) {
        // movies named with their year: a movie's own folder, a genre or a collection
        ++evidence.movies;
    } else if (videos >= 3) {
        // a row of videos without a year: episodes ("Bleach 001", "Bleach 002", ...)
        ++evidence.shows;
    } else if (videos > 0) {
        ++evidence.movies;
    } else if (depth < 2) {
        // nothing but folders: what is in the first few of them says it
        for (int i = 0; i < folders.size() && i < 4; ++i) {
            Evidence below;
            weigh(folders.at(i), below, depth + 1);
            if (below.shows + below.movies > 0) {
                evidence.shows += below.shows > 0 ? 1 : 0;
                evidence.movies += below.shows > 0 ? 0 : 1;
                return;
            }
        }
    }
}

Evidence weighCategory(const QString &path)
{
    Evidence evidence;
    const auto entries = listed(path, QDir::Dirs | QDir::Files);
    for (const auto &entry : entries) {
        if (entry.isDir()) {
            weigh(entry, evidence, 0);
        } else if (isVideo(entry)) {
            if (episodeFile(entry.completeBaseName())) {
                ++evidence.shows;
            } else {
                ++evidence.movies;
            }
        }
    }
    return evidence;
}

QString plain(const QString &name)
{
    QString result;
    for (const auto &c : name.toLower()) {
        if (c.isLetterOrNumber()) {
            result.append(c);
        }
    }
    return result;
}

// "shows" or "movies" when the name of a folder says what is in it, else empty
QString kindByName(const QString &name)
{
    const auto key = plain(name);
    if (key.contains(u"movie"_s) || key.contains(u"film"_s) || key == u"cinema"_s) {
        return u"movies"_s;
    }
    static const QStringList shows = {u"anime"_s, u"cartoon"_s, u"liveaction"_s, u"tvshow"_s, u"tvserie"_s, u"show"_s, u"serie"_s,
                                      u"television"_s, u"documentar"_s, u"animation"_s, u"drama"_s, u"sitcom"_s, u"kids"_s, u"tokusatsu"_s};
    if (key == u"tv"_s) {
        return u"shows"_s;
    }
    for (const auto &word : shows) {
        if (key.contains(word)) {
            return u"shows"_s;
        }
    }
    return {};
}

// a folder's name as the name of a category: "anime" and "ANIME" become "Anime", "tv" "TV"
QString tidyName(const QString &name)
{
    auto result = name.simplified();
    result.replace(u'_', u' ');
    if (result.compare(u"tv"_s, Qt::CaseInsensitive) == 0) {
        return u"TV"_s;
    }
    if (result == result.toLower() || result == result.toUpper()) {
        auto words = result.toLower().split(u' ', Qt::SkipEmptyParts);
        for (auto &word : words) {
            word[0] = word.at(0).toUpper();
            if (word == u"Tv"_s) {
                word = u"TV"_s;
            }
        }
        return words.join(u' ');
    }
    return result;
}

bool systemFolder(const QString &name)
{
    static const QStringList names = {u"$recycle.bin"_s, u"system volume information"_s, u"lost+found"_s, u"recycler"_s, u"found.000"_s};
    return name.startsWith(u'.') || name.startsWith(u'$') || names.contains(name.toLower());
}

QVariantMap guess(const QFileInfo &folder)
{
    const auto evidence = weighCategory(folder.absoluteFilePath());
    const auto byName = kindByName(folder.fileName());
    QString byContent;
    if (evidence.shows > 0 && evidence.shows >= evidence.movies * 2) {
        byContent = u"shows"_s;
    } else if (evidence.movies > 0 && evidence.movies >= evidence.shows * 2) {
        byContent = u"movies"_s;
    }
    // the name says "movies": movies. Else what is in it says it, then the name.
    const auto kind = byName == u"movies"_s ? byName : (!byContent.isEmpty() ? byContent : byName);
    const bool hasVideos = evidence.shows + evidence.movies > 0;
    QString note;
    if (!hasVideos) {
        note = u"no videos found"_s;
    } else if (byContent == u"shows"_s) {
        note = u"looks like shows"_s;
    } else if (byContent == u"movies"_s) {
        note = u"looks like movies"_s;
    } else {
        note = u"shows and movies mixed"_s;
    }
    return QVariantMap{
        {u"path"_s, folder.absoluteFilePath()},
        {u"folder"_s, folder.fileName()},
        {u"name"_s, tidyName(folder.fileName())},
        // sure by its name: ticked
        {u"use"_s, !byName.isEmpty()},
        // its name or what is in it says shows or movies
        {u"sure"_s, !byName.isEmpty() || !byContent.isEmpty()},
        {u"kind"_s, kind.isEmpty() ? u"shows"_s : kind},
        {u"hasVideos"_s, hasVideos},
        {u"note"_s, note},
    };
}

QString driveName(const QString &root, const QList<Volume> &all)
{
    const auto *volume = volumeOf(all, root);
    if (volume && volume->mount == root && volume->mount != u"/"_s) {
        return volume->label.isEmpty() ? QFileInfo(root).fileName() : volume->label;
    }
    const auto name = QFileInfo(root).fileName();
    return name.isEmpty() ? root : name;
}
}

Libraries *Libraries::instance()
{
    static Libraries libraries;
    return &libraries;
}

Libraries *Libraries::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

Libraries::Libraries()
    : QObject{nullptr}
{
    load();
    if (m_entries.isEmpty()) {
        adoptSettingsFolders();
    }
    if (!current() && !m_entries.isEmpty()) {
        m_currentId = m_entries.constFirst().id;
    }
    if (auto *entry = current()) {
        bool found = false;
        const bool learned = locate(*entry, &found);
        m_connected = found;
        if (learned) {
            save();
        }
    }
    m_mounted = mountedNow();
    PosterStore::setCategoryKinds(currentFolders());

    // a drive that is plugged in or pulled out is noticed
    m_timer.setInterval(3000);
    connect(&m_timer, &QTimer::timeout, this, &Libraries::check);
    m_timer.start();
}

QString Libraries::filePath()
{
    // the app's own data folder, never the media folders
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/thegallery/libraries.json"_s;
}

void Libraries::load()
{
    QFile file(filePath());
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    const auto root = QJsonDocument::fromJson(file.readAll()).object();
    m_currentId = root.value(u"current"_s).toString();
    const auto entries = root.value(u"libraries"_s).toArray();
    for (const auto &value : entries) {
        const auto object = value.toObject();
        Entry entry;
        entry.id = object.value(u"id"_s).toString();
        entry.name = object.value(u"name"_s).toString();
        entry.uuid = object.value(u"uuid"_s).toString();
        entry.label = object.value(u"label"_s).toString();
        entry.mount = object.value(u"mount"_s).toString();
        entry.root = object.value(u"root"_s).toString();
        entry.legacy = object.value(u"legacy"_s).toBool();
        const auto folders = object.value(u"folders"_s).toArray();
        for (const auto &folderValue : folders) {
            const auto folder = folderValue.toObject();
            entry.folders.append({folder.value(u"path"_s).toString(), folder.value(u"name"_s).toString(), folder.value(u"movies"_s).toBool(),
                                  folder.value(u"getMore"_s).toBool(true), folder.value(u"hidden"_s).toBool(false)});
        }
        if (!entry.id.isEmpty() && !entry.root.isEmpty()) {
            m_entries.append(entry);
        }
    }
}

void Libraries::save() const
{
    QJsonArray entries;
    for (const auto &entry : m_entries) {
        QJsonArray folders;
        for (const auto &folder : entry.folders) {
            folders.append(QJsonObject{{u"path"_s, folder.path}, {u"name"_s, folder.name}, {u"movies"_s, folder.movies}, {u"getMore"_s, folder.getMore},
                                       {u"hidden"_s, folder.hidden}});
        }
        entries.append(QJsonObject{
            {u"id"_s, entry.id},
            {u"name"_s, entry.name},
            {u"uuid"_s, entry.uuid},
            {u"label"_s, entry.label},
            {u"mount"_s, entry.mount},
            {u"root"_s, entry.root},
            {u"legacy"_s, entry.legacy},
            {u"folders"_s, folders},
        });
    }
    QDir().mkpath(QFileInfo(filePath()).absolutePath());
    QSaveFile file(filePath());
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonObject{{u"current"_s, m_currentId}, {u"libraries"_s, entries}}).toJson());
        file.commit();
    }
}

void Libraries::adoptSettingsFolders()
{
    const auto paths = LibrarySettings::self()->folders();
    if (paths.isEmpty()) {
        return;
    }
    Entry entry;
    entry.id = u"first"_s;
    entry.legacy = true;
    // the folder all of them are in
    auto root = QFileInfo(clean(paths.constFirst())).absolutePath();
    for (const auto &path : paths) {
        while (root.size() > 1 && !inside(clean(path), root)) {
            root = QFileInfo(root).absolutePath();
        }
    }
    entry.root = root;
    entry.name = QFileInfo(root).fileName().isEmpty() ? root : QFileInfo(root).fileName();
    for (const auto &path : paths) {
        // exactly as before: the path as it is in the settings, named after the folder,
        // movies when the name says so
        const auto name = QFileInfo(path).fileName();
        entry.folders.append({path, name, PosterStore::isMovieName(name)});
    }
    m_entries.append(entry);
    m_currentId = entry.id;
    save();
}

Libraries::Entry *Libraries::current()
{
    for (auto &entry : m_entries) {
        if (entry.id == m_currentId) {
            return &entry;
        }
    }
    return nullptr;
}

const Libraries::Entry *Libraries::current() const
{
    for (const auto &entry : m_entries) {
        if (entry.id == m_currentId) {
            return &entry;
        }
    }
    return nullptr;
}

bool Libraries::locate(Entry &entry, bool *found) const
{
    bool changed = false;
    bool asked = false;
    const auto all = volumes(&asked);
    if (asked && !entry.uuid.isEmpty()) {
        const auto drive = std::find_if(all.cbegin(), all.cend(), [&entry](const Volume &volume) {
            return volume.uuid == entry.uuid;
        });
        if (drive == all.cend()) {
            // not plugged in (whatever is at its place now is another drive)
            *found = false;
            return false;
        }
        // the same place, or one of the places it is mounted at
        const bool sameMount = std::any_of(all.cbegin(), all.cend(), [&entry](const Volume &volume) {
            return volume.uuid == entry.uuid && volume.mount == entry.mount;
        });
        if (!sameMount && !entry.mount.isEmpty() && inside(entry.root, entry.mount)) {
            // mounted somewhere else now: the library goes along
            entry.root = moved(entry.root, entry.mount, drive->mount);
            for (auto &folder : entry.folders) {
                if (inside(folder.path, entry.mount)) {
                    folder.path = moved(folder.path, entry.mount, drive->mount);
                }
            }
            entry.mount = drive->mount;
            changed = true;
        }
        *found = QFileInfo(entry.root).isDir();
        return changed;
    }

    *found = QFileInfo(entry.root).isDir();
    if (*found && asked && entry.uuid.isEmpty()) {
        // seen for the first time: from now on it is known by its UUID
        if (const auto *volume = volumeOf(all, entry.root); volume && !volume->uuid.isEmpty()) {
            entry.uuid = volume->uuid;
            entry.label = volume->label;
            entry.mount = volume->mount;
            if (entry.legacy && volume->mount == entry.root && !volume->label.isEmpty()) {
                entry.name = volume->label;
            }
            changed = true;
        }
    }
    return changed;
}

void Libraries::check()
{
    auto *entry = current();
    if (!entry) {
        return;
    }
    // A drive coming or going changes the list of mounts: only then it is looked for. (A
    // library in a folder of the computer's own disk is simply looked at.)
    const auto mounted = mountedNow();
    const bool there = onRemovableDrive(entry->root) ? m_connected : QFileInfo(entry->root).isDir();
    if (mounted == m_mounted && there == m_connected) {
        return;
    }
    m_mounted = mounted;
    retry();
}

void Libraries::retry()
{
    auto *entry = current();
    if (!entry) {
        return;
    }
    bool found = false;
    const bool entryChanged = locate(*entry, &found);
    const bool cameBack = found && !m_connected;
    if (!entryChanged && found == m_connected) {
        return;
    }
    m_connected = found;
    if (entryChanged) {
        apply(true);
    } else {
        Q_EMIT changed();
    }
    if (cameBack) {
        Q_EMIT reconnected();
    }
}

void Libraries::apply(bool foldersToo)
{
    save();
    if (foldersToo) {
        // (the launch script reads the folders of the current library from the settings)
        LibrarySettings::self()->setFolders(currentFolderPaths());
        LibrarySettings::self()->save();
        PosterStore::setCategoryKinds(currentFolders());
    }
    Q_EMIT changed();
    if (foldersToo) {
        Q_EMIT foldersChanged();
    }
}

QVariantList Libraries::libraries() const
{
    QVariantList result;
    for (const auto &entry : m_entries) {
        result.append(QVariantMap{
            {u"id"_s, entry.id},
            {u"name"_s, entry.name},
            {u"root"_s, entry.root},
            {u"current"_s, entry.id == m_currentId},
        });
    }
    return result;
}

bool Libraries::hasLibrary() const
{
    return current() != nullptr;
}

QString Libraries::currentId() const
{
    return m_currentId;
}

QString Libraries::currentName() const
{
    const auto *entry = current();
    return entry ? entry->name : QString{};
}

QString Libraries::currentRoot() const
{
    const auto *entry = current();
    return entry ? entry->root : QString{};
}

bool Libraries::connected() const
{
    return m_connected;
}

QVariantList Libraries::folders() const
{
    QVariantList result;
    const auto all = currentFolders();
    for (const auto &folder : all) {
        result.append(QVariantMap{
            {u"path"_s, folder.path},
            {u"name"_s, folder.name},
            {u"movies"_s, folder.movies},
            {u"getMore"_s, folder.getMore},
            {u"hidden"_s, folder.hidden},
            {u"found"_s, QFileInfo(folder.path).isDir()},
        });
    }
    return result;
}

QList<Libraries::Folder> Libraries::currentFolders() const
{
    const auto *entry = current();
    return entry ? entry->folders : QList<Folder>{};
}

QStringList Libraries::currentFolderPaths() const
{
    QStringList paths;
    const auto all = currentFolders();
    for (const auto &folder : all) {
        paths.append(folder.path);
    }
    return paths;
}

QString Libraries::cacheFile() const
{
    const auto folder = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/thegallery/"_s;
    const auto *entry = current();
    // (the launch script reads library.json too)
    return !entry || entry->legacy ? folder + u"library.json"_s : folder + u"library-%1.json"_s.arg(entry->id);
}

QString Libraries::settingsPrefix() const
{
    const auto *entry = current();
    return !entry || entry->legacy ? QString{} : entry->id + u'/';
}

QString Libraries::hint(const Folder &folder)
{
    const auto folderName = QFileInfo(folder.path).fileName();
    return folderName == folder.name ? folder.name : folder.name + u" / "_s + folderName;
}

QVariantList Libraries::drives() const
{
    bool asked = false;
    const auto all = volumes(&asked);
    QVariantList result;
    const auto mounted = QStorageInfo::mountedVolumes();
    for (const auto &volume : mounted) {
        const auto path = volume.rootPath();
        if (!volume.isReady() || !(path.startsWith(u"/media/"_s) || path.startsWith(u"/run/media/"_s) || path.startsWith(u"/mnt/"_s))) {
            continue;
        }
        if (std::any_of(result.cbegin(), result.cend(), [&path](const QVariant &drive) {
                return drive.toMap().value(u"path"_s).toString() == path;
            })) {
            continue;
        }
        const bool known = std::any_of(m_entries.cbegin(), m_entries.cend(), [&path](const Entry &entry) {
            return entry.root == path;
        });
        result.append(QVariantMap{
            {u"name"_s, driveName(path, all)},
            {u"path"_s, path},
            {u"known"_s, known},
        });
    }
    return result;
}

QString Libraries::pathOf(const QUrl &url)
{
    return clean(realPath(clean(url.toLocalFile())));
}

QString Libraries::problem() const
{
    return m_problem;
}

void Libraries::setProblem(const QString &problem)
{
    if (m_problem != problem) {
        m_problem = problem;
        Q_EMIT problemChanged();
    }
}

void Libraries::clearProblem()
{
    setProblem({});
}

void Libraries::renameLibrary(const QString &id, const QString &name)
{
    const auto newName = name.simplified();
    for (auto &entry : m_entries) {
        if (entry.id == id && !newName.isEmpty() && entry.name != newName) {
            entry.name = newName;
            apply(false);
            return;
        }
    }
}

void Libraries::inspect(const QString &folder)
{
    const auto root = clean(folder.startsWith(u"file:"_s) ? QUrl(folder).toLocalFile() : folder);
    QPointer self(this);
    QThreadPool::globalInstance()->start([self, root]() {
        QVariantMap result{{u"root"_s, root}};
        const QFileInfo info(root);
        if (root.isEmpty() || !info.isDir()) {
            result[u"error"_s] = u"This folder can't be opened."_s;
        } else {
            bool asked = false;
            result[u"name"_s] = driveName(root, volumes(&asked));
            QVariantList sure;
            QVariantList unsure;
            QVariantList empty;
            const auto folders = listed(root, QDir::Dirs);
            for (const auto &entry : folders) {
                if (systemFolder(entry.fileName())) {
                    continue;
                }
                const auto row = guess(entry);
                if (!row.value(u"hasVideos"_s).toBool() && !row.value(u"use"_s).toBool()) {
                    empty.append(row);
                } else if (row.value(u"use"_s).toBool()) {
                    sure.append(row);
                } else {
                    unsure.append(row);
                }
            }
            // the folder itself as one category: when the shows or movies are right in it
            auto own = guess(info);
            own[u"own"_s] = true;
            own[u"use"_s] = sure.isEmpty() && unsure.isEmpty() && own.value(u"hasVideos"_s).toBool();
            QVariantList rows = sure + unsure;
            if (own.value(u"use"_s).toBool()) {
                rows.prepend(own);
            }
            result[u"rows"_s] = rows + empty;
        }
        QMetaObject::invokeMethod(qApp, [self, result]() {
            if (self) {
                Q_EMIT self->inspected(result);
            }
        });
    });
}

void Libraries::setUp(const QString &root, const QString &name, const QVariantList &folders)
{
    const auto path = clean(root);
    QList<Folder> chosen;
    for (const auto &value : folders) {
        const auto map = value.toMap();
        const auto folderPath = clean(map.value(u"path"_s).toString());
        const auto folderName = map.value(u"name"_s).toString().simplified();
        const bool known = std::any_of(chosen.cbegin(), chosen.cend(), [&folderPath](const Folder &folder) {
            return folder.path == folderPath;
        });
        if (folderPath.isEmpty() || known) {
            continue;
        }
        chosen.append({folderPath, folderName.isEmpty() ? QFileInfo(folderPath).fileName() : folderName, map.value(u"movies"_s).toBool()});
    }
    if (path.isEmpty() || chosen.isEmpty()) {
        return;
    }

    auto existing = std::find_if(m_entries.begin(), m_entries.end(), [&path](const Entry &entry) {
        return entry.root == path;
    });
    if (existing != m_entries.end()) {
        existing->folders = chosen;
        m_currentId = existing->id;
    } else {
        Entry entry;
        entry.id = QUuid::createUuid().toString(QUuid::WithoutBraces).left(8);
        entry.root = path;
        entry.name = name.simplified().isEmpty() ? QFileInfo(path).fileName() : name.simplified();
        entry.folders = chosen;
        m_entries.append(entry);
        m_currentId = entry.id;
    }
    bool found = false;
    locate(*current(), &found);
    m_connected = found;
    apply(true);
}

void Libraries::switchTo(const QString &id)
{
    if (id == m_currentId) {
        return;
    }
    const bool known = std::any_of(m_entries.cbegin(), m_entries.cend(), [&id](const Entry &entry) {
        return entry.id == id;
    });
    if (!known) {
        return;
    }
    m_currentId = id;
    bool found = false;
    locate(*current(), &found);
    m_connected = found;
    apply(true);
}

void Libraries::forget(const QString &id)
{
    const auto index = std::find_if(m_entries.cbegin(), m_entries.cend(), [&id](const Entry &entry) {
        return entry.id == id;
    });
    if (index == m_entries.cend()) {
        return;
    }
    const bool wasCurrent = id == m_currentId;
    m_entries.erase(index);
    if (!wasCurrent) {
        apply(false);
        return;
    }
    m_currentId = m_entries.isEmpty() ? QString{} : m_entries.constFirst().id;
    m_connected = false;
    if (auto *entry = current()) {
        bool found = false;
        locate(*entry, &found);
        m_connected = found;
    }
    apply(true);
}

void Libraries::addFolder(const QUrl &folder, const QString &asker)
{
    const auto path = pathOf(folder);
    if (path.isEmpty() || !QFileInfo(path).isDir()) {
        setProblem(u"\u201c%1\u201d can't be opened, so it was not added."_s.arg(path.isEmpty() ? folder.toString() : path));
        return;
    }
    if (const auto *entry = current()) {
        const auto existing = std::find_if(entry->folders.cbegin(), entry->folders.cend(), [&path](const Folder &known) {
            return clean(known.path) == path;
        });
        if (existing != entry->folders.cend()) {
            setProblem(u"This folder is in the library already, as \u201c%1\u201d."_s.arg(existing->name));
            return;
        }
    }
    const auto row = guess(QFileInfo(path));
    const auto name = row.value(u"name"_s).toString();
    if (!row.value(u"sure"_s).toBool()) {
        setProblem({});
        Q_EMIT kindNeeded(path, name, asker);
        return;
    }
    addFolderAs(path, name, row.value(u"kind"_s).toString() == u"movies"_s);
}

void Libraries::addFolderAs(const QString &path, const QString &name, bool movies)
{
    const Folder added{path, name.simplified().isEmpty() ? QFileInfo(path).fileName() : name.simplified(), movies};
    auto *entry = current();
    if (!entry) {
        // no library yet: this folder is one
        setProblem({});
        setUp(path, QFileInfo(path).fileName(), {QVariantMap{{u"path"_s, path}, {u"name"_s, added.name}, {u"movies"_s, added.movies}}});
        return;
    }
    const bool known = std::any_of(entry->folders.cbegin(), entry->folders.cend(), [&path](const Folder &existing) {
        return clean(existing.path) == path;
    });
    if (known) {
        return;
    }
    entry->folders.append(added);
    setProblem({});
    apply(true);
}

void Libraries::removeFolder(const QString &path)
{
    auto *entry = current();
    if (!entry) {
        return;
    }
    const auto removed = entry->folders.removeIf([&path](const Folder &folder) {
        return folder.path == path;
    });
    if (removed > 0) {
        apply(true);
    }
}

void Libraries::renameFolder(const QString &path, const QString &name)
{
    auto *entry = current();
    const auto newName = name.simplified();
    if (!entry || newName.isEmpty()) {
        return;
    }
    for (auto &folder : entry->folders) {
        if (folder.path == path && folder.name != newName) {
            folder.name = newName;
            apply(true);
            return;
        }
    }
}

void Libraries::setFolderMovies(const QString &path, bool movies)
{
    auto *entry = current();
    if (!entry) {
        return;
    }
    for (auto &folder : entry->folders) {
        if (folder.path == path && folder.movies != movies) {
            folder.movies = movies;
            apply(true);
            return;
        }
    }
}

void Libraries::setFolderGetMore(const QString &path, bool on)
{
    auto *entry = current();
    if (!entry) {
        return;
    }
    for (auto &folder : entry->folders) {
        if (folder.path == path && folder.getMore != on) {
            folder.getMore = on;
            // (nothing has to be read again for this)
            apply(false);
            return;
        }
    }
}

bool Libraries::setFolderHidden(const QString &path, bool hidden)
{
    auto *entry = current();
    if (!entry) {
        return false;
    }
    const auto shown = std::count_if(entry->folders.cbegin(), entry->folders.cend(), [](const Folder &folder) {
        return !folder.hidden;
    });
    for (auto &folder : entry->folders) {
        if (folder.path == path && folder.hidden != hidden) {
            // (one card always stays)
            if (hidden && shown <= 1) {
                return false;
            }
            folder.hidden = hidden;
            // (nothing has to be read again for this)
            apply(false);
            return true;
        }
    }
    return false;
}

void Libraries::moveFolder(const QString &path, int by)
{
    auto *entry = current();
    if (!entry) {
        return;
    }
    for (int i = 0; i < entry->folders.size(); ++i) {
        if (entry->folders.at(i).path == path) {
            const int to = i + by;
            if (to >= 0 && to < entry->folders.size() && to != i) {
                entry->folders.move(i, to);
                apply(true);
            }
            return;
        }
    }
}

void Libraries::requestSetup()
{
    Q_EMIT setupRequested();
}

#include "moc_libraries.cpp"
