#!/system/bin/sh
# Hanni Core supervisor. The shipped configuration is shadow-only; the existing
# Shell Engine remains authoritative. No work is performed in post-fs-data.
umask 077
case "$0" in */*) MODDIR=${0%/*} ;; *) MODDIR=${HANNIBOMB_MODDIR:-${MODDIR:-.}} ;; esac
DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
CONFIG="$DATA_DIR/config.conf"
STATE_DIR="$DATA_DIR/core"
LEGACY_BIN="$MODDIR/bin/hanni-core"
NEXT_BIN="$MODDIR/bin/hanni-core-next"
BIN="$NEXT_BIN"
EXPECTED_VERSION="hanni-core/0.5.0-next"
CORE_SELECTED=next
CORE_SELECTED_FILE="$STATE_DIR/core.selected"
LOG="$DATA_DIR/core-supervisor.log"
LOCK="$STATE_DIR/supervisor.lock"
SUP_PID="$STATE_DIR/supervisor.pid"
CHILD_PID="$STATE_DIR/core.pid"
WATCHER_HEARTBEAT="$DATA_DIR/watcher.heartbeat"
WATCHER_PID_FILE="$DATA_DIR/watcher.pid"
STATUS="$STATE_DIR/core.status"
shutdown_requested() {
  [ ! -d "$MODDIR" ] || [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]
}
# A hook that starts after uninstall has begun must not recreate private state
# or chmod binaries under a module directory that is being removed.
shutdown_requested && exit 0
mkdir -p "$STATE_DIR" 2>/dev/null || exit 0
chmod 700 "$DATA_DIR" "$STATE_DIR" 2>/dev/null || :
# Repair only shipped Core executables before validation; no system tuning is touched.
[ -f "$NEXT_BIN" ] && chmod 0755 "$NEXT_BIN" 2>/dev/null || :

cfg() { awk -F= -v k="$1" '$1==k {v=$2} END {print v}' "$CONFIG" 2>/dev/null; }
validate_next_event_state() {
  _event_file="$STATE_DIR/event.state"
  [ -e "$_event_file" ] || [ -L "$_event_file" ] || return 0
  [ -f "$_event_file" ] && [ ! -L "$_event_file" ] || return 1
  _event_bytes=$(wc -c < "$_event_file" 2>/dev/null | tr -d ' ')
  case "$_event_bytes" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_event_bytes" -le 65536 ] 2>/dev/null || return 1
  awk -F= '
    /^[[:space:]]*$/ { next }
    /^[A-Z0-9_]+=/ { }
    !/^[A-Z0-9_]+=/ { bad=1; next }
    $1 ~ /^(EVENT_COUNT|LAST_EVENT_UNIX|ACTIVE_GAME_UNIX|THERMAL_GUARD_UNIX|BOOT_READY)$/ && $2 !~ /^[0-9]*$/ { bad=1 }
    END { exit bad ? 1 : 0 }
  ' "$_event_file"
}
watcher_heartbeat_state() {
  _wh_ts=$(sed -n 's/^TIMESTAMP=//p' "$WATCHER_HEARTBEAT" 2>/dev/null | head -n 1)
  _wh_boot=$(sed -n 's/^BOOT_ID=//p' "$WATCHER_HEARTBEAT" 2>/dev/null | head -n 1)
  _wh_pid=$(sed -n 's/^PID=//p' "$WATCHER_HEARTBEAT" 2>/dev/null | head -n 1)
  _wh_now=$(date +%s 2>/dev/null)
  _wh_boot_now=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  _wh_pid_live=$(cat "$WATCHER_PID_FILE" 2>/dev/null)
  [ -n "$_wh_ts" ] && [ -n "$_wh_pid" ] || { printf 'missing\n'; return 0; }
  case "$_wh_ts" in *[!0-9]*) printf 'invalid_timestamp\n'; return 0 ;; esac
  case "$_wh_pid" in *[!0-9]*) printf 'invalid_pid\n'; return 0 ;; esac
  [ "$_wh_pid" = "$_wh_pid_live" ] || { printf 'pid_mismatch\n'; return 0; }
  [ "$_wh_boot" = "$_wh_boot_now" ] || { printf 'boot_mismatch\n'; return 0; }
  case "$_wh_now" in ''|*[!0-9]*) printf 'clock_unknown\n'; return 0 ;; esac
  [ "$_wh_ts" -le "$_wh_now" ] 2>/dev/null || { printf 'clock_invalid\n'; return 0; }
  kill -0 "$_wh_pid" 2>/dev/null || { printf 'process_dead\n'; return 0; }
  _wh_cmd=$(tr '\000' ' ' < "/proc/$_wh_pid/cmdline" 2>/dev/null)
  case "$_wh_cmd" in *"$MODDIR/watcher.sh"*) ;; *) printf 'identity_mismatch\n'; return 0 ;; esac
  _wh_age=$((_wh_now - _wh_ts))
  if [ "$_wh_age" -le 120 ]; then printf 'fresh:%s\n' "$_wh_age"
  else printf 'stale:%s\n' "$_wh_age"; fi
  return 0
}

write_status() {
  status=$1 detail=$2
  tmp="$STATUS.tmp.$$"
  {
    printf 'CORE_STATUS=%s\n' "$status"
    printf 'CORE_DETAIL=%s\n' "$detail"
    printf 'CORE_MODE=shadow\n'
    printf 'CORE_SUPERVISOR_PID=%s\n' "$$"
    printf 'CORE_WATCHER_HEARTBEAT=%s\n' "$(watcher_heartbeat_state 2>/dev/null || echo unavailable)"
    printf 'CORE_UPDATED_UNIX=%s\n' "$(date +%s 2>/dev/null || echo 0)"
  } > "$tmp" 2>/dev/null && mv "$tmp" "$STATUS" 2>/dev/null || rm -f "$tmp"
}
log() { printf '[%s] %s\n' "$(date '+%F %T' 2>/dev/null)" "$*" >> "$LOG"; }

# Honor markers even when service.sh launched the supervisor before the marker appeared.
if shutdown_requested; then
  write_status disabled_by_marker "Module disable/remove marker detected before Core startup"
  exit 0
fi

# The Core's built-in 180-second game TTL is checked during journal loading.
# Sensor sampling is deliberately paused while a game owns the foreground; the
# Shell Engine/thermal guard already owns faster thermal safety checks then.
core_game_context_active() {
  [ -r "$STATE_DIR/event.state" ] || return 1
  _cgc_game=$(awk -F= '$1=="ACTIVE_GAME" {print substr($0,index($0,"=")+1); exit}' "$STATE_DIR/event.state" 2>/dev/null)
  case "$_cgc_game" in ''|none|unknown|null) return 1 ;; *) return 0 ;; esac
}
# While Core is running, supervise the durable heartbeat and issue GAME_END if
# the watcher has stopped refreshing it. This is a read-only shadow context.
expire_stale_game_context() {
  event_file="$STATE_DIR/event.state"
  [ -r "$event_file" ] || return 0
  event_game=$(awk -F= '$1=="ACTIVE_GAME" {print substr($0,index($0,"=")+1); exit}' "$event_file" 2>/dev/null)
  # The Core persists "none" when no game is active. Treat sentinel values
  # as idle; otherwise the supervisor repeatedly sends GAME_END none and logs
  # a false stale-context recovery every polling interval.
  case "$event_game" in
    ''|none|unknown|null) return 0 ;;
  esac
  event_time=$(awk -F= '$1=="ACTIVE_GAME_UNIX" {print $2; exit}' "$event_file" 2>/dev/null)
  event_boot=$(awk -F= '$1=="BOOT_ID" {print $2; exit}' "$event_file" 2>/dev/null)
  current_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  now=$(date +%s 2>/dev/null)
  case "$now" in ''|*[!0-9]*) return 0 ;; esac
  stale=0
  case "$event_time" in ''|*[!0-9]*) stale=1 ;; *)
    [ "$event_time" -gt 0 ] 2>/dev/null || stale=1
    [ "$event_time" -le "$now" ] 2>/dev/null || stale=1
    if [ "$stale" = 0 ] && [ $((now - event_time)) -gt 180 ]; then stale=1; fi
    ;;
  esac
  [ "$event_boot" = "$current_boot" ] || stale=1
  # A named game context can also be cleared after a full 180-second loss of
  # the independent watcher heartbeat. Missing/old heartbeat during an upgrade
  # falls back to the event timestamp above; idle/none is always exempt.
  watcher_hb=$(watcher_heartbeat_state 2>/dev/null || echo unavailable)
  case "$watcher_hb" in stale:*)
    watcher_age=${watcher_hb#stale:}
    case "$watcher_age" in ''|*[!0-9]*) ;; *) [ "$watcher_age" -gt 180 ] && stale=1 ;; esac ;;
  esac
  [ "$stale" = 1 ] || return 0

  # Re-read immediately before clearing to avoid racing a fresh GAME_START heartbeat.
  check_game=$(awk -F= '$1=="ACTIVE_GAME" {print substr($0,index($0,"=")+1); exit}' "$event_file" 2>/dev/null)
  check_time=$(awk -F= '$1=="ACTIVE_GAME_UNIX" {print $2; exit}' "$event_file" 2>/dev/null)
  [ "$check_game" = "$event_game" ] && [ "$check_time" = "$event_time" ] || return 0
  # Supply the stale package name: Core only clears GAME_END when it still
  # matches the current active package, avoiding deletion of a newer GAME_START.
  if "$BIN" --event GAME_END --value "$event_game" --state-dir "$STATE_DIR" >/dev/null 2>&1; then
    stale_age=unknown
    case "$event_time" in ''|*[!0-9]*) ;; *) stale_age=$((now - event_time)) ;; esac
    log "expired stale Core game context (game=$event_game event_age=$stale_age watcher=$watcher_hb)"
  fi
}

# Recover Core processes orphaned by SIGKILL/crash of their supervisor.
# PID files are hints only. Classify against BOTH packaged executables so a
# CoreNext process still initializing cannot be mistaken for a foreign PID
# merely because the current selection variable points at Legacy Core.
stale_core_running() {
  spid=$1
  case "$spid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$spid" 2>/dev/null || return 1
  spstate=$(sed 's/^.*) //' "/proc/$spid/stat" 2>/dev/null | awk '{print $1}')
  [ "$spstate" != Z ] && [ "$spstate" != X ]
}

stale_core_matches_binary() {
  spid=$1
  candidate_bin=$2
  case "$spid" in ''|*[!0-9]*) return 1 ;; esac
  [ -r "/proc/$spid/cmdline" ] || return 1
  scmd=$(tr '\000' '\n' < "/proc/$spid/cmdline" 2>/dev/null) || return 1
  # Exactly five argv entries: executable, --mode, shadow, --state-dir, path.
  sargc=$(printf '%s\n' "$scmd" | wc -l | tr -d ' ')
  [ "$sargc" = 5 ] || return 1
  [ "$(printf '%s\n' "$scmd" | sed -n '1p')" = "$candidate_bin" ] || return 1
  [ "$(printf '%s\n' "$scmd" | sed -n '2p')" = "--mode" ] || return 1
  [ "$(printf '%s\n' "$scmd" | sed -n '3p')" = "shadow" ] || return 1
  [ "$(printf '%s\n' "$scmd" | sed -n '4p')" = "--state-dir" ] || return 1
  [ "$(printf '%s\n' "$scmd" | sed -n '5p')" = "$STATE_DIR" ] || return 1
  sexe=$(readlink "/proc/$spid/exe" 2>/dev/null) || return 1
  case "$sexe" in "$candidate_bin"|"$candidate_bin (deleted)") return 0 ;; esac
  return 1
}

stale_core_matches() {
  stale_core_matches_binary "$1" "$BIN"
}

stale_core_identify() {
  STALE_CORE_BIN=
  STALE_CORE_VERSION=
  if stale_core_matches_binary "$1" "$NEXT_BIN"; then
    STALE_CORE_BIN=$NEXT_BIN
    STALE_CORE_VERSION=hanni-core/0.5.0-next
    return 0
  fi
  if stale_core_matches_binary "$1" "$LEGACY_BIN"; then
    STALE_CORE_BIN=$LEGACY_BIN
    STALE_CORE_VERSION=hanni-core/0.3.1-ai-adaptive
    return 0
  fi
  return 1
}

stale_core_starttime() {
  _sc_pid=$1
  case "$_sc_pid" in ''|*[!0-9]*) return 1 ;; esac
  [ -r "/proc/$_sc_pid/stat" ] || return 1
  # Strip the parenthesized comm field first; starttime is field 22, i.e. $20
  # after the remaining string begins at original field 3. This is stable even
  # when a process name contains spaces or parentheses.
  _sc_start=$(sed 's/^.*) //' "/proc/$_sc_pid/stat" 2>/dev/null | awk '{print $20}')
  case "$_sc_start" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$_sc_start"
}

stale_core_same_instance() {
  _sc_pid=$1 _sc_expected=$2
  stale_core_running "$_sc_pid" || return 1
  _sc_current=$(stale_core_starttime "$_sc_pid") || return 1
  [ "$_sc_current" = "$_sc_expected" ]
}

stop_validated_orphan_core() {
  orphan_pid=$1
  orphan_bin=$2
  orphan_version=$3
  stale_core_running "$orphan_pid" || return 0
  if ! stale_core_matches_binary "$orphan_pid" "$orphan_bin"; then
    if stale_core_running "$orphan_pid"; then
      log "orphan Core PID $orphan_pid identity mismatch before shutdown; refusing signal"
      return 1
    fi
    return 0
  fi
  orphan_starttime=$(stale_core_starttime "$orphan_pid") || {
    log "orphan Core PID $orphan_pid has no stable /proc start identity; refusing signal"
    return 1
  }
  if [ "$orphan_bin" = "$LEGACY_BIN" ]; then
    # The packaged legacy binary has no matching reproducible source in this
    # source bundle. Never execute it, even for PING/SHUTDOWN. Retire only the
    # exact already-running process after /proc argv + executable + starttime
    # have all been validated above.
    log "legacy Core PID $orphan_pid is quarantined; retiring only by verified /proc identity (legacy binary will not be executed)"
    orphan_wait=30
  else
    orphan_ping=$("$orphan_bin" --request PING --state-dir "$STATE_DIR" 2>/dev/null)
    if [ "$orphan_ping" = "PONG $orphan_version" ]; then
      log "orphan Core PID $orphan_pid identified as $orphan_version; requesting graceful SHUTDOWN"
      "$orphan_bin" --request SHUTDOWN --state-dir "$STATE_DIR" >/dev/null 2>&1 || :
    else
      log "orphan Core PID $orphan_pid is validated by /proc but socket is not ready/responding; proceeding with identity-checked TERM fallback"
    fi
    orphan_wait=0
  fi
  while [ "$orphan_wait" -lt 30 ] && stale_core_same_instance "$orphan_pid" "$orphan_starttime"; do
    if ! stale_core_matches_binary "$orphan_pid" "$orphan_bin"; then
      if stale_core_same_instance "$orphan_pid" "$orphan_starttime"; then
        log "orphan Core PID $orphan_pid identity changed without PID reuse during graceful wait; refusing further signal"
        return 1
      fi
      break
    fi
    sleep 0.1
    orphan_wait=$((orphan_wait + 1))
  done
  if stale_core_same_instance "$orphan_pid" "$orphan_starttime"; then
    if ! stale_core_matches_binary "$orphan_pid" "$orphan_bin"; then
      stale_core_same_instance "$orphan_pid" "$orphan_starttime" && return 1
    else
      log "orphan Core PID $orphan_pid did not exit after SHUTDOWN; sending identity-checked TERM"
      kill -TERM "$orphan_pid" 2>/dev/null || :
    fi
    orphan_wait=0
    while [ "$orphan_wait" -lt 20 ] && stale_core_same_instance "$orphan_pid" "$orphan_starttime"; do
      if ! stale_core_matches_binary "$orphan_pid" "$orphan_bin"; then
        stale_core_same_instance "$orphan_pid" "$orphan_starttime" && return 1
        break
      fi
      sleep 0.1
      orphan_wait=$((orphan_wait + 1))
    done
  fi
  if stale_core_same_instance "$orphan_pid" "$orphan_starttime"; then
    if ! stale_core_matches_binary "$orphan_pid" "$orphan_bin"; then
      stale_core_same_instance "$orphan_pid" "$orphan_starttime" && return 1
    else
      log "orphan Core PID $orphan_pid ignored TERM; sending final identity-checked KILL"
      kill -KILL "$orphan_pid" 2>/dev/null || :
    fi
    orphan_wait=0
    while [ "$orphan_wait" -lt 20 ] && stale_core_same_instance "$orphan_pid" "$orphan_starttime"; do
      sleep 0.1
      orphan_wait=$((orphan_wait + 1))
    done
  fi
  if stale_core_same_instance "$orphan_pid" "$orphan_starttime"; then
    log "orphan Core PID $orphan_pid remains alive; preserving PID marker and aborting duplicate launch"
    return 1
  fi
  # A changed starttime means the original Core exited and the numeric PID was
  # reused. Never signal the new process; the original owner is already gone.
  return 0
}

probe_core_socket() {
  # Only CoreNext is an executable client. The legacy binary is quarantined;
  # its existing process, if any, is discovered and retired by /proc identity.
  SOCKET_CORE_BIN=
  SOCKET_CORE_VERSION=
  [ -x "$NEXT_BIN" ] || return 1
  socket_response=$("$NEXT_BIN" --request PING --state-dir "$STATE_DIR" 2>/dev/null)
  socket_rc=$?
  case "$socket_response" in
    "PONG hanni-core/0.5.0-next")
      SOCKET_CORE_BIN=$NEXT_BIN
      SOCKET_CORE_VERSION=hanni-core/0.5.0-next
      return 0
      ;;
  esac
  if [ "$socket_rc" -eq 0 ] && [ -n "$socket_response" ]; then
    log "core.sock returned an unrecognized protocol response via CoreNext: $socket_response"
    return 2
  fi
  return 1
}

stop_stale_core_child() {
  stale_child=
  if [ -e "$CHILD_PID" ] || [ -L "$CHILD_PID" ]; then
    [ -f "$CHILD_PID" ] && [ ! -L "$CHILD_PID" ] || {
      log "stale Core recovery refused: core.pid is not a regular non-symlink file"
      return 1
    }
    stale_child=$(cat "$CHILD_PID" 2>/dev/null)
    case "$stale_child" in ''|*[!0-9]*)
      log "stale Core recovery refused: core.pid is malformed; preserving marker"
      return 1
      ;;
    esac
  fi

  if [ -n "$stale_child" ] && stale_core_running "$stale_child"; then
    if ! stale_core_identify "$stale_child"; then
      log "stale Core recovery refused: live core.pid=$stale_child cannot be identified as either packaged Core binary; PID marker retained"
      return 1
    fi
    if ! stop_validated_orphan_core "$stale_child" "$STALE_CORE_BIN" "$STALE_CORE_VERSION"; then
      return 1
    fi
  fi

  # A live Core may have lost its PID marker in an earlier crash. Scan only for
  # the exact known executable + argv shape; never signal a generic/unknown PID.
  for orphan_cmdfile in /proc/[0-9]*/cmdline; do
    [ -r "$orphan_cmdfile" ] || continue
    orphan_pid=${orphan_cmdfile#/proc/}; orphan_pid=${orphan_pid%/cmdline}
    case "$orphan_pid" in ''|*[!0-9]*) continue ;; esac
    [ "$orphan_pid" = "$stale_child" ] && continue
    stale_core_running "$orphan_pid" || continue
    if stale_core_identify "$orphan_pid"; then
      log "Core process found without core.pid marker; exact /proc identity validated for PID $orphan_pid"
      stop_validated_orphan_core "$orphan_pid" "$STALE_CORE_BIN" "$STALE_CORE_VERSION" || return 1
    fi
  done

  socket_probe_rc=0
  probe_core_socket || socket_probe_rc=$?
  if [ "$socket_probe_rc" -eq 2 ]; then
    log "stale Core recovery refused: core.sock is owned by an unexpected protocol"
    return 1
  fi
  if [ "$socket_probe_rc" -eq 0 ]; then
    log "Core socket remains responsive without a matching live PID; requesting protocol shutdown"
    "$SOCKET_CORE_BIN" --request SHUTDOWN --state-dir "$STATE_DIR" >/dev/null 2>&1 || :
    socket_wait=0
    while [ "$socket_wait" -lt 30 ]; do
      probe_core_socket || { socket_probe_rc=$?; break; }
      sleep 0.1
      socket_wait=$((socket_wait + 1))
    done
    probe_core_socket && {
      log "stale Core recovery refused: a Core server still responds after SHUTDOWN"
      return 1
    }
    [ "$socket_probe_rc" -ne 2 ] || return 1
  fi

  # Only clear a numeric PID marker after its process has been proven gone.
  if [ -n "$stale_child" ]; then
    stale_core_running "$stale_child" && {
      log "stale Core recovery refused: PID $stale_child is still active; retaining marker"
      return 1
    }
    [ "$(cat "$CHILD_PID" 2>/dev/null)" = "$stale_child" ] && rm -f "$CHILD_PID"
  fi
  return 0
}

