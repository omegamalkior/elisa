#!/bin/bash
# Bug hunt on the real app: a big, messy library; every view, search, playback, playlists, menus, settings,
# rapid clicks, resizing, sorting and quitting mid-scan. After every step: is Elisa still alive, any
# AddressSanitizer/UBSan report, any QML or SQL error in its log?
# needs: OUT, ELISA (the binary to run, built with sanitizers), BIG (number of songs in the big library)
source "$(dirname "$0")/../feature/common.sh"
HERE2=$(cd "$(dirname "$0")" && pwd)
M=$HOME/Music; DATA=$HOME/.local/share/elisa; DB=$DATA/elisaDatabase.db
mkdir -p "$OUT/san"
export ASAN_OPTIONS="detect_leaks=0:abort_on_error=1:symbolize=1:log_path=$OUT/san/asan"
export UBSAN_OPTIONS="print_stacktrace=1:log_path=$OUT/san/ubsan"
export QT_LOGGING_RULES="qt.multimedia*=false;qt.qpa*=false"

start_screen
python3 "$HERE2/make-library.py" "$M" "${BIG:-3000}" | tee -a "$OUT/checks.txt"
EXPECTED=$(python3 -c "import json;print(json.load(open('$HOME/expected.json'))['songs'])")

NOWPLAYING=198; RECENT=234; FREQUENT=270; ARTISTS=306; ALBUMS=342; TRACKS=378; GENRES=414; FILES=450; RADIOS=486; ADDED=522
TILE1=300; TILE2=466; TILE3=631
RUN=0; STEP=start; LOGPOS=0; CRASHES=0

config() {   # $1 = album artist option
  mkdir -p ~/.config
  printf '[ElisaFileIndexer]\nRootPath=%s\n\n[PlayerSettings]\nUseAlbumArtistInArtistsView=%s\n\n[UiSettings]\nColorScheme=BreezeDark\n\n[Views]\nInitialView=AllAlbums\n' \
    "$M" "$1" > ~/.config/elisarc
}
launch() {   # $1 = wait for the window (seconds)
  RUN=$((RUN+1)); LOG=$OUT/elisa-run$RUN.log; LOGPOS=0
  "$ELISA" > "$LOG" 2>&1 &
  PID=$!
  wait_window Elisa ${1:-240} || note "run $RUN: no window after ${1:-240}s"
  sleep 5
  WID=$(main_window Elisa)
  [ -n "$WID" ] && xdotool windowmove $WID 0 0 windowsize $WID 900 648 windowactivate $WID 2>/dev/null; sleep 3
}
san_reports() { ls "$OUT"/san/ 2>/dev/null | wc -l; }
SAN_SEEN=0
# after every step: alive, no new sanitizer report, no new QML/SQL errors
health() {   # $1 = step name
  STEP=$1; local problems=""
  if ! kill -0 $PID 2>/dev/null; then
    wait $PID 2>/dev/null; problems="crashed (exit $?)"; CRASHES=$((CRASHES+1))
  fi
  local n; n=$(san_reports)
  if [ "$n" -gt "$SAN_SEEN" ]; then problems="$problems; new sanitizer report"; SAN_SEEN=$n; fi
  local new; new=$(tail -c +$((LOGPOS+1)) "$LOG" | grep -E "TypeError|ReferenceError|Cannot read property|ASSERT|QSqlError|SQL error|runtime error|Segmentation|Binding loop|is not a function|Unable to assign" | sort -u | head -5)
  LOGPOS=$(stat -c %s "$LOG")
  [ -n "$new" ] && { echo "--- $STEP" >> "$OUT/log-errors.txt"; echo "$new" >> "$OUT/log-errors.txt"; problems="$problems; log errors (see log-errors.txt)"; }
  if [ -z "$problems" ]; then echo "PASS $STEP" | tee -a "$OUT/checks.txt"
  else echo "FAIL $STEP: ${problems#; }" | tee -a "$OUT/checks.txt"; shot "fail-$(echo "$STEP" | tr -c 'a-zA-Z0-9' '-')"
    kill -0 $PID 2>/dev/null || launch 120
  fi
}
db_count() { sqlite3 "$DB" "select count(*) from Tracks" 2>/dev/null || echo 0; }
wait_scan() {   # until the track count stops changing (or $1 seconds)
  local last=-1 same=0 n
  for i in $(seq 1 $((${1:-900} / 10))); do
    n=$(db_count); [ "$n" = "$last" ] && [ "$n" != 0 ] && same=$((same+1)) || same=0
    [ $same -ge 3 ] && break; last=$n; sleep 10
    kill -0 $PID 2>/dev/null || break
  done
  echo $n
}

