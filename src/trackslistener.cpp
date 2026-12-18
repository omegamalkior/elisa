/*
   SPDX-FileCopyrightText: 2017 (c) Matthieu Gallien <matthieu_gallien@yahoo.fr>

   SPDX-License-Identifier: LGPL-3.0-or-later
 */

#include "trackslistener.h"

#include "playListLogging.h"
#include "filescanner.h"
#include "filewriter.h"

#ifdef ELISA_ARTIST_MATCHING
#include "artistqueueaudio.h"
#include <QFutureWatcher>
#include <QtConcurrentRun>
#endif

#include <QSet>
#include <QList>

#include <utility>
#include <array>
#include <algorithm>

class TracksListenerPrivate
{
public:

    QSet<qulonglong> mTracksByIdSet;

    QSet<qulonglong> mRadiosByIdSet;

    QList<std::tuple<QString, QString, QString, int, int>> mTracksByNameSet;

    QList<QUrl> mTracksByFileNameSet;

    DatabaseInterface *mDatabase = nullptr;
#ifdef ELISA_ARTIST_MATCHING
    QHash<qulonglong, std::shared_ptr<std::atomic_bool>> pending;
    quint64 changes = 0;
#endif

    FileScanner mFileScanner;

    FileWriter mFileWriter;
};

TracksListener::TracksListener(DatabaseInterface *database, QObject *parent) : QObject(parent), d(std::make_unique<TracksListenerPrivate>())
{
    d->mDatabase = database;
}

TracksListener::~TracksListener()
{
#ifdef ELISA_ARTIST_MATCHING
    for (const auto &stop : std::as_const(d->pending)) {
        stop->store(true);
    }
#endif
}

void TracksListener::tracksAdded(const ListTrackDataType &allTracks)
{
#ifdef ELISA_ARTIST_MATCHING
    ++d->changes;
#endif
    for (const auto &oneTrack : allTracks) {
        if (d->mTracksByIdSet.contains(oneTrack.databaseId())) {
            Q_EMIT trackHasChanged(oneTrack);
        }

        for (auto itTrack = d->mTracksByNameSet.begin(); itTrack != d->mTracksByNameSet.end(); ) {
            if (!std::get<0>(*itTrack).isEmpty() && std::get<0>(*itTrack) != oneTrack.title()) {
                ++itTrack;
                continue;
            }

            if (!std::get<1>(*itTrack).isEmpty() && std::get<1>(*itTrack) != oneTrack.artist()) {
                ++itTrack;
                continue;
            }

            if (!std::get<2>(*itTrack).isEmpty() && std::get<2>(*itTrack) != oneTrack.album()) {
                ++itTrack;
                continue;
            }

            if (std::get<3>(*itTrack) != oneTrack.trackNumber()) {
                ++itTrack;
                continue;
            }

            if (std::get<4>(*itTrack) != oneTrack.discNumber()) {
                ++itTrack;
                continue;
            }

            Q_EMIT trackHasChanged(TrackDataType(oneTrack));

            d->mTracksByIdSet.insert(oneTrack.databaseId());
            itTrack = d->mTracksByNameSet.erase(itTrack);
        }
    }
}

void TracksListener::trackRemoved(qulonglong id)
{
#ifdef ELISA_ARTIST_MATCHING
    ++d->changes;
#endif
    if (d->mTracksByIdSet.contains(id)) {
        Q_EMIT trackHasBeenRemoved(id);
    }
}

void TracksListener::trackModified(const TrackDataType &modifiedTrack)
{
#ifdef ELISA_ARTIST_MATCHING
    ++d->changes;
#endif
    if (d->mTracksByIdSet.contains(modifiedTrack.databaseId())) {
        Q_EMIT trackHasChanged(modifiedTrack);
    }
}

