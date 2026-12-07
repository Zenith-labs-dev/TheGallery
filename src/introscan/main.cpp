/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// haruna-introscan
//
// Finds the intro and the end credits of the episodes of ONE season, the way Jellyfin's
// Intro Skipper does: the audio of the first and of the last minutes of every episode is
// fingerprinted (Chromaprint), and the stretch that repeats in other episodes of the season
// (the theme song) is the intro, respectively the credits.
//
// The episodes are only read (ffprobe/ffmpeg decode a few minutes of audio). The result and
// the fingerprints are written to the folders given on the command line, in the app's own
// data and cache folders.
//
//   haruna-introscan --out result.json --cache dir [--reference index start end] episode...
//
// --reference: the intro of the episode at index (0 based) was marked by hand at start..end
// seconds; it is looked for in the other episodes instead of comparing them with each other.

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDataStream>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTextStream>

#include <algorithm>
#include <bit>
#include <cstdint>
#include <optional>
#include <vector>

#include <chromaprint.h>

using namespace Qt::StringLiterals;

namespace
{
constexpr int SAMPLE_RATE = 11025;
constexpr quint32 CACHE_VERSION = 2;
// 2: credits also found in the picture
constexpr int RESULT_VERSION = 2;
// two fingerprint points are "the same sound" when at most this many of their 32 bits differ
constexpr int MAX_BIT_DIFFERENCE = 7;
// gaps this long inside a matching stretch don't end it (dialogue over the theme, noise)
constexpr double MAX_GAP_SECONDS = 3.5;
constexpr double MIN_SECONDS = 15.0;
constexpr double MAX_INTRO_SECONDS = 180.0;
constexpr double MAX_CREDITS_SECONDS = 420.0;
// how many other episodes an episode is compared with before giving up
constexpr int MAX_PARTNERS = 6;

// --- finding the credits in the picture ---
// frames are looked at as small grey pictures
constexpr int FRAME_WIDTH = 320;
constexpr int FRAME_HEIGHT = 180;
// video black is 16; a little above it still counts as the black of a credits card
constexpr int PURE_BLACK_LEVEL = 24;
// the end of the episode that is searched for credits: the last quarter, 10 minutes at most
constexpr double VIDEO_TAIL_FRACTION = 0.25;
constexpr double VIDEO_TAIL_SECONDS = 600.0;
// how much of the end is looked at; more for a movie ("--movie")
double videoTailSeconds = VIDEO_TAIL_SECONDS;
// A movie's scrolling credits are denser than an episode's cards (less of the picture is pure
// black), and movie files often have a key frame only once a minute.
double pureBlackShare = 0.90;
double maxCreditsGapSeconds = 60.0;
// credits may be interrupted by studio logos or a short scene for this long
// (key frames of still credits can be 30 seconds apart by themselves)
constexpr double MAX_CREDITS_GAP_SECONDS = 60.0;
// after the credits there may be this much of something else (logos, a last scene)
constexpr double MAX_SCENE_IN_CREDITS_SECONDS = 12.0;
constexpr double CREDITS_BEFORE_GAP_SECONDS = 90.0;
constexpr double MAX_AFTER_CREDITS_SECONDS = 75.0;
constexpr double MIN_VIDEO_CREDITS_SECONDS = 20.0;
constexpr quint32 VIDEO_CACHE_VERSION = 8;

struct Range {
    double start{0};
    double end{0};
    QString source;
};

struct Fingerprint {
    // where the fingerprinted stretch starts in the episode, in seconds
    double offset{0};
    // seconds per fingerprint point, and the delay of the first one
    double itemSeconds{0.1238};
    double delaySeconds{0};
    std::vector<quint32> points;

