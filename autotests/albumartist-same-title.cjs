// Run with Node 24+ from the source tree. No Qt session or live database needed.
const { DatabaseSync } = require('node:sqlite');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { test } = require('node:test');
const assert = require('node:assert/strict');

const source = readFileSync(join(__dirname, '../src/databaseinterface.cpp'), 'utf8');
const db = new DatabaseSync(':memory:');

// Extract the raw SQL at its prepareQuery call and replay the QString replacements
// from albumArtistQueryVariant. Fail if the source format or a predicate changes.
function query(member, filtered) {
    const marker = 'prepareQuery(d->' + member + ',';
    const end = source.indexOf(marker);
    assert.ok(end >= 0 && end === source.lastIndexOf(marker), member);
    const block = source.slice(source.lastIndexOf('uR"(', end) + 4, end);
    let [sql, tail] = block.split(')"_s;');
    assert.ok(tail && sql.trim().startsWith('SELECT'), member);
    if (filtered) {
        const variant = tail.split('albumArtistQueryVariant(')[1];
        const pairs = [...variant.matchAll(/\{u"([^"]+)"_s, u"([^"]+)"_s\}/g)];
        assert.equal(pairs.length, member.includes('AlbumsShort') ? 2 : 1);
        for (const [, from, to] of pairs) {
            assert.ok(sql.includes(from), from);
            sql = sql.replaceAll(from, to);
        }
    }
    const stmt = db.prepare(sql);
    stmt.setReturnArrays(true);
    return params => stmt.all(params);
}

db.exec(`
    CREATE TABLE Albums(ID INTEGER PRIMARY KEY, Title, ArtistName, AlbumPath, CoverFileName,
                        UNIQUE(Title, ArtistName, AlbumPath));
    CREATE TABLE Tracks(ID INTEGER PRIMARY KEY, Title, ArtistName, AlbumArtistName, AlbumTitle,
                        AlbumPath, Genre, FileName, Priority DEFAULT 1, Year, DiscNumber DEFAULT 1,
                        TrackNumber, Rating, HasEmbeddedCover, Duration, Composer, Lyricist,
                        Comment, Channels, BitRate, SampleRate);
    CREATE TABLE TracksData(FileName, FileModifiedTime, ImportDate, FirstPlayDate, LastPlayDate, PlayCounter);
    CREATE TABLE Genre(Name);
    CREATE TABLE Composer(Name);
    CREATE TABLE Lyricist(Name);
    INSERT INTO Genre VALUES ('Jazz'), ('Pop');
    INSERT INTO Albums VALUES
        (3,'Live',NULL,'/music/Sol/Live',''),
        (4,'Live',NULL,'/music/Luna/Live',''),
        (5,'Orbit','Nova','/music/Nova/Orbit',''),
        (6,'Hits','Various','/music/Various/Hits',''),
        (7,'Sessions','Duo','/music/Duo/Paris',''),
        (8,'Sessions','Duo','/music/Duo/Rome','');
    INSERT INTO Tracks(ID, Title, ArtistName, AlbumArtistName, AlbumTitle, AlbumPath, Genre, FileName, TrackNumber)
    SELECT t.id, t.title, t.artist, a.ArtistName, a.Title, a.AlbumPath, t.genre,
           a.AlbumPath || '/' || t.title || '.flac', t.id
    FROM Albums a JOIN (
        SELECT 1 AS id, 'Dawn' AS title, 'Sol' AS artist, 'Jazz' AS genre, 3 AS album
        UNION ALL SELECT 2,'Dusk','Luna','Jazz',4
        UNION ALL SELECT 3,'One','Nova','Pop',5
        UNION ALL SELECT 4,'Two','Nova feat. Ray','Pop',5
        UNION ALL SELECT 5,'Three','Nova','Jazz',6
        UNION ALL SELECT 6,'Paris','Duo','Jazz',7
        UNION ALL SELECT 7,'Rome','Duo','Pop',8
    ) t ON t.album = a.ID;
    INSERT INTO TracksData(FileName) SELECT FileName FROM Tracks;
`);

for (const filtered of [false, true]) {
    const mode = filtered ? 'album artists only' : 'all artists';
    for (const genre of [null, 'Jazz']) {
        const label = mode + ' / ' + (genre || 'all genres');
        const albums = query('mSelectAllAlbumsShortWith' + (genre ? 'Genre' : '')
            + (filtered ? 'AlbumArtist' : 'Artist') + 'FilterQuery', filtered);
        const queue = query('mSelectTracksFrom' + (filtered ? 'AlbumArtist' : 'Artist')
            + (genre ? 'AndGenre' : ''), filtered);
        function check(artist, ids, tracks) {
            test(label + ' / ' + artist + ' albums and counts', () => {
                const rows = albums({artistFilter: artist, ...(genre && {genreFilter: genre})});
                assert.deepEqual(rows.map(r => [r[0], r.at(-1)]).sort(), ids);
            });
            test(label + ' / ' + artist + ' queue and album IDs', () => {
                const rows = queue({artistName: artist, ...(genre && {genre})});
                assert.deepEqual(rows.map(r => [r[1], r[2]]), tracks);
            });
        }
        check('Sol', [[3, 1]], [['Dawn', 3]]);
        check('Luna', [[4, 1]], [['Dusk', 4]]);
        check('Duo', genre ? [[7, 1]] : [[7, 1], [8, 1]],
            genre ? [['Paris', 7]] : [['Paris', 7], ['Rome', 8]]);
        check('Nova', filtered ? (genre ? [] : [[5, 2]]) : (genre ? [[6, 1]] : [[5, 2], [6, 1]]),
            filtered ? (genre ? [] : [['One', 5], ['Two', 5]])
                     : (genre ? [['Three', 6]] : [['Three', 6], ['One', 5], ['Two', 5]]));
    }
}

test('Same title, different folders keep their disc flags, covers and queue order', () => {
    db.exec(`
        UPDATE Tracks SET HasEmbeddedCover=1 WHERE ID IN (6,7);
        INSERT INTO Tracks(ID,Title,ArtistName,AlbumArtistName,AlbumTitle,AlbumPath,Genre,FileName,TrackNumber,DiscNumber)
        VALUES (8,'Encore','Duo','Duo','Sessions','/music/Duo/Rome','Pop','Encore.flac',1,2);
        INSERT INTO TracksData(FileName) VALUES ('Encore.flac');
    `);
    for (const filtered of [false, true]) {
        const artist = filtered ? 'AlbumArtist' : 'Artist';
        for (const genre of ['', 'Pop']) {
            const get = query('mSelectAllAlbumsShortWith' + (genre ? 'Genre' : '') + artist + 'FilterQuery', filtered);
            const rows = get({artistFilter:'Duo', ...(genre && {genreFilter:genre})});
            const expected = [[7,1,'/music/Duo/Paris/Paris.flac',1], [8,0,'/music/Duo/Rome/Rome.flac',2]];
            assert.deepEqual(rows.map(r => [r[0], ...r.slice(-3)]).sort(), genre ? expected.slice(1) : expected);
        }
    }
    const ids = query('mSelectTrackIdQuery');
    assert.deepEqual(ids({albumId:7}), [[6]]);
    assert.deepEqual(ids({albumId:8}), [[7],[8]]);
});
