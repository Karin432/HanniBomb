#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-whitelist-status.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export DATA_DIR="$TMP/data"
export HMC_WHITELIST="$DATA_DIR/memory_whitelist"
export HMC_PID_STATE="$DATA_DIR/memory_whitelist_applied.tsv"
mkdir -p "$DATA_DIR"
. "$ROOT/KernelSUModuleSource/integrations.sh"
ENABLE_MEMORY_WHITELIST=0
fail() { echo "FAIL: $*" >&2; exit 1; }

# Fresh installs do not have either optional file yet; status must stay quiet.
out=$(hanni_memory_whitelist_status 2>"$TMP/stderr") || fail 'status failed on fresh install'
[ ! -s "$TMP/stderr" ] || fail "fresh status emitted stderr: $(cat "$TMP/stderr")"
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_COUNT=0' || fail 'fresh whitelist count is not zero'
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_APPLIED_COUNT=0' || fail 'fresh applied count is not zero'
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_PACKAGES=' || fail 'fresh package list is not empty'
echo 'PASS: absent optional whitelist files produce clean zero/empty status'

# Each file is independently optional; partial state must also remain quiet.
printf 'com.example.alpha\ncom.example.beta\n' > "$HMC_WHITELIST"
out=$(hanni_memory_whitelist_status 2>"$TMP/stderr") || fail 'status failed with whitelist only'
[ ! -s "$TMP/stderr" ] || fail "whitelist-only status emitted stderr: $(cat "$TMP/stderr")"
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_COUNT=2' || fail 'whitelist count mismatch'
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_APPLIED_COUNT=0' || fail 'missing journal did not report zero'
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_PACKAGES=com.example.alpha,com.example.beta' || fail 'package list mismatch'
rm -f "$HMC_WHITELIST"
printf '123\tcom.example.alpha\t10000\t0\t-1000\n' > "$HMC_PID_STATE"
out=$(hanni_memory_whitelist_status 2>"$TMP/stderr") || fail 'status failed with journal only'
[ ! -s "$TMP/stderr" ] || fail "journal-only status emitted stderr: $(cat "$TMP/stderr")"
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_COUNT=0' || fail 'missing whitelist did not report zero'
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_APPLIED_COUNT=1' || fail 'applied journal count mismatch'
printf '%s\n' "$out" | grep -Fxq 'MEMORY_WHITELIST_PACKAGES=' || fail 'missing whitelist did not report empty package list'
echo 'PASS: partially created whitelist/journal state is handled without shell errors'
