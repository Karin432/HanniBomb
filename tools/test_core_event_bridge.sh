#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-core-bridge-$$
mkdir -p "$TMP/module/bin" "$TMP/data/core"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
cp "$ROOT/KernelSUModuleSource/"*.sh "$TMP/module/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
printf '%s\n' next > "$TMP/data/core/core.selected"
cat > "$TMP/module/bin/hanni-core-next" <<'MOCK'
#!/bin/sh
printf '%s\n' "$@" >> "$HANNIBOMB_CORE_TEST_LOG"
exit 0
MOCK
chmod 0755 "$TMP/module/bin/hanni-core-next"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
export HANNIBOMB_CORE_TEST_LOG="$TMP/core-args.log"
. "$ROOT/KernelSUModuleSource/common.sh"

hanni_core_notify_event GAME_END "" || { echo "FAIL: empty GAME_END was rejected"; exit 1; }
hanni_core_notify_event GAME_START com.example.game || { echo "FAIL: GAME_START was not sent"; exit 1; }
hanni_core_notify_event NETWORK_CHANGE wifi-wlan0 || { echo "FAIL: NETWORK_CHANGE was not sent"; exit 1; }
hanni_core_notify_event PROFILE_CHANGE performance || { echo "FAIL: PROFILE_CHANGE was not sent"; exit 1; }
hanni_core_notify_event THERMAL_GUARD normal || { echo "FAIL: THERMAL_GUARD was not sent"; exit 1; }
[ "$(grep -c '^--event$' "$HANNIBOMB_CORE_TEST_LOG")" -eq 5 ] || { echo "FAIL: expected five Core event invocations"; exit 1; }
[ "$(grep -c '^notify_event()' "$ROOT/KernelSUModuleSource/common.sh")" -eq 1 ] || {
  echo "FAIL: Core notifier still collides with the Android notification queue API"; exit 1;
}

before=$(wc -l < "$HANNIBOMB_CORE_TEST_LOG" | tr -d ' ')
if hanni_core_notify_event UNKNOWN value 2>/dev/null; then echo "FAIL: unknown event was accepted"; exit 1; fi
if hanni_core_notify_event PROFILE_CHANGE turbo 2>/dev/null; then echo "FAIL: invalid profile was accepted"; exit 1; fi
if hanni_core_notify_event GAME_START "" 2>/dev/null; then echo "FAIL: empty GAME_START was accepted"; exit 1; fi
if hanni_core_notify_event GAME_START 'bad;package' 2>/dev/null; then echo "FAIL: unsafe package token was accepted"; exit 1; fi
sed -i 's/^ENABLE_UNIFIED_CORE=.*/ENABLE_UNIFIED_CORE=0/' "$CONFIG"
if hanni_core_notify_event GAME_START com.example.game 2>/dev/null; then echo "FAIL: disabled Core accepted a new event"; exit 1; fi
sed -i 's/^ENABLE_UNIFIED_CORE=.*/ENABLE_UNIFIED_CORE=1/' "$CONFIG"
after=$(wc -l < "$HANNIBOMB_CORE_TEST_LOG" | tr -d ' ')
[ "$before" = "$after" ] || { echo "FAIL: invalid/disabled event reached the Core binary"; exit 1; }

# A Core outage must not alter normal foreground game-detection cadence.
# Game Auto intentionally has a dedicated, faster 3-second detection tick.
! grep -q 'nap=2' "$ROOT/KernelSUModuleSource/watcher.sh" || {
  echo "FAIL: watcher still contains fixed 2-second Core polling"; exit 1;
}
grep -q 'nap=3' "$ROOT/KernelSUModuleSource/watcher.sh" &&
  grep -q 'nap=3' "$ROOT/KernelSUModuleSource/watcher.sh" &&
  grep -q 'nap=5' "$ROOT/KernelSUModuleSource/watcher.sh" &&
  grep -q 'nap=30' "$ROOT/KernelSUModuleSource/watcher.sh" || {
    echo "FAIL: 3-second Game Auto cadence or conservative fallback cadence is missing"; exit 1;
  }
echo "PASS: Core event bridge validates and forwards supported events; Core retry uses normal non-Game-Auto cadence while Game Auto uses a bounded 3-second check"