ai_enabled=$(cfg ENABLE_HANNI_AI_CORE)
[ -n "$ai_enabled" ] || ai_enabled=1  # migrate older persisted configs safely
if [ "$ai_enabled" != 1 ]; then
  write_status ai_disabled_shell_fallback "HanniCoreX disabled by config; Shell Engine remains active"
  exit 0
fi
core_enabled=$(cfg ENABLE_UNIFIED_CORE)
[ -n "$core_enabled" ] || core_enabled=1  # migrate older persisted configs safely
if [ "$core_enabled" != 1 ]; then
  write_status disabled_by_config "Existing Shell Engine remains active"
  exit 0
fi
core_mode=$(cfg UNIFIED_CORE_MODE)
[ -n "$core_mode" ] || core_mode=shadow
case "$core_mode" in
  shadow|'') ;;
  *) write_status unsupported_mode "Only shadow mode is supported; Shell Engine remains active"; exit 0 ;;
esac

# Validate the optional CoreNext candidate without touching a running legacy Core.
# The actual hand-off is deferred until this process owns the exclusive supervisor lock.
NEXT_VALID=0
if [ -x "$NEXT_BIN" ]; then
  next_magic=$(LC_ALL=C od -An -t x1 -N 4 "$NEXT_BIN" 2>/dev/null | tr -d ' \n')
  next_machine=$(LC_ALL=C od -An -t x1 -j 18 -N 2 "$NEXT_BIN" 2>/dev/null | tr -d ' \n')
  next_version=
  if [ "$next_magic" = 7f454c46 ] && [ "$next_machine" = b700 ]; then
    next_version=$("$NEXT_BIN" --version 2>/dev/null | head -n 1)
  fi
  if [ "$next_magic" = 7f454c46 ] && [ "$next_machine" = b700 ] && [ "$next_version" = "hanni-core/0.5.0-next" ]; then
    NEXT_VALID=1
    if ! validate_next_event_state; then
      NEXT_VALID=0
      log "CoreNext rejected: shared event.state is not a bounded regular compatible key/value file; Shell Engine remains authoritative"
    else
      log "CoreNext candidate validated; shared event.state passed compatibility checks; waiting for exclusive supervisor lock"
    fi
  else
    log "CoreNext unavailable or rejected (ELF=$next_magic machine=$next_machine version=${next_version:-unreadable}); legacy Core execution is disabled"
  fi