void TracksListener::trackByNameInList(const QVariant &title, const QVariant &artist, const QVariant &album,
                                       const QVariant &trackNumber, const QVariant &discNumber)
{
    const auto realTitle = title.toString();
    const auto realArtist = artist.toString();
    const auto albumIsValid = !album.isNull() && album.isValid() && !album.toString().isEmpty();
    auto realAlbum = std::optional<QString>{};
    if (albumIsValid) {
        realAlbum = album.toString();
    }
    auto trackNumberIsValid = bool{};
    const auto trackNumberValue = trackNumber.toInt(&trackNumberIsValid);
    auto realTrackNumber = std::optional<int>{};
    if (trackNumberIsValid) {
        realTrackNumber = trackNumberValue;
    }
    auto discNumberIsValid = bool{};
    const auto discNumberValue = discNumber.toInt(&discNumberIsValid);
    auto realDiscNumber = std::optional<int>{};
    if (discNumberIsValid) {
        realDiscNumber = discNumberValue;
    }

    auto newTrackId = d->mDatabase->trackIdFromTitleAlbumTrackDiscNumber(realTitle, realArtist, realAlbum,
                                                                         realTrackNumber, realDiscNumber);
    if (newTrackId == 0) {
        auto newTrack = std::tuple<QString, QString, QString, int, int>(realTitle, realArtist, album.toString(), trackNumber.toInt(), discNumber.toInt());
        d->mTracksByNameSet.push_back(newTrack);

        return;
    }

    d->mTracksByIdSet.insert(newTrackId);

    auto newTrack = d->mDatabase->trackDataFromDatabaseId(newTrackId);

    if (!newTrack.isEmpty()) {
        Q_EMIT trackHasChanged(newTrack);
    }
}

void TracksListener::trackByFileNameInList(ElisaUtils::PlayListEntryType type, const QUrl &fileName)
{
    Q_UNUSED(type)

    if (fileName.isLocalFile() || fileName.scheme().isEmpty()) {
        auto newTrackId = d->mDatabase->trackIdFromFileName(fileName);
        if (newTrackId == 0) {
            auto newTrack = d->mFileScanner.scanOneFile(fileName);

            if (newTrack.isValid()) {
                d->mTracksByFileNameSet.push_back(fileName);

                Q_EMIT trackHasChanged(newTrack);
                return;
            }

            d->mTracksByFileNameSet.push_back(fileName);

            return;
        }
    } else {
        auto newRadioId = d->mDatabase->radioIdFromFileName(fileName);
        if (newRadioId) {
            auto newRadio = d->mDatabase->radioDataFromDatabaseId(newRadioId);

            if (!newRadio.isEmpty()) {
                Q_EMIT trackHasChanged({newRadio});
            }
            return;
        }

        auto newTrack = d->mFileScanner.scanOneFile(fileName);
        if (newTrack.isValid()) {
            Q_EMIT trackHasChanged(newTrack);
        }
    }
}

void TracksListener::newAlbumInList(qulonglong newDatabaseId, const QString &entryTitle)
{
    qCDebug(orgKdeElisaPlayList()) << "TracksListener::newAlbumInList" << newDatabaseId << entryTitle << d->mDatabase->albumData(newDatabaseId);
    Q_EMIT tracksListAdded(newDatabaseId, entryTitle, ElisaUtils::Album, d->mDatabase->albumData(newDatabaseId));
}

