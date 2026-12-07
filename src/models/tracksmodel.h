/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef TRACKSMODEL_H
#define TRACKSMODEL_H

#include <QAbstractListModel>
#include <QUrl>
#include <qqmlregistration.h>

using namespace Qt::StringLiterals;

struct Track {
    int trackid{-1};
    QString lang;
    QString title;
    QString codec;
    std::optional<QUrl> externalPath;
    int streamIndex{-1};
    // what the file says about the track
    bool isDefault{false};
    bool isForced{false};
    // for the visually or hearing impaired (audio description, SDH)
    bool isForImpaired{false};

    QString display() const
    {
        QString text;
        auto _title = title;
        if (!_title.isEmpty()) {
            text += _title.append(u" "_s);
        }
        auto _lang = lang;
        if (!_lang.isEmpty()) {
            text += _lang.append(u" "_s);
        }
        if (!codec.isEmpty()) {
            text += codec;
        }

        return text;
    }
};

class TracksModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit TracksModel(QObject *parent = nullptr);

    // clang-format off
    enum Roles {
        IdRole = Qt::UserRole,
        TextRole,
        LanguageRole,
        TitleRole,
        CodecRole,
        ExternalPathRole,
        StreamIndexRole,
        // the language in full ("English"), without the number that tells same-language tracks apart
        LanguageNameRole,
    };
    Q_ENUM(Roles)
    // clang-format on

    Q_PROPERTY(int rowCount READ rowCount NOTIFY rowCountChanged)
    Q_SIGNAL void rowCountChanged();
    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    void clear();
    void addTrack(const Track &track);
    Track track(int row) const;
    void addTrackId(int trackId);
    bool hasTrackId(int trackId);
    QString trackInfo(int row) const;
    // What the track at row is called on screen: its language in full, in English ("English",
    // "Japanese"), "Unknown" without a language tag. Tracks that would get the same name are
    // numbered ("English", "English 2").
    QString displayName(int row) const;
    // full English name of an ISO 639 language code (2 or 3 letters), "Unknown" if there is none
    static QString languageName(const QString &code);

    int activeRow() const;
    void setActiveRow(int newActiveTrack);
    int nextRow();
    int previousRow();
    Q_INVOKABLE int findTrackRow(int trackId) const;

public Q_SLOTS:
    void setTracks(QList<Track> tracks);

private:
    QList<Track> m_data;
    QList<int> m_trackIds;
    int m_activeRow{-1};
};

#endif // TRACKSMODEL_H
