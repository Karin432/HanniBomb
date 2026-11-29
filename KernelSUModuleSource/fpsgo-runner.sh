#!/system/bin/sh
# Build180: legacy FPSGO recovery-only worker. Never launches a native FPS engine.
umask 077
MODDIR=${0%/*}
export MODDIR HANNIBOMB_MODDIR="$MODDIR"
DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
export HANNIBOMB_DATA_DIR="$DATA_DIR"
STATE="$DATA_DIR/kamigo_fpsgo"
PIDFILE="$STATE/runner.pid"
runner_shutdown_requested() {
  [ ! -d "$MODDIR" ] || [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]
}
runner_shutdown_requested && exit 0
mkdir -p "$STATE" 2>/dev/null || exit 1
runner_shutdown_requested && exit 0
LOCK_DIR="$STATE/runner.lock"
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  oldpid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
  case "$oldpid" in *[!0-9]*|'') oldpid= ;; esac
  if [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null; then
    oldcmd=$(tr '\000' ' ' < "/proc/$oldpid/cmdline" 2>/dev/null)
    case "$oldcmd" in *"$MODDIR/fpsgo-runner.sh"*) exit 0 ;; esac
    # A live but unclassified owner is not a stale lock; do not steal it.
    exit 0
  fi
  [ -z "$oldpid" ] || [ ! -e "/proc/$oldpid" ] || exit 0
  rm -rf "$LOCK_DIR" 2>/dev/null
  mkdir "$LOCK_DIR" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "$LOCK_DIR/pid" 2>/dev/null
printf '%s\n' "$$" > "$PIDFILE.tmp" 2>/dev/null && mv "$PIDFILE.tmp" "$PIDFILE" 2>/dev/null
cleanup_runner() {
  _runner_owner=$(cat "$PIDFILE" 2>/dev/null)
  [ "$_runner_owner" = "$$" ] && rm -f "$PIDFILE" 2>/dev/null || :
  _runner_lock_owner=$(cat "$LOCK_DIR/pid" 2>/dev/null)
  if [ "$_runner_lock_owner" = "$$" ]; then
    rm -f "$LOCK_DIR/pid" 2>/dev/null || :
    rmdir "$LOCK_DIR" 2>/dev/null || :
  fi
}
trap cleanup_runner EXIT
trap 'cleanup_runner; exit 0' HUP INT TERM
. "$MODDIR/common.sh"
recover_rc=0
runner_shutdown_requested && exit 0
kamigo_unseal >> "$DATA_DIR/fpsgo_legacy_unseal.log" 2>&1 || recover_rc=1
runner_shutdown_requested && exit 0
fpsgo_legacy_restore >> "$DATA_DIR/fpsgo_legacy_restore.log" 2>&1 || recover_rc=1
if [ "$recover_rc" = 0 ]; then
  kamigo_write_boot_status native_backend_removed
  log "Build180 recovery worker finished: legacy mount seals and boost_ta journal reconciled; native FPSGO engine is not present"
  exit 0
fi
kamigo_write_boot_status legacy_recovery_pending
log "Build180 recovery worker: one or more legacy recovery journals remain pending; native FPSGO engine is not present"
exit 1
