#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-game-speed.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$TMP/module/common.sh"
func=$(sed -n '/^foreground_package_candidates() {/,/^}/p' "$ROOT/KernelSUModuleSource/watcher.sh")
[ -n "$func" ] || { echo 'FAIL: watcher foreground candidate helper missing'; exit 1; }
eval "$func"
top_func=$(sed -n '/^hanni_extract_top_activity_package() {/,/^}/p' "$ROOT/KernelSUModuleSource/common.sh")
[ -n "$top_func" ] || { echo 'FAIL: strict activity-top parser missing'; exit 1; }
unset HANNIBOMB_TEST_MODE
export GAME_PACKAGES=com.dts.freefiremax,com.mobile.legends
cat > "$TMP/bin/dumpsys" <<'DUMP'
#!/bin/sh
printf '%s\n' "$*" >> "$DUMP_LOG"
case "$*" in
  'activity activities') cat "$DUMP_ACTIVITY" ;;
  'window windows') cat "$DUMP_WINDOW" ;;
  'activity top') cat "$DUMP_TOP" ;;
esac
DUMP
chmod 700 "$TMP/bin/dumpsys"
export PATH="$TMP/bin:$PATH" DUMP_LOG="$TMP/dumpsys.log"

# Common path: ActivityManager reports both the Hanni overlay and resumed game;
# WindowManager/ActivityTaskManager must not be started unnecessarily.
cat > "$TMP/activity" <<'SNAP'
topResumedActivity=ActivityRecord{u0 com.hannibomb.manager/.MainActivity t10}
mResumedActivity: ActivityRecord{u0 com.dts.freefiremax/.MainActivity t11}
SNAP
: > "$TMP/window"; : > "$TMP/top"
export DUMP_ACTIVITY="$TMP/activity" DUMP_WINDOW="$TMP/window" DUMP_TOP="$TMP/top"
: > "$DUMP_LOG"
found=$(foreground_package_candidates)
printf '%s\n' "$found" | grep -q 'com.dts.freefiremax' || { echo 'FAIL: activity fast path missed game behind Hanni overlay'; exit 1; }
[ "$(wc -l < "$DUMP_LOG" | tr -d ' ')" -eq 1 ] || { echo 'FAIL: common game path ran unnecessary dumpsys fallbacks'; cat "$DUMP_LOG"; exit 1; }
echo 'PASS: recognized foreground game short-circuits after one ActivityManager snapshot'

# A historical task ACTIVITY line must not promote a non-foreground game.
cat > "$TMP/activity" <<'SNAP'
topResumedActivity=ActivityRecord{u0 com.android.launcher3/.Launcher t10}
mResumedActivity: ActivityRecord{u0 com.android.launcher3/.Launcher t10}
ACTIVITY com.dts.freefiremax/.MainActivity pid=999
SNAP
: > "$DUMP_LOG"
found=$(foreground_package_candidates)
! printf '%s\n' "$found" | grep -q 'com.dts.freefiremax' || { echo 'FAIL: background task/history game leaked into candidates'; exit 1; }
[ "$(wc -l < "$DUMP_LOG" | tr -d ' ')" -eq 1 ] || { echo 'FAIL: active launcher record should short-circuit fallbacks'; cat "$DUMP_LOG"; exit 1; }
echo 'PASS: background game in task/history rows cannot trigger Game Auto'

# Parser-empty fallback: only an empty ActivityManager snapshot may trigger WindowManager.
cat > "$TMP/activity" <<'SNAP'
SNAP
cat > "$TMP/window" <<'SNAP'
mFocusedApp=ActivityRecord{u0 com.dts.freefiremax/com.dts.freefiremax.FFMainActivity t11}
SNAP
: > "$DUMP_LOG"
found=$(foreground_package_candidates)
printf '%s\n' "$found" | grep -q 'com.dts.freefiremax' || { echo 'FAIL: WindowManager overlay fallback missed game'; exit 1; }
! grep -q '^activity top$' "$DUMP_LOG" || { echo 'FAIL: WindowManager positive match did not short-circuit ActivityTaskManager'; cat "$DUMP_LOG"; exit 1; }
[ "$(grep -Ec '^(activity activities|window windows)$' "$DUMP_LOG")" -eq 2 ] || { echo 'FAIL: expected ActivityManager then WindowManager only'; cat "$DUMP_LOG"; exit 1; }
echo 'PASS: WindowManager is consulted only after an inconclusive activity snapshot'

# If both ActivityManager and WindowManager are inconclusive, parse only the
# dedicated first ACTIVITY header from `dumpsys activity top`.
: > "$TMP/activity"; : > "$TMP/window"
cat > "$TMP/top" <<'SNAP'
ACTIVITY com.dts.freefiremax/.MainActivity 1234 pid=999
  Local Activity 1234
ACTIVITY com.mobile.legends/.OtherActivity 5678 pid=888
SNAP
: > "$DUMP_LOG"
found=$(foreground_package_candidates)
printf '%s\n' "$found" | grep -qx 'com.dts.freefiremax' || { echo 'FAIL: dedicated activity-top fallback did not parse first active header: $found'; exit 1; }
! printf '%s\n' "$found" | grep -q 'com.mobile.legends' || { echo 'FAIL: activity-top parser consumed a later history row'; exit 1; }
echo 'PASS: activity-top fallback accepts only its first active ACTIVITY header'

python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys
s=(Path(sys.argv[1])/'KernelSUModuleSource/watcher.sh').read_text()
assert 'nap=2' in s and not __import__('re').search(r'nap=3(?:\D|$)', s)
fn=s.split('foreground_package_candidates() {',1)[1].split('\n}',1)[0]
assert 'if [ -n \"$_fg_activity\" ]' in fn and 'if [ -n \"$_fg_windows\" ]' in fn
assert 'dumpsys activity top' in fn and 'hanni_extract_top_activity_package' in fn and '_fg_activity_game' not in fn
assert 'last_tcp_watch' in s and '-ge 30' in s
assert 'gpu_retry_stamp' in s and '-ge 60' in s
assert 'workload_elapsed' in s and '-ge 2' in s and 'nap=2' in s
assert 'last_network_probe' in s and '-ge 15' in s
print('PASS: 2-second Game Auto and Balance+ workload cadence; GPU/TCP/network maintenance is independently rate-limited')
PY
