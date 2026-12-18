#!/usr/bin/env python3
"""A big, messy music library for the bug hunt.

usage: make-library.py MUSIC_DIR BIG_COUNT
Writes MUSIC_DIR/expected.json with what Elisa should find.
"""
import json, os, random, shutil, subprocess, sys
from mutagen.id3 import ID3, TIT2, TPE1, TPE2, TALB, TRCK, TPOS, TDRC, TCON, TCMP
from mutagen.flac import FLAC
from mutagen.oggvorbis import OggVorbis
from mutagen.mp4 import MP4

root, big = sys.argv[1], int(sys.argv[2])
random.seed(7)
base = os.path.join(root, '.base')
os.makedirs(base, exist_ok=True)
for ext, codec in (('mp3', ['-c:a', 'libmp3lame']), ('flac', ['-c:a', 'flac']), ('ogg', ['-c:a', 'libvorbis']), ('m4a', ['-c:a', 'aac'])):
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=3',
                    '-map_metadata', '-1', *codec, os.path.join(base, 'base.' + ext)], check=True)

songs = 0
def song(rel, title=None, artist=None, album=None, albumartist=None, track=None, disc=None, year=None, genre=None,
         ext='mp3', compilation=None):
    global songs
    path = os.path.join(root, rel + '.' + ext)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    shutil.copy(os.path.join(base, 'base.' + ext), path)
    if ext == 'mp3':
        t = ID3()
        for frame, value in ((TIT2, title), (TPE1, artist), (TALB, album), (TPE2, albumartist), (TRCK, track),
                             (TPOS, disc), (TDRC, year), (TCON, genre), (TCMP, compilation)):
            if value is not None:
                t.add(frame(encoding=3, text=value if isinstance(value, list) else [value]))
        t.save(path)
    else:
        f = {'flac': FLAC, 'ogg': OggVorbis}.get(ext)
        if f:
            t = f(path)
            for k, v in (('title', title), ('artist', artist), ('album', album), ('albumartist', albumartist),
                         ('tracknumber', track), ('discnumber', disc), ('date', year), ('genre', genre)):
                if v is not None:
                    t[k] = v if isinstance(v, list) else [v]
            t.save()
        else:
            t = MP4(path)
            for k, v in (('\xa9nam', title), ('\xa9ART', artist), ('\xa9alb', album), ('aART', albumartist), ('\xa9day', year)):
                if v is not None:
                    t[k] = [v]
            if track:
                t['trkn'] = [(int(str(track).split('/')[0]), 0)]
            t.save()
    songs += 1

# 1. big library
for i in range(big):
    a = i % 80; al = i % 200
    song(f'Big/Artist {a:02d}/Album {al:03d}/{i:05d} Song', title=f'Song {i}', artist=f'Artist {a:02d}',
         album=f'Album {al:03d}', albumartist=f'Artist {a:02d}', track=str(i % 15 + 1), year=str(1960 + i % 60),
         genre=['Rock', 'Pop', 'Jazz', 'Électro', '日本のポップ'][i % 5], ext=['mp3', 'flac', 'ogg', 'm4a'][i % 4])

