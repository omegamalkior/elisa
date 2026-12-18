// SPDX-License-Identifier: LGPL-3.0-or-later
// No media player or real library. Exercise the linked production reader and playlist.
#include "../src/artistqueueaudio.h"
#include "../src/mediaplaylist.h"
#include <QCoreApplication>
#include <QTemporaryDir>

int main(int argc, char **argv)
{
    QCoreApplication app(argc,argv);
    QTemporaryDir dir;
    if (!dir.isValid()) return 1;
    for (const int depth : {16,24}) {
        DataTypes::ListTrackDataType tracks;
        for (int i=0; i<6; ++i) {
            const auto name = dir.filePath(QString::number(i) + (i==0 ? QStringLiteral(".wav") : QStringLiteral(".flac")));
            SF_INFO info{};
            info.channels = 2;
            info.samplerate = depth==16 ? 44100 : 96000;
            info.format = (i==0 ? SF_FORMAT_WAV : SF_FORMAT_FLAC) | (depth==16 ? SF_FORMAT_PCM_16 : SF_FORMAT_PCM_24);
            auto *file = sf_open(QFile::encodeName(name).constData(), SFM_WRITE, &info);
            if (!file) return 2;
            std::vector<int> data(2 * 4100);
            for (int n=0;n<8200;++n) data[n]=(n-4000)*65536;
            if (i==2) data.back() ^= 1 << (32-depth);
            const auto written = sf_writef_int(file,data.data(),4100);
            if (sf_close(file) || written != 4100) return 3;
            DataTypes::TrackDataType t;
            t[DataTypes::DatabaseIdRole]=i+1;
            t[DataTypes::ResourceRole]=QUrl::fromLocalFile(name);
            t[DataTypes::ArtistRole]=QStringLiteral("Aster");
            t[DataTypes::TitleRole]=QStringLiteral("Harbor");
            t[DataTypes::AlbumRole]=QStringList{QStringLiteral("Single"),QStringLiteral("Album"),QStringLiteral("Album"),
                QStringLiteral("Live"),QStringLiteral("Remastered"),QStringLiteral("Hits")}.at(i);
            tracks.push_back(t);
        }
        std::atomic_bool stop{false};
        const auto result=ArtistQueue::select(tracks,stop);
        if (result != DataTypes::ListTrackDataType{tracks[0],tracks[2],tracks[3],tracks[4]}) return 4;
        MediaPlayList playlist;
        qulonglong token=0;
        QObject::connect(&playlist,&MediaPlayList::artistSelectionRequested,&playlist,
                         [&](qulonglong id, const QString &,const QList<qulonglong> &){token=id;});
        playlist.requestArtistSelection(QStringLiteral("Aster"),{});
        const auto stale=token;
        playlist.clearPlayList();
        playlist.requestArtistSelection(QStringLiteral("Aster"),{});
        playlist.tracksListAdded(stale,QStringLiteral("Aster"),ElisaUtils::Container,tracks);
        if (playlist.rowCount()!=1) return 5;
        playlist.tracksListAdded(token,QStringLiteral("Aster"),ElisaUtils::Container,result);
        if (playlist.rowCount()!=4) return 6;
        for (int i=0;i<4;++i) {
            if (playlist.index(i,0).data(MediaPlayList::ResourceRole).toUrl()!=result.at(i).resourceURI()) return 7;
        }
        playlist.clearPlayList();
        DataTypes::MusicDataType album;
        album[DataTypes::DatabaseIdRole]=77;
        album[DataTypes::ElementTypeRole]=QVariant::fromValue(ElisaUtils::Album);
        playlist.enqueueOneEntry({album,QStringLiteral("Album"),{}});
        playlist.tracksListAdded(77,QStringLiteral("Album"),ElisaUtils::Album,tracks);
        if (playlist.rowCount()!=tracks.size()) return 8;
        for (int i=0;i<tracks.size();++i) {
            if (playlist.index(i,0).data(MediaPlayList::ResourceRole).toUrl()!=tracks.at(i).resourceURI()) return 9;
        }
    }
}
