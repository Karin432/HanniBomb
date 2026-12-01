#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-notify-off-backlog.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
HELPER="$ROOT/KernelSUModuleSource/companion/manager_notification_bridge.sh"
mkdir -p "$TMP/data/manager_notifications"
printf 'ENABLE_NOTIFICATIONS=0\n' > "$TMP/data/config.conf"
now=$(date +%s)
old="event.$now.101"
off="event.$now.102"
printf '%s|HanniBomb · Feature|stale profile changed~ ♡|1\n' "$now" > "$TMP/data/manager_notifications/$old"
printf '%s|HanniBomb · Notifikasi|Notifikasi OFF~ Hanni menuntaskan antrean terakhir, ya ♡|0\n' "$now" > "$TMP/data/manager_notifications/$off"
python3 - "$HELPER" "$TMP/helper.sh" "$TMP" <<'PYHELPER'
from pathlib import Path
import sys
src=Path(sys.argv[1]).read_text(); tmp=sys.argv[3]
src=src.replace('DATA_DIR=/data/adb/hannibomb',f'DATA_DIR={tmp}/data')
src=src.replace('/data/adb/modules/hannibomb/module.prop',f'{tmp}/modules/hannibomb/module.prop')
src=src.replace('/data/adb/modules_update/hannibomb/module.prop',f'{tmp}/modules_update/hannibomb/module.prop')
Path(sys.argv[2]).write_text(src)
PYHELPER
sh "$TMP/helper.sh" manager-notification-poll > "$TMP/poll.out"
grep -q '^MODULE_NOTIFICATIONS=0$' "$TMP/poll.out" || { echo 'FAIL: OFF preference was not exposed by poll'; exit 1; }
grep -q '^MANAGER_QUEUE_SUPPRESSED=1$' "$TMP/poll.out" || { echo 'FAIL: stale queued notification was not pruned'; exit 1; }
grep -q '^MANAGER_QUEUE_PENDING=1$' "$TMP/poll.out" || { echo 'FAIL: final OFF confirmation was not retained as the only event'; exit 1; }
grep -q "^MANAGER_EVENT_ID=$off$" "$TMP/poll.out" || { echo 'FAIL: OFF confirmation did not pass the poll filter'; exit 1; }
[ ! -e "$TMP/data/manager_notifications/$old" ] || { echo 'FAIL: stale event remains in queue'; exit 1; }
[ -e "$TMP/data/manager_notifications/$off" ] || { echo 'FAIL: OFF event was removed'; exit 1; }
python3 - "$ROOT" <<'PYSTATIC'
from pathlib import Path
import sys
r=Path(sys.argv[1]); bridge=(r/'KernelSUModuleSource/companion/root_bridge.sh').read_text(); java=(r/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationRelayService.java').read_text()
assert 'if [ "$module_notifications" = 0 ]; then' in bridge and 'notification_lifecycle_allowed' in bridge
assert 'for (java.util.Iterator<QueuedEvent> it = events.iterator(); it.hasNext();)' in java
assert 'if (!isNotificationLifecycleEvent(it.next())) it.remove();' in java
print('PASS: foreground/root bridge and background native relay both enforce OFF-state lifecycle-only delivery')
PYSTATIC
echo 'PASS: notifications OFF prunes stale backlog and retains only its confirmation event'
