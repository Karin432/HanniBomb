#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-game-cpu-apply-$$
MOD="$TMP/module"; DATA="$TMP/data"; CPU="$TMP/sys/devices/system/cpu"
mkdir -p "$MOD" "$DATA" "$CPU/cpufreq/policy0" "$CPU/cpufreq/policy4"
cp "$ROOT/KernelSUModuleSource/"*.sh "$MOD/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$MOD/config.conf"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
for policy in policy0 policy4; do
  printf 'schedutil performance conservative\n' > "$CPU/cpufreq/$policy/scaling_available_governors"
  printf 'schedutil\n' > "$CPU/cpufreq/$policy/scaling_governor"
  chmod 666 "$CPU/cpufreq/$policy/scaling_governor" "$CPU/cpufreq/$policy/scaling_available_governors"
done
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$MOD" HANNIBOMB_DATA_DIR="$DATA" HB_CPU_SYSFS_ROOT="$CPU"
. "$ROOT/KernelSUModuleSource/common.sh"
# The test creates a live Android Game Mode journal to reproduce the former
# observe-only regression. A known-empty conflict registry permits our two
# synthetic CPU policies to be tested deterministically.
printf 'PACKAGE=com.example.game\nORIGINAL_MODE=standard\nAPPLIED_MODE=performance\n' > "$HANNI_GO_GAME_MODE_STATE"
printf 'MODE=manual\nPROFILE=performance\nENABLE_GOVERNOR_CONTROL=1\nGOVERNOR_PERFORMANCE=performance\n' > "$CONFIG"
domain_conflict_guard(){ return 0; }
HANNIBOMB_AUTO_GAME_SESSION=1
export HANNIBOMB_AUTO_GAME_SESSION
HANNIBOMB_GAME_CPU_FALLBACK=0
export HANNIBOMB_GAME_CPU_FALLBACK
out=$(apply_governor_profile performance 2>&1) || { echo "FAIL: governor apply failed during Android Game Mode: $out" >&2; exit 1; }
[ "$(cat "$CPU/cpufreq/policy0/scaling_governor")" = performance ] || { echo 'FAIL: policy0 was not set to Performance' >&2; exit 1; }
[ "$(cat "$CPU/cpufreq/policy4/scaling_governor")" = performance ] || { echo 'FAIL: policy4 was not set to Performance' >&2; exit 1; }
printf '%s\n' "$out" | grep -Fq 'CPU_APPLY_STATUS=applied' || { echo "FAIL: applied status missing: $out" >&2; exit 1; }
# An unchanged Performance reconcile must stay read-only and skip the expensive
# conflict inventory while preserving the Android Game Mode recovery journal.
domain_conflict_guard(){ echo 'FAIL: conflict scan should be skipped for an already-active governor' >&2; return 99; }
out=$(apply_governor_profile performance 2>&1) || { echo "FAIL: already-active governor reconcile failed: $out" >&2; exit 1; }
printf '%s\n' "$out" | grep -Fq 'CPU_APPLY_STATUS=already_active' || { echo "FAIL: no-op status missing: $out" >&2; exit 1; }
[ -f "$HANNI_GO_GAME_MODE_STATE" ] || { echo 'FAIL: Android Game Mode journal was unexpectedly removed' >&2; exit 1; }
echo 'PASS: validated Performance applies across CPU policies; unchanged game-session reconcile is read-only and skips conflict scans'