fi
if [ "$NEXT_VALID" != 1 ]; then
  write_status core_next_rejected "CoreNext is unavailable or failed validation; the Shell Engine remains authoritative and legacy Core execution is disabled"
  exit 0
fi

if [ ! -x "$BIN" ]; then
  write_status missing_binary_shell_fallback "HanniCoreX ARM64 executable is not installed; Shell Engine remains active"
  log "HanniCoreX executable missing; existing watcher/Shell Engine left active"
  exit 0
fi
# A prior experimental package accidentally shipped a shell-script stand-in
# that answered --version without implementing the socket protocol. Require a
# real little-endian ELF AArch64 executable before allowing supervisor launch.
elf_magic=$(LC_ALL=C od -An -t x1 -N 4 "$BIN" 2>/dev/null | tr -d ' \n')
elf_machine=$(LC_ALL=C od -An -t x1 -j 18 -N 2 "$BIN" 2>/dev/null | tr -d ' \n')
if [ "$elf_magic" != 7f454c46 ] || [ "$elf_machine" != b700 ]; then
  write_status invalid_binary_shell_fallback "HanniCoreX binary is not a valid ARM64 ELF; Shell Engine remains active"
  log "HanniCoreX rejected: ELF magic=$elf_magic machine=$elf_machine"
  exit 0