void TracksListener::newEntryInList(qulonglong newDatabaseId,
                                    const QString &entryTitle,
                                    ElisaUtils::PlayListEntryType databaseIdType)
{
    qCDebug(orgKdeElisaPlayList()) << "TracksListener::newEntryInList" << newDatabaseId << entryTitle << databaseIdType;
    switch (databaseIdType)
    {
    case ElisaUtils::Track:
    {
        d->mTracksByIdSet.insert(newDatabaseId);

        auto newTrack = d->mDatabase->trackDataFromDatabaseId(newDatabaseId);
        if (!newTrack.isEmpty()) {
            Q_EMIT trackHasChanged(newTrack);
        }
        break;
    }
    case ElisaUtils::Radio:
    {
        d->mRadiosByIdSet.insert(newDatabaseId);

        auto newRadio = d->mDatabase->radioDataFromDatabaseId(newDatabaseId);
        if (!newRadio.isEmpty()) {
            Q_EMIT trackHasChanged(newRadio);
        }
        break;
    }
    case ElisaUtils::Artist:
        newArtistInList(newDatabaseId, entryTitle);
        break;
    case ElisaUtils::FileName:
        newUrlInList(QUrl::fromLocalFile(entryTitle), ElisaUtils::FileName);
        break;
    case ElisaUtils::Album:
        newAlbumInList(newDatabaseId, entryTitle);
        break;
    case ElisaUtils::Genre:
        newGenreInList(newDatabaseId, entryTitle);
        break;
    case ElisaUtils::Lyricist:
    case ElisaUtils::Composer:
    case ElisaUtils::Unknown:
    case ElisaUtils::Container:
    case ElisaUtils::PlayList:
        break;
    }
}

void TracksListener::newUrlInList(const QUrl &entryUrl, ElisaUtils::PlayListEntryType databaseIdType)
{
    switch (databaseIdType)
    {
    case ElisaUtils::Track:
    case ElisaUtils::FileName:
    {
        auto newDatabaseId = d->mDatabase->trackIdFromFileName(entryUrl);

        if (!newDatabaseId)
        {
            trackByFileNameInList(databaseIdType, entryUrl);
            return;
        }

        d->mTracksByIdSet.insert(newDatabaseId);

        auto newTrack = d->mDatabase->trackDataFromDatabaseIdAndUrl(newDatabaseId, entryUrl);
        if (!newTrack.isEmpty()) {
            Q_EMIT trackHasChanged(newTrack);
        }
        break;
    }
    case ElisaUtils::Radio:
    {
        auto newDatabaseId = d->mDatabase->radioIdFromFileName(entryUrl);

        if (!newDatabaseId)
        {
            return;
        }

        d->mRadiosByIdSet.insert(newDatabaseId);

        auto newRadio = d->mDatabase->radioDataFromDatabaseId(newDatabaseId);
        if (!newRadio.isEmpty()) {
            Q_EMIT trackHasChanged(newRadio);
        }
        break;
    }
    case ElisaUtils::Artist:
    case ElisaUtils::Album:
    case ElisaUtils::Lyricist:
    case ElisaUtils::Composer:
    case ElisaUtils::Genre:
    case ElisaUtils::Unknown:
    case ElisaUtils::Container:
    case ElisaUtils::PlayList:
        break;
    }
}

void TracksListener::artistSelectionCancelled(qulonglong token)
{
#ifdef ELISA_ARTIST_MATCHING
    if (const auto stop = d->pending.take(token)) {
        stop->store(true);
    }
#else
    Q_UNUSED(token)
#endif
}