########## 1. first start on a big messy library ##########
config true
T0=$(date +%s); launch 300
shot first-start
health "first start with a $EXPECTED-song library"
LIB=$(wait_scan 1200); T1=$(date +%s)
note "scan finished: $LIB songs in the library of $EXPECTED written, in $((T1-T0)) s"
health "scanning the whole library"
check "most songs are in the library (some odd ones may be merged)" '[ "$LIB" -ge $((EXPECTED * 95 / 100)) ]'
sqlite3 "$DB" "select Title, ArtistName, AlbumTitle, AlbumArtistName, TrackNumber, DiscNumber from Tracks where FileName not like '%/Big/%' order by FileName" > "$OUT/db-odd-tracks.txt" 2>&1 \
  || sqlite3 "$DB" ".schema Tracks" > "$OUT/db-odd-tracks.txt"
check "Elisa survived broken files (zero bytes, random, truncated, fake ID3, link loop, read-only)" 'kill -0 $PID'

########## 2. every view ##########
for v in NOWPLAYING RECENT FREQUENT ARTISTS ALBUMS TRACKS GENRES FILES RADIOS ADDED; do
  click 60 ${!v} 4; shot "view-$v"; health "view $v"
done

########## 3. open things ##########
click 60 $ALBUMS; click $TILE1 320 5; shot album-page; health "open an album"; key alt+Left
click 60 $ARTISTS; click $TILE1 320 5; shot artist-page; health "open an artist"
click $TILE1 320 5; shot artist-album-page; health "open the artist's album"; key alt+Left; key alt+Left
click 60 $GENRES; click $TILE1 320 5; click $TILE1 320 5; shot genre-artist; health "genre, then artist"
click 60 $FILES; click $TILE1 320 4; click $TILE1 320 4; shot files-deep; health "browse folders in Files"

########## 4. long lists: scroll fast ##########
click 60 $TRACKS 6
for i in $(seq 1 40); do xdotool mousemove 500 450 click 5; done; sleep 1; shot tracks-scrolled
xdotool key --clearmodifiers End; sleep 2; xdotool key --clearmodifiers Home; sleep 2
health "scroll the full track list"
click 60 $ALBUMS 6
for i in $(seq 1 60); do xdotool mousemove 500 450 click 5; done; sleep 1; shot albums-scrolled
health "scroll the full album grid"

########## 5. search with odd text ##########
for v in ALBUMS ARTISTS TRACKS; do
  click 60 ${!v} 4; click 695 197 2
  for q in "音楽" "🎵" "%1" "'\"<>" "Artist 0" "zzzzzzzzzz-no-match"; do
    xdotool key --clearmodifiers ctrl+a BackSpace; xdotool type --delay 30 "$q"; sleep 2
  done
  shot "search-$v"; xdotool key --clearmodifiers ctrl+a BackSpace Escape; sleep 1
  health "search in $v (unicode, emoji, %1, quotes, no match)"
done

########## 6. playback: play, rapid next/previous/pause ##########
click 60 $ALBUMS 4; hover $TILE1 320; click $((TILE1-49)) 378 5; shot playing
health "play an album"
for i in $(seq 1 25); do xdotool mousemove 111 153 click 1; sleep 0.15; done; sleep 2
health "press Next 25 times quickly"
for i in $(seq 1 25); do xdotool mousemove 80 153 click 1; sleep 0.1; done; sleep 2
health "press Play/Pause 25 times quickly"
for i in $(seq 1 15); do xdotool mousemove 50 153 click 1; sleep 0.15; done; sleep 2
health "press Previous 15 times quickly"
for x in 450 600 750 500 420 760; do xdotool mousemove $x 147 click 1; sleep 0.3; done
health "seek around the song"

