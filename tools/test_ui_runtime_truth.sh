#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UI="$ROOT/AndroidProject/app/src/main/assets/appui/index.html"
COMMON="$ROOT/KernelSUModuleSource/common.sh"
fail(){ echo "FAIL: $*" >&2; exit 1; }
for status in disabled observe_only game_session_observe_only no_distinct_performance_governor not_applied preflight_failed partial failed cancelled restore_pending external_owner_change write_failed_rollback_attempted battery_fallback_to_balance unsupported applied_with_skips; do
  grep -Fq "$status" "$UI" || fail "UI runtime status parser does not recognize $status"
done
grep -Fq 'PROFILE_CPU_APPLY_STATUS=command_completed; inspect CPU_APPLY_STATUS' "$COMMON" || fail 'CPU selection vs hardware status not separated'
grep -Fq 'PROFILE_MEMORY_APPLY_STATUS=$_profile_memory_status' "$COMMON" || fail 'memory result not returned in profile detail'
# Inspect only the governor-application function. Capability scanners elsewhere may
# mention min/max frequency nodes for read-only discovery; they are not writes.
governor_fn=$(sed -n '/^apply_governor_profile() {/,/^}/p' "$COMMON")
[ -n "$governor_fn" ] || fail 'governor application function is missing'
if printf '%s\n' "$governor_fn" | grep -Eq '(echo|printf|tee).*scaling_(min|max)_freq|scaling_(min|max)_freq.*(>|tee)'; then fail 'unexpected explicit CPU frequency cap writes detected'; fi
echo 'PASS: UI distinguishes selected preferences from actual hardware/runtime application'
echo 'PASS: CPU governor path does not set min/max CPU frequency limits'
