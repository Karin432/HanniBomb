#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-notif-coldstart.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/data/manager_notifications" "$TMP/real"
HELPER="$ROOT/KernelSUModuleSource/companion/manager_notification_bridge.sh"
now=$(date +%s)
printf '%s|title|old one\n' "$now" > "$TMP/data/manager_notifications/event.$now.1"
printf '%s|title|old two\n' "$now" > "$TMP/data/manager_notifications/event.$now.2"
printf '%s|HanniBomb · Status|HanniBomb OFF~ pengawas berhenti; cek jurnal jika pemulihan tertunda ♡\n' "$now" > "$TMP/data/manager_notifications/event.$now.5"
printf '%s|title|temporary\n' "$now" > "$TMP/data/manager_notifications/event.$now.tmp"
printf '%s|title|temporary-name\n' "$now" > "$TMP/data/manager_notifications/event.$now.3.tmp"
printf '%s|title|symlink target\n' "$now" > "$TMP/real/event.$now.4"
ln -s "$TMP/real/event.$now.4" "$TMP/data/manager_notifications/event.$now.4"
python3 - "$HELPER" "$TMP/helper.sh" "$TMP/data" <<'PY'
from pathlib import Path
import sys
src=Path(sys.argv[1]).read_text()
src=src.replace('DATA_DIR=/data/adb/hannibomb', 'DATA_DIR='+sys.argv[3])
Path(sys.argv[2]).write_text(src)
PY
sh "$TMP/helper.sh" manager-notification-discard > "$TMP/discard.out"
grep -q '^MANAGER_QUEUE_DISCARDED=2$' "$TMP/discard.out" || { echo 'FAIL: stale queue discard count is incorrect'; cat "$TMP/discard.out"; exit 1; }
[ ! -e "$TMP/data/manager_notifications/event.$now.1" ] || { echo 'FAIL: old event one remains'; exit 1; }
[ ! -e "$TMP/data/manager_notifications/event.$now.2" ] || { echo 'FAIL: old event two remains'; exit 1; }
[ -f "$TMP/data/manager_notifications/event.$now.tmp" ] || { echo 'FAIL: event.tmp should not be touched'; exit 1; }
[ -f "$TMP/data/manager_notifications/event.$now.5" ] || { echo 'FAIL: final OFF event should be preserved'; exit 1; }
[ -f "$TMP/data/manager_notifications/event.$now.3.tmp" ] || { echo 'FAIL: temporary event should not be touched'; exit 1; }
[ -f "$TMP/real/event.$now.4" ] || { echo 'FAIL: symlink target must remain untouched'; exit 1; }
python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys
r=Path(sys.argv[1])
bridge=(r/'KernelSUModuleSource/companion/root_bridge.sh').read_text()
java=(r/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNativeBridge.java').read_text()
html=(r/'AndroidProject/app/src/main/assets/appui/index.html').read_text()
activity=(r/'AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java').read_text()
assert 'manager-notification-discard)' in bridge and 'manager-notification-discard' in java
assert 'managerNotificationSessionPrepared=true' in html
assert html.index('if(!await prepareManagerNotificationSession())return null;') < html.index("bridgeExec(moduleArgs(['manager-notification-poll']))")
assert 'managerForeground = true;' in activity
assert 'managerNotificationBlockedNoticeShown' not in html and 'managerNotificationDeliveryNoticeShown' not in html
assert "HanniBomb OFF" in (r/'KernelSUModuleSource/companion/manager_notification_bridge.sh').read_text()
assert '.toastarea{display:none!important}' in html and "const status=$('actionStatus')" in html
assert "document.createElement('div');el.className='toast'" not in html and 'pendingToast' not in html
assert (r/'AndroidProject/app/src/main/assets/appui/index.html').read_bytes()==(r/'KernelSUModuleSource/companion/appui/index.html').read_bytes()
print('PASS: Manager startup discards stale events before polling, blocks relay drain, and removes bottom floating toasts while keeping inline action feedback and final OFF event')
PY
echo 'PASS: cold-start discard removes stale feature events but preserves final OFF, temp files, and symlink targets'
