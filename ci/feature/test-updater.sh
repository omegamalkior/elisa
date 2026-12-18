#!/bin/bash
# Self-update of the AppImage: a real older build finds the newest release, installs it over itself and restarts into it.
# needs: OLD_BUILD (release number to start from), GH_TOKEN
set -x
source "$(dirname "$0")/common.sh"
start_screen
write_elisarc
mkdir -p ~/Music; cp -r test-music/* ~/Music/

APPDIR_HOME=$HOME/Applications; mkdir -p "$APPDIR_HOME"
APP=$APPDIR_HOME/Elisa-album-artist-x86_64.AppImage
gh release download "album-artist-build-$OLD_BUILD" -R "$GITHUB_REPOSITORY" -p '*.AppImage' -O "$APP" --clobber
chmod +x "$APP"
OLD_SHA=$(sha256sum "$APP" | cut -d' ' -f1)
LATEST_JSON=$(gh api "repos/$GITHUB_REPOSITORY/releases/latest")
LATEST_TAG=$(echo "$LATEST_JSON" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')
LATEST_SHA=$(echo "$LATEST_JSON" | python3 -c 'import json,sys; print([a["digest"] for a in json.load(sys.stdin)["assets"] if a["name"].endswith(".AppImage")][0].split(":")[1])')
LATEST_BUILD=${LATEST_TAG##*-}
note "starting from build $OLD_BUILD ($OLD_SHA), latest release is $LATEST_TAG ($LATEST_SHA)"

# OLD_BUILD_AS: make the old build believe it is this older number (to test a fix in the restart of the newest build)
env ${OLD_BUILD_AS:+ELISA_FORK_BUILD_NUMBER_OVERRIDE=$OLD_BUILD_AS} ELISA_UPDATE_GITHUB_TOKEN=$GH_TOKEN "$APP" > "$OUT/elisa.log" 2>&1 &
wait_window Elisa 90
sleep 20
WID=$(main_window Elisa); xdotool windowmove $WID 0 0 windowsize $WID 900 648 windowactivate $WID; sleep 3
OLD_PIDS=$(pgrep -x elisa | tr '\n' ' ')
# the old copy's AppImage runtime processes (they must all be gone after the restart)
OLD_RUNTIMES=$(pgrep -f Elisa-album-artist | tr '\n' ' ')
note "old AppImage runtime processes: $OLD_RUNTIMES"
note "old Elisa processes: $OLD_PIDS"
shot old-build-update-banner
check "old build $OLD_BUILD shows the update banner" 'wait_text "newer Elisa is available" 20'

click_text "Update Now" 20 || click 763 207
sleep 4; shot downloading
check "download finished and the update was installed (banner says Restart)" 'wait_text "Restart Elisa to use it" 240'
shot installed-ready-to-restart
NEW_SHA=$(sha256sum "$APP" | cut -d' ' -f1)
note "file on disk now: $NEW_SHA"
check "the AppImage file on disk is now the latest release (sha256 matches GitHub)" '[ "$NEW_SHA" = "$LATEST_SHA" ]'
check "the AppImage is still executable" '[ -x "$APP" ]'
check "no leftover download file" '! ls "$APP".update-part >/dev/null 2>&1'
ls -la "$APPDIR_HOME" | tee -a "$OUT/checks.txt"

click_text "Restart Now" 3 || click 835 207
shot right-after-restart-click
# the old copy must close and a new one must start from the same file
NEW_PID=""
for i in $(seq 1 60); do
  for p in $(pgrep -x elisa); do case " $OLD_PIDS " in *" $p "*) ;; *) NEW_PID=$p ;; esac; done
  [ -n "$NEW_PID" ] && break; sleep 1
done
note "new Elisa process: ${NEW_PID:-none}; still running old: $(for p in $OLD_PIDS; do kill -0 $p 2>/dev/null && echo $p; done)"
old_running() { for p in $OLD_PIDS; do kill -0 $p 2>/dev/null && return 0; done; return 1; }
check "the old Elisa closed" '! old_running'
check "a new Elisa started by itself" '[ -n "$NEW_PID" ]'
# the old AppImage runtime must unmount and exit: only the new copy's mount may remain
mounts_left() { grep -c " /tmp/.mount_Elisa" /proc/mounts; }
stale_runtimes() { for p in $OLD_RUNTIMES; do kill -0 $p 2>/dev/null && echo $p; done; }
for i in $(seq 1 20); do [ "$(mounts_left)" -le 1 ] && [ -z "$(stale_runtimes)" ] && break; sleep 1; done
note "AppImage mounts now: $(mounts_left); old runtime processes left: $(stale_runtimes | paste -sd" ")"
grep " /tmp/.mount_" /proc/mounts | tee -a "$OUT/checks.txt"
check "the old AppImage runtime closed and unmounted (nothing left behind)" '[ -n "$OLD_RUNTIMES" ] && [ "$(mounts_left)" -le 1 ] && [ -z "$(stale_runtimes)" ]'
if [ -n "$NEW_PID" ]; then
  tr '\0' '\n' < /proc/$NEW_PID/environ | grep -E '^(APPIMAGE|APPDIR|ARGV0|QT_PLUGIN_PATH|XDG_DATA_DIRS|LD_LIBRARY_PATH)=' > "$OUT/new-process-env.txt"
  cat "$OUT/new-process-env.txt"
  check "the new Elisa runs from the updated file" 'grep -qx "APPIMAGE=$APP" "$OUT/new-process-env.txt"'
fi
wait_window Elisa 60; sleep 20
WID=$(main_window Elisa); xdotool windowmove $WID 0 0 windowsize $WID 900 648 windowactivate $WID; sleep 3
shot after-restart
check "the restarted Elisa shows its window" '[ -n "$WID" ]'
check "the restarted Elisa does not offer an update any more" '! wait_text "newer Elisa is available" 3'
# ☰ menu > Check for Updates: says up to date with the new build number
click 880 154 2; shot menu
click_text "Check for Updates" 5
check "Check for Updates says 'up to date (build $LATEST_BUILD)'" 'wait_text "up to date (build $LATEST_BUILD)" 30'
shot check-for-updates-up-to-date
grep -i "update" "$OUT/elisa.log" | tee -a "$OUT/checks.txt"
pkill -x elisa; sleep 2
