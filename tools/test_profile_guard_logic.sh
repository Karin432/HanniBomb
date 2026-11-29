#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-profile-test-$$
mkdir -p "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/"*.sh "$TMP/module/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
: > "$TMP/data/ai_battery_guard.latch"
: > "$TMP/data/ai_thermal_guard.latch"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
export TEST_LOW_POWER=1 TEST_BATTERY_LEVEL=51 TEST_BATTERY_TEMP=350 TEST_THERMAL_STATUS=0
. "$ROOT/KernelSUModuleSource/common.sh"

# Android Battery Saver remains advisory for explicit/manual profiles.
sed -i 's/^MODE=.*/MODE=manual/; s/^PROFILE=.*/PROFILE=balanced/; s/^ENABLE_NOTIFICATIONS=.*/ENABLE_NOTIFICATIONS=0/' "$CONFIG"
load_config; select_profile
[ "$LOW_POWER" = 1 ] && [ "$AI_BATTERY_GUARD_ACTIVE" = 0 ] && [ "$SELECTED_PROFILE" = balanced ] || { echo "FAIL: Manual Balance was overridden by Android Battery Saver"; exit 1; }
echo "PASS: Android Battery Saver does not replace Manual Balance"

sed -i 's/^PROFILE=.*/PROFILE=multitasking/' "$CONFIG"
load_config; select_profile
[ "$PROFILE" = balanced ] && [ "$SELECTED_PROFILE" = balanced ] || { echo "FAIL: legacy PROFILE=multitasking did not normalize to Balance+"; exit 1; }
echo "PASS: legacy Multitasking selection is normalized to the unified Balance+ profile"

# Explicit Performance must not be downshifted by Hanni's internal battery/thermal policy.
sed -i 's/^PROFILE=.*/PROFILE=performance/' "$CONFIG"
export TEST_LOW_POWER=0 TEST_BATTERY_LEVEL=15 TEST_BATTERY_TEMP=480 TEST_THERMAL_STATUS=6
load_config; select_profile
[ "$AI_SAFETY_GUARD_ACTIVE" = 1 ] && [ "$SELECTED_PROFILE" = performance ] || { echo "FAIL: explicit Manual Performance was downshifted by Hanni guard"; exit 1; }
echo "PASS: explicit Manual Performance remains selected during Hanni advisory guards"

sed -i 's/^PROFILE=.*/PROFILE=battery/' "$CONFIG"
load_config; select_profile
[ "$SELECTED_PROFILE" = battery ] || { echo "FAIL: Manual Battery profile was overridden"; exit 1; }
echo "PASS: Manual Battery Saver remains selectable"

# Explicit manual choices must never be silently replaced by Hanni's advisory
# Battery/Thermal selector, even when those guard signals are active.
export TEST_LOW_POWER=0 TEST_BATTERY_LEVEL=51 TEST_BATTERY_TEMP=480 TEST_THERMAL_STATUS=6
for manual_profile in balanced battery; do
  sed -i "s/^MODE=.*/MODE=manual/; s/^PROFILE=.*/PROFILE=$manual_profile/" "$CONFIG"
  load_config; select_profile
  [ "$SELECTED_PROFILE" = "$manual_profile" ] || { echo "FAIL: Manual $manual_profile was replaced under Thermal Guard with $SELECTED_PROFILE"; exit 1; }
done
export TEST_LOW_POWER=1 TEST_BATTERY_LEVEL=15 TEST_BATTERY_TEMP=350 TEST_THERMAL_STATUS=0
for manual_profile in balanced battery; do
  sed -i "s/^MODE=.*/MODE=manual/; s/^PROFILE=.*/PROFILE=$manual_profile/" "$CONFIG"
  load_config; select_profile
  [ "$SELECTED_PROFILE" = "$manual_profile" ] || { echo "FAIL: Manual $manual_profile was replaced under Battery Guard with $SELECTED_PROFILE"; exit 1; }