########## 7. playlist: enqueue many albums, clear, repeat ##########
for round in 1 2 3; do
  click 60 $ALBUMS 3
  for t in $TILE1 $TILE2 $TILE3; do hover $t 320 1; click $((t+3)) 378 1; done
  health "enqueue three albums (round $round)"
done
shot playlist-full
click_text "Clear" 3 last "790,190,1280,260" || true
health "clear the playlist"
for round in $(seq 1 10); do hover $TILE1 320 0.3; click $((TILE1+3)) 378 0.3; xdotool key ctrl+shift+Delete 2>/dev/null; done; sleep 2
health "enqueue and clear 10 times quickly"

########## 8. rapid view switching ##########
for i in $(seq 1 120); do
  set -- $NOWPLAYING $RECENT $FREQUENT $ARTISTS $ALBUMS $TRACKS $GENRES $FILES $RADIOS $ADDED
  shift $((RANDOM % 10)); xdotool mousemove 60 $1 click 1; sleep 0.08
done; sleep 4; shot after-rapid-switching
health "switch views 120 times quickly"
for i in $(seq 1 20); do xdotool mousemove $TILE1 320 click 1; sleep 0.1; xdotool key alt+Left; sleep 0.1; done; sleep 3
health "open and go back 20 times quickly"

########## 9. menus, settings, shortcuts ##########
click 880 154 2; shot main-menu; key Escape; health "open the main menu"
click 880 154 2; hover 646 328 2; hover 646 355 2; shot submenus; key Escape; key Escape; health "submenus"
click 880 154 2; click 646 301 4; shot dark-off; click 880 154 2; click 646 301 4; shot dark-on; health "toggle dark mode twice"
key ctrl+shift+comma 4; shot settings; health "open settings"
click 230 294 1; click 230 294 1; key Escape; health "settings: tick and untick, Escape"
key F9; key F9; health "F9 hide/show playlist"
for i in 1 2 3 4 5 6 7 8; do xdotool key ctrl+Down; done; for i in 1 2 3 4 5 6 7 8; do xdotool key ctrl+Up; done; sleep 1
health "volume shortcuts"
click 880 154 2; click_text "Check for Updates" 5 || key Escape; sleep 5; shot update-check; health "check for updates"

########## 10. window sizes ##########
for size in "400 300" "1280 800" "560 900" "300 200" "900 648"; do
  xdotool windowsize --sync $WID $size 2>/dev/null; sleep 2
done; shot resized
health "resize the window small, big, tall, tiny, back"

########## 11. right-click menus ##########
click 60 $ALBUMS 3; rclick $TILE1 320 2; shot album-right-click; key Escape
click 60 $TRACKS 3; rclick 500 300 2; shot track-right-click; key Escape
click 60 $ARTISTS 3; rclick $TILE1 320 2; shot artist-right-click; key Escape
health "right-click menus"

########## 12. album artist option off (restart) ##########
xdotool key ctrl+q; for i in $(seq 1 30); do kill -0 $PID 2>/dev/null || break; sleep 1; done
kill -0 $PID 2>/dev/null && { note "Ctrl+Q did not quit within 30 s"; kill $PID; }
wait $PID; QUIT=$?
check "quits cleanly with Ctrl+Q (exit 0)" '[ $QUIT -eq 0 ]'
config false; launch 180; sleep 10
click 60 $ARTISTS 5; shot artists-option-off; health "restart with the album artist option off"
click $TILE1 320 4; shot artist-option-off-page; health "artist page with the option off"

