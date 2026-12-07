/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef EPISODETHUMBNAILS_H
#define EPISODETHUMBNAILS_H

#include <QHash>
#include <QObject>
#include <QSet>
#include <QThreadPool>
#include <QtQml/qqmlregistration.h>

/**
 * Episode thumbnails, the same ones the file manager (Nemo) shows.
 *
 * Nemo makes video thumbnails with "ffmpegthumbnailer -i <video> -o <png> -s 256 -f"
 * (frame at 10% of the video, film strip overlay) and keeps them in the freedesktop
 * thumbnail cache, ~/.cache/thumbnails/large/<md5 of the file's URI>.png.
 *
 * A thumbnail found there is used as is (that folder is only ever read).
 * A missing one is made with the same command, but saved in the app's own cache folder.
 * A thumbnail whose frame says nothing (nearly all black, white or one flat colour: a fade,
 * a flash) is replaced: other points of the video are tried and the first frame with a real
 * picture is saved, in the app's own cache folder too (the file manager's is left as it is).
 * Videos are only read, nothing is written next to them.
 */
class EpisodeThumbnails : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit EpisodeThumbnails(QObject *parent = nullptr);
    ~EpisodeThumbnails() override;

    // Url of the thumbnail of the video at path if it is already known, else an empty
    // string: it is then looked up or generated in the background and ready() is emitted.
    Q_INVOKABLE QString request(const QString &path);
    // forget the requests that have not started yet (the page was closed)
    Q_INVOKABLE void cancelPending();

Q_SIGNALS:
    // url is empty when no thumbnail could be made
    void ready(const QString &path, const QString &url);

private:
    // file:// URI of path, escaped exactly like GLib does, as the thumbnail cache is keyed on it
    static QByteArray fileUri(const QString &path);
    // runs in the thread pool
    static QString lookupOrGenerate(const QString &path);

    QThreadPool m_pool;
    QHash<QString, QString> m_known;
    QSet<QString> m_pending;
    // bumped by cancelPending(), queued work of an older generation does nothing
    std::shared_ptr<std::atomic<int>> m_generation;
};

#endif // EPISODETHUMBNAILS_H
