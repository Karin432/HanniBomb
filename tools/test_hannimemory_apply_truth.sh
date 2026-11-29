#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-hmc-apply.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export DATA_DIR="$TMP/data" HMC_STATE="$TMP/data/memory_controller.state"
export HMC_PID_STATE="$TMP/data/memory_whitelist_applied.tsv" HMC_WHITELIST="$TMP/data/memory_whitelist"
export HMC_APPLY_REPORT="$TMP/data/memory_controller_apply.status"
mkdir -p "$DATA_DIR"
hanni_module_shutdown_requested(){ return 1; }
log(){ printf '%s\n' "$*" >> "$TMP/log"; }
load_config(){ ENABLE_MEMORY_CONTROLLER=1; ENABLE_MEMORY_WHITELIST=0; MEMORY_PROFILE=auto; }
domain_conflict_guard(){ return 0; }
select_profile(){ SELECTED_PROFILE=performance; }
_hmc_effective_profile(){ echo performance; }
_hmc_ram_tier(){ echo mid; }
_hmc_ram_mb(){ echo 4096; }
_hmc_detect_kernel(){ echo psi_lmkd; }
fail_control(){ return 1; }
cancel_control(){ return 2; }
skip_control(){ _hmc_apply_skip 'mock node not exposed'; return 0; }
. "$ROOT/KernelSUModuleSource/integrations.sh"
# integration definitions load into the test shell; override device probes afterwards.
hanni_module_shutdown_requested(){ return 1; }
log(){ printf '%s\n' "$*" >> "$TMP/log"; }
load_config(){ ENABLE_MEMORY_CONTROLLER=1; ENABLE_MEMORY_WHITELIST=0; MEMORY_PROFILE=auto; }
domain_conflict_guard(){ return 0; }
select_profile(){ SELECTED_PROFILE=performance; }
_hmc_effective_profile(){ echo performance; }
_hmc_ram_tier(){ echo mid; }
_hmc_ram_mb(){ echo 4096; }
_hmc_detect_kernel(){ echo psi_lmkd; }
fail(){ echo "FAIL: $*" >&2; exit 1; }

# A normal write failure must be captured as partial, not swallowed or mistaken for cancellation.
_hmc_apply_psi_props(){ _hmc_apply_soft_continue 'mock property write' fail_control; }
_hmc_apply_vm(){ return 0; }
_hmc_maybe_reinit_lmkd(){ return 0; }
_hmc_apply_zram_algorithm(){ return 0; }
out=$(hanni_memory_controller_apply 2>&1) && rc=0 || rc=$?
[ "$rc" -eq 1 ] || fail "expected partial rc=1, got $rc: $out"
printf '%s\n' "$out" | grep -Fq 'MEMORY_CONTROLLER_APPLY_STATUS=partial' || fail 'partial status missing'
printf '%s\n' "$out" | grep -Fq 'MEMORY_CONTROLLER_APPLY_FAILURES=1' || fail 'one failed optional operation not counted'
grep -Fxq 'STATUS=partial' "$HMC_APPLY_REPORT" || fail 'partial report not persisted'
echo 'PASS: HanniMemory aggregates and reports a real partial failure'

# Unsupported controls are skipped without disabling other HanniMemory domains.
_hmc_apply_psi_props(){ _hmc_apply_soft_continue 'mock absent node' skip_control; }
_hmc_maybe_reinit_lmkd(){ _hmc_apply_skip 'mock LMKD service unavailable'; return 0; }
_hmc_apply_vm(){ _hmc_apply_skip 'mock VM nodes unavailable'; return 0; }
_hmc_apply_zram_algorithm(){ _hmc_apply_skip 'mock ZRAM ABI unavailable'; return 0; }
out=$(hanni_memory_controller_apply 2>&1) && rc=0 || rc=$?
[ "$rc" -eq 1 ] || fail "expected unsupported rc=1, got $rc: $out"
printf '%s\n' "$out" | grep -Fq 'MEMORY_CONTROLLER_APPLY_STATUS=unsupported' || fail 'unsupported status missing'
printf '%s\n' "$out" | grep -Fq 'MEMORY_CONTROLLER_APPLY_SKIPPED=' || fail 'skipped count missing'
echo 'PASS: unavailable optional kernel interfaces are reported as skipped/unsupported'

# Module shutdown cancellation remains distinct and leaves recovery state intact.
_hmc_apply_psi_props(){ _hmc_apply_soft_continue 'mock cancel' cancel_control || return 2; }
out=$(hanni_memory_controller_apply 2>&1) && rc=0 || rc=$?
[ "$rc" -eq 2 ] || fail "expected cancellation rc=2, got $rc: $out"
printf '%s\n' "$out" | grep -Fq 'MEMORY_CONTROLLER_APPLY_STATUS=cancelled' || fail 'cancelled status missing'
echo 'PASS: HanniMemory cancellation is distinct from failure'

# Conflict remains explicit and never attempts writes.
domain_conflict_guard(){ return 1; }
out=$(hanni_memory_controller_apply 2>&1) && rc=0 || rc=$?
[ "$rc" -eq 3 ] || fail "expected conflict rc=3, got $rc: $out"
printf '%s\n' "$out" | grep -Fq 'MEMORY_CONTROLLER_APPLY_STATUS=blocked_conflict' || fail 'conflict status missing'
echo 'PASS: HanniMemory conflict guard reports blocked state'
