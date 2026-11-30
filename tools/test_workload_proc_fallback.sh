#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-workload-proc.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data" "$TMP/proc/sys/kernel/random"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
printf '%s\n' '12345678-1234-1234-1234-123456789abc' > "$TMP/proc/sys/kernel/random/boot_id"
cat > "$TMP/proc/loadavg" <<'LOAD'
6.0 5.5 5.0 4/500 1000
LOAD
cat > "$TMP/proc/meminfo" <<'MEM'
MemTotal:        8000000 kB
MemAvailable:    4000000 kB
MEM
write_stat() {
  total=$1 idle=$2 iowait=$3
  printf 'cpu %s 0 0 %s %s 0 0 0\n' "$((total-idle-iowait))" "$idle" "$iowait" > "$TMP/proc/stat"
  i=0
  while [ "$i" -lt 8 ]; do printf 'cpu%s 1 0 0 1 0 0 0 0\n' "$i" >> "$TMP/proc/stat"; i=$((i+1)); done
}
write_stat 100000 50000 0
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data" HB_PROC_ROOT="$TMP/proc" HB_BOOT_ID=12345678-1234-1234-1234-123456789abc
. "$TMP/module/common.sh"
printf '%s\n' 'MODE=hybrid' 'PROFILE=balanced' 'AI_ADAPTIVE=1' 'ENABLE_GOVERNOR_CONTROL=1' 'GOVERNOR_BALANCED=schedutil' 'GOVERNOR_WORKLOAD_BOOST=performance' > "$CONFIG"
export LOW_POWER=0 BATTERY_LEVEL=90 BATTERY_TEMP=300 SOC_TEMP_TENTHS=500 THERMAL_STATUS=0
export HANNIBOMB_GOVERNOR_OPTIONS_CACHED=1 HANNIBOMB_GOVERNOR_OPTIONS='schedutil performance'
HB_NOW_UNIX=100 hanni_workload_adaptive_tick
[ "$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE")" = normal ] || { echo 'FAIL: first sample without prior /proc/stat delta must not boost'; exit 1; }
write_stat 104000 50800 0
HB_NOW_UNIX=104 hanni_workload_adaptive_tick
[ "$(sed -n 's/^SOURCE=//p' "$WORKLOAD_ADAPTIVE_STATE")" = proc_fallback ] || { echo 'FAIL: kernel without PSI did not select /proc fallback'; cat "$WORKLOAD_ADAPTIVE_STATE"; exit 1; }
[ "$(sed -n 's/^HIGH_COUNT=//p' "$WORKLOAD_ADAPTIVE_STATE")" = 1 ] || { echo 'FAIL: first high CPU sample was not counted'; cat "$WORKLOAD_ADAPTIVE_STATE"; exit 1; }
write_stat 108000 51600 0
HB_NOW_UNIX=108 hanni_workload_adaptive_tick
[ "$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE")" = boost ] || { echo 'FAIL: two valid CPU-bound samples did not enable Balance+ temporary boost'; cat "$WORKLOAD_ADAPTIVE_STATE"; exit 1; }
# A high iowait fraction is a hard veto; the temporary boost must be released.
write_stat 112000 52400 1000
HB_NOW_UNIX=112 hanni_workload_adaptive_tick
[ "$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE")" = normal ] || { echo 'FAIL: high iowait did not veto/release workload boost'; cat "$WORKLOAD_ADAPTIVE_STATE"; exit 1; }
grep -q 'REASON=memory_or_io_pressure_veto' "$WORKLOAD_ADAPTIVE_STATE" || { echo 'FAIL: iowait veto reason was not recorded'; exit 1; }
echo 'PASS: legacy-kernel Balance+ fallback uses CPU busy/load/iowait plus memory headroom; unknown first sample never boosts and I/O pressure vetoes'

# A reset (especially game handoff/exit) must discard the prior CPU counter baseline.
printf 'BOOT_ID=%s\nTOTAL=999999\nIDLE=999999\nIOWAIT=0\n' "$HB_BOOT_ID" > "$WORKLOAD_CPU_SAMPLE_STATE"
HB_NOW_UNIX=116 hanni_workload_adaptive_reset game_session
[ ! -e "$WORKLOAD_CPU_SAMPLE_STATE" ] || { echo 'FAIL: workload reset retained a stale /proc/stat sample'; exit 1; }
[ "$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE")" = normal ] || { echo 'FAIL: workload reset did not clear boost state'; exit 1; }
echo 'PASS: Balance+ reset clears stale CPU deltas before a new workload session'
