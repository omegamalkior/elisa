// SPDX-License-Identifier: LGPL-3.0-or-later
#pragma once

#include "artistqueue.h"
#include "datatypes.h"

#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QStringList>
#include <atomic>
#include <memory>
#include <sndfile.h>
#include <fileref.h>
#include <tfile.h>
#include <tpropertymap.h>

namespace ArtistQueue
{
class AudioReader
{
public:
    explicit AudioReader(const QByteArray &path)
        : file(sf_open(path.constData(), SFM_READ, &info), &sf_close)
    {
    }

    Format format() const
    {
        const int container = info.format & SF_FORMAT_TYPEMASK;
        const int encoding = info.format & SF_FORMAT_SUBMASK;
        if (!file || info.channels != 2 || info.sections != 1 || info.frames <= 0
            || (container != SF_FORMAT_WAV && container != SF_FORMAT_WAVEX && container != SF_FORMAT_FLAC)) {
            return {};
        }
        return {info.frames, info.samplerate, encoding == SF_FORMAT_PCM_16 ? 16 : encoding == SF_FORMAT_PCM_24 ? 24 : 0};
    }

    sf_count_t read(int *samples, int frames)
    {
        return sf_readf_int(file.get(), samples, frames);
    }

    bool complete()
    {
        int extra[2];
        return read(extra, 1) == 0 && sf_error(file.get()) == SF_ERR_NO_ERROR && sf_close(file.release()) == 0;
    }

private:
    SF_INFO info{};
    std::unique_ptr<SNDFILE, decltype(&sf_close)> file;
};

// Keep conflicting or one-sided version metadata even when two files decode alike.
inline bool compatibleTags(const QByteArray &a, const QByteArray &b)
{
    TagLib::FileRef left(a.constData(), false), right(b.constData(), false);
    if (left.isNull() || right.isNull() || !left.file()->isValid() || !right.file()->isValid()) {
        return false;
    }
    const auto x = left.file()->properties();
    const auto y = right.file()->properties();
    for (const char *field : {"ARTIST", "TITLE", "ISRC", "MUSICBRAINZ_TRACKID", "MASTERID", "VERSION", "MIX",
                              "MIXNAME", "REMIXER", "LIVE", "PERFORMANCE", "REMASTER", "REMASTERED", "MASTERING", "COMMENT"}) {
        const TagLib::String key(field, TagLib::String::Latin1);
        if (x.contains(key) != y.contains(key) || (x.contains(key) && x[key] != y[key])) {
            return false;
        }
    }
    return true;
}

inline QStringList candidateKey(const DataTypes::TrackDataType &t)
{
    const auto title = t.title().trimmed().toCaseFolded();
    const auto artist = t.artist().trimmed().toCaseFolded();
    const auto url = t.resourceURI();
    if (!url.isLocalFile() || !url.host().isEmpty() || title.isEmpty() || artist.isEmpty()
        || title == QStringLiteral("unknown") || artist == QStringLiteral("unknown")
        || artist == QStringLiteral("unknown artist") || artist == QStringLiteral("various artists")) {
        return {};
    }
    const auto ext = QFileInfo(url.toLocalFile()).suffix().toLower();
    if (ext != QStringLiteral("flac") && ext != QStringLiteral("wav")) {
        return {};
    }
    static const QRegularExpression version(QStringLiteral("\\b(live|remaster(?:ed)?|remix|mix|edit|instrumental|acoustic|demo|mono|stereo)\\b"),
                                             QRegularExpression::CaseInsensitiveOption);
    const auto album = t.album();
    return {artist, title, t.comment(), version.match(album).hasMatch() ? album : QString{}};
}

inline DataTypes::ListTrackDataType select(const DataTypes::ListTrackDataType &tracks, const std::atomic_bool &stop)
{
    using Key = std::vector<QString>;
    std::vector<Key> keys;
    keys.reserve(tracks.size());
    for (const auto &t : tracks) {
        if (stop.load(std::memory_order_relaxed)) {
            return {};
        }
        const auto key = candidateKey(t);
        keys.emplace_back(key.cbegin(), key.cend());
    }
    const auto cancelled = [&] { return stop.load(std::memory_order_relaxed); };
    const auto same = [&](std::size_t i, std::size_t j) {
        if (cancelled()) {
            return false;
        }
        const QFileInfo a(tracks.at(i).resourceURI().toLocalFile());
        const QFileInfo b(tracks.at(j).resourceURI().toLocalFile());
        if (!a.isFile() || !b.isFile() || !a.isReadable() || !b.isReadable()) {
            return false;
        }
        const auto pathA = QFile::encodeName(a.filePath());
        const auto pathB = QFile::encodeName(b.filePath());
        if (!compatibleTags(pathA, pathB)) {
            return false;
        }
        AudioReader left(pathA), right(pathB);
        const auto unchanged = [](const QFileInfo &before) {
            const QFileInfo now(before.filePath());
            return now.isFile() && now.size() == before.size() && now.lastModified() == before.lastModified();
        };
        return identical(left, right, cancelled) && unchanged(a) && unchanged(b);
    };
    const auto indices = keepFirst(keys, same, cancelled);
    DataTypes::ListTrackDataType result;
    result.reserve(indices.size());
    for (auto index : indices) {
        result.push_back(tracks.at(index));
    }
    return result;
}
}
