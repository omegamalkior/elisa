// SPDX-License-Identifier: LGPL-3.0-or-later
#include "databaseinterface.h"
#include "mediaplaylist.h"
#include "mediaplaylistproxymodel.h"
#include "trackslistener.h"
#include "elisa_settings.h"
#include <QCoreApplication>
#include <QTemporaryDir>
#include <QThreadPool>
#include <sndfile.h>
#include <fileref.h>
#include <tfile.h>
#include <tpropertymap.h>
#include <QFileInfo>
#include <QDir>
#include <vector>
#include <QSet>
#include <QMap>
using namespace Qt::StringLiterals;
#include <QStandardPaths>
#include <QFile>
#include "models/gridviewproxymodel.h"
#include <QStandardItemModel>
struct TestGrid : GridViewProxyModel {
    using GridViewProxyModel::lessThan;
    void drain() { mThreadPool.waitForDone(); QCoreApplication::processEvents(); }
};
#define VERIFY(x) do { if (!(x)) { qWarning()<<"failed"<<__LINE__<<#x; return 1; } } while(0)
int main(int argc,char **argv) {
    QCoreApplication app(argc,argv);
    QTemporaryDir tmp;
    VERIFY(tmp.isValid());
    qputenv("XDG_DATA_HOME",tmp.path().toUtf8());
    const auto folder=QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    VERIFY(QDir{}.mkpath(folder));
    QFile cache(folder+QStringLiteral("/album-lookups.json"));
    VERIFY(cache.open(QIODevice::WriteOnly));
    cache.write(R"({"artist\naster":"","artist\nother":""})");
    cache.close();
    qputenv("XDG_CONFIG_HOME",tmp.path().toUtf8()); // 26.12: the settings file is always elisarc in the config folder
    DatabaseInterface db;
    db.init(QStringLiteral("isolated"),tmp.filePath(QStringLiteral("music.db")));
    DataTypes::ListTrackDataType tracks;
    const QString artist=QStringLiteral("Aster");
    const bool discs = app.arguments().contains(u"--discs"_s);
    QStringList paths={u"Single"_s,u"Standard"_s,u"Standard"_s,u"Deluxe"_s,u"Deluxe"_s,u"Live"_s,u"Remaster"_s,u"Other"_s,u"Hits"_s,u"Deluxe"_s,u"Deluxe"_s};
    if (discs) {
        paths[1] += u"/CD1"_s;
        paths[2] += u"/CD2"_s;
        for (int i : {3,4,9,10}) paths[i] += i==3 ? u"/CD1"_s : u"/CD2"_s;
    }
    const QStringList albums={u"A Single"_s,u"B Album"_s,u"B Album"_s,u"B Album"_s,u"B Album"_s,u"C Live"_s,u"D Remastered"_s,u"B Album"_s,u"E Hits"_s,u"B Album"_s,u"B Album"_s};
    for(int i=0;i<paths.size();++i) {
        VERIFY(QDir(tmp.path()).mkpath(paths[i]));
        const QString path=tmp.filePath(paths[i]+u"/"_s+QString::number(i)+(i==0?u".wav"_s:u".flac"_s));
        SF_INFO info{};
        info.channels=2; info.samplerate=96000;
        info.format=(i==0?SF_FORMAT_WAV:SF_FORMAT_FLAC)|SF_FORMAT_PCM_24;
        auto *file=sf_open(QFile::encodeName(path).constData(),SFM_WRITE,&info);
        VERIFY(file);
        std::vector<int> samples(8200);
        for(int n=0;n<8200;++n) samples[n]=(n-4000)*65536;
        if(i==2 || i==4) samples.back()^=256;
        if(i==9) samples.front()^=512;
        VERIFY(sf_writef_int(file,samples.data(),4100)==4100);
        VERIFY(!sf_close(file));
        tracks.append(DataTypes::TrackDataType{true,QString::number(i),QStringLiteral("0"),i==9?QStringLiteral("Bonus"):QStringLiteral("Harbor"),
            i==7?QStringLiteral("Other"):artist,albums[i],{},i==4?2:i==9?3:i==10?4:1,(i==2 || (discs && (i==4 || i==9 || i==10)))?2:1,QTime::fromMSecsSinceStartOfDay(43),
            QUrl::fromLocalFile(path),QFileInfo(path).lastModified(),{},0,i!=1&&i!=2,{}, {}, {},false});
    }
    if (discs) {
        // Separate scan batches, disc two arriving first, then a rescan.
        for (auto it=tracks.crbegin();it!=tracks.crend();++it) db.insertTracksList({*it});
    }
    if (app.arguments().contains(u"--mixed"_s)) {
        // The later disc has no Album Artist tag. The earlier disc names
        // the same performer explicitly, and both belong to Standard.
        tracks[1][DataTypes::AlbumArtistRole] = artist;
        tracks[2].remove(DataTypes::AlbumArtistRole);
    }
    db.insertTracksList(tracks);
    VERIFY(db.allTracksData().size()==11);
    TracksListener listener(&db);
    MediaPlayList list;
    MediaPlayListProxyModel proxy;
    proxy.setPlayListModel(&list);
    const auto delivery = app.arguments().contains(u"--queued"_s) ? Qt::QueuedConnection : Qt::AutoConnection;
    QObject::connect(&listener,&TracksListener::tracksListAdded,&list,&MediaPlayList::tracksListAdded,delivery);
    QObject::connect(&list,&MediaPlayList::artistSelectionRequested,&listener,&TracksListener::artistSelectionRequested,delivery);
    QObject::connect(&list,&MediaPlayList::artistSelectionCancelled,&listener,&TracksListener::artistSelectionCancelled,delivery);
    QObject::connect(&list,&MediaPlayList::newEntryInList,&listener,&TracksListener::newEntryInList,delivery);

    QObject::connect(&db, &DatabaseInterface::tracksAdded, &listener, &TracksListener::tracksAdded);
    QObject::connect(&db, &DatabaseInterface::trackModified, &listener, &TracksListener::trackModified);
    QObject::connect(&db, &DatabaseInterface::trackRemoved, &listener, &TracksListener::trackRemoved);
    auto ids=[&](const auto &rows){
        QList<int> out;
        for (const auto &row:rows) out<<QFileInfo(row.resourceURI().toLocalFile()).baseName().toInt();
        return out;
    };
    auto check=[&](const QList<int>& expected){
        // Drain the database request, worker completion and playlist reply in order.
        for (int round = 0; round < 3; ++round) {
            QCoreApplication::sendPostedEvents(&listener, QEvent::MetaCall);
            QThreadPool::globalInstance()->waitForDone();
            QCoreApplication::processEvents();
            QCoreApplication::sendPostedEvents(&list, QEvent::MetaCall);
        }
        QList<int> result;
        for(int i=0;i<list.rowCount();++i) {
            auto url=list.index(i,0).data(MediaPlayList::ResourceRole).toUrl();
            if(url!=proxy.index(i,0).data(MediaPlayList::ResourceRole).toUrl())return false;
            result<< (url.isLocalFile()?QFileInfo(url.toLocalFile()).baseName().toInt():-1);
        }
        qInfo()<<"queue"<<result<<"expected"<<expected;
        return result==expected;
    };
    auto play=[&](const DataTypes::EntryDataList &entries){proxy.enqueue(entries,ElisaUtils::ReplacePlayList,ElisaUtils::TriggerPlay);};
    DataTypes::MusicDataType card;
    card[DataTypes::ElementTypeRole]=ElisaUtils::Artist;
    const DataTypes::EntryDataList artistCard={{card,artist,{}}};
    auto *cfg=Elisa::ElisaConfiguration::self();
    for(bool filter:{false,true}){
        db.setUseAlbumArtistInArtistsView(filter);
        const auto available=db.allAlbumsDataByArtist(artist);
        QMap<int,DataTypes::EntryData> entries;
        qInfo()<<"filter"<<filter<<"albums"<<available.size();
        for(const auto &a:available){
            const auto order=ids(db.albumData(a.databaseId()));
            qInfo()<<a.title()<<a.value(DataTypes::TracksCountRole)<<order;
            VERIFY(!order.isEmpty() && !order.contains(7));
            VERIFY(a.value(DataTypes::TracksCountRole).toInt()==order.size());
            entries[order.first()]={a,a.title(),{},true};
        }
        VERIFY(available.size()==6 && db.allAlbumsData().size()==7);
        VERIFY(entries.contains(0)&&entries.contains(1)&&entries.contains(3));
        const auto all=db.tracksDataFromAuthor(artist);
        const auto original=ids(all);
        VERIFY(original.size()==10&&!original.contains(7));
        cfg->setMatchArtistRecordings(false);
        play(artistCard); VERIFY(check(original));
        cfg->setMatchArtistRecordings(true);
        QList<int> unique;
        QSet<int> seen;
        for(int n:original){
            int key=(n==1||n==3||n==8||n==10)?0:n==4?2:n;
            if(!seen.contains(key))unique<<n;
            seen.insert(key);
        }
        play(artistCard); VERIFY(check(unique));
        if (app.arguments().contains(u"--batch"_s)) {
            // A re-index delivers tracks in batches. Every registered ID must
            // reach the playlist, even when no name lookups are outstanding.
            QList<qulonglong> received;
            const auto notice = QObject::connect(&listener, &TracksListener::trackHasChanged,
                [&](const auto &track) { received << track.databaseId(); });
            listener.tracksAdded({all.first(), all.last()});
            QObject::disconnect(notice);
            qInfo() << "reindexed" << received;
            VERIFY(received == QList<qulonglong>({all.first().databaseId(), all.last().databaseId()}));
        }
        if (app.arguments().contains(u"--count"_s)) {
            QStandardItemModel albums;
            QStandardItemModel next;
            TestGrid view;
            view.setSourceModel(&albums);
            int shown = view.tracksCount();
            auto changed = QObject::connect(&view, &GridViewProxyModel::tracksCountChanged, [&] {
                shown = view.tracksCount();
            });
            auto row = [&](int i) {
                auto *item = new QStandardItem(entries[i].title);
                item->setData(entries[i].musicData.value(DataTypes::TracksCountRole), DataTypes::TracksCountRole);
                return item;
            };
            albums.appendRow(row(1));
            albums.appendRow(row(3));
            qInfo() << "All tracks" << shown << "actual" << view.tracksCount();
            VERIFY(shown == 6);
            view.setFilterText(u"hidden"_s);
            VERIFY(view.rowCount() == 0);
            albums.item(1)->setData(3, DataTypes::TracksCountRole);
            VERIFY(shown == 5);
            albums.removeRow(1);
            VERIFY(shown == 2);
            albums.clear();
            VERIFY(shown == 0);
            next.appendRow(row(3));
            view.setSourceModel(&next);
            VERIFY(shown == 4);
            shown = -1;
            albums.appendRow(row(1));
            VERIFY(shown == -1);
            view.setSourceModel(nullptr);
            VERIFY(shown == 0);
            QObject::disconnect(changed);
        }
        if (app.arguments().contains(u"--sort"_s)) {
            QStandardItemModel tied;
            for (int i : {1, 3}) {
                auto *row = new QStandardItem(entries[i].title);
                row->setData(QVariant::fromValue(entries[i].musicData), DataTypes::FullDataRole);
                row->setData(i, DataTypes::DatabaseIdRole);
                tied.appendRow(row);
            }
            TestGrid view;
            view.setSourceModel(&tied);
            view.setPlayList(&proxy);
            for (auto order : {Qt::AscendingOrder, Qt::DescendingOrder, Qt::AscendingOrder}) {
                view.sort(0, order);
                auto left = tied.index(0, 0);
                auto right = tied.index(1, 0);
                qInfo() << "ties" << order << view.lessThan(left, left) << view.lessThan(left, right) << view.lessThan(right, left)
                        << view.index(0, 0).data(DataTypes::DatabaseIdRole).toInt();
                VERIFY(!view.lessThan(left, left));
                VERIFY(!view.lessThan(left, right) && !view.lessThan(right, left));
                VERIFY(view.index(0, 0).data(DataTypes::DatabaseIdRole).toInt() == 1);
                view.playArtistView();
                view.drain();
                VERIFY(check({1, 2, 9}));
            }
        }
        if (app.arguments().contains(u"--order"_s)) {
            QList<int> byAlbum;
            for (const auto &album : available) byAlbum.append(ids(db.albumData(album.databaseId())));
            qInfo() << "artist vs grid" << original << byAlbum;
            VERIFY(original == byAlbum);
        }
        if (app.arguments().contains(u"--rescan"_s)) {
            // Change the SQL result after dispatch and before the asynchronous
            // match is delivered, even when the worker has already finished.
            auto extra = tracks[8];
            const auto path = tmp.filePath(u"Hits/11.flac"_s);
            VERIFY(QFile::copy(extra.resourceURI().toLocalFile(), path));
            extra[DataTypes::ResourceRole] = QUrl::fromLocalFile(path);
            extra[DataTypes::TrackNumberRole] = 2;
            extra[DataTypes::TitleRole] = u"New track"_s;
            play(artistCard);
            QCoreApplication::sendPostedEvents(&listener, QEvent::MetaCall);
            db.insertTracksList({extra});
            VERIFY(db.allTracksData().size() == 12);
            auto refreshed = unique;
            refreshed.append(11);
            VERIFY(check(refreshed));
            // Replacing a refreshed selection must also cancel a second pass.
            play(artistCard);
            QCoreApplication::sendPostedEvents(&listener, QEvent::MetaCall);
            db.removeTracksList({extra.resourceURI()});
            QThreadPool::globalInstance()->waitForDone();
            QCoreApplication::processEvents();
            auto direct = entries[1];
            direct.artistViewBatch = false;
            play({direct});
            VERIFY(check({1,2}));
            db.insertTracksList({extra});
            play(artistCard);
            QCoreApplication::sendPostedEvents(&listener, QEvent::MetaCall);
            db.removeTracksList({extra.resourceURI()});
            VERIFY(QFile::remove(path));
            VERIFY(check(unique));
        }
        play({entries[0],entries[1],entries[3],entries[5],entries[6],entries[8]});
        VERIFY(check({0,2,9,5,6}));
        play({entries[3],entries[1],entries[0]}); VERIFY(check({3,4,9}));
        DataTypes::EntryDataList reversed;
        for(int i:{8,4,1,2,0,6,5,9})reversed.append({all[original.indexOf(i)],QStringLiteral("row"),{},true});
        play(reversed); VERIFY(check({8,4,6,5,9}));
        auto standard=entries[1],deluxe=entries[3];
        standard.artistViewBatch=deluxe.artistViewBatch=false;
        play({standard}); VERIFY(check({1,2}));
        if (app.arguments().contains(u"--cancel"_s)) {
            // Keep a real queue while a large batch of recordings is pending.
            DataTypes::EntryDataList longBatch;
            for (int i = 0; i < 128; ++i) longBatch.append(reversed);
            int started = 0;
            auto connection = QObject::connect(&proxy, &MediaPlayListProxyModel::requestPlay, [&]{ ++started; });
            play(longBatch);
            QCoreApplication::sendPostedEvents(&listener, QEvent::MetaCall);
            qInfo() << "before cancel" << list.rowCount();
            VERIFY(list.removeRows(list.rowCount() - 1, 1));
            VERIFY(check({1,2}));
            VERIFY(started == 0);
            play(artistCard);
            play(artistCard);
            VERIFY(check(unique));
            VERIFY(started == 1);
            QObject::disconnect(connection);
            play({standard}); VERIFY(check({1,2}));
        }
        play(artistCard); play({deluxe}); VERIFY(check({3,4,9,10}));
        play(artistCard); list.clearPlayList(); VERIFY(check({}));
        QStandardItemModel rows;
        for (int n:{0,1,3,5,6,8}) {
            auto *item=new QStandardItem(entries[n].title);
            item->setData(QVariant::fromValue(entries[n].musicData),DataTypes::FullDataRole);
            rows.appendRow(item);
        }
        TestGrid grid;
        grid.setSourceModel(&rows);
        grid.setPlayList(&proxy);
        grid.playArtistView();
        grid.drain();
        VERIFY(check({0,2,9,5,6}));
        grid.playArtistView();
        play({standard});
        grid.drain();
        VERIFY(check({1,2}));
        grid.playArtistView();
        list.clearPlayList();
        grid.drain();
        VERIFY(check({}));
    }

    if (discs) {
        auto checkSets = [&](int count) {
            const auto sets = db.allAlbumsDataByArtist(artist);
            if (sets.size()!=count) return false;
            for (const auto &a:sets) {
                const auto order=ids(db.albumData(a.databaseId()));
                if (order.isEmpty() || a.value(DataTypes::TracksCountRole).toInt()!=order.size()) return false;
                if (order.contains(3) && order!=QList<int>{3,4,9,10}) return false;
                if (order.contains(1) && count==7 && order.size()!=1) return false;
            }
            return true;
        };
        auto second=tracks[2];
        second[DataTypes::DiscNumberRole]=1;
        db.insertTracksList({second});
        VERIFY(checkSets(7));
        db.insertTracksList({tracks[2]});
        VERIFY(checkSets(6));
        const auto path=tracks[2].resourceURI().toLocalFile();
        auto setEdition=[&](const char *name){
            TagLib::FileRef file(QFile::encodeName(path).constData(),false);
            if(file.isNull())return false;
            auto props=file.file()->properties();
            if(name) props.replace("EDITION",TagLib::StringList(TagLib::String(name)));
            else props.erase("EDITION");
            file.file()->setProperties(props);
            return file.save();
        };
        VERIFY(setEdition("Anniversary"));
        db.insertTracksList({tracks[2]});
        VERIFY(checkSets(7));
        VERIFY(setEdition(nullptr));
        db.insertTracksList({tracks[2]});
        VERIFY(checkSets(6));
        if (app.arguments().contains(u"--vanished"_s)) {
            const auto folder = QFileInfo(path).absolutePath();
            VERIFY(QDir{}.rename(folder, folder + u"-moved"_s));
        } else {
            VERIFY(QFile::remove(path));
        }
        db.removeTracksList({tracks[2].resourceURI()});
        VERIFY(checkSets(6));
        VERIFY(db.allTracksData().size()==10);
        db.removeTracksList({tracks[1].resourceURI()});
        VERIFY(checkSets(5));
        VERIFY(db.allAlbumsData().size()==6);
        qInfo()<<"Reverse scan, reindex, conflicting disc and edition, removal passed";
    }

    // Two guests share a compilation. Direct playback keeps both songs,
    // but the artist toolbar must honor the selected guest or genre.
    for (int i : {12, 13}) {
        auto t = tracks[7];
        const auto path = tmp.filePath(QString::number(i) + u".flac"_s);
        VERIFY(QFile::copy(t.resourceURI().toLocalFile(), path));
        t[DataTypes::ResourceRole] = QUrl::fromLocalFile(path);
        t[DataTypes::AlbumRole] = u"Shared release"_s;
        t[DataTypes::AlbumArtistRole] = u"Host"_s;
        t[DataTypes::ArtistRole] = i == 12 ? u"First Guest"_s : u"Second Guest"_s;
        t[DataTypes::GenreRole] = i == 12 ? u"Jazz"_s : u"Rock"_s;
        t[DataTypes::TrackNumberRole] = i - 11;
        db.insertTracksList({t});
    }
    for (bool filter : {false, true}) {
        db.setUseAlbumArtistInArtistsView(filter);
        for (bool matching : {false, true}) {
            cfg->setMatchArtistRecordings(matching);
            const auto visible = db.allAlbumsDataByArtist(u"First Guest"_s);
            VERIFY(visible.size() == 1);
            const auto album = visible.first();
            VERIFY(album.value(DataTypes::TracksCountRole).toInt() == 1);
            play({{album, album.title(), {}, true}});
            VERIFY(check({12}));
            play({{album, album.title(), {}, false}});
            VERIFY(check({12,13}));
            const auto jazz = db.allAlbumsDataByGenreAndArtist(u"Jazz"_s, u"Host"_s);
            VERIFY(jazz.size() == 1);
            play({{jazz.first(), jazz.first().title(), {}, true}});
            VERIFY(check({12}));
        }
    }
}