# 2. odd tags
long_jp = '音楽' * 100
odd = [
    dict(rel='Odd/rtl', title='موسيقى عربية', artist='فنان', album='ألبوم'),
    dict(rel='Odd/emoji', title='🎵 Song 🎸', artist='Emoji 🎤 Band', album='💿 Album'),
    dict(rel='Odd/combining', title='Zé́́bra', artist='Aë̈', album='Combining'),
    dict(rel='Odd/cjk-long', title=long_jp, artist=long_jp, album=long_jp, albumartist=long_jp),
    dict(rel='Odd/very-long', title='T' * 1000, artist='A' * 1000, album='L' * 1000),
    dict(rel='Odd/empty-strings', title='', artist='', album=''),
    dict(rel='Odd/whitespace', title='   ', artist='   ', album='  '),
    dict(rel='Odd/track-of', title='Track of', artist='Odd Numbers', album='Numbers', track='3/12', disc='1/2'),
    dict(rel='Odd/track-zero', title='Track zero', artist='Odd Numbers', album='Numbers', track='0'),
    dict(rel='Odd/track-huge', title='Track huge', artist='Odd Numbers', album='Numbers', track='99999', disc='999'),
    dict(rel='Odd/track-text', title='Track text', artist='Odd Numbers', album='Numbers', track='abc', year='not a year'),
    dict(rel='Odd/multi-artist', title='Duet', artist=['Singer One', 'Singer Two'], album='Duets'),
    dict(rel='Odd/multi-genre', title='Genres', artist='Genre Band', album='Genres', genre=['Rock', 'Jazz', '']),
    dict(rel='Odd/acdc', title='Slash', artist='AC/DC', album='Back/In/Black'),
    dict(rel='Odd/dotdot', title='Dots', artist='..', album='../../etc'),
    dict(rel='Odd/hidden-name', title='Hidden', artist='.hidden', album='...'),
    dict(rel='Odd/trailing', title='Trailing', artist='Trailing Dots...', album='Spaces   '),
    dict(rel='Odd/case1', title='Case 1', artist='The Beatles', album='Abbey Road'),
    dict(rel='Odd/case2', title='Case 2', artist='the beatles', album='abbey road'),
    dict(rel='Odd/null-in-tag', title='Null\x00Inside', artist='Null\x00Artist', album='Null'),
    dict(rel='Odd/quotes', title='He said "hi" & \'bye\' <b>', artist='Quote "Band"', album='<script>alert(1)</script>'),
    dict(rel='Odd/qml', title='%1 %2 {{x}} ${y}', artist='%1', album='Qt %1'),
    dict(rel='Odd/flac-unicode', title='Ünïcödé', artist='Ärtist', album='Ålbum', ext='flac'),
    dict(rel='Odd/m4a-noalbum', title='No album m4a', artist='M4A Artist', ext='m4a'),
    dict(rel='Odd/only-albumartist', title='Only AA', albumartist='Only Album Artist', album='AA Only'),
    dict(rel='Odd/only-title', title='Only a title'),
]
for o in odd:
    song(**o)

# 3. album artist edge cases
for i, (artist, aa) in enumerate([('Guest A', 'Host'), ('Guest B', 'Host'), ('Host', 'Host')]):
    song(f'AA/Host Album/{i}', title=f'Host {i}', artist=artist, albumartist=aa, album='Shared Name', track=str(i + 1))
song('AA/Other/1', title='Other Shared', artist='Other Host', albumartist='Other Host', album='Shared Name')
for i in range(4):  # compilation without an album artist tag
    song(f'AA/Comp/{i}', title=f'Comp {i}', artist=f'Comp Artist {i}', album='Now 2000', track=str(i + 1), compilation='1')
for i in range(3):  # album artist differs only by case
    song(f'AA/CaseAA/{i}', title=f'CaseAA {i}', artist='X', albumartist=['Mixed Case', 'mixed case', 'MIXED CASE'][i], album='Case AA')

# 4. broken files (not songs, Elisa must survive them)
os.makedirs(os.path.join(root, 'Broken/ro'), exist_ok=True)
open(os.path.join(root, 'Broken/zero.mp3'), 'wb').close()
with open(os.path.join(root, 'Broken/random.mp3'), 'wb') as f:
    f.write(os.urandom(50000))
data = open(os.path.join(base, 'base.flac'), 'rb').read()
with open(os.path.join(root, 'Broken/truncated.flac'), 'wb') as f:
    f.write(data[:len(data) // 3])
with open(os.path.join(root, 'Broken/notes.txt'), 'w') as f:
    f.write('not music')
with open(os.path.join(root, 'Broken/fake.mp3'), 'wb') as f:
    f.write(b'ID3\x04\x00\x00\x7f\x7f\x7f\x7f' + b'\xff' * 100)  # ID3 header claiming a huge tag
os.symlink('..', os.path.join(root, 'Broken/loop'))
song('Broken/ro/readonly', title='Read only', artist='RO', album='RO')
os.chmod(os.path.join(root, 'Broken/ro'), 0o555)
song('Broken/name with\nnewline', title='Newline file', artist='NL', album='NL')

shutil.rmtree(base)
json.dump({'songs': songs}, open(os.path.join(root, '..', 'expected.json'), 'w'))
print(f'{songs} songs written')
