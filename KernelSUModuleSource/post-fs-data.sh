#!/system/bin/sh
umask 077
# HanniBomb Boot Stability Monitor + bounded legacy FPSGo recovery worker.
MODDIR=${0%/*}
DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
CONFIG="$DATA_DIR/config.conf"
POSTFS_PID="$DATA_DIR/post-fs-data.pid"
PENDING="$DATA_DIR/boot_guard.pending"
REACHED="$DATA_DIR/boot_guard.reached"
FAILURES="$DATA_DIR/boot_guard.failures"
STATUS="$DATA_DIR/boot_guard.status"
module_shutdown_requested() {
  [ ! -d "$MODDIR" ] || [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]
}
module_shutdown_requested && exit 0
mkdir -p "$DATA_DIR" 2>/dev/null || exit 0
chmod 700 "$DATA_DIR" 2>/dev/null || :
module_shutdown_requested && exit 0
if ! printf '%s\n' "$$" > "$POSTFS_PID.tmp" 2>/dev/null ||
   ! chmod 600 "$POSTFS_PID.tmp" 2>/dev/null ||
   ! mv -f "$POSTFS_PID.tmp" "$POSTFS_PID" 2>/dev/null; then
  rm -f "$POSTFS_PID.tmp"
  exit 0
fi
postfs_cleanup() {
  _postfs_owner=$(cat "$POSTFS_PID" 2>/dev/null)
  [ "$_postfs_owner" = "$$" ] && rm -f "$POSTFS_PID"
}
trap postfs_cleanup EXIT
trap 'postfs_cleanup; exit 0' HUP INT TERM
module_shutdown_requested && exit 0
[ -f "$CONFIG" ] || cp "$MODDIR/config.conf" "$CONFIG" 2>/dev/null
module_shutdown_requested && exit 0
get_cfg() { awk -F= -v k="$1" '$1==k {v=$2} END {print v}' "$CONFIG" 2>/dev/null; }
enabled=$(get_cfg ENABLE_BOOT_GUARD)
case "$enabled" in
  0)
    rm -f "$PENDING"
    printf 'disabled\n' > "$STATUS"
    # Do not exit: a legacy FPSGo recovery journal may still need the early root mount namespace.
    ;;
  ''|1)
    max_failures=$(get_cfg BOOT_GUARD_MAX_FAILURES)
    case "$max_failures" in 1|2|3) ;; *) max_failures=2 ;; esac
    failures=$(cat "$FAILURES" 2>/dev/null); case "$failures" in ''|*[!0-9]*) failures=0 ;; esac
    if [ -f "$PENDING" ]; then
      failures=$((failures + 1))
      reported_failures=$failures
      printf '%s\n' "$failures" > "$FAILURES.tmp" 2>/dev/null && mv "$FAILURES.tmp" "$FAILURES" 2>/dev/null
      if [ "$failures" -ge "$max_failures" ]; then
        # Diagnostic-only boot guard: never create KernelSU's module-wide disable
        # marker and never suspend unrelated Hanni features. Manual recovery remains
        # under the user's control. Record the warning and continue with the short
        # early-boot worker only.
        printf 'warning_after_%s_incomplete_boots\n' "$failures" > "$STATUS.tmp" 2>/dev/null && mv "$STATUS.tmp" "$STATUS" 2>/dev/null || :
        printf '[%s] HanniBomb boot guard warning: %s consecutive incomplete boots; module remains enabled by design.\n' "$(date '+%F %T' 2>/dev/null)" "$failures" >> "$DATA_DIR/boot_guard.log"
        failures=0
        printf '0\n' > "$FAILURES.tmp" 2>/dev/null && mv "$FAILURES.tmp" "$FAILURES" 2>/dev/null || :
      fi
    else
      reported_failures=0
      failures=0
      printf '0\n' > "$FAILURES.tmp" 2>/dev/null && mv "$FAILURES.tmp" "$FAILURES" 2>/dev/null
    fi
    # A legacy REACHED marker from v1.2.3 is intentionally ignored. A boot only
    # counts as successful after service.sh completes the stability window.
    rm -f "$REACHED"
    printf 'pending\n' > "$PENDING.tmp" 2>/dev/null && mv "$PENDING.tmp" "$PENDING" 2>/dev/null
    printf 'attempting\n' > "$STATUS.tmp" 2>/dev/null && mv "$STATUS.tmp" "$STATUS" 2>/dev/null
    printf '[%s] HanniBomb boot attempt armed; prior incomplete boots=%s/%s\n' "$(date '+%F %T' 2>/dev/null)" "$reported_failures" "$max_failures" >> "$DATA_DIR/boot_guard.log"
    ;;
  *)
    printf 'invalid_config_fail_closed\n' > "$STATUS"
    exit 0
    ;;
esac
module_shutdown_requested && exit 0
# post-fs-data is a blocking KernelSU stage. Keep it short: queue the recovery/FPS
# recovery worker here so it inherits PID 1's mount namespace, but do not source the native engine,
# restore old journals, or wait for a binary in this hook.
FPS_STATE="$DATA_DIR/kamigo_fpsgo"
mkdir -p "$FPS_STATE" 2>/dev/null || exit 0
legacy_journal="$DATA_DIR/fpsgo_boost_ta_backup.tsv"
legacy_seals="$FPS_STATE/seals.manifest"
if [ -s "$legacy_journal" ] || [ -s "$legacy_seals" ]; then
  module_shutdown_requested && exit 0
  printf 'queued_legacy_recovery_only\n' > "$FPS_STATE/boot.status.tmp" 2>/dev/null && mv "$FPS_STATE/boot.status.tmp" "$FPS_STATE/boot.status" 2>/dev/null || :
  module_shutdown_requested && exit 0
  sh "$MODDIR/fpsgo-runner.sh" </dev/null >> "$DATA_DIR/kamigo_boot.log" 2>&1 &
  worker_pid=$!
  module_shutdown_requested && { kill -TERM "$worker_pid" 2>/dev/null || :; exit 0; }
  printf '%s\n' "$worker_pid" > "$FPS_STATE/queued.pid.tmp" 2>/dev/null && mv "$FPS_STATE/queued.pid.tmp" "$FPS_STATE/queued.pid" 2>/dev/null || :
  printf '[%s] Legacy FPSGo recovery-only worker queued in PID 1 mount namespace (pid=%s); no native engine launch.\n' "$(date '+%F %T' 2>/dev/null)" "$worker_pid" >> "$DATA_DIR/kamigo_boot.log"
else
  printf 'native_backend_removed\n' > "$FPS_STATE/boot.status.tmp" 2>/dev/null && mv "$FPS_STATE/boot.status.tmp" "$FPS_STATE/boot.status" 2>/dev/null || :
fi
exit 0
