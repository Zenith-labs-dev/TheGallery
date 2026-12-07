/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include <utility>

#include "tracksmodel.h"

#include <QLocale>
#include <QRegularExpression>

#include <KLocalizedString>

using namespace Qt::StringLiterals;

TracksModel::TracksModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int TracksModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }

    return m_data.count();
}

QVariant TracksModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid()) {
        return {};
    }

    const auto &item = m_data.at(index.row());

    switch (role) {
    case IdRole:
        return item.trackid;
    case TextRole:
        return displayName(index.row());
    case LanguageRole:
        return item.lang;
    case TitleRole:
        return item.title;
    case CodecRole:
        return item.codec;
    case ExternalPathRole:
        if (item.externalPath.has_value()) {
            return item.externalPath.value();
        }
        return {};
    case StreamIndexRole:
        return item.streamIndex;
    case LanguageNameRole:
        return item.trackid == 0 ? QString{} : languageName(item.lang);
    }

    return {};
}

QHash<int, QByteArray> TracksModel::roleNames() const
{
    // clang-format off
    static QHash<int, QByteArray> roles{
        {IdRole,            QByteArrayLiteral("trackId")},
        {TextRole,          QByteArrayLiteral("displayText")},
        {LanguageRole,      QByteArrayLiteral("language")},
        {TitleRole,         QByteArrayLiteral("title")},
        {CodecRole,         QByteArrayLiteral("codec")},
        {ExternalPathRole,  QByteArrayLiteral("externalPath")},
        {StreamIndexRole,   QByteArrayLiteral("streamIndex")},
        {LanguageNameRole,  QByteArrayLiteral("languageName")},
    };
    // clang-format on

    return roles;
}

QString TracksModel::languageName(const QString &code)
{
    // "en-US", "pt_BR": the language is the first part
    static const QRegularExpression separator(u"[-_]"_s);
    const auto language = code.trimmed().toLower().section(separator, 0, 0);
    // und: undetermined, zxx: no language, mis/mul: uncoded/several
    if (language.isEmpty() || language == u"und"_s || language == u"zxx"_s || language == u"mis"_s || language == u"mul"_s) {
        return i18nc("@item:inmenu a track whose language is not known", "Unknown");
    }
    // ISO 639-1 (en), 639-2 (eng, also the old "bibliographic" codes like chi, ger, fre) and 639-3
    const auto known = QLocale::codeToLanguage(language, QLocale::AnyLanguageCode);
    if (known != QLocale::AnyLanguage && known != QLocale::C) {
        return QLocale::languageToString(known);
    }
    // a few files spell the language out
    for (int value = QLocale::C + 1; value <= QLocale::LastLanguage; ++value) {
        const auto name = QLocale::languageToString(static_cast<QLocale::Language>(value));
        if (name.compare(language, Qt::CaseInsensitive) == 0) {
            return name;
        }
    }
    return i18nc("@item:inmenu a track whose language is not known", "Unknown");
}

QString TracksModel::displayName(int row) const
{
    if (row < 0 || row >= m_data.count()) {
        return {};
    }
    const auto &track = m_data.at(row);
    if (track.trackid == 0) {
        // the entry that turns the subtitles off
        return track.title;
    }
    const auto name = languageName(track.lang);
    // the second, third, ... track with the same name gets a number
    int sameBefore = 0;
    for (int i = 0; i < row; ++i) {
        if (m_data.at(i).trackid != 0 && languageName(m_data.at(i).lang) == name) {
            ++sameBefore;
        }
    }
    return sameBefore == 0 ? name : u"%1 %2"_s.arg(name).arg(sameBefore + 1);
}

void TracksModel::clear()
{
    beginResetModel();
    m_data.clear();
    m_trackIds.clear();
    endResetModel();
}

void TracksModel::addTrack(const Track &track)
{
    beginInsertRows(QModelIndex(), m_data.count(), m_data.count());
    m_data.append(track);
    addTrackId(track.trackid);
    endInsertRows();
    Q_EMIT rowCountChanged();
}

Track TracksModel::track(int row) const
{
    return m_data.at(row);
}

void TracksModel::setTracks(QList<Track> tracks)
{
    beginResetModel();
    m_data = std::move(tracks);
    endResetModel();
    Q_EMIT rowCountChanged();
}

void TracksModel::addTrackId(int trackId)
{
    if (hasTrackId(trackId)) {
        return;
    }
    m_trackIds.append(trackId);
}

bool TracksModel::hasTrackId(int trackId)
{
    return m_trackIds.contains(trackId);
}

int TracksModel::nextRow()
{
    auto row = activeRow() + 1;
    if (row < 0 || row >= rowCount()) {
        return 0;
    }

    return row;
}

int TracksModel::previousRow()
{
    auto row = activeRow() - 1;
    if (row < 0 || row >= rowCount()) {
        return rowCount() - 1;
    }

    return row;
}

int TracksModel::activeRow() const
{
    return m_activeRow;
}

void TracksModel::setActiveRow(int newActiveTrack)
{
    m_activeRow = newActiveTrack;
}

int TracksModel::findTrackRow(int trackId) const
{
    for (int row = 0; row < m_data.size(); ++row) {
        if (m_data.at(row).trackid == trackId) {
            return row;
        }
    }

    return -1;
}

#include "moc_tracksmodel.cpp"
