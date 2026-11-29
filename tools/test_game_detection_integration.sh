#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-game-detection-test-$$
mkdir -p "$TMP/module" "$TMP/data"
: > "$TMP/data/ai_battery_guard.latch"
: > "$TMP/data/ai_thermal_guard.latch"
cp "$ROOT/KernelSUModuleSource/"*.sh "$TMP/module/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$ROOT/KernelSUModuleSource/common.sh"

snapshot=$(cat <<'EOF'
  topResumedActivity=ActivityRecord{u0 com.hannibomb.manager.debug/.MainActivity t10}
  mResumedActivity: ActivityRecord{u0 com.dts.freefiremax/.MainActivity t11}
  mCurrentFocus=Window{u0 com.hannibomb.manager.debug/.MainActivity}
  mFocusedApp=ActivityRecord{u0 com.dts.freefiremax/com.dts.freefiremax.FFMainActivity t11}
  ACTIVITY com.mobile.legends/.MainActivity pid=999
EOF
)
parsed=$(printf '%s\n' "$snapshot" | hanni_extract_activity_packages)
case "$parsed" in
  *com.hannibomb.manager.debug*'com.dts.freefiremax'*) ;;
  *) echo "FAIL: Android abbreviated foreground component parser missed active candidates: $parsed"; exit 1 ;;
esac
case "$parsed" in *com.mobile.legends*) echo "FAIL: task/history ACTIVITY row leaked into foreground candidates: $parsed"; exit 1 ;; esac
resolved=$(hanni_game_package_from_candidates "$parsed" "com.dts.freefiremax")
[ "$resolved" = com.dts.freefiremax ] || { echo "FAIL: game behind Hanni overlay did not resolve: $resolved"; exit 1; }

# A game that exists only in a task/history row must not be called foreground.
background_snapshot=$(cat <<'EOF'
  topResumedActivity=ActivityRecord{u0 com.android.launcher3/.Launcher t1}
  mResumedActivity: ActivityRecord{u0 com.android.launcher3/.Launcher t1}
  mLastResumedActivity: ActivityRecord{u0 com.dts.freefiremax/.MainActivity t9}
  mObscuringWindow=Window{u0 com.dts.freefiremax/.MainActivity}
  ACTIVITY com.dts.freefiremax/.MainActivity pid=999
EOF
)
background_candidates=$(printf '%s\n' "$background_snapshot" | hanni_extract_activity_packages)
[ -z "$(hanni_game_package_from_candidates "$background_candidates" "com.dts.freefiremax" 2>/dev/null || :)" ] || {
  echo "FAIL: background game history caused a false Game Auto hit: $background_candidates"; exit 1;
}
hanni_write_game_detection_state "$parsed" "$resolved" || { echo "FAIL: game detection diagnostic snapshot could not be written"; exit 1; }
grep -q '^GAME=com.dts.freefiremax$' "$GAME_DETECTION_STATE" 2>/dev/null || { echo "FAIL: detection snapshot omitted recognized game"; exit 1; }
grep -q 'com.hannibomb.manager.debug,com.dts.freefiremax' "$GAME_DETECTION_STATE" 2>/dev/null || { echo "FAIL: detection snapshot omitted foreground candidates"; exit 1; }
echo "PASS: foreground-only dumpsys parsing keeps game behind Hanni overlay and rejects background task/history games"

mkdir -p "$TMP/packages"
printf '%s\n' 'Package [com.mobile.legends]' '  category=0' > "$TMP/packages/com.mobile.legends.txt"
printf '%s\n' 'Package [com.example.social]' '  category=1' > "$TMP/packages/com.example.social.txt"
export HB_GAME_PACKAGE_DUMP_ROOT="$TMP/packages"
hanni_is_game_package com.mobile.legends "" || { echo "FAIL: Android CATEGORY_GAME positive metadata was not accepted"; exit 1; }
! hanni_is_game_package com.example.social "" || { echo "FAIL: non-game Android category was incorrectly accepted"; exit 1; }
echo "PASS: universal detection accepts CATEGORY_GAME and rejects a non-game category"

printf '%s\n' 'MODE=hybrid' 'PROFILE=balanced' 'ENABLE_NOTIFICATIONS=0' > "$CONFIG"
hanni_write_game_active_state com.dts.freefiremax
printf '%s\n' 'hybrid' 'balanced' '1' > "$GAME_OVERRIDE"
if hanni_game_active_state_is_fresh && [ -f "$GAME_OVERRIDE" ]; then
  HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
else
  echo "FAIL: manager status gate did not recognize current Game Auto session"; exit 1
fi
load_config; select_profile
[ "$SELECTED_PROFILE" = performance ] || { echo "FAIL: fresh Game Auto session still selected $SELECTED_PROFILE"; exit 1; }
unset HANNIBOMB_AUTO_GAME_SESSION
rm -f "$GAME_OVERRIDE"
echo "PASS: fresh current-boot Game Auto snapshot makes status/profile selector report Performance"

hanni_write_game_active_state com.dts.freefiremax
hanni_game_active_state_is_fresh || { echo "FAIL: fresh watcher game state was not accepted"; exit 1; }
hanni_mark_game_user_hold || { echo "FAIL: explicit in-game user selection hold was not written"; exit 1; }
hanni_game_user_hold_matches com.dts.freefiremax || { echo "FAIL: same-session user profile hold did not match"; exit 1; }
! hanni_game_user_hold_matches com.mobile.legends || { echo "FAIL: user profile hold leaked to another game"; exit 1; }
echo "PASS: Game Auto honors manual user profile choice only for the current game/session"