done
export TEST_LOW_POWER=0 TEST_BATTERY_LEVEL=51 TEST_BATTERY_TEMP=350 TEST_THERMAL_STATUS=0
GAME_PACKAGES="com.dts.freefiremax"
overlay_game=$(hanni_game_package_from_candidates "com.hannibomb.manager.debug com.dts.freefiremax com.android.launcher" "$GAME_PACKAGES")
[ "$overlay_game" = com.dts.freefiremax ] || { echo "FAIL: foreground game behind HanniBomb overlay was not selected"; exit 1; }
echo "PASS: Balance+/Battery Saver remain selected under Hanni Battery and Thermal Guard; game behind overlay is resolved"

# Hybrid Performance is also an explicit choice and remains selected during Hanni guard.
sed -i 's/^MODE=.*/MODE=hybrid/; s/^PROFILE=.*/PROFILE=performance/' "$CONFIG"
load_config; select_profile
[ "$SELECTED_PROFILE" = performance ] || { echo "FAIL: Hybrid Performance was overridden by Hanni guard"; exit 1; }
echo "PASS: Hybrid Performance remains selected during Hanni advisory guards"

# Game Auto can promote from any saved non-game profile, including low battery/thermal advisory states.
for game_profile in balanced battery performance; do
  sed -i "s/^MODE=.*/MODE=hybrid/; s/^PROFILE=.*/PROFILE=$game_profile/" "$CONFIG"
  printf 'hybrid\n%s\n1\n' "$game_profile" > "$GAME_OVERRIDE"
  HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
  load_config; select_profile
  [ "$SELECTED_PROFILE" = performance ] || { echo "FAIL: Game Auto did not select Performance from $game_profile under Hanni guard"; exit 1; }
done
unset HANNIBOMB_AUTO_GAME_SESSION
rm -f "$GAME_OVERRIDE"
echo "PASS: Game Auto selects Performance from Balance+, Battery Saver, and Performance"

# A game session must return to Hybrid with the previous non-game profile.
# A pre-game Performance selection intentionally maps back to Hybrid Balance.
for saved_profile in balanced multitasking battery performance; do
  printf 'MODE=manual\nPROFILE=performance\nENABLE_NOTIFICATIONS=0\n' > "$CONFIG"
  printf 'hybrid\n%s\n1\n' "$saved_profile" > "$GAME_OVERRIDE"
  restore_game_override || { echo "FAIL: game exit restore failed for $saved_profile"; exit 1; }
  restored_mode=$(awk -F= '$1=="MODE" {print $2}' "$CONFIG")
  restored_profile=$(awk -F= '$1=="PROFILE" {print $2}' "$CONFIG")
  expected_profile=$saved_profile
  case "$expected_profile" in performance|multitasking) expected_profile=balanced ;; esac
  [ "$restored_mode" = hybrid ] && [ "$restored_profile" = "$expected_profile" ] || {
    echo "FAIL: game exit returned $restored_mode/$restored_profile; expected hybrid/$expected_profile from $saved_profile"; exit 1;
  }
  [ ! -f "$GAME_OVERRIDE" ] || { echo "FAIL: game journal remained after successful restore"; exit 1; }
done
echo "PASS: game exit restores Hybrid + previous non-game profile; legacy Multitasking maps to Balance+ and prior Performance maps to Hybrid Balance+"

# Android Battery Saver alone does not block Game Auto. Low battery and thermal
# advisories also no longer override the requested game profile; native OS/kernel
# throttling remains in force outside this profile selector.
export TEST_LOW_POWER=1 TEST_BATTERY_LEVEL=15 TEST_BATTERY_TEMP=480 TEST_THERMAL_STATUS=6
load_config
hanni_game_performance_override_safe || { echo "FAIL: Game Auto profile policy unexpectedly rejected a valid mode"; exit 1; }
echo "PASS: Hanni Game Auto profile gate is not a duplicate device thermal controller"

# Default Free Fire MAX is explicitly recognized even if package metadata is inconclusive.
GAME_PACKAGES="com.example.game,com.dts.freefiremax,com.other.game"
[ "$GAME_PACKAGES" = "com.example.game,com.dts.freefiremax,com.other.game" ] && hanni_is_game_package com.dts.freefiremax "$GAME_PACKAGES" || { echo "FAIL: Free Fire MAX package missing from multi-game allowlist"; exit 1; }
echo "PASS: Free Fire MAX is recognized inside a multi-game allowlist"