fi
version_output=$("$BIN" --version 2>&1)
version_rc=$?
version=$(printf '%s\n' "$version_output" | head -n 1)
if [ "$version_rc" -ne 0 ]; then
  write_status execution_denied_shell_fallback "HanniCoreX execution failed (rc=$version_rc); Shell Engine remains active"
  log "HanniCoreX execution failed rc=$version_rc mode=$(stat -c %a "$BIN" 2>/dev/null || echo unknown) output=${version_output:-empty}; check /data mount flags and SELinux AVC"
  exit 0
fi
[ "$version" = "$EXPECTED_VERSION" ] || {
  write_status invalid_binary_shell_fallback "Unexpected HanniCoreX version: ${version:-unreadable}"
  log "HanniCoreX binary rejected: version=${version:-unreadable}"
  exit 0
}
# Single-supervisor lock with PID/cmdline validation; stale locks are renamed
# atomically instead of being deleted while another launcher may be starting.
if ! mkdir "$LOCK" 2>/dev/null; then
  # A competing launcher can observe the directory in the tiny interval
  # between mkdir and the owner's PID write. Prefer the PID stored inside the
  # lock and allow that initialization window to complete before stale checks.
  owner=
  owner_attempt=0
  while [ "$owner_attempt" -lt 5 ]; do
    owner=$(cat "$LOCK/pid" 2>/dev/null)
    case "$owner" in ''|*[!0-9]*) owner= ;; esac
    [ -n "$owner" ] && break
    owner_attempt=$((owner_attempt + 1))
    sleep 0.1
  done
  # Compatibility fallback for a stale/legacy lock created before LOCK/pid
  # was written. The cmdline check below still validates the process identity.
  if [ -z "$owner" ]; then
    owner=$(cat "$SUP_PID" 2>/dev/null)
    case "$owner" in ''|*[!0-9]*) owner= ;; esac
  fi
  alive=0
  if [ -n "$owner" ] && kill -0 "$owner" 2>/dev/null; then
    cmd=$(tr '\000' ' ' < "/proc/$owner/cmdline" 2>/dev/null)
    case "$cmd" in *"$MODDIR/core-supervisor.sh"*) alive=1 ;; esac
  fi
  if [ "$alive" = 1 ]; then
    log "duplicate launch ignored; supervisor PID $owner already owns the Core runtime"
    exit 0
  fi
  stale="$LOCK.stale.$$"
  if mv "$LOCK" "$stale" 2>/dev/null; then rm -rf "$stale"; fi
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "$SUP_PID" 2>/dev/null || { rmdir "$LOCK" 2>/dev/null || :; exit 0; }
printf '%s\n' "$$" > "$LOCK/pid" 2>/dev/null || :

