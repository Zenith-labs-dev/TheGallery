/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "datamove.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QList>
#include <QLockFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
struct Places {
    QString config;
    QString data;
    QString cache;
};

struct Tree {
    QString what;
    QString from;
    QString to;
    int files{0};
    qint64 bytes{0};
};

// Only the folders of this app from before it had its own name are taken over, never those
// of a Haruna that happens to be installed too: the library's files are what tells them apart.
bool isOurs(const Places &before)
{
    for (const auto &name : {u"libraries.json"_s, u"posters.json"_s, u"watch-history.json"_s}) {
        if (QFileInfo::exists(before.data + u"/haruna/"_s + name)) {
            return true;
        }
    }
    QFile settings(before.config + u"/haruna/haruna.conf"_s);
    if (settings.open(QIODevice::ReadOnly)) {
        return settings.readAll().contains("[Library]");
    }
    return false;
}

// the name a file of before has now
QString nameNow(const QString &relative)
{
    if (relative == u"haruna.conf"_s) {
        return u"thegallery.conf"_s;
    }
    if (relative.startsWith(u"haruna.db"_s)) {
        return u"thegallery.db"_s + relative.mid(9);
    }
    return relative;
}

QByteArray hashOf(const QString &path, bool *ok)
{
    QFile file(path);
    QCryptographicHash hash(QCryptographicHash::Sha256);
    *ok = file.open(QIODevice::ReadOnly) && hash.addData(&file);
    return hash.result();
}

bool copyFile(const QString &from, const QString &to, QString *error)
{
    QDir().mkpath(QFileInfo(to).absolutePath());
    if (!QFile::copy(from, to)) {
        *error = u"“%1” could not be copied."_s.arg(from);
        return false;
    }
    // (writable, as a file of the app's own, and as old as its original)
    QFile copy(to);
    copy.setPermissions(copy.permissions() | QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    if (copy.open(QIODevice::ReadWrite)) {
        copy.setFileTime(QFileInfo(from).lastModified(), QFileDevice::FileModificationTime);
        copy.close();
    }
    bool readFrom = false;
    bool readTo = false;
    const auto original = hashOf(from, &readFrom);
    const auto copied = hashOf(to, &readTo);
    if (!readFrom || !readTo || original != copied || QFileInfo(from).size() != QFileInfo(to).size()) {
        *error = u"The copy of “%1” is not the same as the original (was it changed while copying?)."_s.arg(from);
        return false;
    }
    return true;
}

// a folder of before, or one file of it, into the folder that is put in place afterwards
bool copyTree(Tree &tree, const QString &incoming, QString *error)
{
    const QFileInfo source(tree.from);
    if (!source.exists()) {
        return true;
    }
    if (source.isFile()) {
        tree.files = 1;
        tree.bytes = source.size();
        return copyFile(tree.from, incoming, error);
    }
    if (!QDir().mkpath(incoming)) {
        *error = u"The folder “%1” could not be made."_s.arg(incoming);
        return false;
    }
    const QDir root(tree.from);
    QDirIterator it(tree.from, QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const auto info = it.fileInfo();
        const auto relative = root.relativeFilePath(info.absoluteFilePath());
        const auto target = incoming + u'/' + nameNow(relative);
        if (info.isSymLink()) {
            continue;
        }
        if (info.isDir()) {
            QDir().mkpath(target);
            continue;
        }
        if (!copyFile(info.absoluteFilePath(), target, error)) {
            return false;
        }
        tree.files++;
        tree.bytes += info.size();
    }
    return true;
}
}