void TracksListener::artistSelectionRequested(qulonglong token, const QString &title, const QList<qulonglong> &orderedIds, bool trackRows, const QStringList &filters, bool matchRecordings)
{
    // Read Qt SQL objects only on the database thread. The toolbar supplies
    // displayed album or track IDs in view order. An artist card uses the artist query.
    const auto load = [this, orderedIds, trackRows, title, filters]() {
        if (orderedIds.isEmpty()) {
            return d->mDatabase->tracksDataFromAuthor(title);
        }
        ListTrackDataType ordered;
        if (!trackRows && !filters.isEmpty()) {
            // Use only the tracks counted by this artist page. Direct album
            // playback deliberately bypasses the page's artist and genre.
            const auto tracks = filters.size() == 1
                ? d->mDatabase->tracksDataFromAuthor(filters.first())
                : d->mDatabase->tracksDataFromGenreAndAuthor(filters.at(1), filters.first());
            QHash<qulonglong, ListTrackDataType> albums;
            for (const auto &track : tracks) {
                albums[track.albumId()].append(track);
            }
            for (const auto id : orderedIds) {
                ordered.append(albums.value(id));
            }
            return ordered;
        }
        // A request contains either album IDs or track IDs. Reuse a repeated
        // row's expansion only within this snapshot, keeping its display order.
        // Audio equality is still checked separately by the matching worker.
        QHash<qulonglong, QPair<qsizetype, qsizetype>> ranges;
        for (const auto id : orderedIds) {
            const auto prior = ranges.constFind(id);
            if (prior != ranges.cend()) {
                ordered.append(ordered.mid(prior->first, prior->second));
                continue;
            }
            const auto start = ordered.size();
            if (trackRows) {
                const auto track = d->mDatabase->trackDataFromDatabaseId(id);
                if (!track.isEmpty()) {
                    ordered.append(track);
                }
            } else {
                ordered.append(d->mDatabase->albumData(id));
            }
            ranges.insert(id, {start, ordered.size() - start});
        }
        return ordered;
    };
    const auto publish = [this, token, title](const ListTrackDataType &tracks) {
        for (const auto &track : tracks) {
            d->mTracksByIdSet.insert(track.databaseId());
        }
        Q_EMIT tracksListAdded(token, title, ElisaUtils::Container, tracks);
    };
    const auto tracks = load();
#ifndef ELISA_ARTIST_MATCHING
    Q_UNUSED(matchRecordings)
#else
    if (matchRecordings && tracks.size() > 1) {
        auto *watcher = new QFutureWatcher<ListTrackDataType>(this);
        const auto stop = std::make_shared<std::atomic_bool>(false);
        d->pending.insert(token, stop);
        const auto match = [watcher, stop](const ListTrackDataType &snapshot) {
            watcher->setFuture(QtConcurrent::run([snapshot, stop] {
                return ArtistQueue::select(snapshot, *stop);
            }));
        };
        connect(watcher, &QFutureWatcher<ListTrackDataType>::finished, this,
                [this, token, watcher, stop, match, publish, load, revision = d->changes, snapshot = tracks]() mutable {
            if (d->pending.value(token) != stop) {
                watcher->deleteLater();
                return;
            }
            if (revision != d->changes) {
                auto current = load();
                if (current != snapshot) {
                    // A rescan changed this selection. Match the new snapshot
                    // under the same cancellation token before replacing the queue.
                    revision = d->changes;
                    snapshot = std::move(current);
                    match(snapshot);
                    return;
                }
            }
            d->pending.remove(token);
            watcher->deleteLater();
            publish(watcher->result());
        });
        match(tracks);
        return;
    }
#endif
    publish(tracks);
}

void TracksListener::newArtistInList(qulonglong newDatabaseId, const QString &artist)
{
    const auto newTracks = d->mDatabase->tracksDataFromAuthor(artist);
    if (newTracks.isEmpty()) {
        return;
    }

    for (const auto &oneTrack : newTracks) {
        d->mTracksByIdSet.insert(oneTrack.databaseId());
    }

    Q_EMIT tracksListAdded(newDatabaseId, artist, ElisaUtils::Artist, newTracks);
}

void TracksListener::newGenreInList(qulonglong newDatabaseId, const QString &entryTitle)
{
    const auto newTracks = d->mDatabase->tracksDataFromGenre(entryTitle);

    if (newTracks.isEmpty()) {
        return;
    }

    for (const auto &oneTrack : newTracks) {
        d->mTracksByIdSet.insert(oneTrack.databaseId());
    }

    Q_EMIT tracksListAdded(newDatabaseId, entryTitle, ElisaUtils::Genre, newTracks);
}

void TracksListener::updateSingleFileMetaData(const QUrl &url, DataTypes::ColumnsRoles role, const QVariant &data)
{
    d->mFileWriter.writeSingleMetaDataToFile(url, role, data);
}

#include "moc_trackslistener.cpp"