    double timeOf(int index) const
    {
        return offset + delaySeconds + index * itemSeconds;
    }
};

// what a frame looks like, for telling credits from the film
struct FrameKind {
    double time{0};
    // text on a dark background: mostly dark, some bright pixels, many sharp dark/bright edges
    bool credits{false};
    // (nearly) all black, e.g. between two credit cards
    bool black{false};
    // could be part of the credits: black, or dark with text too faint or small to be sure of
    bool compatible{false};
    // clearly a picture from the film (not dark): credits don't continue across much of this
    bool scene{false};
};

struct Episode {
    QString path;
    qint64 mtime{0};
    qint64 size{0};
    double duration{0};
    std::optional<Range> chapterIntro;
    std::optional<Range> chapterCredits;
    Fingerprint head;
    Fingerprint tail;
    bool hasFingerprints{false};
    // where the credit text starts in the picture, -1 if no credits were seen
    double videoCreditsStart{-1};
    // the credits chapter of the file is not believed (see main), what was found otherwise is used
    bool chapterCreditsDistrusted{false};
    std::optional<Range> intro;
    std::optional<Range> credits;
};

QTextStream &out()
{
    static QTextStream stream(stdout);
    return stream;
}

// duration and chapters, without decoding anything
void probe(Episode &episode)
{
    QProcess ffprobe;
    ffprobe.start(u"ffprobe"_s,
                  {u"-v"_s, u"error"_s, u"-print_format"_s, u"json"_s, u"-show_chapters"_s, u"-show_entries"_s, u"format=duration"_s, episode.path});
    if (!ffprobe.waitForFinished(60000)) {
        ffprobe.kill();
        ffprobe.waitForFinished(2000);
        return;
    }
    const auto root = QJsonDocument::fromJson(ffprobe.readAllStandardOutput()).object();
    episode.duration = root.value(u"format"_s).toObject().value(u"duration"_s).toString().toDouble();

    // the same rules as the Skip button of the player uses for chapter names
    static const QRegularExpression introName(u"\\b(intro(duction)?|opening|op\\s*\\d*)\\b"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression creditsName(u"\\b(credits?|ending|ed\\s*\\d*|outro|closing)\\b"_s, QRegularExpression::CaseInsensitiveOption);
    const auto chapters = root.value(u"chapters"_s).toArray();
    for (const auto &item : chapters) {
        const auto chapter = item.toObject();
        const double start = chapter.value(u"start_time"_s).toString().toDouble();
        const double end = chapter.value(u"end_time"_s).toString().toDouble();
        const auto title = chapter.value(u"tags"_s).toObject().value(u"title"_s).toString();
        if (end - start < 5) {
            continue;
        }
        if (introName.match(title).hasMatch()) {
            if (!episode.chapterIntro && start < episode.duration * 0.5 && end - start <= 300) {
                episode.chapterIntro = Range{start, end, u"chapters"_s};
            }
        } else if (creditsName.match(title).hasMatch()) {
            if (!episode.chapterCredits && start >= episode.duration * 0.5) {
                episode.chapterCredits = Range{start, end, u"chapters"_s};
            }
        }
    }
}

// fingerprint of length seconds of the first audio track of path, starting at start
Fingerprint fingerprintOf(const QString &path, double start, double length)
{
    Fingerprint fingerprint;
    fingerprint.offset = start;
    if (length < MIN_SECONDS) {
        return fingerprint;
    }

    QProcess ffmpeg;
    ffmpeg.setProcessChannelMode(QProcess::SeparateChannels);
    ffmpeg.setStandardErrorFile(QProcess::nullDevice());
    ffmpeg.start(u"ffmpeg"_s,
                 {u"-v"_s,  u"error"_s, u"-nostdin"_s, u"-ss"_s, QString::number(start, 'f', 3), u"-t"_s,  QString::number(length, 'f', 3),
                  u"-i"_s,  path,       u"-map"_s,     u"0:a:0"_s, u"-vn"_s, u"-sn"_s, u"-dn"_s, u"-ac"_s, u"1"_s,
                  u"-ar"_s, QString::number(SAMPLE_RATE), u"-f"_s, u"s16le"_s, u"-"_s});

    auto *context = chromaprint_new(CHROMAPRINT_ALGORITHM_DEFAULT);
    chromaprint_start(context, SAMPLE_RATE, 1);
    QByteArray pending;
    while (ffmpeg.state() != QProcess::NotRunning || ffmpeg.bytesAvailable() > 0) {
        if (ffmpeg.bytesAvailable() == 0 && !ffmpeg.waitForReadyRead(120000)) {
            break;
        }
        pending.append(ffmpeg.readAllStandardOutput());
        const qsizetype usable = pending.size() - (pending.size() % 2);
        if (usable > 0) {
            chromaprint_feed(context, reinterpret_cast<const int16_t *>(pending.constData()), static_cast<int>(usable / 2));
            pending.remove(0, usable);
        }
    }
    ffmpeg.waitForFinished(5000);
    if (ffmpeg.state() != QProcess::NotRunning) {
        ffmpeg.kill();
        ffmpeg.waitForFinished(2000);
    }
    chromaprint_finish(context);

    uint32_t *raw = nullptr;
    int count = 0;
    if (chromaprint_get_raw_fingerprint(context, &raw, &count) == 1 && raw != nullptr) {
        fingerprint.points.assign(raw, raw + count);
        chromaprint_dealloc(raw);
    }
    fingerprint.itemSeconds = chromaprint_get_item_duration_ms(context) / 1000.0;
    fingerprint.delaySeconds = chromaprint_get_delay_ms(context) / 1000.0;
    chromaprint_free(context);
    return fingerprint;
}

QString cacheFileOf(const QString &cacheDir, const QString &path)
{
    return cacheDir + u'/' + QString::fromLatin1(QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Md5).toHex()) + u".fp"_s;
}

void writeFingerprint(QDataStream &stream, const Fingerprint &fingerprint)
{
    stream << fingerprint.offset << fingerprint.itemSeconds << fingerprint.delaySeconds << static_cast<quint32>(fingerprint.points.size());
    for (const quint32 point : fingerprint.points) {
        stream << point;
    }
}

bool readFingerprint(QDataStream &stream, Fingerprint &fingerprint)
{
    quint32 count = 0;
    stream >> fingerprint.offset >> fingerprint.itemSeconds >> fingerprint.delaySeconds >> count;
    if (stream.status() != QDataStream::Ok || count > 100000) {
        return false;
    }
    fingerprint.points.resize(count);
    for (quint32 i = 0; i < count; ++i) {
        stream >> fingerprint.points[i];
    }
    return stream.status() == QDataStream::Ok;
}

// the fingerprints of an episode: from the cache if the file didn't change, else from its audio
void loadFingerprints(Episode &episode, const QString &cacheDir)
{
    const auto cacheFile = cacheFileOf(cacheDir, episode.path);
    {
        QFile file(cacheFile);
        if (file.open(QIODevice::ReadOnly)) {
            QDataStream stream(&file);
            quint32 version = 0;
            qint64 mtime = 0;
            qint64 size = 0;
            stream >> version >> mtime >> size;
            if (version == CACHE_VERSION && mtime == episode.mtime && size == episode.size && readFingerprint(stream, episode.head)
                && readFingerprint(stream, episode.tail)) {
                episode.hasFingerprints = true;
                return;
            }
        }
    }
    if (episode.duration < 120) {
        return;
    }
    // intro: the first 35%, 10 minutes at most; credits: the last fifth, 5 minutes at most
    const double headLength = std::min(600.0, episode.duration * 0.35);
    const double tailLength = std::min(300.0, episode.duration * 0.20);
    episode.head = fingerprintOf(episode.path, 0, headLength);
    episode.tail = fingerprintOf(episode.path, episode.duration - tailLength, tailLength);
    episode.hasFingerprints = !episode.head.points.empty();
    if (!episode.hasFingerprints) {
        return;
    }
    QDir().mkpath(cacheDir);
    QSaveFile file(cacheFile);
    if (file.open(QIODevice::WriteOnly)) {
        QDataStream stream(&file);
        stream << CACHE_VERSION << episode.mtime << episode.size;
        writeFingerprint(stream, episode.head);
        writeFingerprint(stream, episode.tail);
        file.commit();
    }
}

FrameKind classify(const uchar *pixels, double time)
{
    int dark = 0;
    int pureBlack = 0;
    int bright = 0;
    int edges = 0;
    for (int y = 0; y < FRAME_HEIGHT; ++y) {
        const uchar *row = pixels + y * FRAME_WIDTH;
        for (int x = 0; x < FRAME_WIDTH; ++x) {
            const int value = row[x];
            if (value <= PURE_BLACK_LEVEL) {
                ++pureBlack;
            }
            if (value < 48) {
                ++dark;
            } else if (value > 150) {
                ++bright;
            }
            // a jump from dark to bright (or back) within two pixels: the edge of a letter
            if (x >= 2) {
                const int before = row[x - 2];
                if ((before < 60 && value > 140) || (before > 140 && value < 60)) {
                    ++edges;
                }
            }
        }
    }
    const double total = FRAME_WIDTH * FRAME_HEIGHT;
    FrameKind kind;
    kind.time = time;
    kind.black = dark / total >= 0.985 && bright / total < 0.001;
    // Credit cards are almost entirely black (a night scene with lamps is not), and small
    // print credits light up well under 1% of the picture.
    // The background of a card is pure black; a night scene is dark, but not black all over.
    const bool blackBackground = pureBlack / total >= pureBlackShare && (dark - pureBlack) / total <= 0.05;
    kind.credits = blackBackground && bright / total >= 0.0005 && bright / total <= 0.08 && edges / total >= 0.0015;
    kind.compatible = kind.credits || kind.black || (blackBackground && bright / total < 0.02);
    kind.scene = dark / total < 0.70;
    if (qEnvironmentVariableIntValue("HARUNA_INTROSCAN_DEBUG") == 1) {
        out() << "frame " << QString::number(time, 'f', 1) << " dark " << QString::number(dark / total, 'f', 3) << " bright "
              << QString::number(bright / total, 'f', 4) << " edges " << QString::number(edges / total, 'f', 4) << " pure "
              << QString::number(pureBlack / total, 'f', 3)
              << (kind.credits ? " CREDITS" : kind.black ? " black" : kind.compatible ? " dim" : kind.scene ? " scene" : "") << "\n";
    }
    return kind;
}

// The frames of path from start on, as small grey pictures, classified.
// keyFramesOnly: only the key frames are decoded (one every few seconds), which is fast;
// otherwise framesPerSecond frames of length seconds are decoded.
QList<FrameKind> scanFrames(const QString &path, double start, double length, bool keyFramesOnly, double framesPerSecond)
{
    QStringList arguments{u"-hide_banner"_s, u"-nostats"_s, u"-nostdin"_s, u"-loglevel"_s, keyFramesOnly ? u"info"_s : u"error"_s};
    QString filter = u"scale=%1:%2,format=gray"_s.arg(FRAME_WIDTH).arg(FRAME_HEIGHT);
    if (keyFramesOnly) {
        arguments << u"-skip_frame"_s << u"nokey"_s;
        // showinfo prints the time of every frame
        filter += u",showinfo"_s;
    } else {
        filter = u"fps=%1,"_s.arg(framesPerSecond) + filter;
    }
    arguments << u"-ss"_s << QString::number(start, 'f', 3);
    if (length > 0) {
        arguments << u"-t"_s << QString::number(length, 'f', 3);
    }
    arguments << u"-i"_s << path << u"-map"_s << u"0:v:0"_s << u"-an"_s << u"-sn"_s << u"-dn"_s << u"-vf"_s << filter;
    if (keyFramesOnly) {
        arguments << u"-fps_mode"_s << u"passthrough"_s;
    }
    arguments << u"-f"_s << u"rawvideo"_s << u"-"_s;

    QProcess ffmpeg;
    ffmpeg.setProcessChannelMode(QProcess::SeparateChannels);
    ffmpeg.start(u"ffmpeg"_s, arguments);

    const qsizetype frameSize = FRAME_WIDTH * FRAME_HEIGHT;
    QByteArray pending;
    QByteArray log;
    QList<QByteArray> frames;
    while (ffmpeg.state() != QProcess::NotRunning || ffmpeg.bytesAvailable() > 0) {
        if (ffmpeg.bytesAvailable() == 0 && !ffmpeg.waitForReadyRead(120000)) {
            if (ffmpeg.state() == QProcess::NotRunning) {
                break;
            }
            continue;
        }
        pending.append(ffmpeg.readAllStandardOutput());
        log.append(ffmpeg.readAllStandardError());
        while (pending.size() >= frameSize) {
            frames.append(pending.left(frameSize));
            pending.remove(0, frameSize);
        }
    }
    ffmpeg.waitForFinished(5000);
    if (ffmpeg.state() != QProcess::NotRunning) {
        ffmpeg.kill();
        ffmpeg.waitForFinished(2000);
    }
    log.append(ffmpeg.readAllStandardError());

    QList<double> times;
    if (keyFramesOnly) {
        static const QRegularExpression ptsTime(u"pts_time:\\s*([0-9.]+)"_s);
        auto it = ptsTime.globalMatch(QString::fromUtf8(log));
        while (it.hasNext()) {
            times.append(start + it.next().captured(1).toDouble());
        }
    }
    QList<FrameKind> kinds;
    for (int i = 0; i < frames.size(); ++i) {
        const double time = keyFramesOnly ? times.value(i, -1) : start + i / framesPerSecond;
        if (time < 0) {
            break;
        }
        kinds.append(classify(reinterpret_cast<const uchar *>(frames.at(i).constData()), time));
    }
    // key frames don't always come out in the order of their times
    std::stable_sort(kinds.begin(), kinds.end(), [](const FrameKind &a, const FrameKind &b) {
        return a.time < b.time;
    });
    return kinds;
}

// Where the credit text starts in the picture: the beginning of the last stretch of
// "text on dark" frames that runs to (nearly) the end of the episode, studio logos and
// short scenes in between allowed. -1 if there is no such stretch (e.g. credits over animation).
double findVideoCreditsStart(const Episode &episode)
{
    if (episode.duration < 240) {
        return -1;
    }
    const double window = std::min(videoTailSeconds, episode.duration * VIDEO_TAIL_FRACTION);
    const double windowStart = episode.duration - window;
    const auto frames = scanFrames(episode.path, windowStart, -1, true, 0);
    if (frames.size() < 5) {
        return -1;
    }

    // from the end backwards: the last credits frame, then back for as long as credits frames keep coming
    int last = -1;
    for (int i = frames.size() - 1; i >= 0; --i) {
        if (frames.at(i).credits) {
            last = i;
            break;
        }
    }
    if (last < 0 || episode.duration - frames.at(last).time > MAX_AFTER_CREDITS_SECONDS) {
        return -1;
    }
    // Frames that could be credits (text, black, faint text) keep the stretch going; anything
    // else (logos, a scene) may interrupt it for a while. It starts at its first frame with text.
    int first = last;
    double earliestCompatible = frames.at(last).time;
    bool sceneInGap = false;
    for (int i = last - 1; i >= 0; --i) {
        const auto &frame = frames.at(i);
        const double gap = earliestCompatible - frame.time;
        if (gap > maxCreditsGapSeconds) {
            break;
        }
        if (frame.scene) {
            sceneInGap = true;
            continue;
        }
        if (!frame.compatible) {
            // dark but not credits, e.g. a studio logo
            continue;
        }
        // Dark frames (logos) may separate two parts of the credits for a while. Pictures from
        // the film may not, beyond a flash: a teaser or a last scene before the credits has
        // black frames and title cards of its own, which are not the credits.
        if (sceneInGap && gap > MAX_SCENE_IN_CREDITS_SECONDS) {
            // ... unless what comes before is solidly credits again: then the pictures were
            // bright studio logos in the middle of the credits. (Film scenes have many more
            // key frames than still credits, so a scene before the gap clearly outweighs a card.)
            int before = 0;
            int compatibleBefore = 0;
            for (int k = i; k >= 0 && frame.time - frames.at(k).time <= CREDITS_BEFORE_GAP_SECONDS; --k) {
                ++before;
                if (frames.at(k).compatible) {
                    ++compatibleBefore;
                }
            }
            if (before < 3 || compatibleBefore < before * 0.8) {
                break;
            }
        }
        earliestCompatible = frame.time;
        sceneInGap = false;
        // text has to keep coming: a single card (or a lamp in the dark) long before the
        // rest is not the start of the credits
        if (frame.credits && frames.at(first).time - frame.time <= maxCreditsGapSeconds) {
            first = i;
        }
    }
    if (frames.at(last).time - frames.at(first).time < MIN_VIDEO_CREDITS_SECONDS) {
        return -1;
    }
    if (first == 0) {
        // the credits were already running at the start of the searched part: no beginning seen
        return frames.at(0).time;
    }

    // the key frames are seconds apart: look at every quarter second between the last frame
    // without credits and the first one with, for the exact moment the text appears
    const double from = frames.at(first - 1).time;
    const double to = frames.at(first).time;
    const auto fine = scanFrames(episode.path, from, to - from + 0.5, false, 4);
    double start = to;
    for (int i = fine.size() - 1; i >= 0; --i) {
        if (fine.at(i).credits) {
            start = fine.at(i).time;
        } else if (!fine.at(i).black) {
            break;
        }
    }
    return start;
}

QString videoCacheFileOf(const QString &cacheDir, const QString &path)
{
    return cacheDir + u'/' + QString::fromLatin1(QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Md5).toHex()) + u".vc"_s;
}

