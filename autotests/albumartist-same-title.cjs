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
                        AlbumPath, Genre, FileName, Priority DEFAULT 1, Year, DiscNumber INTEGER DEFAULT 1,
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

db.exec(source.split('const auto albumMatches = uR"(')[1].split(')"_s;')[0]);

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

test('Only legacy CD records request a rescan, without changing stored history', () => {
    db.exec('SAVEPOINT disc_upgrade');
    try {
        const add = db.prepare('INSERT INTO Tracks(FileName, AlbumPath, DiscNumber, TrackNumber, AlbumTitle, ArtistName, AlbumArtistName) VALUES (?,?,?,?,?,?,?)');
        const history = db.prepare('INSERT INTO TracksData VALUES (?, ?, 10, 20, 30, 7)');
        const time = '2026-01-01T00:00:00.000';
        const cases = [
            ['/music/Standard/CD1/', 1, 1, 'A', 'B', null, true],
            ['/music/Deluxe/cd2/', 2, 1, 'A', null, 'B', true],
            ['/music/CD10/', 10, 1, 'A', 'B', null, true],
            ['/music/CD2/', 1, 1, 'A', 'B', null, false],
            ['/music/CD01/', 1, 1, 'A', 'B', null, false],
            ['/music/CD1/', 1, 0, 'A', 'B', null, false],
            ['/music/CD1/', 1, 1, '', 'B', null, false],
            ['/music/CD1/', 1, 1, 'A', ' ', null, false],
            ['/CD1/', 1, 1, 'A', 'B', null, false],
            ['elisa-disc-set:/music/key', 1, 1, 'A', 'B', null, false],
            ['/music/Deluxe/', 1, 1, 'A', 'B', null, false],
        ];
        cases.forEach((row, i) => {
            add.run('disc-' + i, ...row.slice(0, 6));
            history.run('disc-' + i, time);
        });
        const stored = db.prepare('SELECT * FROM TracksData ORDER BY FileName');
        const before = stored.all();
        const restored = new Map(query('mSelectAllTrackFilesQuery')({}));
        cases.forEach((row, i) => {
            assert.equal(restored.get('disc-' + i), row[6] ? '1970-01-01T00:00:00.000' : time, row[0]);
        });
        assert.deepEqual(stored.all(), before);
    } finally {
        db.exec('ROLLBACK TO disc_upgrade; RELEASE disc_upgrade');
    }
});

test('A missing Album Artist tag at the end of a named release retains its count and disc', () => {
    db.exec('SAVEPOINT mixed_tags');
    try {
        db.exec('UPDATE Tracks SET AlbumArtistName=NULL WHERE ID=8');
        for (const filtered of [false,true]) {
            const mode = filtered ? 'AlbumArtist' : 'Artist';
            for (const genre of ['', 'Pop']) {
                const grid = query('mSelectAllAlbumsShortWith' + (genre ? 'Genre' : '') + mode + 'FilterQuery', filtered);
                const queue = query('mSelectTracksFrom' + mode + (genre ? 'AndGenre' : ''), filtered);
                const rows = grid({artistFilter:'Duo', ...(genre && {genreFilter:genre})});
                assert.deepEqual(rows.filter(r => r[0] === 8).map(r => [r[10], r[12]]), [[0,2]]);
                assert.deepEqual(queue({artistName:'Duo', ...(genre && {genre})}).filter(r => r[2] === 8).map(r => r[0]), [7,8]);
            }
        }
        assert.deepEqual(query('mSelectTrackIdQuery')({albumId:8}), [[7],[8]]);
    } finally {
        db.exec('ROLLBACK TO mixed_tags; RELEASE mixed_tags');
    }
});

test('Same-folder collision resolves once, while a lone compilation retains guests', () => {
    db.exec('SAVEPOINT guest_case');
    try {
        db.exec("UPDATE Tracks SET AlbumArtistName=NULL, ArtistName='Guest' WHERE ID=8");
        const direct = query('mSelectTrackIdQuery');
        assert.deepEqual(direct({albumId:8}), [[7],[8]]);
        db.exec("UPDATE Tracks SET ArtistName='Duo' WHERE ID=8");
        db.exec("INSERT INTO Albums VALUES (9,'Sessions','Other','/music/Duo/Rome','')");
        db.exec("INSERT INTO Tracks(ID,Title,ArtistName,AlbumArtistName,AlbumTitle,AlbumPath,Genre,FileName,TrackNumber) VALUES (9,'Finale','Other','Other','Sessions','/music/Duo/Rome','Pop','Finale.flac',1)");
        db.exec("INSERT INTO TracksData(FileName) VALUES ('Finale.flac')");
        for (const filtered of [false,true]) {
            const mode = filtered ? 'AlbumArtist' : 'Artist';
            for (const genre of ['', 'Pop']) {
                const queue = query('mSelectTracksFrom' + mode + (genre ? 'AndGenre' : ''), filtered);
                const rows = queue({artistName:'Duo', ...(genre && {genre})});
                assert.deepEqual(rows.filter(r => r[0] === 8).map(r => r[2]), [8]);
            }
        }
        assert.deepEqual(direct({albumId:8}), [[7],[8]]);
        assert.deepEqual(direct({albumId:9}), [[9]]);
        db.exec("INSERT INTO Albums VALUES (10,'Sessions',NULL,'/music/Duo/Rome','')");
        assert.deepEqual(direct({albumId:8}), [[7]]);
        assert.deepEqual(direct({albumId:10}), [[8]]);
    } finally {
        db.exec('ROLLBACK TO guest_case; RELEASE guest_case');
    }
});

