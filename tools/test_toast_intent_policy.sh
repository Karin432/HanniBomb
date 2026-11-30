#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-toast-intent.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data" "$TMP/bin"
cp "$ROOT/KernelSUModuleSource/"*.sh "$TMP/module/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_TEST_DATA_DIR="$TMP/data" HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$ROOT/KernelSUModuleSource/common.sh"
load_config
set_config ENABLE_NOTIFICATIONS 1

last_event() { ls -1t "$TMP/data/manager_notifications"/event.* 2>/dev/null | grep -v '\.tmp$' | head -n 1; }
assert_toast_flag() {
  expected=$1 file=$(last_event)
  [ -n "$file" ] || { echo 'FAIL: notification record missing'; exit 1; }
  actual=$(awk -F'|' '{if (NF >= 4) print $4; else print 0}' "$file")
  [ "$actual" = "$expected" ] || { echo "FAIL: expected Toast intent $expected, got $actual"; exit 1; }
}

# Passive changes must remain status-bar-only.
unset HANNIBOMB_USER_ACTION HANNIBOMB_TOAST_ELIGIBLE
notify_event "Adaptive workload updated" hannibomb-state "HanniBomb · Adaptive" >/dev/null
assert_toast_flag 0
echo 'PASS: passive adaptive/profile events are Toast-ineligible'

# User actions and routine settings stay status-bar-only, even when legacy flags are present.
HANNIBOMB_USER_ACTION=1 HANNIBOMB_TOAST_ELIGIBLE=1 notify_event "Manual Performance profile saved" hannibomb-state "HanniBomb · Performance" >/dev/null
assert_toast_flag 0
echo 'PASS: manual user actions do not bypass the four-transition Toast policy'

# Confirmed Game Auto start/exit can opt in only with the explicit transition reason.
notify_event_async "Game com.example.game terdeteksi · Hanni mengaktifkan Performance." hannibomb-game "HanniBomb · Game Mode" 0 game_enter >/dev/null
# Wait for the asynchronous notification writer instead of racing its queue commit.
attempt=0
while :; do
  file=$(last_event)
  actual=0
  [ -n "$file" ] && actual=$(awk -F'|' '{if (NF >= 4) print $4; else print 0}' "$file")
  [ "$actual" = 1 ] && break
  attempt=$((attempt + 1))
  [ "$attempt" -lt 50 ] || { echo "FAIL: async Game Auto Toast event not committed within 5 seconds"; exit 1; }
  sleep 0.1
done
assert_toast_flag 1
echo 'PASS: verified Game Auto transition stores Toast intent'

# A passive Game-tagged watcher change remains quiet.
notify_event "Game Auto preference refreshed" hannibomb-game "HanniBomb · Game Auto" >/dev/null
assert_toast_flag 0
echo 'PASS: passive game-tagged event cannot create Toast intent'

# Warnings stay status-bar-only; no severity can bypass the transition policy.
notify_event "Safety warning" hannibomb-warning "HanniBomb · Warning" >/dev/null
assert_toast_flag 0
echo 'PASS: warnings remain status-bar-only'

# Both foreground and persistent background queue readers expose the same metadata.
sh "$ROOT/KernelSUModuleSource/companion/manager_notification_bridge.sh" manager-notification-poll > "$TMP/poll.out"
grep -q '^MANAGER_EVENT_TOAST=1$' "$TMP/poll.out" || { echo 'FAIL: persistent relay omitted Toast metadata'; exit 1; }
grep -q '^MANAGER_EVENT=' "$TMP/poll.out" || { echo 'FAIL: persistent relay omitted status-bar payload'; exit 1; }
legacy_id="event.$(date +%s).legacy"
printf '%s|Legacy title|Legacy three-field event\n' "$(date +%s)" > "$TMP/data/manager_notifications/$legacy_id"
sh "$ROOT/KernelSUModuleSource/companion/manager_notification_bridge.sh" manager-notification-poll > "$TMP/poll-legacy.out"
grep -A1 -F "MANAGER_EVENT_ID=$legacy_id" "$TMP/poll-legacy.out" | grep -Fq 'MANAGER_EVENT_TOAST=0' || { echo 'FAIL: legacy three-field record did not default Toast-off'; exit 1; }
echo 'PASS: background queue publishes Toast intent adjacent to the status-bar event; legacy queue defaults Toast-off'

python3 - "$ROOT" <<'PYTEST'
from pathlib import Path
import sys
root=Path(sys.argv[1])
center=(root/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationCenter.java').read_text()
bridge=(root/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNativeBridge.java').read_text()
relay=(root/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationRelayService.java').read_text()
ui=(root/'AndroidProject/app/src/main/assets/appui/index.html').read_text()
common=(root/'KernelSUModuleSource/common.sh').read_text()
assert 'postModuleNotificationWithIntent' in bridge and 'toastEligible' in bridge
assert 'return postEvent(context, title, message, eventId, false)' in center and 'boolean toastEligible' in center
assert 'boolean toastQueued = MAIN_HANDLER.post(() -> {' in center
assert center.find('boolean toastQueued = MAIN_HANDLER.post') < center.find('HanniNotificationDeliveryStore.markPosted(context, eventId)')
assert 'HanniNotificationDeliveryStore.releaseClaim(context, eventId);' in center
assert 'MainActivity.isManagerForeground()' in center
assert 'event.toastEligible' in relay and 'MANAGER_EVENT_TOAST=' in relay
assert 'postModuleNotificationWithIntent(title,message,eventId,currentToastEligible)' in ui
assert 'manager_background_toast "$NOTIFICATION_MESSAGE"' not in common
assert 'MANAGER_EVENT_TOAST=%s' in (root/'KernelSUModuleSource/companion/root_bridge.sh').read_text()
assert 'MANAGER_EVENT_TOAST=%s' in (root/'KernelSUModuleSource/companion/manager_notification_bridge.sh').read_text()
assert 'managerForegroundLeaseLastRefresh>=5000' in ui
print('PASS: one durable event ID drives status-bar notifications; Toast intent is restricted to four explicit transitions')
PYTEST

echo 'PASS: four-transition Toast policy and status-bar delivery synchronization'
