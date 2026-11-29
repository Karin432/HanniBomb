#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-background-toast.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/data" "$TMP/bin"
chmod 700 "$TMP/data"
cat > "$TMP/bin/am" <<'STUB'
#!/bin/sh
printf '<%s>\n' "$@" >> "$AM_CAPTURE"
STUB
chmod 0755 "$TMP/bin/am"
export PATH="$TMP/bin:$PATH" AM_CAPTURE="$TMP/am.args"
export HANNIBOMB_MODDIR="$ROOT/KernelSUModuleSource"
export HANNIBOMB_DATA_DIR="$TMP/data"

# Token provisioning must create one private 256-bit token and preserve a valid one.
sh -c '. "$HANNIBOMB_MODDIR/common.sh"; manager_toast_bridge_token_ensure'
TOKEN_FILE="$TMP/data/manager_toast_bridge.token"
[ -f "$TOKEN_FILE" ] && [ ! -L "$TOKEN_FILE" ]
token=$(cat "$TOKEN_FILE")
case "$token" in *[!0-9a-f]*|'') echo 'FAIL: generated Toast token is not lowercase hex'; exit 1 ;; esac
[ "${#token}" -eq 64 ]
[ "$(stat -c %a "$TOKEN_FILE")" = 600 ]
# A later boot/module-service pass preserves the same private token and repairs mode.
chmod 0644 "$TOKEN_FILE"
sh -c '. "$HANNIBOMB_MODDIR/common.sh"; manager_toast_bridge_token_ensure'
[ "$(cat "$TOKEN_FILE")" = "$token" ]
[ "$(stat -c %a "$TOKEN_FILE")" = 600 ]

# Legacy compatibility helper still validates and bounds an explicitly requested Toast.
rm -f "$AM_CAPTURE"
export TEST_TOAST_MESSAGE="Profile 'Performance' ready; Safety Guard OK"
sh -c '. "$HANNIBOMB_MODDIR/common.sh"; ENABLE_NOTIFICATIONS=1; manager_background_toast "$TEST_TOAST_MESSAGE"'
grep -Fxq '<com.hannibomb.manager.action.ROOT_TOAST>' "$AM_CAPTURE"
grep -Fxq '<com.hannibomb.manager/.HanniToastReceiver>' "$AM_CAPTURE"
grep -Fxq "<$token>" "$AM_CAPTURE"
grep -Fxq "<Profile 'Performance' ready; Safety Guard OK>" "$AM_CAPTURE"

# No legacy Toast while notification delivery is disabled.
rm -f "$AM_CAPTURE"
sh -c '. "$HANNIBOMB_MODDIR/common.sh"; ENABLE_NOTIFICATIONS=0; manager_background_toast "must not display"'
[ ! -s "$AM_CAPTURE" ]

# A fresh Manager foreground lease suppresses an explicit legacy Toast; its app-native
# NotificationManager path remains authoritative while Activity is visible.
now=$(date +%s)
printf '1\n%s\n' "$now" > "$TMP/data/manager_foreground"
export TEST_TOAST_MESSAGE="Profile 'Performance' ready; Safety Guard OK"
sh -c '. "$HANNIBOMB_MODDIR/common.sh"; ENABLE_NOTIFICATIONS=1; manager_background_toast "$TEST_TOAST_MESSAGE"'
[ ! -s "$AM_CAPTURE" ]

# Invalid/symlink token files fail closed.
rm -f "$TMP/data/manager_foreground" "$TOKEN_FILE"
printf 'invalid-token\n' > "$TOKEN_FILE"
rm -f "$AM_CAPTURE"
export TEST_TOAST_MESSAGE="Profile 'Performance' ready; Safety Guard OK"
sh -c '. "$HANNIBOMB_MODDIR/common.sh"; ENABLE_NOTIFICATIONS=1; manager_background_toast "$TEST_TOAST_MESSAGE"'
[ ! -s "$AM_CAPTURE" ]
rm -f "$TOKEN_FILE"
ln -s /etc/passwd "$TOKEN_FILE"
sh -c '. "$HANNIBOMB_MODDIR/common.sh"; manager_toast_bridge_token_ensure' >/dev/null 2>&1 && {
  echo 'FAIL: token provisioning accepted a symlink'; exit 1;
}
[ -L "$TOKEN_FILE" ]

python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
receiver=(root/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniToastReceiver.java').read_text()
manifest=(root/'AndroidProject/app/src/main/AndroidManifest.xml').read_text()
bridge=(root/'KernelSUModuleSource/companion/root_bridge.sh').read_text()
native=(root/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNativeBridge.java').read_text()
service=(root/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationRelayService.java').read_text()
module_service=(root/'KernelSUModuleSource/service.sh').read_text()
assert 'MessageDigest.isEqual' in receiver and 'MIN_INTERVAL_MS = 2200L' in receiver
assert 'Toast.makeText(context, message, Toast.LENGTH_SHORT).show()' in receiver
assert 'manager-toast-token' in bridge and 'HANNIBOMB_TOAST_TOKEN=' in bridge
assert 'postModuleNotificationWithIntent' in native and 'HanniToastReceiver.TOKEN_KEY' not in native
assert 'android:stopWithTask="false"' in manifest and 'return START_STICKY;' in service
assert 'onTaskRemoved(Intent rootIntent)' in service and 'scheduleNextPoll(1L)' in service
assert 'service_launch_root_worker "$MODDIR/watcher.sh" watcher' in module_service
assert 'service_launch_root_worker "$MODDIR/core-supervisor.sh"' in module_service
common=(root/'KernelSUModuleSource/common.sh').read_text()
notify=common[common.index('\nnotify_event() {')+1:common.index('\nnotify_event_async() {', common.index('\nnotify_event() {')+1)]
async_fn=common[common.index('\nnotify_event_async() {')+1:common.index('\nrecord_mode_transition() {', common.index('\nnotify_event_async() {')+1)]
bridge_src=(root/'KernelSUModuleSource/companion/root_bridge.sh').read_text()
watcher=(root/'KernelSUModuleSource/watcher.sh').read_text()
assert 'manager_background_toast "$NOTIFICATION_MESSAGE"' not in notify
assert 'toast_eligible' in notify and "printf '%s|%s|%s|%s\\n'" in notify
assert 'HANNIBOMB_TOAST_ELIGIBLE' in notify and 'MANAGER_EVENT_TOAST' not in notify
assert 'HANNIBOMB_USER_ACTION' in async_fn and 'HANNIBOMB_TOAST_ELIGIBLE' in async_fn
assert 'MANAGER_EVENT_TOAST=%s' in bridge_src
assert 'HANNIBOMB_USER_ACTION=1' in bridge_src and 'manager_read_only=1' in bridge_src
assert 'hannibomb-game "$_hgn_title" 0 1' in watcher
assert 'hannibomb-game "HanniBomb · Game selesai" 0 1' in watcher
assert 'Ini bukan Game Auto' in common and 'HanniBomb · Adaptive Boost' in common
print('PASS: explicit profile/feature actions retain Toast; automatic watcher/profile changes do not; confirmed Game Auto events opt in')
PY

echo 'PASS: authenticated Toast remains enabled with user-intent and validated-game gating'
