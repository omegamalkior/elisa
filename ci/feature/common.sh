#!/bin/bash
# Shared helpers for the feature tests: virtual screen, dark mode, screenshots, clicks found by reading the screen (OCR).
OUT=${OUT:-$PWD/results}; mkdir -p "$OUT"
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
: > "$OUT/checks.txt"
N=0

check() { if eval "$2"; then echo "PASS $1" | tee -a "$OUT/checks.txt"; else echo "${3:-FAIL} $1" | tee -a "$OUT/checks.txt"; fi; }
note()  { echo "NOTE $*" | tee -a "$OUT/checks.txt"; }

grab() {   # $1 = output png: the whole virtual screen
  python3 - "$1" <<'EOP'
import struct, sys
from PIL import Image
d = open('/tmp/fb/Xvfb_screen0', 'rb').read()
hs = struct.unpack('>I', d[0:4])[0]; w = struct.unpack('>I', d[16:20])[0]; h = struct.unpack('>I', d[20:24])[0]
ncol = struct.unpack('>I', d[76:80])[0]; bpl = struct.unpack('>I', d[48:52])[0]
off = hs + ncol * 12
Image.frombuffer('RGBX', (w, h), d[off:off + bpl * h], 'raw', 'BGRX', bpl, 1).convert('RGB').save(sys.argv[1])
EOP
}
shot() { sleep 1; N=$((N+1)); LAST_SHOT="$OUT/$(printf "%02d-%s" $N "$1").png"; grab "$LAST_SHOT"; echo "screenshot $LAST_SHOT"; }

click()  { xdotool mousemove $1 $2 click 1; sleep ${3:-2}; }
rclick() { xdotool mousemove $1 $2 click 3; sleep ${3:-2}; }
hover()  { xdotool mousemove $1 $2; sleep ${3:-1}; }
key()    { xdotool key --clearmodifiers "$@"; sleep 2; }

# where is this text on screen? prints "x y" (center), or nothing
find_text() {   # $1 = text, $2 = optional "last" (lowest match), $3 = optional region x0,y0,x1,y1
  grab /tmp/ocr-screen.png
  python3 "$HERE/ocr-find.py" /tmp/ocr-screen.png "$1" "${2:-first}" "${3:-}"
}
# waits up to $2 seconds for text, then clicks it; returns 1 if it never shows
click_text() {   # $1 = text, $2 = seconds to wait, $3 = which, $4 = region, $5 = button (1 or 3)
  local xy
  for i in $(seq 1 ${2:-10}); do
    xy=$(find_text "$1" "${3:-first}" "${4:-}")
    if [ -n "$xy" ]; then
      echo "found '$1' at $xy"
      xdotool mousemove $xy click ${5:-1}; sleep 2; return 0
    fi
    sleep 1
  done
  echo "text not found on screen: '$1'"; return 1
}
wait_text() {   # $1 = text, $2 = seconds
  for i in $(seq 1 ${2:-10}); do [ -n "$(find_text "$1")" ] && return 0; sleep 1; done; return 1
}

start_screen() {
  mkdir -p /tmp/fb
  Xvfb :99 -screen 0 1280x800x24 -fbdir /tmp/fb +extension GLX >/dev/null 2>&1 &
  export DISPLAY=:99
  sleep 2
  mkdir -p ~/.config/openbox
  cat > ~/.config/openbox/rc.xml <<'EOX'
<?xml version="1.0"?>
<openbox_config xmlns="http://openbox.org/3.4/rc">
  <applications><application class="*"><decor>no</decor><position force="yes"><x>0</x><y>0</y></position></application></applications>
</openbox_config>
EOX
  openbox >/dev/null 2>&1 &
  sleep 2
}

# Elisa settings: music folder, dark colors
write_elisarc() {
  mkdir -p ~/.config
  cat > ~/.config/elisarc <<EOC
[ElisaFileIndexer]
RootPath=$HOME/Music

[UiSettings]
ColorScheme=BreezeDark

[Views]
InitialView=${1:-AllAlbums}
EOC
}

# the biggest visible window with this name
main_window() {   # $1 = window name
  for w in $(xdotool search --onlyvisible --name "$1" 2>/dev/null); do
    echo "$(xdotool getwindowgeometry $w | awk '/Geometry/{split($2,a,"x"); print a[1]*a[2]}') $w"
  done | sort -n | tail -1 | cut -d' ' -f2
}
wait_window() {   # $1 = name, $2 = seconds
  for i in $(seq 1 ${2:-60}); do [ -n "$(main_window "$1")" ] && return 0; sleep 1; done; return 1
}

# a short song with tags (empty tag = left out); no tags at all with "-"
make_song() {   # $1 = file, $2 = title, $3 = artist, $4 = album, $5 = album artist, $6 = track
  mkdir -p "$(dirname "$1")"
  if [ "$2" = "-" ]; then
    ffmpeg -loglevel error -y -f lavfi -i "sine=frequency=$((300 + RANDOM % 600)):duration=4" -map_metadata -1 -fflags +bitexact -flags:a +bitexact -id3v2_version 0 -write_id3v1 0 "$1"
    return
  fi
  local meta=()
  [ -n "$2" ] && meta+=(-metadata "title=$2")
  [ -n "$3" ] && meta+=(-metadata "artist=$3")
  [ -n "$4" ] && meta+=(-metadata "album=$4")
  [ -n "$5" ] && meta+=(-metadata "album_artist=$5")
  [ -n "$6" ] && meta+=(-metadata "track=$6")
  ffmpeg -loglevel error -y -f lavfi -i "sine=frequency=$((300 + RANDOM % 600)):duration=4" "${meta[@]}" "$1"
}

# a dialog's button: the text to the right of "Cancel", on the same row
click_dialog_button() {   # $1 = button text
  local c; c=$(find_text "Cancel" last)
  [ -z "$c" ] && { echo "no Cancel button on screen"; return 1; }
  set -- "$1" $c
  click_text "$1" 3 first "$2,$(( $3 - 18 )),1280,$(( $3 + 18 ))"
}