select_core_after_lock() {
  # CoreNext is the only launchable runtime. Legacy processes from older
  # installations are retired by stop_stale_core_child using verified /proc
  # identity; the legacy executable itself is never launched or queried.
  [ "$NEXT_VALID" = 1 ] || {
    log "CoreNext selection refused: executable or shared-state validation failed"
    return 1
  }
  BIN="$NEXT_BIN"
  EXPECTED_VERSION="hanni-core/0.5.0-next"
  version="$EXPECTED_VERSION"
  CORE_SELECTED=next
  stop_stale_core_child || {
    log "CoreNext selection refused: stale Core process/socket could not be safely retired"
    return 1
  }
  selected_tmp="$CORE_SELECTED_FILE.tmp.$$"
  printf '%s\n' "$CORE_SELECTED" > "$selected_tmp" 2>/dev/null && chmod 600 "$selected_tmp" 2>/dev/null && mv -f "$selected_tmp" "$CORE_SELECTED_FILE" 2>/dev/null || {
    rm -f "$selected_tmp"
    return 1
  }
  log "CoreNext 0.5.0-next selected; legacy Core is quarantined and cannot be auto-launched"
  return 0
}

fallback_to_legacy_core() {
  [ "$CORE_SELECTED" = next ] || return 1
  log "CoreNext runtime failed; legacy fallback deliberately disabled because its matching source/reproducible provenance is unavailable. Shell Engine remains authoritative."
  return 1
}

