#!/bin/bash
# "Elisa: Import to Music" clicked in Dolphin's real right-click menu (KDE Plasma 6 Dolphin, dark mode).
# needs: APP (the AppImage; started once so it installs the menu entry)
set -x
source "$(dirname "$0")/common.sh"
start_screen
write_elisarc
mkdir -p ~/Music
DL=$HOME/Downloads; mkdir -p "$DL"
TRASH=$HOME/.local/share/Trash/files

# KDE in dark mode (what Plasma writes when Breeze Dark is chosen)
COLORS=$(find /usr/share/color-schemes -name 'BreezeDark.colors' | head -n 1)
{ cat "$COLORS"; printf '\n[General]\nColorScheme=BreezeDark\n\n[KDE]\nwidgetStyle=Breeze\n\n[Icons]\nTheme=breeze-dark\n'; } > ~/.config/kdeglobals
export QT_QPA_PLATFORMTHEME=kde XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6 KDE_FULL_SESSION=true

# 1. Elisa installs the menu entry when it starts
"$APP" > "$OUT/elisa.log" 2>&1 &
wait_window Elisa 120; sleep 15; shot elisa-started
MENUDIR=$HOME/.local/share/kio/servicemenus
check "Elisa installed the Dolphin menu entry" '[ -x "$MENUDIR/elisa-import-to-music.desktop" ] && [ -x "$MENUDIR/elisa-import-to-music.sh" ]'
cp "$MENUDIR/elisa-import-to-music.desktop" "$OUT/" 2>/dev/null
pkill -x elisa; pkill -f Elisa-album-artist; sleep 2

# 2. things to import
mkdir -p /tmp/z/"Zip Album"
make_song "/tmp/z/Zip Album/01 Zip One.mp3" "Zip One" "Zip Band" "Zip Album" "" 1
make_song "/tmp/z/Zip Album/02 Zip Two.mp3" "Zip Two" "Zip Band" "Zip Album" "" 2
(cd /tmp/z && bsdtar -a -cf "$DL/Zip Album.zip" "Zip Album")
mkdir -p /tmp/t/"Tar Album"
make_song "/tmp/t/Tar Album/01 Tar One.mp3" "Tar One" "Tar Band" "Tar Album" "" 1
(cd /tmp/t && tar -czf "$DL/Tar Album.tar.gz" "Tar Album")
make_song "$DL/Folder Album/01 Folder One.mp3" "Folder One" "Folder Band" "Folder Album" "" 1
make_song "$DL/Folder Album/02 Folder Two.mp3" "Folder Two" "Folder Band" "Folder Album" "" 2
make_song "$DL/Loose Song.mp3" "Loose Song" "Loose Band" "Loose LP" "" 1
echo "not music" > "$DL/notes.txt"
ls -la "$DL"

dolphin --version | tee -a "$OUT/checks.txt"
dolphin --new-window "$DL" > "$OUT/dolphin.log" 2>&1 &
wait_window Dolphin 60; sleep 5
WID=$(main_window Dolphin); xdotool windowmove $WID 0 0 windowsize $WID 1100 700 windowactivate $WID; sleep 2
key ctrl+3; sleep 2      # details view: one row per item
shot dolphin-downloads

# menu entry: top level, or inside "Actions"
click_menu_entry() {
  if click_text "Import to Music" 4; then return 0; fi
  local xy; xy=$(find_text "Actions")
  [ -n "$xy" ] && { xdotool mousemove $xy; sleep 1.5; shot actions-submenu; click_text "Import to Music" 4 && return 0; }
  return 1
}

# 3. one archive
click_text "Zip Album.zip" 5 first "" 3
shot right-click-menu-on-zip
check "Dolphin menu shows 'Elisa: Import to Music' for a zip" 'click_menu_entry'
sleep 6; shot after-import-zip
check "zip: unpacked into Music/Zip Album" '[ -f "$HOME/Music/Zip Album/01 Zip One.mp3" ] && [ -f "$HOME/Music/Zip Album/02 Zip Two.mp3" ]'
check "zip: no folder in a folder" '[ ! -e "$HOME/Music/Zip Album/Zip Album" ]'
check "zip: the archive left Downloads" '[ ! -e "$DL/Zip Album.zip" ]'
check "zip: the archive is in the Trash" '[ -f "$TRASH/Zip Album.zip" ]'

# 4. several at once: a folder, a loose song and a tar.gz
xy=$(find_text "Folder Album"); xdotool mousemove $xy click 1; sleep 1
xy=$(find_text "Loose Song.mp3"); xdotool keydown ctrl mousemove $xy click 1 keyup ctrl; sleep 1
xy=$(find_text "Tar Album.tar.gz"); xdotool keydown ctrl mousemove $xy click 1 keyup ctrl; sleep 1
shot three-selected
rclick $xy 2
shot right-click-menu-on-three
check "Dolphin menu shows 'Elisa: Import to Music' for 3 selected items" 'click_menu_entry'
sleep 8; shot after-import-three
check "folder: moved into Music" '[ -f "$HOME/Music/Folder Album/01 Folder One.mp3" ] && [ -f "$HOME/Music/Folder Album/02 Folder Two.mp3" ] && [ ! -e "$DL/Folder Album" ]'
check "loose song: moved into Music" '[ -f "$HOME/Music/Loose Song.mp3" ] && [ ! -e "$DL/Loose Song.mp3" ]'
check "tar.gz: unpacked into Music/Tar Album" '[ -f "$HOME/Music/Tar Album/01 Tar One.mp3" ]'
check "tar.gz: the archive is in the Trash" '[ ! -e "$DL/Tar Album.tar.gz" ] && [ -f "$TRASH/Tar Album.tar.gz" ]'
check "the text file was not touched" '[ -f "$DL/notes.txt" ]'
check "no temporary folder left in Music" '! ls -d $HOME/Music/.elisa-import-* >/dev/null 2>&1'

# 5. a text file alone does not get the entry
click_text "notes.txt" 5 first "" 3
shot right-click-menu-on-text-file
check "no 'Import to Music' entry for a text file" '! wait_text "Import to Music" 2'
key Escape

# show the Music folder in Dolphin
key ctrl+l; xdotool type --delay 30 "$HOME/Music"; key Return; sleep 2
shot dolphin-music-folder
(cd ~/Music && find . | sort) | tee "$OUT/music-folder.txt"
ls -la "$TRASH" | tee -a "$OUT/checks.txt"