test('Detached history stays available without restoring a phantom track', () => {
    db.exec('SAVEPOINT detached_history');
    try {
        db.exec("INSERT INTO TracksData VALUES ('absent.flac', 123, 10, 20, 30, 7)");
        const restore = query('mSelectAllTrackFilesQuery');
        assert.equal(new Map(restore({})).has('absent.flac'), false);
        db.exec("INSERT INTO Tracks(FileName) VALUES ('absent.flac')");
        assert.equal(new Map(restore({})).get('absent.flac'), 123);
        assert.equal(db.prepare("SELECT PlayCounter FROM TracksData WHERE FileName='absent.flac'").get().PlayCounter, 7);
    } finally {
        db.exec('ROLLBACK TO detached_history; RELEASE detached_history');
    }
});

test('Tied disc and track positions use the same title and file order everywhere', () => {
    db.exec('SAVEPOINT tied_positions');
    try {
        db.exec(`
            INSERT INTO Albums VALUES (31,'Ties','Tied','/ties','');
            INSERT INTO Tracks(ID,Title,ArtistName,AlbumArtistName,AlbumTitle,AlbumPath,Genre,FileName,TrackNumber)
            VALUES (31,'Z','Tied','Tied','Ties','/ties','Jazz','z.flac',1),
                   (32,'A','Tied','Tied','Ties','/ties','Jazz','b.flac',1),
                   (33,'A','Tied','Tied','Ties','/ties','Jazz','a.flac',1);
            INSERT INTO TracksData(FileName) SELECT FileName FROM Tracks WHERE ID>=31;
        `);
        const expected = [33,32,31];
        for (const member of ['mSelectTrackIdQuery','mSelectTrackQuery']) {
            assert.deepEqual(query(member)({albumId:31}).map(r => r[0]), expected);
        }
        for (const filtered of [true,false]) {
            const mode = filtered ? 'AlbumArtist' : 'Artist';
            for (const genre of ['', 'Jazz']) {
                const rows = query('mSelectTracksFrom' + mode + (genre ? 'AndGenre' : ''), filtered);
                assert.deepEqual(rows({artistName:'Tied', ...(genre && {genre})}).map(r => r[0]), expected);
            }
        }
    } finally {
        db.exec('ROLLBACK TO tied_positions; RELEASE tied_positions');
    }
});

test('Artist cards, album lists and genre pages keep the same edition order after reimport', () => {
    db.exec('SAVEPOINT edition_order');
    try {
        const albums = [
            ['Zeta', '/last', 43],
            ['a song', '/first', 42],
            ['Music \u266b', '/music/Standard', 41],
            ['Music \u266b', '/music/Deluxe', 40],
        ];
        for (const reversed of [false,true]) {
            for (const [index, [title, path, id]] of (reversed ? [...albums].reverse() : albums).entries()) {
                db.prepare('INSERT INTO Albums VALUES (?,?,NULL,?,?)').run(40 + index, title, path, '');
                db.prepare('INSERT INTO Tracks(ID,Title,ArtistName,AlbumArtistName,AlbumTitle,AlbumPath,Genre,FileName,TrackNumber) VALUES (?,?,?,NULL,?,?,?,?,1)')
                    .run(id, 'Intro', '\u00c9cho', title, path, 'Pop', path + '/intro.flac');
                db.prepare('INSERT INTO TracksData(FileName) VALUES (?)').run(path + '/intro.flac');
            }
            const expected = [42,40,41,43];
            for (const filtered of [false,true]) {
                const mode = filtered ? 'AlbumArtist' : 'Artist';
                for (const genre of ['', 'Pop']) {
                    const grid = query('mSelectAllAlbumsShortWith' + (genre ? 'Genre' : '') + mode + 'FilterQuery', filtered);
                    const rows = grid({artistFilter:'\u00c9cho', ...(genre && {genreFilter:genre})});
                    const queue = query('mSelectTracksFrom' + mode + (genre ? 'AndGenre' : ''), filtered);
                    const direct = query('mSelectTrackIdQuery');
                    assert.deepEqual(rows.map(r => r[12]), [1,1,1,1]);
                    assert.deepEqual(rows.flatMap(r => direct({albumId:r[0]}).map(t => t[0])), expected);
                    assert.deepEqual(queue({artistName:'\u00c9cho', ...(genre && {genre})}).map(r => r[0]), expected);
                }
            }
            db.exec('ROLLBACK TO edition_order');
        }
    } finally {
        db.exec('ROLLBACK TO edition_order; RELEASE edition_order');
    }
});
