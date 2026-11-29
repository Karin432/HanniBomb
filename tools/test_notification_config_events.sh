#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-notification-test-$$
mkdir -p "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/"*.sh "$TMP/module/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$ROOT/KernelSUModuleSource/common.sh"
load_config
# Make post-commit notifications synchronous in this isolated test so queue
# contents can be asserted without relying on a detached Android/Termux process.
notify_event_async() {
  HANNIBOMB_FORCE_NOTIFY=${4:-0} notify_event "$1" "${2:-hannibomb-state}" "${3:-HanniBomb}"
}

set_config ENABLE_GAME_AUTO_PROFILE 0
queue="$TMP/data/manager_notifications"
[ -d "$queue" ] || { echo "FAIL: feature-change notification queue was not created"; exit 1; }
feature_event=$(grep -l 'Game Auto Profile OFF' "$queue"/event.* 2>/dev/null | head -n 1 || :)
[ -n "$feature_event" ] || { echo "FAIL: Game Auto Profile change was not queued"; exit 1; }
echo "PASS: feature configuration changes create app-native status-bar events"

set_config ENABLE_NOTIFICATIONS 0
final_off_event=$(grep -l 'Notifikasi OFF' "$queue"/event.* 2>/dev/null | head -n 1 || :)
[ -n "$final_off_event" ] || { echo "FAIL: final notification-OFF event was not queued"; exit 1; }
echo "PASS: notification-OFF confirmation is queued before later event suppression"
set_config ENABLE_MEMORY_CONTROLLER 1
[ "$(find "$queue" -maxdepth 1 -type f -name 'event.*' | wc -l | tr -d ' ')" -eq 2 ] || { echo "FAIL: feature change was queued after notifications were disabled"; exit 1; }
echo "PASS: non-lifecycle feature events remain suppressed while notifications are OFF"

# Re-enable in the test config to prove the generic fallback catches future
# configuration keys without requiring a new hard-coded UI action mapping.
set_config ENABLE_MEMORY_CONTROLLER 0
sed -i 's/^ENABLE_NOTIFICATIONS=.*/ENABLE_NOTIFICATIONS=1/' "$CONFIG"
load_config
set_config ENABLE_MEMORY_CONTROLLER 1
fallback_event=$(grep -l 'Fitur MEMORY CONTROLLER ON' "$queue"/event.* 2>/dev/null | head -n 1 || :)
[ -n "$fallback_event" ] || { echo "FAIL: generic configuration fallback did not create an event"; exit 1; }
echo "PASS: generic config keys also produce feature-change events"
