#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-off-remove.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
HELPER="$ROOT/KernelSUModuleSource/companion/manager_notification_bridge.sh"
mkdir -p "$TMP/data/manager_notifications" "$TMP/modules/hannibomb" "$TMP/modules_update/hannibomb"
printf 'ENABLE_NOTIFICATIONS=1\n' > "$TMP/data/config.conf"
now=$(date +%s)
event_id="event.$now.4242"
stale_event_id="event.$now.4141"
printf '%s|HanniBomb Feature|old queued event\n' "$now" > "$TMP/data/manager_notifications/$stale_event_id"
printf '%s|HanniBomb · Status|HanniBomb OFF~ pengawas berhenti; cek jurnal jika pemulihan tertunda ♡\n' "$now" > "$TMP/data/manager_notifications/$event_id"
python3 - "$HELPER" "$TMP/helper.sh" "$TMP" <<'PY'
from pathlib import Path
import sys
src=Path(sys.argv[1]).read_text()
out=Path(sys.argv[2])
tmp=sys.argv[3]
src=src.replace('DATA_DIR=/data/adb/hannibomb', f'DATA_DIR={tmp}/data')
src=src.replace('/data/adb/modules/hannibomb/module.prop', f'{tmp}/modules/hannibomb/module.prop')
src=src.replace('/data/adb/modules_update/hannibomb/module.prop', f'{tmp}/modules_update/hannibomb/module.prop')
out.write_text(src)
PY
# First-session cleanup discards stale feature records but preserves the final OFF lifecycle event.
sh "$TMP/helper.sh" manager-notification-discard > "$TMP/discard.out"
grep -q '^MANAGER_QUEUE_DISCARDED=1$' "$TMP/discard.out" || { echo 'FAIL: persistent discard did not report one removed queued event'; exit 1; }
[ ! -e "$TMP/data/manager_notifications/$stale_event_id" ] || { echo 'FAIL: persistent discard left stale feature event'; exit 1; }
[ -e "$TMP/data/manager_notifications/$event_id" ] || { echo 'FAIL: persistent discard removed the final OFF event'; exit 1; }
sh "$TMP/helper.sh" manager-notification-poll > "$TMP/poll.out"
grep -q "MANAGER_EVENT_ID=$event_id" "$TMP/poll.out" || { echo 'FAIL: OFF event not visible through persistent poll'; exit 1; }
grep -q 'MANAGER_EVENT=HanniBomb · Status|HanniBomb OFF~ pengawas berhenti; cek jurnal jika pemulihan tertunda ♡' "$TMP/poll.out" || { echo 'FAIL: notification payload changed'; exit 1; }
grep -q 'MANAGER_MODULE_PRESENT=0' "$TMP/poll.out" || { echo 'FAIL: removed module state not reported'; exit 1; }
sh "$TMP/helper.sh" manager-notification-ack "$event_id" > "$TMP/ack.out"
grep -q "MANAGER_EVENT_ACK=$event_id" "$TMP/ack.out" || { echo 'FAIL: persistent ACK failed'; exit 1; }
[ ! -e "$TMP/data/manager_notifications/$event_id" ] || { echo 'FAIL: ACK did not remove the event'; exit 1; }
sh "$TMP/helper.sh" manager-notification-ack "$event_id" > "$TMP/ack2.out"
grep -q "MANAGER_EVENT_ACK_ALREADY_REMOVED=$event_id" "$TMP/ack2.out" || { echo 'FAIL: repeated ACK is not idempotent'; exit 1; }
if sh "$TMP/helper.sh" profile performance >/dev/null 2>&1; then echo 'FAIL: persistent bridge accepted a tuning command'; exit 1; fi

python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys
r=Path(sys.argv[1])
bridge=(r/'KernelSUModuleSource/companion/root_bridge.sh').read_text()
uninstall=(r/'KernelSUModuleSource/uninstall.sh').read_text()
common=(r/'KernelSUModuleSource/common.sh').read_text()
service=(r/'KernelSUModuleSource/service.sh').read_text()
watcher=(r/'KernelSUModuleSource/watcher.sh').read_text()
assert 'status|manager-notification-poll|manager-notification-ack|manager-notification-discard|manager-toast-token' in bridge, 'disabled/removal allow-list missing'
assert 'manager_notification_bridge_install()' in common and 'chmod 0700' in common, 'persistent helper installer missing'
assert 'manager_notification_bridge_install' in service and 'manager_notification_bridge_install' in uninstall, 'persistent helper not copied at service/uninstall'
assert 'rm -rf "$DATA_DIR/manager_notifications"' not in uninstall, 'uninstall still deletes durable event queue'
assert 'notify_event "HanniBomb OFF:' in watcher, 'watcher final OFF event is not committed synchronously'
assert 'notify_event "HanniBomb OFF:' in uninstall, 'uninstall fallback OFF event is missing'
print('PASS: disabled/removal gate is notification-only; uninstall preserves queue and persistent bridge')
PY

# A symlinked data parent must fail closed and must not read/remove the target queue.
mkdir -p "$TMP/real_data/manager_notifications"
symlink_event="event.$now.4343"
printf '%s|HanniBomb Status|symlink target must survive\n' "$now" > "$TMP/real_data/manager_notifications/$symlink_event"
ln -s "$TMP/real_data" "$TMP/data_link"
sed "s|DATA_DIR=/data/adb/hannibomb|DATA_DIR=$TMP/data_link|" "$HELPER" > "$TMP/helper-symlink.sh"
sh "$TMP/helper-symlink.sh" manager-notification-poll > "$TMP/symlink-poll.out"
grep -q 'MANAGER_MODULE_PRESENT=0' "$TMP/symlink-poll.out" || { echo 'FAIL: symlinked data parent did not fail closed'; exit 1; }
[ -e "$TMP/real_data/manager_notifications/$symlink_event" ] || { echo 'FAIL: symlink target queue was modified'; exit 1; }

echo 'PASS: persistent notification poll/ACK works after module removal, including idempotent ACK and no tuning passthrough'
