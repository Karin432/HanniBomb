#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-wifi-scan-throttle.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data" "$TMP/bin"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
export WIFI_TEST_VALUE="$TMP/wifi-value"
cat > "$TMP/bin/settings" <<'SETTINGS'
#!/bin/sh
case "$1:$2:$3" in
  get:global:wifi_scan_throttle_enabled)
    [ -f "$WIFI_TEST_VALUE" ] && cat "$WIFI_TEST_VALUE" || printf 'null\n'
    ;;
  put:global:wifi_scan_throttle_enabled)
    printf '%s\n' "$4" > "$WIFI_TEST_VALUE"
    ;;
  *) exit 2 ;;
esac
SETTINGS
chmod 700 "$TMP/bin/settings"
export PATH="$TMP/bin:$PATH"
. "$TMP/module/common.sh"
domain_conflict_guard() { return 0; }
log() { :; }
notify_feature_transition() { :; }

# Android's public getter is authoritative when it already reports ON.
printf '1\n' > "$WIFI_TEST_VALUE"
set_config ENABLE_WIFI_SCAN_THROTTLE 1
out=$(apply_wifi_scan_throttle enabled)
printf '%s\n' "$out" | grep -q 'WIFI_APPLY_STATUS=already_enabled_android'
[ ! -e "$WIFI_BACKUP" ] || { echo 'FAIL: Hanni claimed ownership of an already-enabled Android value'; exit 1; }
echo 'PASS: Android WifiManager ON is respected without creating an ownership journal'

# If the ROM hides the old Settings.Global value, preference stays ON but runtime is not claimed.
rm -f "$WIFI_TEST_VALUE"
out=$(apply_wifi_scan_throttle disabled)
printf '%s\n' "$out" | grep -q 'WIFI_APPLY_STATUS=unsupported_unexposed'
[ ! -e "$WIFI_BACKUP" ] || { echo 'FAIL: unknown original value was journaled'; exit 1; }
load_config
[ "$ENABLE_WIFI_SCAN_THROTTLE" = 1 ] || { echo 'FAIL: unsupported runtime rolled back saved preference'; exit 1; }
echo 'PASS: unexposed ROM keeps the preference ON and reports runtime unsupported without guessing'

# When the original legacy value is known and Android getter reports OFF, record it before write.
printf '0\n' > "$WIFI_TEST_VALUE"
out=$(apply_wifi_scan_throttle disabled)
printf '%s\n' "$out" | grep -q 'WIFI_APPLY_STATUS=legacy_setting_written_runtime_unverified'
[ "$(cat "$WIFI_BACKUP")" = 0 ] || { echo 'FAIL: original Wi-Fi value was not saved'; exit 1; }
[ "$(cat "$WIFI_TEST_VALUE")" = 1 ] || { echo 'FAIL: legacy best-effort write was not reflected'; exit 1; }
echo 'PASS: known baseline is journaled before best-effort write and runtime remains explicitly unverified'

# Hanni restores only its exact write; a third-party value is never overwritten.
printf '7\n' > "$WIFI_TEST_VALUE"
if restore_wifi_scan_throttle; then echo 'FAIL: external Wi-Fi change was overwritten or reported as restored'; exit 1; fi
[ "$(cat "$WIFI_TEST_VALUE")" = 7 ] || { echo 'FAIL: external Wi-Fi state changed'; exit 1; }
[ -e "$WIFI_BACKUP" ] || { echo 'FAIL: pending ownership journal was discarded'; exit 1; }
echo 'PASS: third-party Wi-Fi value is preserved and Hanni keeps the recovery journal'

# Revert to Hanni's write then compare-and-restore the original.
printf '1\n' > "$WIFI_TEST_VALUE"
restore_wifi_scan_throttle
[ "$(cat "$WIFI_TEST_VALUE")" = 0 ] || { echo 'FAIL: owned Wi-Fi setting did not return to original value'; exit 1; }
[ ! -e "$WIFI_BACKUP" ] || { echo 'FAIL: completed Wi-Fi journal was not cleared'; exit 1; }
echo 'PASS: Hanni-owned Wi-Fi setting is restored to the saved original value'
