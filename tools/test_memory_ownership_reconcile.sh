#!/bin/sh
# Deterministic test for baseline-aware HanniMemory ownership reconciliation.
set -eu
ROOT=${0%/*}/..
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hanni-memory-owner.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM
export HANNIBOMB_TEST_MODE=1
export HB_PROC_ROOT="$TMP/proc"
export DATA_DIR="$TMP/data"
export HMC_STATE="$DATA_DIR/memory_controller.state"
mkdir -p "$HB_PROC_ROOT/sys/vm" "$DATA_DIR" "$TMP/bin" "$TMP/props"
: > "$HMC_STATE"

hanni_module_shutdown_requested() { return 1; }
log() { printf '%s\n' "$*" >> "$TMP/test.log"; }
getprop() { cat "$TMP/props/$1" 2>/dev/null || :; }
cat > "$TMP/bin/resetprop" <<'RP'
#!/bin/sh
printf '%s' "$2" > "$HANNI_TEST_PROP_DIR/$1"
RP
chmod 755 "$TMP/bin/resetprop"
export PATH="$TMP/bin:$PATH"
export HANNI_TEST_PROP_DIR="$TMP/props"
. "$ROOT/KernelSUModuleSource/integrations.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
assert_file_value() { got=$(cat "$1"); [ "$got" = "$2" ] || fail "$1 expected=$2 got=$got"; }
assert_state_row() {
  awk -F '\t' -v t="$1" -v k="$2" -v o="$3" -v a="$4" \
    '$1==t && $2==k && $3==o && $4==a {found=1} END {exit !found}' "$HMC_STATE" || fail "journal row mismatch: $1 $2 $3 $4"
}

# A platform reset to the exact captured original is safe to reacquire.
printf '60' > "$HB_PROC_ROOT/sys/vm/swappiness"
printf 'NODE\t/proc/sys/vm/swappiness\t60\t120\n' > "$HMC_STATE"
_hmc_apply_node /proc/sys/vm/swappiness 130 || fail 'baseline node reacquisition returned failure'
assert_file_value "$HB_PROC_ROOT/sys/vm/swappiness" 130
grep -F 'NODE	/proc/sys/vm/swappiness	60	130' "$HMC_STATE" >/dev/null || fail 'node applied journal not refreshed'
echo 'PASS: baseline-restored VM node is safely reacquired'

# A value different from both last-applied and original is external ownership.
printf '90' > "$HB_PROC_ROOT/sys/vm/swappiness"
if _hmc_apply_node /proc/sys/vm/swappiness 140; then fail 'external node edit was overwritten'; fi
assert_file_value "$HB_PROC_ROOT/sys/vm/swappiness" 90
grep -F 'NODE	/proc/sys/vm/swappiness	60	__EXTERNAL__' "$HMC_STATE" >/dev/null || fail 'external node owner was not journaled'
if _hmc_apply_node /proc/sys/vm/swappiness 140; then fail 'external node owner was not preserved on repeat'; fi
assert_file_value "$HB_PROC_ROOT/sys/vm/swappiness" 90
[ "$(grep -c 'ownership surrendered to external writer' "$TMP/test.log")" -eq 1 ] || fail 'external ownership log was not de-duplicated'
echo 'PASS: third-party VM node edits are preserved and logged once'

# Returning to the original baseline permits a later safe reacquisition.
printf '60' > "$HB_PROC_ROOT/sys/vm/swappiness"
_hmc_apply_node /proc/sys/vm/swappiness 140 || fail 'baseline-return node reacquisition failed'
assert_file_value "$HB_PROC_ROOT/sys/vm/swappiness" 140
echo 'PASS: external-owned node can be reacquired only after returning to baseline'

# Same rules apply to Android properties, including the recorded original value.
printf '70' > "$TMP/props/ro.lmk.psi_partial_stall_ms"
printf 'PROP\tro.lmk.psi_partial_stall_ms\t70\t90\n' > "$HMC_STATE"
_hmc_apply_prop ro.lmk.psi_partial_stall_ms 100 || fail 'baseline property reacquisition failed'
assert_file_value "$TMP/props/ro.lmk.psi_partial_stall_ms" 100
assert_state_row PROP ro.lmk.psi_partial_stall_ms 70 100
echo 'PASS: baseline-restored LMKD property is safely reacquired'

printf '75' > "$TMP/props/ro.lmk.psi_partial_stall_ms"
if _hmc_apply_prop ro.lmk.psi_partial_stall_ms 110; then fail 'external property edit was overwritten'; fi
assert_file_value "$TMP/props/ro.lmk.psi_partial_stall_ms" 75
assert_state_row PROP ro.lmk.psi_partial_stall_ms 70 __EXTERNAL__
if _hmc_apply_prop ro.lmk.psi_partial_stall_ms 110; then fail 'external property owner not preserved'; fi
assert_file_value "$TMP/props/ro.lmk.psi_partial_stall_ms" 75
printf '70' > "$TMP/props/ro.lmk.psi_partial_stall_ms"
_hmc_apply_prop ro.lmk.psi_partial_stall_ms 110 || fail 'property baseline reacquisition failed'
assert_file_value "$TMP/props/ro.lmk.psi_partial_stall_ms" 110
echo 'PASS: LMKD external property edits are preserved; baseline restore permits reacquisition'

echo 'PASS: HanniMemory ownership reconciliation tests complete'