// the video credits start of an episode: from the cache if the file didn't change, else from its picture
void loadVideoCredits(Episode &episode, const QString &cacheDir)
{
    const auto cacheFile = videoCacheFileOf(cacheDir, episode.path);
    {
        QFile file(cacheFile);
        if (file.open(QIODevice::ReadOnly)) {
            QDataStream stream(&file);
            quint32 version = 0;
            qint64 mtime = 0;
            qint64 size = 0;
            double start = -1;
            stream >> version >> mtime >> size >> start;
            if (stream.status() == QDataStream::Ok && version == VIDEO_CACHE_VERSION && mtime == episode.mtime && size == episode.size) {
                episode.videoCreditsStart = start;
                return;
            }
        }
    }
    episode.videoCreditsStart = findVideoCreditsStart(episode);
    QDir().mkpath(cacheDir);
    QSaveFile file(cacheFile);
    if (file.open(QIODevice::WriteOnly)) {
        QDataStream stream(&file);
        stream << VIDEO_CACHE_VERSION << episode.mtime << episode.size << episode.videoCreditsStart;
        file.commit();
    }
}

struct Match {
    int startA{0};
    int endA{0};
    int startB{0};
    int endB{0};
    int length() const
    {
        return endA - startA;
    }
};

// The longest stretch that sounds the same in a and b, wherever it is in each of them.
// Every alignment of the two is tried; in each, runs of matching points (small gaps allowed)
// are collected and the longest one overall wins.
Match longestCommonStretch(const Fingerprint &a, const Fingerprint &b)
{
    Match best;
    const int sizeA = static_cast<int>(a.points.size());
    const int sizeB = static_cast<int>(b.points.size());
    if (sizeA == 0 || sizeB == 0) {
        return best;
    }
    const int maxGap = static_cast<int>(MAX_GAP_SECONDS / a.itemSeconds);
    for (int shift = -(sizeB - 1); shift < sizeA; ++shift) {
        // a[i] is compared with b[i - shift]
        const int from = std::max(0, shift);
        const int to = std::min(sizeA, sizeB + shift);
        int runStart = -1;
        int lastHit = -1;
        int hits = 0;
        auto closeRun = [&]() {
            if (runStart >= 0) {
                const int length = lastHit - runStart + 1;
                // mostly matching, not a few chance hits strung together by the allowed gaps
                if (length > best.length() && hits * 2 >= length) {
                    best = Match{runStart, lastHit + 1, runStart - shift, lastHit + 1 - shift};
                }
            }
            runStart = -1;
            hits = 0;
        };
        for (int i = from; i < to; ++i) {
            const quint32 pointA = a.points[i];
            const quint32 pointB = b.points[i - shift];
            // digital silence fingerprints as the same value everywhere, that is not a theme song
            const bool hit = pointA != 0 && pointB != 0 && std::popcount(pointA ^ pointB) <= MAX_BIT_DIFFERENCE;
            if (hit) {
                if (runStart < 0) {
                    runStart = i;
                }
                lastHit = i;
                ++hits;
            } else if (runStart >= 0 && i - lastHit > maxGap) {
                closeRun();
            }
        }
        closeRun();
    }
    return best;
}

