#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-hannigo-manual.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
export HB_GAME_MANAGER_STATE="$TMP/android-game-mode.state"
printf '%s\n' standard > "$HB_GAME_MANAGER_STATE"
cat > "$TMP/game-manager" <<'MOCK'
#!/bin/sh
case "$*" in
  'game help') printf '%s\n' 'game mode' 'game list-modes' ;;
  'game list-modes com.example.game') printf 'Current mode: %s, available game modes: [standard, performance, battery]\n' "$(cat "$HB_GAME_MANAGER_STATE")" ;;
  'game mode performance com.example.game') printf '%s\n' performance > "$HB_GAME_MANAGER_STATE" ;;
  'game mode standard com.example.game') printf '%s\n' standard > "$HB_GAME_MANAGER_STATE" ;;
  *) echo "unexpected game manager request: $*" >&2; exit 2 ;;
esac
MOCK
chmod 700 "$TMP/game-manager"
export HB_GAME_MANAGER_CMD="$TMP/game-manager"
. "$TMP/module/common.sh"
printf '%s\n' 'MODE=manual' 'PROFILE=balanced' 'ENABLE_HANNI_GO_ANDROID_MODE=1' 'ENABLE_GAME_AUTO_PROFILE=1' > "$CONFIG"
load_config
# Stub only the conflict detector; the production apply/parse/journal/restore
# code remains under test.
hanni_go_native_conflict_active() { return 1; }
kamigo_external_active() { return 1; }
hanni_go_game_mode_apply com.example.game || { echo 'FAIL: manual mode did not invoke Android Game Mode Performance'; exit 1; }
[ "$(cat "$HB_GAME_MANAGER_STATE")" = performance ] || { echo 'FAIL: Android Game Mode did not become Performance'; exit 1; }
[ "$(sed -n 's/^ORIGINAL_MODE=//p' "$HANNI_GO_GAME_MODE_STATE")" = standard ] || { echo 'FAIL: original Android mode was not journaled'; exit 1; }
hanni_go_game_mode_restore test || { echo 'FAIL: original Android Game Mode did not restore'; exit 1; }
[ "$(cat "$HB_GAME_MANAGER_STATE")" = standard ] || { echo 'FAIL: Android Game Mode restore readback mismatch'; exit 1; }
[ ! -e "$HANNI_GO_GAME_MODE_STATE" ] || { echo 'FAIL: restored Game Mode journal was not cleared'; exit 1; }
echo 'PASS: Android Game Mode PERFORMANCE apply/verify/restore works in manual mode without per-game policy'
