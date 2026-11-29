#!/system/bin/sh
# HanniBomb root runtime supervisor.
# Keeps the authoritative Shell Engine watcher independent from the Manager
# Activity and Recents task. It only restarts a missing/dead watcher; it never
# writes tuning nodes, kills unrelated processes, or bypasses Android safety.
umask 077
MODDIR=${0%/*}
WATCHER_SCRIPT="$MODDIR/watcher.sh"

if [ "${HANNIBOMB_RUNTIME_TEST_MODE:-0}" = 1 ]; then
  DATA_DIR=${HANNIBOMB_RUNTIME_TEST_DATA_DIR:?test data directory is required}
  SYSTEM_SHELL=${HANNIBOMB_RUNTIME_TEST_SHELL:-/bin/sh}
  POLL_SECONDS=${HANNIBOMB_RUNTIME_TEST_POLL_SECONDS:-1}
else
  DATA_DIR=/data/adb/hannibomb
  SYSTEM_SHELL=/system/bin/sh
  POLL_SECONDS=5
fi
SUPERVISOR_PID_FILE="$DATA_DIR/runtime-supervisor.pid"
SUPERVISOR_LOCK="$DATA_DIR/runtime-supervisor.lock"
LAST_LAUNCH_FILE="$DATA_DIR/watcher.supervisor.last_launch"
SUPERVISOR_LOG="$DATA_DIR/runtime-supervisor.log"
HANNIBOMB_DATA_DIR="$DATA_DIR"
export HANNIBOMB_DATA_DIR

shutdown_requested() {
  [ ! -d "$MODDIR" ] || [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] ||
    [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]
}

process_matches_script() {
  _rsm_pid=$1
  _rsm_script=$2
  case "$_rsm_pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$_rsm_pid" 2>/dev/null || return 1
  [ -r "/proc/$_rsm_pid/cmdline" ] || return 1
  _rsm_state=$(awk '{print $3}' "/proc/$_rsm_pid/stat" 2>/dev/null)
  [ "$_rsm_state" != Z ] || return 1
  set -- $(tr '\000' '\n' 2>/dev/null < "/proc/$_rsm_pid/cmdline")
  case "$#" in
    1) [ "$1" = "$_rsm_script" ] ;;
    2)
      case "$1" in sh|/system/bin/sh|/bin/sh|/system/bin/mksh) [ "$2" = "$_rsm_script" ] ;; *) return 1 ;; esac
      ;;
    *) return 1 ;;
  esac
}

cleanup_supervisor() {
  _rsm_owner=$(cat "$SUPERVISOR_PID_FILE" 2>/dev/null)
  [ "$_rsm_owner" = "$$" ] && rm -f "$SUPERVISOR_PID_FILE"
  _rsm_lock_owner=$(cat "$SUPERVISOR_LOCK/pid" 2>/dev/null)
  if [ "$_rsm_lock_owner" = "$$" ]; then rm -rf "$SUPERVISOR_LOCK" 2>/dev/null || :; fi
}

[ -f "$WATCHER_SCRIPT" ] && [ ! -L "$WATCHER_SCRIPT" ] || exit 0
shutdown_requested && exit 0
mkdir -p "$DATA_DIR" 2>/dev/null || exit 0
chmod 700 "$DATA_DIR" 2>/dev/null || :

if ! mkdir "$SUPERVISOR_LOCK" 2>/dev/null; then
  _rsm_owner=$(cat "$SUPERVISOR_LOCK/pid" 2>/dev/null)
  case "$_rsm_owner" in ''|*[!0-9]*) _rsm_owner= ;; esac
  _rsm_wait=0
  while [ -z "$_rsm_owner" ] && [ "$_rsm_wait" -lt 10 ]; do
    sleep 0.1
    _rsm_owner=$(cat "$SUPERVISOR_LOCK/pid" 2>/dev/null)
    case "$_rsm_owner" in ''|*[!0-9]*) _rsm_owner= ;; esac
    _rsm_wait=$((_rsm_wait + 1))
  done
  if [ -n "$_rsm_owner" ] && process_matches_script "$_rsm_owner" "$0"; then exit 0; fi
  _rsm_stale="$SUPERVISOR_LOCK.stale.$$"
  mv "$SUPERVISOR_LOCK" "$_rsm_stale" 2>/dev/null || exit 0
  rm -rf "$_rsm_stale" 2>/dev/null || :
  mkdir "$SUPERVISOR_LOCK" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "$SUPERVISOR_LOCK/pid" 2>/dev/null || { rmdir "$SUPERVISOR_LOCK" 2>/dev/null || :; exit 0; }
if ! printf '%s\n' "$$" > "$SUPERVISOR_PID_FILE.tmp.$$" 2>/dev/null ||
   ! chmod 600 "$SUPERVISOR_PID_FILE.tmp.$$" 2>/dev/null ||
   ! mv -f "$SUPERVISOR_PID_FILE.tmp.$$" "$SUPERVISOR_PID_FILE" 2>/dev/null; then
  rm -f "$SUPERVISOR_PID_FILE.tmp.$$"
  cleanup_supervisor
  exit 0
fi
trap cleanup_supervisor EXIT
trap 'cleanup_supervisor; exit 0' HUP INT TERM

log_supervisor() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$SUPERVISOR_LOG" 2>/dev/null || :
}

watcher_is_alive() {
  [ -f "$DATA_DIR/watcher.pid" ] && [ ! -L "$DATA_DIR/watcher.pid" ] || return 1
  _rsm_wpid=$(cat "$DATA_DIR/watcher.pid" 2>/dev/null)
  process_matches_script "$_rsm_wpid" "$WATCHER_SCRIPT"
}

launch_watcher_if_needed() {
  shutdown_requested && return 0
  watcher_is_alive && return 0
  [ -f "$WATCHER_SCRIPT" ] && [ ! -L "$WATCHER_SCRIPT" ] || return 0
  _rsm_now=$(date +%s 2>/dev/null)
  case "$_rsm_now" in ''|*[!0-9]*) _rsm_now=0 ;; esac
  _rsm_last=$(cat "$LAST_LAUNCH_FILE" 2>/dev/null)
  case "$_rsm_last" in ''|*[!0-9]*) _rsm_last=0 ;; esac
  if [ "$_rsm_now" -gt 0 ] && [ "$_rsm_now" -ge "$_rsm_last" ] &&
     [ $((_rsm_now - _rsm_last)) -lt 2 ] 2>/dev/null; then return 0; fi
  _rsm_tmp="$LAST_LAUNCH_FILE.tmp.$$"
  if ! printf '%s\n' "$_rsm_now" > "$_rsm_tmp" 2>/dev/null ||
     ! chmod 600 "$_rsm_tmp" 2>/dev/null ||
     ! mv -f "$_rsm_tmp" "$LAST_LAUNCH_FILE" 2>/dev/null; then
    rm -f "$_rsm_tmp" 2>/dev/null
    return 1
  fi
  if command -v nohup >/dev/null 2>&1; then
    nohup "$SYSTEM_SHELL" "$WATCHER_SCRIPT" </dev/null >> "$SUPERVISOR_LOG" 2>&1 &
  else
    "$SYSTEM_SHELL" "$WATCHER_SCRIPT" </dev/null >> "$SUPERVISOR_LOG" 2>&1 &
  fi
  log_supervisor "watcher restart requested pid=$! after missing/dead process"
}

log_supervisor "root runtime supervisor started pid=$$; watcher checks are independent of Manager Activity/Recents"
while :; do
  shutdown_requested && break
  launch_watcher_if_needed || log_supervisor "watcher restart request failed; will retry"
  sleep "$POLL_SECONDS"
done
log_supervisor "root runtime supervisor stopping because module is disabled or removed"
exit 0