// Where the stretch from..to of the reference is in other, if it is there: the alignment with the most matching points
std::optional<Match> findStretch(const Fingerprint &reference, int from, int to, const Fingerprint &other)
{
    const int length = to - from;
    const int sizeOther = static_cast<int>(other.points.size());
    if (length <= 0 || sizeOther < length / 2) {
        return std::nullopt;
    }
    int bestHits = 0;
    int bestStart = 0;
    for (int start = -(length / 4); start <= sizeOther - length + length / 4; ++start) {
        int hits = 0;
        for (int i = 0; i < length; ++i) {
            const int j = start + i;
            if (j < 0 || j >= sizeOther) {
                continue;
            }
            const quint32 pointA = reference.points[from + i];
            const quint32 pointB = other.points[j];
            if (pointA != 0 && pointB != 0 && std::popcount(pointA ^ pointB) <= MAX_BIT_DIFFERENCE) {
                ++hits;
            }
        }
        if (hits > bestHits) {
            bestHits = hits;
            bestStart = start;
        }
    }
    // at least a third of the marked stretch has to be recognised
    if (bestHits * 3 < length) {
        return std::nullopt;
    }
    return Match{from, to, std::max(0, bestStart), std::min(sizeOther, bestStart + length)};
}

std::optional<Range> rangeOf(const Fingerprint &fingerprint, int from, int to, double maxSeconds, double duration)
{
    const double start = fingerprint.timeOf(from);
    const double end = std::min(duration, fingerprint.timeOf(to));
    if (end - start < MIN_SECONDS || end - start > maxSeconds) {
        return std::nullopt;
    }
    return Range{std::max(0.0, start), end, u"audio"_s};
}

