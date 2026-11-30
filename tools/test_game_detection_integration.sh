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

# CATEGORY_UNDEFINED is not a 24-hour rejection: the GameManager fallback may
# positively identify a game, while an unsupported response is cached briefly.
cat > "$TMP/bin-game-manager" <<'GM'
#!/bin/sh
printf '%s\n' "$*" >> "$HB_GAME_MANAGER_LOG"
case "$*" in
  'game list-modes com.example.undefinedgame')
    echo 'Current mode: standard, available game modes: [standard, performance]'
    ;;
  'game list-modes com.example.unsupported')
    echo 'Current mode: unsupported, available game modes: []'
    ;;
  *) echo 'unknown command'; exit 1 ;;
esac
GM
chmod 700 "$TMP/bin-game-manager"
export HB_GAME_MANAGER_CMD="$TMP/bin-game-manager" HB_GAME_MANAGER_LOG="$TMP/game-manager.log"
printf '%s\n' 'Package [com.example.undefinedgame]' '  category=-1' > "$TMP/packages/com.example.undefinedgame.txt"
printf '%s\n' 'Package [com.example.unsupported]' '  category=UNDEFINED' > "$TMP/packages/com.example.unsupported.txt"
hanni_is_game_package com.example.undefinedgame "" || { echo 'FAIL: CATEGORY_UNDEFINED game did not fall through to GameManager'; exit 1; }
[ "$(sed -n '1p' "$TMP/data/game_category_cache/com.example.undefinedgame.state")" = game ] || { echo 'FAIL: GameManager positive result was not cached'; exit 1; }
! hanni_is_game_package com.example.unsupported "" || { echo 'FAIL: unsupported GameManager response was promoted to a game'; exit 1; }
first_calls=$(wc -l < "$HB_GAME_MANAGER_LOG" | tr -d ' ')
! hanni_is_game_package com.example.unsupported "" || { echo 'FAIL: cached unknown GameManager response became a game'; exit 1; }
second_calls=$(wc -l < "$HB_GAME_MANAGER_LOG" | tr -d ' ')
[ "$first_calls" = "$second_calls" ] || { echo 'FAIL: 60-second unknown cache did not suppress repeated GameManager calls'; exit 1; }
[ "$(sed -n '1p' "$TMP/data/game_category_cache/com.example.unsupported.state")" = unknown ] || { echo 'FAIL: unsupported GameManager result not cached as unknown'; exit 1; }
echo 'PASS: CATEGORY_UNDEFINED uses validated GameManager fallback; unsupported results are short-cached as unknown'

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
[ "$(hanni_game_profile_target)" = performance ] || { echo "FAIL: detected game target is not mandatory Performance"; exit 1; }
grep -q 'game_target_profile=$(hanni_game_profile_target)' "$ROOT/KernelSUModuleSource/watcher.sh" || { echo "FAIL: watcher bypasses global mandatory Performance policy"; exit 1; }
! grep -q 'hanni_game_user_hold\|hanni_game_app_profile' "$ROOT/KernelSUModuleSource/watcher.sh" || { echo "FAIL: legacy per-game override remains in watcher"; exit 1; }
echo "PASS: every detected game uses mandatory Performance without per-game profile overrides"

# Hanni's CPU profile must be attempted before Android Game Mode, otherwise
# an early GameManager/PowerHAL transition can be overwritten on entry.
WATCHER="$ROOT/KernelSUModuleSource/watcher.sh"
hanni_apply_line=$(grep -nF 'apply_selected_profile >> "$LOG" 2>&1 || game_apply_rc=$?' "$WATCHER" | sed -n '1s/:.*//p')
android_apply_line=$(grep -nF 'hanni_go_game_mode_apply_cached "$fg"' "$WATCHER" | sed -n '1s/:.*//p')
[ -n "$hanni_apply_line" ] && [ -n "$android_apply_line" ] && [ "$android_apply_line" -gt "$hanni_apply_line" ] || {
  echo "FAIL: Android Game Mode call is not ordered after Hanni profile apply"; exit 1;
}
# Active-game governor verification is bounded to 10 seconds; idle remains 30.
grep -Fq 'governor_reconcile_interval=30' "$WATCHER" || { echo "FAIL: idle governor reconcile baseline missing"; exit 1; }
grep -Fq 'governor_reconcile_interval=10' "$WATCHER" || { echo "FAIL: active-game governor reconcile interval missing"; exit 1; }
grep -Fq 'if [ "$governor_reconcile_elapsed" -ge "$governor_reconcile_interval" ]; then' "$WATCHER" || {
  echo "FAIL: configurable governor reconcile interval is not used"; exit 1;
}
echo "PASS: Game Auto applies Hanni before Android Game Mode and verifies governor at a bounded 10-second active-game cadence"
