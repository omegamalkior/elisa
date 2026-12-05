#!/bin/bash
# "Elisa: Import to Music" script with hostile input: odd names, archives that try to write outside, broken archives.
# needs: OUT; runs the script from the source tree (the same file Elisa installs)
source "$(dirname "$0")/../feature/common.sh"
SCRIPT=$(cd "$(dirname "$0")/../.." && pwd)/src/elisa-import-to-music.sh
W=$(mktemp -d); export HOME=$W/home; mkdir -p "$HOME"
DEST=$HOME/Music; SRC=$W/src; mkdir -p "$SRC" "$DEST"
export ELISA_IMPORT_DEST=$DEST ELISA_IMPORT_QUIET=1
run() { sh "$SCRIPT" "$@" >> "$OUT/import-output.txt" 2>&1; }
outside_files() { find "$W" -path "$DEST" -prune -o -path "$SRC" -prune -o -path "$HOME/.local" -prune -o -type f -print | grep -v '^$' ; }

# odd names
for n in "quote ' and \" name.mp3" "-starts-with-dash.mp3" "spaces  inside .mp3" "$(printf 'new\nline.mp3')" "日本語 🎵 ملف.mp3"; do
  printf x > "$SRC/$n"
done
run "$SRC"/*
check "odd file names are all imported" '[ "$(find "$DEST" -maxdepth 1 -type f -printf . | wc -c)" -eq 5 ]'
check "nothing left behind in the source" '[ -z "$(ls -A "$SRC")" ]'

# zip-slip: entries pointing outside the Music folder
python3 - "$SRC/slip.zip" "$SRC/slip.tar" <<'EOP'
import sys, zipfile, tarfile, io
with zipfile.ZipFile(sys.argv[1], 'w') as z:
    z.writestr('../../evil-zip.txt', 'evil'); z.writestr('/tmp/evil-abs-zip.txt', 'evil'); z.writestr('ok/song.mp3', 'x')
with tarfile.open(sys.argv[2], 'w') as t:
    for name in ('../../evil-tar.txt', 'ok/song.mp3'):
        data = b'x'; i = tarfile.TarInfo(name); i.size = len(data); t.addfile(i, io.BytesIO(data))
EOP
run "$SRC/slip.zip"; run "$SRC/slip.tar"
check "a zip cannot write outside the Music folder" '[ -z "$(outside_files)" ] && [ ! -e /tmp/evil-abs-zip.txt ] && [ ! -e "$W/evil-zip.txt" ]'
check "a tar cannot write outside the Music folder" '[ ! -e "$W/evil-tar.txt" ] && [ ! -e "$HOME/evil-tar.txt" ]'
outside_files | sed 's/^/outside: /' >> "$OUT/checks.txt"

# a folder that already exists in Music gets a new name, nothing is merged or overwritten
mkdir -p "$DEST/Album" && printf old > "$DEST/Album/song.mp3"
mkdir -p "$SRC/zipdir/Album" && printf new > "$SRC/zipdir/Album/song.mp3"
(cd "$SRC/zipdir" && python3 -m zipfile -c ../Album.zip Album)
run "$SRC/Album.zip"
check "existing album folder is not overwritten" '[ "$(cat "$DEST/Album/song.mp3")" = old ] && [ "$(cat "$DEST/Album (2)/song.mp3")" = new ]'

# broken and empty archives fail cleanly and are kept
head -c 3000 /dev/urandom > "$SRC/broken.zip"
python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1],'w').close()" "$SRC/empty.zip"
run "$SRC/broken.zip"; run "$SRC/empty.zip"
check "a broken zip is kept, not trashed" '[ -f "$SRC/broken.zip" ]'
check "an empty zip is kept, not trashed" '[ -f "$SRC/empty.zip" ]'
check "no leftover unpack folders" '[ -z "$(find "$DEST" -maxdepth 1 -name ".elisa-import-*")" ]'

# a link to a file somewhere else: the link is imported, the real file stays where it is
mkdir -p "$W/keep"; printf real > "$W/keep/real.mp3"; ln -s "$W/keep/real.mp3" "$SRC/link.mp3"
run "$SRC/link.mp3"
check "importing a link does not take the file it points to" '[ -f "$W/keep/real.mp3" ]'
check "importing a link brings a real copy into Music" '[ -f "$DEST/link.mp3" ] && [ ! -L "$DEST/link.mp3" ] && [ "$(cat "$DEST/link.mp3")" = real ] && [ ! -e "$SRC/link.mp3" ]'

# the Music folder itself, and a folder holding it, are refused without damage
run "$DEST"; run "$HOME"
check "importing the Music folder or its parent changes nothing" '[ -d "$DEST" ] && [ "$(cat "$DEST/Album/song.mp3")" = old ]'

find "$W" | sed "s|$W|W|" > "$OUT/import-tree.txt"
cat "$OUT/import-output.txt"
