#!/bin/bash
# ☰ menu > "Sort Music into Artist/Album Folders…" on a library Elisa already knows.
# Tagged songs move to Music/Artist/Album; untagged ones stay; hidden songs and albums stay where they are and stay hidden.
# needs: APP (the AppImage to test)
set -x
source "$(dirname "$0")/common.sh"
start_screen
write_elisarc AllAlbums
M=$HOME/Music
mkdir -p $M; cp -r test-music/* $M/

# a messy library: songs in the wrong folders
make_song "$M/Unsorted/Sort Band - Tagged One.mp3" "Tagged One" "Sort Band" "Sort LP" "" 1
make_song "$M/Unsorted/random2.mp3"                "Tagged Two" "Feat Guy"  "Sort LP" "Sort Band" 2
make_song "$M/Unsorted/track07.mp3"                -
make_song "$M/Unsorted/Nobody Known - Mystery Song.mp3" -
make_song "$M/Unsorted/Solo Guy - Untagged Song.mp3"    -
make_song "$M/Unsorted/Hidden One.mp3"             "Hidden One" "Hidden Band" "Hidden LP" "" 1
make_song "$M/Misc/ga1.mp3"                        "Ghost Song 1" "Ghost Band" "Ghost Album" "" 1
make_song "$M/Misc/ga2.mp3"                        "Ghost Song 2" "Ghost Band" "Ghost Album" "" 2

# hidden before Elisa starts: one song, one album (this is how Elisa stores what was hidden from the right-click menu)
DATA=$HOME/.local/share/elisa; mkdir -p $DATA
cat > $DATA/hidden-music.json <<EOJ
{
    "entries": [
        { "album": false, "artist": "Hidden Band", "files": [ "file://$M/Unsorted/Hidden%20One.mp3" ], "hidden": true, "title": "Hidden One" },
        { "album": true, "artist": "Ghost Band", "files": [ "file://$M/Misc/ga1.mp3", "file://$M/Misc/ga2.mp3" ], "hidden": true, "title": "Ghost Album" }
    ]
}
EOJ
HIDDEN_SHA=$(sha256sum $DATA/hidden-music.json | cut -d' ' -f1)
(cd $M && find . -type f | sort) > "$OUT/music-before.txt"

"$APP" > "$OUT/elisa.log" 2>&1 &
wait_window Elisa 90; sleep 30
WID=$(main_window Elisa); xdotool windowmove $WID 0 0 windowsize $WID 900 648 windowactivate $WID; sleep 3
shot albums-before-sort
sqlite3 $DATA/elisaDatabase.db "select Title || ' | ' || FileName from Tracks order by Title" > "$OUT/db-tracks-before.txt"
check "before: hidden song and hidden album are not in the library" '! grep -qE "Hidden One|Ghost Song" "$OUT/db-tracks-before.txt"'
check "before: the tagged songs are in the library" 'grep -q "Tagged One" "$OUT/db-tracks-before.txt"'

click 880 154 2; shot menu
click_text "Sort Music into" 5
shot sort-question
{ click_dialog_button "Sort" || click 843 351; }
sleep 2; shot sorting
wait_text "sorted into" 180
shot sort-finished
sleep 20
shot albums-after-sort
(cd $M && find . -type f | sort) > "$OUT/music-after.txt"
diff "$OUT/music-before.txt" "$OUT/music-after.txt" > "$OUT/music-diff.txt"; cat "$OUT/music-diff.txt"

shot after-sort-click-check
check "tagged song moved to Sort Band/Sort LP" '[ -n "$(ls "$M/Sort Band/Sort LP/" 2>/dev/null | grep -i "tagged one")" ]'
check "song with an album artist went to the album artist folder (Sort Band/Sort LP)" '[ -n "$(ls "$M/Sort Band/Sort LP/" 2>/dev/null | grep -iE "random2|tagged two")" ] && [ ! -e "$M/Feat Guy" ]'
check "untagged track07.mp3 stayed put" '[ -f "$M/Unsorted/track07.mp3" ]'
check "untagged 'Nobody Known - Mystery Song.mp3' stayed put" '[ -f "$M/Unsorted/Nobody Known - Mystery Song.mp3" ]' NOTE
check "untagged 'Solo Guy - Untagged Song.mp3' (known artist in the name) stayed put" '[ -f "$M/Unsorted/Solo Guy - Untagged Song.mp3" ]' NOTE
check "hidden song stayed where it was" '[ -f "$M/Unsorted/Hidden One.mp3" ] && [ ! -e "$M/Hidden Band" ]'
check "hidden album stayed where it was" '[ -f "$M/Misc/ga1.mp3" ] && [ -f "$M/Misc/ga2.mp3" ] && [ ! -e "$M/Ghost Band" ]'
check "hidden list unchanged" '[ "$(sha256sum $DATA/hidden-music.json | cut -d" " -f1)" = "$HIDDEN_SHA" ]'
check "already sorted library was left alone" '[ -f "$M/Daft Punk/Random Access Memories/01 Get Lucky.mp3" ] && [ -f "$M/Solo Guy/Loose Track/01 Alone.mp3" ]'
sqlite3 $DATA/elisaDatabase.db "select Title || ' | ' || FileName from Tracks order by Title" > "$OUT/db-tracks-after.txt"
check "after: hidden song and album did not come back into the library" '! grep -qE "Hidden One|Ghost Song" "$OUT/db-tracks-after.txt"'
check "after: moved songs are still in the library" 'grep -q "Tagged One" "$OUT/db-tracks-after.txt" && grep -q "Tagged Two" "$OUT/db-tracks-after.txt"'
check "after: the library points at the new place" 'grep -q "Sort%20Band/Sort%20LP\|Sort Band/Sort LP" "$OUT/db-tracks-after.txt"' WARN

# run it a second time: nothing left to move, nothing breaks
click 880 154 2; click_text "Sort Music into" 5; { click_dialog_button "Sort" || click 843 351; }; sleep 15
(cd $M && find . -type f | sort) > "$OUT/music-after-second-sort.txt"
check "a second sort changes nothing" 'diff -q "$OUT/music-after.txt" "$OUT/music-after-second-sort.txt"'
shot after-second-sort
pkill -x elisa; sleep 2
