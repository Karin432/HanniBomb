#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-game-toast.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$TMP/module/common.sh"
printf '%s\n' 'ENABLE_NOTIFICATIONS=1' 'ENABLE_GAME_AUTO_PROFILE=1' 'ENABLE_HANNI_GO_ANDROID_MODE=1' > "$CONFIG"
load_config

# Exercise the actual queue writer: only the four strict transition reasons
# can persist Toast intent; legacy booleans and severity/tag do not bypass it.
queue_toast() {
  f=$(find "$DATA_DIR/manager_notifications" -type f -name 'event.*' ! -name '*.tmp' | sort | tail -n 1)
  [ -n "$f" ] || { echo 'FAIL: event was not written to Manager queue'; exit 1; }
  awk -F'|' '{print $4}' "$f"
}
HANNIBOMB_TOAST_REASON=game_enter notify_event 'Game com.example.game terdeteksi.' hannibomb-game 'ignored'
[ "$(queue_toast)" = 1 ] || { echo 'FAIL: valid game-enter Toast not queued'; exit 1; }
[ "$(awk -F'|' '{print $3}' "$(find "$DATA_DIR/manager_notifications" -type f -name 'event.*' ! -name '*.tmp' | sort | tail -n 1)")" = 'Game com.example.game terdeteksi · Hanni mengaktifkan Performance.' ] || { echo 'FAIL: game-enter message was not canonical'; exit 1; }
HANNIBOMB_TOAST_REASON=game_exit notify_event 'Game com.example.game selesai.' hannibomb-game 'ignored'
[ "$(queue_toast)" = 1 ] || { echo 'FAIL: valid game-exit Toast not queued'; exit 1; }
HANNIBOMB_TOAST_REASON=performance_enter notify_event 'profile changed' hannibomb-state 'ignored'
[ "$(queue_toast)" = 1 ] || { echo 'FAIL: valid Performance-enter Toast not queued'; exit 1; }
HANNIBOMB_TOAST_REASON=performance_exit notify_event 'profile changed' hannibomb-state 'ignored'
[ "$(queue_toast)" = 1 ] || { echo 'FAIL: valid Performance-exit Toast not queued'; exit 1; }
HANNIBOMB_TOAST_REASON=none HANNIBOMB_USER_ACTION=1 HANNIBOMB_TOAST_ELIGIBLE=1 notify_event 'Routine setting changed' hannibomb-warning 'Warning'
[ "$(queue_toast)" = 0 ] || { echo 'FAIL: legacy Toast flags allowed routine warning Toast'; exit 1; }
HANNIBOMB_TOAST_REASON=game_enter notify_event 'Game com.example.game terdeteksi' hannibomb-warning 'Warning'
[ "$(queue_toast)" = 0 ] || { echo 'FAIL: non-game event tag received a Toast'; exit 1; }
echo 'PASS: only four validated transitions create Toast intent; warnings/routine/legacy flags remain status-bar only'

# Exercise once-per-session watcher helpers without starting the watcher loop.
helpers=$(sed -n '/^notify_game_session_once() {/,/^}/p; /^notify_game_session_exit_once() {/,/^}/p' "$ROOT/KernelSUModuleSource/watcher.sh")
[ -n "$helpers" ] || { echo 'FAIL: game notification lifecycle helpers missing'; exit 1; }
eval "$helpers"
notify_event_async() { printf '%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "${4:-0}" "${5:-none}" >> "$TMP/async.log"; }
: > "$TMP/async.log"
: > "$DATA_DIR/game_notification_session.state"
: > "$DATA_DIR/game_notification_exit.state"
: > "$DATA_DIR/game_exit_latched.state"
: > "$DATA_DIR/game_notification_sequence.state"
notify_game_session_once com.example.game 'entry' >/dev/null
notify_game_session_once com.example.game 'entry duplicate' >/dev/null
[ "$(wc -l < "$TMP/async.log" | tr -d ' ')" = 1 ] || { echo 'FAIL: duplicate game-enter Toast was emitted'; exit 1; }
notify_game_session_exit_once com.example.game >/dev/null
notify_game_session_exit_once com.example.game >/dev/null
[ "$(wc -l < "$TMP/async.log" | tr -d ' ')" = 2 ] || { echo 'FAIL: game-exit Toast was missing or duplicated'; cat "$TMP/async.log"; exit 1; }
grep -q '|game_enter$' "$TMP/async.log" || { echo 'FAIL: game-enter reason token missing'; exit 1; }
grep -q '|game_exit$' "$TMP/async.log" || { echo 'FAIL: game-exit reason token missing'; exit 1; }
: > "$DATA_DIR/game_notification_session.state"
notify_game_session_once com.example.game 'new session' >/dev/null
notify_game_session_exit_once com.example.game >/dev/null
[ "$(wc -l < "$TMP/async.log" | tr -d ' ')" = 4 ] || { echo 'FAIL: subsequent game session did not receive its own enter/exit pair'; cat "$TMP/async.log"; exit 1; }
echo 'PASS: game enter/exit Toast is once per session and repeated recovery does not spam'

# Delivery-boundary allow-lists must match the canonical game-enter/game-exit
# messages and exact Performance transitions in both Manager and RootBridge.
for f in "$ROOT/KernelSUModuleSource/companion/manager_notification_bridge.sh" "$ROOT/KernelSUModuleSource/companion/root_bridge.sh"; do
  grep -Fq "'Game '*terdeteksi*'Hanni mengaktifkan Performance.'" "$f" || { echo "FAIL: game-enter sanitizer mismatch in $f"; exit 1; }
  grep -Fq "'Game '*selesai*'Hanni memulihkan profil.'" "$f" || { echo "FAIL: game-exit sanitizer mismatch in $f"; exit 1; }
  grep -Fq "'Mode Performance diaktifkan.'|'Mode Performance dinonaktifkan.'" "$f" || { echo "FAIL: Performance sanitizer mismatch in $f"; exit 1; }
done
echo 'PASS: both notification relay layers enforce the same four Toast transition allow-list'

grep -Fq 'notify_game_session_exit_once "$_hgs_notice_pkg"' "$ROOT/KernelSUModuleSource/watcher.sh" || { echo 'FAIL: game-to-game switch does not close prior notification session'; exit 1; }
grep -Fq 'notify_game_session_once "$current_event_game"' "$ROOT/KernelSUModuleSource/watcher.sh" || { echo 'FAIL: game-to-game switch cannot create a fresh entry event'; exit 1; }
echo 'PASS: game-to-game switch creates one exit/enter pair without replacing the original profile journal'
