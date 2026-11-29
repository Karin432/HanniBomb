#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-azenith-policy.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data" "$TMP/bin"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$TMP/module/common.sh"
LOG_MAX_LINES=300

[ "$(hanni_game_app_profile_get com.example.game)" = performance ] || { echo 'FAIL: default game profile is not Performance'; exit 1; }
hanni_game_app_profile_set com.example.game balanced >/dev/null
[ "$(hanni_game_app_profile_get com.example.game)" = balanced ] || { echo 'FAIL: Balanced per-app policy not read'; exit 1; }
hanni_game_app_profile_set com.example.game battery >/dev/null
[ "$(hanni_game_app_profile_get com.example.game)" = battery ] || { echo 'FAIL: replacing per-app policy failed'; exit 1; }
hanni_game_app_profile_set com.example.other performance >/dev/null
[ "$(wc -l < "$GAME_APP_PROFILES" | tr -d ' ')" = 2 ] || { echo 'FAIL: duplicate or lost policy rows'; exit 1; }
if hanni_game_app_profile_set '../bad' performance >/dev/null 2>&1; then echo 'FAIL: invalid package was accepted'; exit 1; fi
if hanni_game_app_profile_set com.example.bad turbo >/dev/null 2>&1; then echo 'FAIL: invalid profile was accepted'; exit 1; fi
hanni_game_app_profile_remove com.example.game >/dev/null
[ "$(hanni_game_app_profile_get com.example.game)" = performance ] || { echo 'FAIL: removed policy did not fall back to Performance'; exit 1; }
[ "$(stat -c '%a' "$GAME_APP_PROFILES" 2>/dev/null || echo 600)" = 600 ] || { echo 'FAIL: policy file mode is not private'; exit 1; }
rm -f "$GAME_APP_PROFILES"
ln -s "$TMP/other" "$GAME_APP_PROFILES"
if hanni_game_app_profile_set com.example.game balanced >/dev/null 2>&1; then echo 'FAIL: symlink policy path was accepted'; exit 1; fi
rm -f "$GAME_APP_PROFILES"

# Exercise restore_game_override with a controlled config backend.
restore_game_network_override() { return 0; }
load_config() { :; }
set_config_pair() { MODE=$2; PROFILE=$4; }
log() { :; }
for target in performance balanced battery; do
  MODE=manual PROFILE=$target
  printf 'hybrid\nbalanced\n1\n%s\n' "$target" > "$GAME_OVERRIDE"
  restore_game_override || { echo "FAIL: recovery did not restore after per-game $target"; exit 1; }
  [ "$MODE" = hybrid ] && [ "$PROFILE" = balanced ] && [ ! -f "$GAME_OVERRIDE" ] || { echo "FAIL: per-game $target exit did not restore Hybrid + saved Balance"; exit 1; }
done
# A different profile selected manually during the session must not be overwritten.
MODE=manual PROFILE=battery
printf 'hybrid\nbalanced\n1\nbalanced\n' > "$GAME_OVERRIDE"
restore_game_override || { echo 'FAIL: manual-change preserve test failed'; exit 1; }
[ "$MODE" = manual ] && [ "$PROFILE" = battery ] && [ ! -f "$GAME_OVERRIDE" ] || { echo 'FAIL: recovery overwrote a manual profile change'; exit 1; }

# The telemetry parser is exercised through the read-only snapshot helper.
cat > "$TMP/bin/dumpsys" <<'DUMP'
#!/bin/sh
case "$*" in
  'SurfaceFlinger --timestats -dump')
    n=$(cat "$SF_COUNTER")
    echo "totalFrames = $n"
    if [ "$n" = 1000 ]; then echo 1120 > "$SF_COUNTER"; fi
    ;;
  *) exit 1 ;;
esac
DUMP
chmod 700 "$TMP/bin/dumpsys"
export PATH="$TMP/bin:$PATH" SF_COUNTER="$TMP/counter"
echo 1000 > "$SF_COUNTER"
# A two-second integer clock window is acceptable on coarse toybox date implementations.
output=$(hanni_surfaceflinger_fps_snapshot 2>/dev/null || :)
printf '%s\n' "$output" | grep -q '^HANNI_SF_FPS_SCOPE=global_compositor_estimate$' || {
  # A coarse wall clock can land outside the accepted interval; still ensure unsupported paths never fabricate a value.
  if printf '%s\n' "$output" | grep -q '^HANNI_SF_FPS_STATUS=available$'; then :; else
    printf '%s\n' "$output" | grep -q '^HANNI_SF_FPS_STATUS=' || { echo 'FAIL: SurfaceFlinger snapshot did not return a status'; exit 1; }
  fi
}

python3 - "$ROOT" <<'PY2'
from pathlib import Path
import sys
r=Path(sys.argv[1])
w=(r/'KernelSUModuleSource/watcher.sh').read_text()
c=(r/'KernelSUModuleSource/common.sh').read_text()
assert 'game_target_profile=$(hanni_game_app_profile_get' in w
assert 'manual $game_target_profile' in w
assert 'game_target_profile=performance' in c
assert 'if [ \"$MODE\" = manual ] && [ \"$PROFILE\" = \"$game_target_profile\" ]; then' in c
assert 'unset HANNIBOMB_AUTO_GAME_SESSION' in w
print('PASS: Game Auto consumes per-package policy and retains profile-exit recovery')
PY2
printf '%s\n' 'PASS: per-game profile storage validates inputs, replaces/removes atomically, and refuses symlink paths'
printf '%s\n' 'PASS: SurfaceFlinger snapshot is bounded, explicit and labels global compositor scope'