shutdown_requested && { write_status disabled_by_marker "Module disable/remove marker detected after lock acquisition"; exit 0; }
select_core_after_lock || {
  write_status selection_marker_failed "Core selection marker could not be committed; Shell Engine remains active"
  current_supervisor=$(cat "$SUP_PID" 2>/dev/null)
  [ "$current_supervisor" = "$$" ] && rm -f "$SUP_PID"
  current_lock_owner=$(cat "$LOCK/pid" 2>/dev/null)
  [ "$current_lock_owner" = "$$" ] && rm -rf "$LOCK" 2>/dev/null || :
  exit 0
}

# The supervisor lock is now exclusively ours. If a prior supervisor was
# killed without running traps, retire its orphan Core before binding a new one.
shutdown_requested && { write_status disabled_by_marker "Module disable/remove marker detected before stale-Core recovery"; exit 0; }
if ! stop_stale_core_child; then
  write_status stale_core_recovery_failed "An orphan Core could not be stopped safely; Shell Engine remains active"
  log "startup aborted rather than launching a duplicate Core instance"
  current_supervisor=$(cat "$SUP_PID" 2>/dev/null)
  [ "$current_supervisor" = "$$" ] && rm -f "$SUP_PID"
  current_lock_owner=$(cat "$LOCK/pid" 2>/dev/null)
  [ "$current_lock_owner" = "$$" ] && rm -rf "$LOCK" 2>/dev/null || :
  exit 0
fi

child=
normal_exit=0
cleanup_done=0
lock_owned=1

core_child_running() {
  cpid=$1
  case "$cpid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$cpid" 2>/dev/null || return 1
  # A terminated child can remain as a zombie until wait() reaps it.
  cstate=$(sed 's/^.*) //' "/proc/$cpid/stat" 2>/dev/null | awk '{print $1}')
  [ "$cstate" != Z ] && [ "$cstate" != X ]
}

