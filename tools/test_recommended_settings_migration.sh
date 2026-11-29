#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-recommended-test-$$
mkdir -p "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/"*.sh "$TMP/module/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$ROOT/KernelSUModuleSource/common.sh"
notify_event_async(){ return 0; }
printf '%s\n' \
  'MODE=manual' 'PROFILE=performance' 'AI_ADAPTIVE=0' \
  'ENABLE_GOVERNOR_CONTROL=1' 'ENABLE_GPU_ADAPTIVE=1' \
  'ENABLE_MEMORY_CONTROLLER=1' 'ENABLE_MEMORY_WHITELIST=1' \
  'ENABLE_GAME_AUTO_PROFILE=0' 'GAME_AUTO_DETECT_ALL=0' \
  'ENABLE_NOTIFICATIONS=0' 'ENABLE_NETWORK_TWEAKS=0' 'NETWORK_PRESET=game' \
  'ENABLE_CONFLICT_PROTECTION=0' 'ENABLE_DSCP=1' 'ENABLE_TC_SHAPING=1' \
  'GAME_PACKAGES=com.example.customgame' 'CUSTOM_USER_KEY=preserved' > "$CONFIG"
old_copy=$(cat "$CONFIG")
hanni_apply_recommended_settings_once || { echo "FAIL: safe recommendations migration returned failure"; exit 1; }
[ -f "$CONFIG.pre-recommended-v1.bak" ] || { echo "FAIL: original config backup missing"; exit 1; }
[ "$(cat "$CONFIG.pre-recommended-v1.bak")" = "$old_copy" ] || { echo "FAIL: original config backup differs"; exit 1; }
for pair in 'MODE=hybrid' 'PROFILE=balanced' 'AI_ADAPTIVE=1' 'ENABLE_GOVERNOR_CONTROL=1' 'ENABLE_GPU_ADAPTIVE=0' 'ENABLE_MEMORY_CONTROLLER=0' 'ENABLE_MEMORY_WHITELIST=0' 'ENABLE_GAME_AUTO_PROFILE=1' 'GAME_AUTO_DETECT_ALL=1' 'ENABLE_NOTIFICATIONS=1' 'ENABLE_CONFLICT_PROTECTION=1' 'ENABLE_DSCP=0' 'ENABLE_TC_SHAPING=0' 'NETWORK_PRESET=balanced'; do
  grep -Fxq "$pair" "$CONFIG" || { echo "FAIL: recommended value missing: $pair"; exit 1; }
done
grep -Fxq 'GAME_PACKAGES=com.example.customgame' "$CONFIG" || { echo "FAIL: user's game package list was not preserved"; exit 1; }
grep -Fxq 'CUSTOM_USER_KEY=preserved' "$CONFIG" || { echo "FAIL: unrelated user config key was not preserved"; exit 1; }
echo 'PASS: one-time safe recommended baseline applies with backup and preserves custom package list/other keys'
printf '%s\n' 'PROFILE=battery' >> "$CONFIG"
hanni_apply_recommended_settings_once || { echo "FAIL: second idempotent migration returned failure"; exit 1; }
grep -Fxq 'PROFILE=battery' "$CONFIG" || { echo "FAIL: migration reran and overwrote later user changes"; exit 1; }
echo 'PASS: recommendation migration is idempotent and does not overwrite subsequent user settings'