########## 13. sort the messy library from the menu ##########
(cd "$M" && find . -type f | sort) > "$OUT/music-before-sort.txt"
BEFORE=$(wc -l < "$OUT/music-before-sort.txt")
OUTSIDE_BEFORE=$(find "$HOME" -path "$M" -prune -o -path "$HOME/.local" -prune -o -path "$HOME/.config" -prune -o -path "$HOME/.cache" -prune -o -type f -print | wc -l)
click 880 154 2; click_text "Sort Music into" 5 || note "Sort menu entry not found"
{ click_dialog_button "Sort" || click 843 351; }
wait_text "sorted into" 900; sleep 3; shot sort-finished
health "sort the whole messy library"
sleep 30
(cd "$M" && find . -type f | sort) > "$OUT/music-after-sort.txt"
check "sorting lost no file" '[ "$(wc -l < "$OUT/music-after-sort.txt")" -eq "$BEFORE" ]'
OUTSIDE_AFTER=$(find "$HOME" -path "$M" -prune -o -path "$HOME/.local" -prune -o -path "$HOME/.config" -prune -o -path "$HOME/.cache" -prune -o -type f -print | wc -l)
check "sorting put nothing outside the Music folder" '[ "$OUTSIDE_AFTER" -eq "$OUTSIDE_BEFORE" ]'
check "long Japanese names were sorted too" 'grep -q "音楽音楽" "$OUT/music-after-sort.txt" && ! grep -q "^./Odd/cjk-long" "$OUT/music-after-sort.txt"'
check "AC/DC went to a safe folder" 'grep -q "^./AC-DC/" "$OUT/music-after-sort.txt"'
grep -iE "sort|organi" "$LOG" | tail -5 >> "$OUT/checks.txt"
N2=$(wait_scan 300)
check "the library still has all songs after sorting ($N2)" '[ "$N2" -ge $((LIB * 98 / 100)) ]'

# folders vanishing while Elisa watches them (this crashed the folder watcher): five rounds of
# moving every folder into one, then sorting it all back out
for round in 1 2 3 4 5; do
  mkdir -p "$M/Pile $round"
  for d in "$M"/*/; do case "$d" in *"/Pile "*) ;; *) mv "$d" "$M/Pile $round/" 2>/dev/null ;; esac; done
  sleep 3
  health "move every folder into one, while Elisa watches (round $round)"
  click 880 154 2; click_text "Sort Music into" 5 || note "Sort menu entry not found"
  { click_dialog_button "Sort" || click 843 351; }
  # done when the music folder stops changing (untagged songs stay in the pile on purpose)
  last=""; same=0
  for i in $(seq 1 120); do
    now=$(cd "$M" && find . -type f | sort | md5sum)
    [ "$now" = "$last" ] && same=$((same+1)) || same=0
    [ $same -ge 3 ] && break; last=$now; sleep 5
  done
  shot "stress-round-$round"
  note "round $round: $(find "$M/Pile $round" -type f 2>/dev/null | wc -l) files left in the pile (untagged), settled after $(( i * 5 )) s"
  health "sort everything back out (round $round)"
done
(cd "$M" && find . -type f | sort) > "$OUT/music-after-stress.txt"
check "five rounds of piling up and sorting lost no file" '[ "$(wc -l < "$OUT/music-after-stress.txt")" -eq "$BEFORE" ]'
xdotool key ctrl+q; sleep 8; kill $PID 2>/dev/null; wait $PID

########## 14. quit in the middle of a scan, then start again ##########
rm -f "$DB"*
launch 180; sleep 8; xdotool key ctrl+q; sleep 10
kill -0 $PID 2>/dev/null && { note "did not quit during a scan within 10 s"; kill -9 $PID; }
wait $PID; QUIT=$?
check "quitting during the first scan exits cleanly (exit $QUIT)" '[ $QUIT -eq 0 ]'
launch 180; N3=$(wait_scan 1200)
check "after quitting mid-scan, the next start finds the library again ($N3)" '[ "$N3" -ge $((LIB * 95 / 100)) ]'
health "start after an interrupted scan"
xdotool key ctrl+q; sleep 8; kill $PID 2>/dev/null; wait $PID

########## the end ##########
note "crashes: $CRASHES; sanitizer reports: $(san_reports)"
check "no sanitizer reports" '[ "$(san_reports)" -eq 0 ]'
for f in "$OUT"/san/*; do [ -f "$f" ] && { echo "=== $f"; head -60 "$f"; }; done
chmod -R u+w "$M"
pkill -x elisa; true