stop_core_child() {
  cpid=$1
  case "$cpid" in ''|*[!0-9]*) return 0 ;; esac
  if core_child_running "$cpid"; then
    stale_core_matches "$cpid" || {
      log "Core PID $cpid is alive but no longer matches selected executable/argv; refusing to signal or clear marker"
      return 1
    }
    cpid_starttime=$(stale_core_starttime "$cpid") || {
      log "Core PID $cpid has no stable /proc start identity; refusing to signal"
      return 1
    }
    # Ask the event-driven Core to persist its stopped status and unlink core.sock.
    "$BIN" --request SHUTDOWN --state-dir "$STATE_DIR" >/dev/null 2>&1 || :
    stop_wait=0
    while [ "$stop_wait" -lt 30 ] && stale_core_same_instance "$cpid" "$cpid_starttime"; do
      if ! stale_core_matches "$cpid"; then
        stale_core_same_instance "$cpid" "$cpid_starttime" && return 1
        break
      fi
      sleep 0.1
      stop_wait=$((stop_wait + 1))
    done
    if stale_core_same_instance "$cpid" "$cpid_starttime"; then
      stale_core_matches "$cpid" || { stale_core_same_instance "$cpid" "$cpid_starttime" && return 1; }
      if stale_core_same_instance "$cpid" "$cpid_starttime"; then
        log "Core PID $cpid did not honor SHUTDOWN; sending SIGTERM fallback"
        kill -TERM "$cpid" 2>/dev/null || :
      fi
      stop_wait=0
      while [ "$stop_wait" -lt 20 ] && stale_core_same_instance "$cpid" "$cpid_starttime"; do
        if ! stale_core_matches "$cpid"; then
          stale_core_same_instance "$cpid" "$cpid_starttime" && return 1
          break
        fi
        sleep 0.1
        stop_wait=$((stop_wait + 1))
      done
    fi
    if stale_core_same_instance "$cpid" "$cpid_starttime"; then
      stale_core_matches "$cpid" || { stale_core_same_instance "$cpid" "$cpid_starttime" && return 1; }
      if stale_core_same_instance "$cpid" "$cpid_starttime"; then
        log "Core PID $cpid ignored SIGTERM; sending final validated SIGKILL fallback"
        kill -KILL "$cpid" 2>/dev/null || :
      fi
      stop_wait=0
      while [ "$stop_wait" -lt 20 ] && stale_core_same_instance "$cpid" "$cpid_starttime"; do
        sleep 0.1
        stop_wait=$((stop_wait + 1))
      done
    fi
    if stale_core_same_instance "$cpid" "$cpid_starttime"; then
      log "Core PID $cpid remains alive after shutdown escalation; preserving core.pid and refusing fallback restart"
      return 1
    fi
  fi
  wait "$cpid" 2>/dev/null || :
  [ "$(cat "$CHILD_PID" 2>/dev/null)" = "$cpid" ] && rm -f "$CHILD_PID"
  return 0
}

cleanup() {
  [ "$cleanup_done" = 1 ] && return 0
  cleanup_done=1
  child_stop_failed=0
  if [ -n "$child" ]; then
    if stop_core_child "$child"; then
      child=
    else
      child_stop_failed=1
      log "cleanup could not prove Core child stopped; preserving core.pid for next recovery"
    fi
  fi
  if [ "$child_stop_failed" = 1 ]; then
    write_status core_stop_failed "Supervisor stopped but Core child may remain; core.pid retained for validated recovery"
  elif [ "$normal_exit" != 1 ]; then
    write_status supervisor_stopped "Supervisor stopped; Shell Engine remains active"
  fi
  current_supervisor=$(cat "$SUP_PID" 2>/dev/null)
  [ "$current_supervisor" = "$$" ] && rm -f "$SUP_PID"
  current_lock_owner=$(cat "$LOCK/pid" 2>/dev/null)
  if [ "$lock_owned" = 1 ] && [ "$current_lock_owner" = "$$" ]; then
    rm -rf "$LOCK" 2>/dev/null || :
  fi
}
trap 'cleanup; exit 0' HUP INT TERM
trap cleanup 0

window_start=$(date +%s 2>/dev/null); case "$window_start" in ''|*[!0-9]*) window_start=0 ;; esac
failures=0
write_status starting "Validated $version; local adaptive AI policy in read-only shadow mode"
log "starting $version; local adaptive AI, bounded on-device memory, blocking event loop"