QJsonValue toJson(const std::optional<Range> &range)
{
    if (!range) {
        return QJsonValue{};
    }
    return QJsonObject{{u"start"_s, range->start}, {u"end"_s, range->end}, {u"source"_s, range->source}};
}
}

int main(int argc, char *argv[])
{
    QCoreApplication app(argc, argv);
    auto args = app.arguments().mid(1);

    QString outFile;
    QString cacheDir;
    int referenceIndex = -1;
    double referenceStart = 0;
    double referenceEnd = 0;
    // --credits-reference index start: the credits of that episode were marked by hand
    int creditsReferenceIndex = -1;
    double creditsReferenceStart = 0;
    QList<Episode> episodes;
    while (!args.isEmpty()) {
        const auto arg = args.takeFirst();
        if (arg == u"--out"_s && !args.isEmpty()) {
            outFile = args.takeFirst();
        } else if (arg == u"--cache"_s && !args.isEmpty()) {
            cacheDir = args.takeFirst();
        } else if (arg == u"--movie"_s) {
            // a movie's credits are longer than an episode's
            videoTailSeconds = 900.0;
            pureBlackShare = 0.84;
            maxCreditsGapSeconds = 95.0;
        } else if (arg == u"--reference"_s && args.size() >= 3) {
            referenceIndex = args.takeFirst().toInt();
            referenceStart = args.takeFirst().toDouble();
            referenceEnd = args.takeFirst().toDouble();
        } else if (arg == u"--credits-reference"_s && args.size() >= 2) {
            creditsReferenceIndex = args.takeFirst().toInt();
            creditsReferenceStart = args.takeFirst().toDouble();
        } else {
            Episode episode;
            episode.path = arg;
            episodes.append(episode);
        }
    }
    if (outFile.isEmpty() || cacheDir.isEmpty() || episodes.isEmpty()) {
        out() << "usage: haruna-introscan --out result.json --cache dir [--reference index start end] episode...\n";
        return 2;
    }

    for (auto &episode : episodes) {
        const QFileInfo info(episode.path);
        episode.mtime = info.lastModified().toSecsSinceEpoch();
        episode.size = info.size();
        if (info.isFile()) {
            probe(episode);
        }
    }

    // a season whose files all name their intro and credits chapters needs no audio work
    const bool chaptersEverywhere = std::all_of(episodes.cbegin(), episodes.cend(), [](const Episode &episode) {
        return episode.chapterIntro && episode.chapterCredits;
    });
    // HARUNA_INTROSCAN_FORCE=1: compare the audio even then (to check the detection against the chapters)
    // A credits chapter that starts far earlier before the end than in the rest of the season
    // is a mistake in the file (e.g. chapters copied from another episode): not believed.
    QList<double> creditsLengths;
    for (const auto &episode : std::as_const(episodes)) {
        if (episode.chapterCredits) {
            creditsLengths.append(episode.duration - episode.chapterCredits->start);
        }
    }
    bool chapterDistrusted = false;
    if (creditsLengths.size() >= 3) {
        std::sort(creditsLengths.begin(), creditsLengths.end());
        const double median = creditsLengths.at(creditsLengths.size() / 2);
        for (auto &episode : episodes) {
            if (!episode.chapterCredits) {
                continue;
            }
            const double length = episode.duration - episode.chapterCredits->start;
            if (length > median * 3 && length > median + 180) {
                episode.chapterCreditsDistrusted = true;
                chapterDistrusted = true;
            }
        }
    }

    const bool useAudio = referenceIndex >= 0 || creditsReferenceIndex >= 0 || !chaptersEverywhere || chapterDistrusted
        || qEnvironmentVariableIntValue("HARUNA_INTROSCAN_FORCE") == 1;

    if (useAudio) {
        int done = 0;
        for (auto &episode : episodes) {
            loadFingerprints(episode, cacheDir);
            // the picture is only needed where no chapter says where the credits are
            if (!episode.chapterCredits || episode.chapterCreditsDistrusted || qEnvironmentVariableIntValue("HARUNA_INTROSCAN_FORCE") == 1) {
                loadVideoCredits(episode, cacheDir);
            }
            out() << "analysed " << ++done << "/" << episodes.size() << "\n";
            out().flush();
        }

        const int count = episodes.size();
        // the intro marked by hand in one episode, looked for in the others
        if (referenceIndex >= 0 && referenceIndex < count) {
            auto &reference = episodes[referenceIndex];
            reference.intro = Range{referenceStart, referenceEnd, u"manual"_s};
            const auto &fingerprint = reference.head;
            const int from = std::max(0, static_cast<int>((referenceStart - fingerprint.offset - fingerprint.delaySeconds) / fingerprint.itemSeconds));
            const int to = std::min(static_cast<int>(fingerprint.points.size()),
                                    static_cast<int>((referenceEnd - fingerprint.offset - fingerprint.delaySeconds) / fingerprint.itemSeconds));
            for (int i = 0; i < count; ++i) {
                if (i == referenceIndex) {
                    continue;
                }
                auto &episode = episodes[i];
                std::optional<Match> match;
                if (reference.hasFingerprints && episode.hasFingerprints && to - from > 20) {
                    match = findStretch(fingerprint, from, to, episode.head);
                }
                if (match) {
                    episode.intro = Range{episode.head.timeOf(match->startB), episode.head.timeOf(match->endB), u"manual-audio"_s};
                } else {
                    // not recognised by sound: the same times as in the marked episode
                    episode.intro = Range{referenceStart, std::min(referenceEnd, episode.duration), u"manual-approximate"_s};
                }
            }
        }

        for (int i = 0; i < count; ++i) {
            auto &episode = episodes[i];
            if (!episode.hasFingerprints) {
                continue;
            }
            // the nearest episodes first: i+1, i-1, i+2, i-2, ...
            QList<int> partners;
            for (int distance = 1; partners.size() < MAX_PARTNERS && distance < count; ++distance) {
                for (const int partner : {i + distance, i - distance}) {
                    if (partner >= 0 && partner < count && episodes[partner].hasFingerprints) {
                        partners.append(partner);
                    }
                }
            }
            // Compared with each of them; the longest stretch found wins, as one partner may
            // only share part of the theme (a shortened intro, dialogue over the music).
            auto longer = [](const std::optional<Range> &a, const std::optional<Range> &b) {
                if (!a) {
                    return b;
                }
                if (!b) {
                    return a;
                }
                return (b->end - b->start) > (a->end - a->start) ? b : a;
            };
            const bool findIntro = !episode.intro && referenceIndex < 0;
            for (const int partner : std::as_const(partners)) {
                if (findIntro) {
                    const auto match = longestCommonStretch(episode.head, episodes[partner].head);
                    episode.intro = longer(episode.intro, rangeOf(episode.head, match.startA, match.endA, MAX_INTRO_SECONDS, episode.duration));
                }
                const auto match = longestCommonStretch(episode.tail, episodes[partner].tail);
                episode.credits = longer(episode.credits, rangeOf(episode.tail, match.startA, match.endA, MAX_CREDITS_SECONDS, episode.duration));
            }
        }
    }

    // The credits marked by hand in one episode: found in the others by the sound of their
    // first minute, else at the same distance from the end.
    if (creditsReferenceIndex >= 0 && creditsReferenceIndex < episodes.size()) {
        auto &reference = episodes[creditsReferenceIndex];
        const auto &fingerprint = reference.tail;
        const int from = static_cast<int>((creditsReferenceStart - fingerprint.offset - fingerprint.delaySeconds) / fingerprint.itemSeconds);
        const int to = std::min(static_cast<int>(fingerprint.points.size()), from + static_cast<int>(60.0 / fingerprint.itemSeconds));
        const double fromEnd = reference.duration - creditsReferenceStart;
        for (int i = 0; i < episodes.size(); ++i) {
            auto &episode = episodes[i];
            if (i == creditsReferenceIndex) {
                episode.credits = Range{creditsReferenceStart, episode.duration, u"manual"_s};
                continue;
            }
            std::optional<Match> match;
            if (reference.hasFingerprints && episode.hasFingerprints && from >= 0 && to - from > 80) {
                match = findStretch(fingerprint, from, to, episode.tail);
            }
            if (match) {
                episode.credits = Range{episode.tail.timeOf(match->startB), episode.duration, u"manual-audio"_s};
            } else if (episode.duration > fromEnd + 60) {
                episode.credits = Range{episode.duration - fromEnd, episode.duration, u"manual-approximate"_s};
            }
        }
    }

    // Credits: the audio comparison finds the music that repeats in every episode, which can
    // start well after the first credit is on screen (each episode has its own score under
    // the first cards). Where the picture shows the credit text starting earlier, that wins.
    for (auto &episode : episodes) {
        if (episode.videoCreditsStart < 0) {
            continue;
        }
        if (episode.credits && episode.credits->source.startsWith(u"manual"_s)) {
            continue;
        }
        if (!episode.credits) {
            episode.credits = Range{episode.videoCreditsStart, episode.duration, u"video"_s};
        } else if (episode.videoCreditsStart < episode.credits->start - 2.0) {
            episode.credits = Range{episode.videoCreditsStart, std::max(episode.credits->end, episode.videoCreditsStart + MIN_SECONDS), u"video"_s};
        }
    }

    QJsonObject result;
    for (const auto &episode : std::as_const(episodes)) {
        // what the file itself says (chapter names) wins over the audio comparison
        const auto intro = episode.chapterIntro ? episode.chapterIntro : episode.intro;
        // ... except credits marked by hand, and a credits chapter that can't be right
        const bool manualCredits = episode.credits && episode.credits->source.startsWith(u"manual"_s);
        const bool overridesChapter = episode.chapterCredits && episode.credits && (manualCredits || episode.chapterCreditsDistrusted);
        const auto credits = episode.chapterCredits && !overridesChapter ? episode.chapterCredits : episode.credits;
        result.insert(episode.path,
                      QJsonObject{
                          {u"mtime"_s, episode.mtime},
                          {u"size"_s, episode.size},
                          {u"duration"_s, episode.duration},
                          {u"intro"_s, toJson(intro)},
                          {u"credits"_s, toJson(credits)},
                          // the player should use these credits although the file has a credits chapter
                          {u"creditsOverridesChapter"_s, overridesChapter},
                          // what the audio comparison alone found, for checking it
                          {u"audioIntro"_s, toJson(episode.intro)},
                          {u"audioCredits"_s, toJson(episode.credits)},
                          {u"videoCreditsStart"_s, episode.videoCreditsStart},
                      });
    }
    QDir().mkpath(QFileInfo(outFile).absolutePath());
    QSaveFile file(outFile);
    if (!file.open(QIODevice::WriteOnly)) {
        return 1;
    }
    file.write(QJsonDocument(QJsonObject{{u"version"_s, RESULT_VERSION}, {u"episodes"_s, result}}).toJson(QJsonDocument::Compact));
    file.commit();
    out() << "done\n";
    return 0;
}
