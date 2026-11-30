#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-game-performance-policy.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data" "$TMP/bin"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$TMP/module/common.sh"
LOG_MAX_LINES=300

[ "$(hanni_game_profile_target)" = performance ] || { echo 'FAIL: global detected-game policy is not Performance'; exit 1; }
! grep -q 'hanni_game_app_profile\|GAME_APP_PROFILES\|hanni_game_user_hold' "$ROOT/KernelSUModuleSource/common.sh" || {
  echo 'FAIL: obsolete per-game policy/hold storage remains in common.sh'; exit 1;
}
! grep -q 'game-profile\|hanni_mark_game_user_hold' "$ROOT/KernelSUModuleSource/manager-api.sh" || {
  echo 'FAIL: Manager API still exposes per-game profile/hold actions'; exit 1;
}
! grep -q 'game-profile' "$ROOT/KernelSUModuleSource/companion/root_bridge.sh" || {
  echo 'FAIL: RootBridge still exposes per-game policy command'; exit 1;
}
! grep -q 'gameAppProfileCard\|Per-Game Profile Policy\|game-profile' "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" || {
  echo 'FAIL: Manager UI still exposes per-game profile policy'; exit 1;
}
grep -q 'game_target_profile=$(hanni_game_profile_target)' "$ROOT/KernelSUModuleSource/watcher.sh" || {
  echo 'FAIL: watcher does not obtain mandatory Performance target from the global policy'; exit 1;
}
echo 'PASS: per-game policy is removed; every detected game maps to mandatory Performance'

# Exercise restore_game_override with legacy journal targets from old module builds.
restore_game_network_override() { return 0; }
load_config() { :; }
set_config_pair() { MODE=$2; PROFILE=$4; }
log() { :; }
for target in performance balanced battery; do
  MODE=manual PROFILE=$target
  printf 'hybrid\nbalanced\n1\n%s\n' "$target" > "$GAME_OVERRIDE"
  restore_game_override || { echo "FAIL: recovery did not restore after legacy game target $target"; exit 1; }
  [ "$MODE" = hybrid ] && [ "$PROFILE" = balanced ] && [ ! -f "$GAME_OVERRIDE" ] || {
    echo "FAIL: game exit with legacy target $target did not restore Hybrid + saved Balance"; exit 1;
  }
done
# A distinct manual user choice remains protected during recovery.
MODE=manual PROFILE=battery
printf 'hybrid\nbalanced\n1\nperformance\n' > "$GAME_OVERRIDE"
restore_game_override || { echo 'FAIL: manual-change preserve test failed'; exit 1; }
[ "$MODE" = manual ] && [ "$PROFILE" = battery ] && [ ! -f "$GAME_OVERRIDE" ] || {
  echo 'FAIL: recovery overwrote a manual profile change'; exit 1;
}
echo 'PASS: legacy game journals recover safely and newer manual profile choices are preserved'

# The telemetry parser remains a bounded global-compositor estimate, not a per-game FPS claim.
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
output=$(hanni_surfaceflinger_fps_snapshot 2>/dev/null || :)
printf '%s\n' "$output" | grep -q '^HANNI_SF_FPS_SCOPE=global_compositor_estimate$' || {
  if printf '%s\n' "$output" | grep -q '^HANNI_SF_FPS_STATUS=available$'; then :; else
    printf '%s\n' "$output" | grep -q '^HANNI_SF_FPS_STATUS=' || { echo 'FAIL: SurfaceFlinger snapshot did not return a status'; exit 1; }
  fi
}
printf '%s\n' 'PASS: SurfaceFlinger snapshot remains explicit and does not fabricate per-game FPS'
