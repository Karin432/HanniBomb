#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-performance-governor.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
MOD="$TMP/module"; DATA="$TMP/data"; CPU="$TMP/sys/devices/system/cpu"
mkdir -p "$MOD" "$DATA" "$CPU/cpufreq/policy0" "$CPU/cpufreq/policy4"
cp "$ROOT/KernelSUModuleSource/common.sh" "$ROOT/KernelSUModuleSource/integrations.sh" "$MOD/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$MOD/config.conf"
for policy in policy0 policy4; do
  printf 'schedutil performance conservative\n' > "$CPU/cpufreq/$policy/scaling_available_governors"
  printf 'schedutil\n' > "$CPU/cpufreq/$policy/scaling_governor"
  chmod 666 "$CPU/cpufreq/$policy/scaling_governor" "$CPU/cpufreq/$policy/scaling_available_governors"
done
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$MOD" HANNIBOMB_DATA_DIR="$DATA" HB_CPU_SYSFS_ROOT="$CPU"
. "$ROOT/KernelSUModuleSource/common.sh"
printf '%s\n' 'MODE=manual' 'PROFILE=performance' 'ENABLE_GOVERNOR_CONTROL=1' 'GOVERNOR_BALANCED=schedutil' 'GOVERNOR_PERFORMANCE=schedutil' > "$CONFIG"
domain_conflict_guard(){ return 0; }
out=$(apply_governor_profile performance 2>&1) || { echo "FAIL: Performance profile failed: $out"; exit 1; }
[ "$(cat "$CPU/cpufreq/policy0/scaling_governor")" = performance ] || { echo 'FAIL: supported Performance governor was not selected when config matched Balance'; echo "$out"; exit 1; }
[ "$(cat "$CPU/cpufreq/policy4/scaling_governor")" = performance ] || { echo 'FAIL: supported Performance governor was not selected on all policies'; echo "$out"; exit 1; }
printf '%s\n' "$out" | grep -Fq 'CPU_APPLY_DETAIL=using performance governor verified across all CPU policies' || { echo 'FAIL: no verified-governor explanation'; echo "$out"; exit 1; }
# If any policy lacks the performance governor, no partial/mixed policy write is allowed.
printf 'schedutil conservative\n' > "$CPU/cpufreq/policy4/scaling_available_governors"
printf 'schedutil\n' > "$CPU/cpufreq/policy0/scaling_governor"
printf 'schedutil\n' > "$CPU/cpufreq/policy4/scaling_governor"
HANNIBOMB_GOVERNOR_OPTIONS_CACHED=0
out=$(apply_governor_profile performance 2>&1) || { echo "FAIL: safe fallback path returned error: $out"; exit 1; }
[ "$(cat "$CPU/cpufreq/policy0/scaling_governor")" = schedutil ] && [ "$(cat "$CPU/cpufreq/policy4/scaling_governor")" = schedutil ] || { echo 'FAIL: unsupported governor changed CPU policies'; exit 1; }
echo 'PASS: Performance selects performance governor only when common to every policy; unsupported capability preserves Balance governor without mixed writes'