bool DataMove::run(QString *error)
{
    const Places now{QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation),
                     QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation),
                     QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)};
    if (now.config.isEmpty() || now.data.isEmpty() || now.cache.isEmpty()) {
        return true;
    }
    // already its own: nothing is ever copied over what is there
    if (QFileInfo::exists(now.config + u"/thegallery"_s) || QFileInfo::exists(now.data + u"/thegallery"_s)) {
        return true;
    }

    // where it was: next to the new folders, or (as a Flatpak) in the folders of its id of before
    QList<Places> candidates{now};
    const auto sandbox = QDir::homePath() + u"/.var/app/"_s;
    if (now.data.startsWith(sandbox)) {
        const auto before = sandbox + u"org.kde.haruna"_s;
        candidates.append({before + u"/config"_s, before + u"/data"_s, before + u"/cache"_s});
    }
    Places from;
    for (const auto &candidate : std::as_const(candidates)) {
        if (isOurs(candidate)) {
            from = candidate;
            break;
        }
    }
    if (from.data.isEmpty()) {
        return true;
    }

    QDir().mkpath(now.config);
    QLockFile lock(now.config + u"/thegallery-moving.lock"_s);
    lock.setStaleLockTime(0);
    if (!lock.tryLock(120000)) {
        *error = u"Another start of the app is still copying."_s;
        return false;
    }
    // (another start did it while this one waited)
    if (QFileInfo::exists(now.config + u"/thegallery"_s) || QFileInfo::exists(now.data + u"/thegallery"_s)) {
        return true;
    }

    QList<Tree> trees{
        {u"settings"_s, from.config + u"/haruna"_s, now.config + u"/thegallery"_s},
        {u"window settings"_s, from.config + u"/harunarc"_s, now.config + u"/thegalleryrc"_s},
        {u"data"_s, from.data + u"/haruna"_s, now.data + u"/thegallery"_s},
        {u"cache"_s, from.cache + u"/haruna"_s, now.cache + u"/thegallery"_s},
    };
    const auto incomingOf = [](const Tree &tree) {
        return tree.to + u".incoming"_s;
    };
    const auto cleanUp = [&]() {
        for (const auto &tree : std::as_const(trees)) {
            const auto incoming = incomingOf(tree);
            if (QFileInfo(incoming).isDir()) {
                QDir(incoming).removeRecursively();
            } else {
                QFile::remove(incoming);
            }
        }
    };

    // 1: copy and compare, next to where it goes
    cleanUp();
    for (auto &tree : trees) {
        if (QFileInfo::exists(tree.to)) {
            // (only the cache or the window settings can be there already: left as they are)
            tree.from.clear();
            continue;
        }
        QDir().mkpath(QFileInfo(tree.to).absolutePath());
        if (!copyTree(tree, incomingOf(tree), error)) {
            cleanUp();
            return false;
        }
    }

    // 2: what was copied and where from, kept with the data
    QString receipt = u"The Gallery took over the settings, data and cache it had as Haruna.\n"
                      "They were copied; the folders of before were only read and are still there.\n"
                      "Every copy was compared with its original (SHA-256).\n\nWhen: %1\n\n"_s.arg(
        QDateTime::currentDateTime().toString(Qt::ISODate));
    for (const auto &tree : std::as_const(trees)) {
        if (tree.from.isEmpty() || !QFileInfo::exists(tree.from)) {
            continue;
        }
        receipt += u"%1: %2 files, %3 bytes\n  from %4\n  to   %5\n"_s.arg(tree.what).arg(tree.files).arg(tree.bytes).arg(tree.from, tree.to);
    }
    const auto dataIncoming = incomingOf(trees.at(2));
    QDir().mkpath(dataIncoming);
    QFile note(dataIncoming + u"/moved-from-haruna.txt"_s);
    if (note.open(QIODevice::WriteOnly)) {
        note.write(receipt.toUtf8());
        note.close();
    }

    // 3: in place, the settings last: they are what says "done" at the next start
    for (const int index : {3, 1, 2, 0}) {
        const auto &tree = trees.at(index);
        const auto incoming = incomingOf(tree);
        if (!QFileInfo::exists(incoming)) {
            continue;
        }
        if (!QFile::rename(incoming, tree.to)) {
            *error = u"“%1” could not be put in place."_s.arg(tree.to);
            // (back to nothing in place, so the next start tries again)
            for (const int done : {3, 1, 2, 0}) {
                if (done == index) {
                    break;
                }
                const auto &placed = trees.at(done);
                if (placed.from.isEmpty()) {
                    continue;
                }
                if (QFileInfo(placed.to).isDir()) {
                    QDir(placed.to).removeRecursively();
                } else {
                    QFile::remove(placed.to);
                }
            }
            cleanUp();
            return false;
        }
    }
    // (a first start with nothing to settle in the settings folder: it still has to exist)
    QDir().mkpath(now.config + u"/thegallery"_s);
    return true;
}