while :; do
  if shutdown_requested; then
    normal_exit=1
    write_status disabled_by_marker "Module disable/remove marker detected; stopping shadow Core"
    exit 0
  fi
  "$BIN" --mode shadow --state-dir "$STATE_DIR" >> "$LOG" 2>&1 &
  child=$!
  if ! { printf '%s\n' "$child" > "$CHILD_PID.tmp.$$" && chmod 600 "$CHILD_PID.tmp.$$" && mv -f "$CHILD_PID.tmp.$$" "$CHILD_PID"; }; then
    rm -f "$CHILD_PID.tmp.$$"
    log "Core PID marker could not be committed; stopping this child instead of running untracked"
    stop_core_child "$child" || log "untracked Core child could not be stopped; duplicate launch remains blocked by failed supervisor status"
    normal_exit=1
    write_status child_marker_failed "Core child PID marker could not be committed; no replacement Core will be launched"
    exit 1
  fi

  # Wait for initialized state and a valid PING response.
  ready=0
  ready_attempt=0
  child_exited=0
  child_exit_rc=1
  while [ "$ready_attempt" -lt 10 ]; do
    if shutdown_requested; then
      normal_exit=1
      write_status disabled_by_marker "Module disable/remove marker detected during Core readiness"
      if ! stop_core_child "$child"; then
        write_status core_stop_failed "Removal/disable requested but Core could not be stopped safely; PID marker retained"
        exit 1
      fi
      child=
      exit 0
    fi
    if ! kill -0 "$child" 2>/dev/null; then
      wait "$child" 2>/dev/null
      child_exit_rc=$?
      child_exited=1
      break
    fi

    ping_response=$("$BIN" --request PING --state-dir "$STATE_DIR" 2>/dev/null)
    if [ "$ping_response" = "PONG $version" ] && kill -0 "$child" 2>/dev/null; then
      ready=1
      break
    fi

    ready_attempt=$((ready_attempt + 1))
    [ "$ready_attempt" -lt 10 ] && sleep 1
  done

  if [ "$ready" -eq 1 ]; then
    "$BIN" --event BOOT_READY --value ready --state-dir "$STATE_DIR" >/dev/null 2>&1 || \
      log "BOOT_READY event could not be recorded; Core remains shadow-only"
    write_status running "HanniCoreX PID $child; PING verified; event-driven shadow policy active"
    core_health_failed=0
    # Poll at a low cadence so stale game events can be cleared while the
    # event-driven Core is otherwise blocked in accept().
    health_tick=0
    while core_child_running "$child"; do
      sleep 1
      if shutdown_requested; then
        normal_exit=1
        write_status disabled_by_marker "Module disable/remove marker detected; stopping shadow Core"
        if ! stop_core_child "$child"; then
          write_status core_stop_failed "Removal/disable requested but Core could not be stopped safely; PID marker retained"
          child=
          exit 1
        fi
        child=
        exit 0
      fi
      health_tick=$((health_tick + 1))
      [ "$health_tick" -ge 30 ] || continue
      health_tick=0
      core_child_running "$child" || break
      # PID liveness is not enough: a stuck event loop can leave a process
      # alive while its Unix socket no longer serves requests. Verify the
      # protocol before sampling telemetry or publishing a healthy status.
      ping_response=$("$BIN" --request PING --state-dir "$STATE_DIR" 2>/dev/null)
      if [ "$ping_response" != "PONG $version" ]; then
        log "Core heartbeat failed (response=${ping_response:-empty}); retiring only the validated child PID"
        write_status core_unresponsive "Core process is alive but PING failed; supervised restart/fallback is starting"
        core_health_failed=1
        if ! stop_core_child "$child"; then
          write_status core_stop_failed "Unresponsive Core could not be stopped safely; no replacement Core will be launched"
          normal_exit=1
          child=
          exit 1
        fi
        break
      fi
      expire_stale_game_context
      watcher_hb=$(watcher_heartbeat_state 2>/dev/null || echo unavailable)
      write_status running "HanniCoreX PID $child; PING verified; sampled read-only shadow policy active; watcher=$watcher_hb"
      if [ "$CORE_SELECTED" = next ] && ! core_game_context_active; then
        "$BIN" --event SAMPLE --value supervisor_heartbeat --state-dir "$STATE_DIR" >/dev/null 2>&1 || log "CoreNext periodic telemetry sample failed; previous snapshot retained"
      fi
    done
    if [ "$core_health_failed" = 1 ]; then
      rc=1 # stop_core_child already reaped the unresponsive child
    else
      wait "$child"
      rc=$?
    fi
  else
    log "Core readiness failed after $ready_attempt attempts; child_exit=$child_exit_rc"
    write_status startup_failed "Core did not return the expected PING response; Shell Engine remains active"
    if [ "$child_exited" -eq 0 ]; then
      if ! stop_core_child "$child"; then
        write_status core_stop_failed "Readiness failure left a live Core child; no duplicate/fallback will be launched"
        normal_exit=1
        child=
        exit 1
      fi
    fi
    rc=1
  fi

  exited_child=$child
  child=
  if [ -n "$exited_child" ] && [ "$(cat "$CHILD_PID" 2>/dev/null)" = "$exited_child" ] && ! core_child_running "$exited_child"; then
    rm -f "$CHILD_PID"
  fi
  if shutdown_requested; then
    normal_exit=1
    write_status disabled_by_marker "Module disable/remove marker detected after Core exit; Shell Engine remains active"
    exit 0
  fi
  if [ "$CORE_SELECTED" = next ] && fallback_to_legacy_core; then
    failures=0
    write_status restarting "CoreNext failed; legacy fallback is disabled; Shell Engine remains authoritative"
    continue
  fi
  now=$(date +%s 2>/dev/null); case "$now" in ''|*[!0-9]*) now=$window_start ;; esac
  if [ "$rc" -eq 0 ]; then
    rc=1
    log "Core exited cleanly while supervisor was active; treating it as unexpected and restarting"
  fi
  if [ $((now - window_start)) -gt 300 ]; then
    window_start=$now
    failures=0
  fi
  failures=$((failures + 1))
  if [ "$failures" -ge 3 ]; then
    normal_exit=1
    write_status circuit_breaker "3 Core failures within 5 minutes; shell fallback remains active"
    log "Core circuit breaker opened after $failures failures; no more automatic restarts this boot"
    exit 0
  fi
  case "$failures" in 1) delay=5 ;; 2) delay=15 ;; *) delay=30 ;; esac
  write_status restarting "Core exit=$rc; retry $failures/3 after ${delay}s"
  log "Core failed rc=$rc; retry $failures/3 after ${delay}s"
  sleep "$delay"
done
