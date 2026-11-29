#!/system/bin/sh
umask 077
# Restore values changed by HanniBomb only when the observed state still matches our last write.
MODDIR=${0%/*}
export MODDIR HANNIBOMB_MODDIR="$MODDIR"
DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
REMOVE_MARKER="$MODDIR/remove"
CPU_BACKUP="$DATA_DIR/governor_backup.tsv"
WIFI_BACKUP="$DATA_DIR/wifi_scan_throttle_original"

# Serialize uninstall against every boot/service worker. Leave the marker in
# place on failure so no new writer can start while recovery remains pending.
if [ -L "$REMOVE_MARKER" ]; then
  echo "ERROR: remove marker is a symlink; refusing unsafe uninstall startup."
  exit 1
fi
if [ ! -e "$REMOVE_MARKER" ]; then
  _remove_tmp="$MODDIR/remove.tmp.$$"
  if ! { printf 'uninstall_requested pid=%s\n' "$$" > "$_remove_tmp" && chmod 600 "$_remove_tmp" && mv -f "$_remove_tmp" "$REMOVE_MARKER"; }; then
    rm -f "$_remove_tmp"
    echo "ERROR: could not atomically create uninstall marker; no restore was attempted."
    exit 1
  fi
fi
. "$MODDIR/common.sh"
manager_notification_bridge_install || echo "WARNING: could not preserve notification bridge; final queue may require reinstalling HanniBomb."

# Stop all background writers before the first device-state restore. PID files
# are hints only; each signal is gated by an exact command-line identity check.
hb_active() {
  _pid=$1
  case "$_pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$_pid" 2>/dev/null || return 1
  _state=$(sed 's/^.*) //' "/proc/$_pid/stat" 2>/dev/null | awk '{print $1}')
  [ "$_state" != Z ] && [ "$_state" != X ]
}

hb_proc_starttime() {
  _p=$1
  case "$_p" in ''|*[!0-9]*) return 1 ;; esac
  [ -r "/proc/$_p/stat" ] || return 1
  _start=$(sed 's/^.*) //' "/proc/$_p/stat" 2>/dev/null | awk '{print $20}')
  case "$_start" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$_start"
}

hb_same_process_instance() {
  _p=$1 _expected_start=$2
  hb_active "$_p" || return 1
  _current_start=$(hb_proc_starttime "$_p") || return 1
  [ "$_current_start" = "$_expected_start" ]
}

hb_script_matches() {
  _pid=$1 _path=$2
  [ -r "/proc/$_pid/cmdline" ] || return 1
  set -- $(tr '\000' '\n' < "/proc/$_pid/cmdline" 2>/dev/null)
  case "$#" in
    1) [ "$1" = "$_path" ] ;;
    2)
      case "$1" in sh|/system/bin/sh|/bin/sh|/system/bin/mksh) [ "$2" = "$_path" ] ;; *) return 1 ;; esac
      ;;
    *) return 1 ;;
  esac
}

# PID files/lock directories can be lost or stale. Scan /proc for exact script
# argv shapes as a second line of defense before restoring any owned domain.
hb_wait_script_instances() {
  _path=$1 _rounds=${2:-50}
  _wait=0
  while [ "$_wait" -lt "$_rounds" ]; do
    _found=0
    for _cmdfile in /proc/[0-9]*/cmdline; do
      [ -r "$_cmdfile" ] || continue
      _pid=${_cmdfile#/proc/}; _pid=${_pid%/cmdline}
      case "$_pid" in ''|*[!0-9]*) continue ;; esac
      if hb_active "$_pid" && hb_script_matches "$_pid" "$_path"; then _found=1; break; fi
    done
    [ "$_found" = 0 ] && return 0
    sleep 0.1
    _wait=$((_wait + 1))
  done
  return 1
}

hb_stop_script_instances() {
  _path=$1 _label=$2
  _pass=0
  while [ "$_pass" -lt 3 ]; do
    _found=0
    for _cmdfile in /proc/[0-9]*/cmdline; do
      [ -r "$_cmdfile" ] || continue
      _pid=${_cmdfile#/proc/}; _pid=${_pid%/cmdline}
      case "$_pid" in ''|*[!0-9]*) continue ;; esac
      if hb_active "$_pid" && hb_script_matches "$_pid" "$_path"; then
        _found=1
        hb_stop_script "$_pid" "$_path" "$_label" || return 1
      fi
    done
    [ "$_found" = 0 ] && return 0
    _pass=$((_pass + 1))
  done
  for _cmdfile in /proc/[0-9]*/cmdline; do
    [ -r "$_cmdfile" ] || continue
    _pid=${_cmdfile#/proc/}; _pid=${_pid%/cmdline}
    case "$_pid" in ''|*[!0-9]*) continue ;; esac
    if hb_active "$_pid" && hb_script_matches "$_pid" "$_path"; then
      echo "ERROR: $_label process $_pid survived validated shutdown."
      return 1
    fi
  done
  return 0
}

# PID markers are hints, not authority. Remove only markers whose owner is
# provably absent/zombie; never erase a live or identity-ambiguous owner.
hb_clear_dead_pid_marker() {
  _marker=$1
  [ -e "$_marker" ] || return 0
  [ -f "$_marker" ] && [ ! -L "$_marker" ] || {
    echo "ERROR: unsafe PID marker path: $_marker"
    return 1
  }
  _marked_pid=$(cat "$_marker" 2>/dev/null)
  case "$_marked_pid" in
    ''|*[!0-9]*)
      echo "ERROR: malformed PID marker $_marker; refusing to erase an ambiguous owner hint."
      return 1
      ;;
  esac
  if hb_active "$_marked_pid"; then
    echo "ERROR: PID marker $_marker still refers to active PID $_marked_pid; refusing to clear it."
    return 1
  fi
  rm -f "$_marker"
}

hb_clear_dead_lock() {
  _lock=$1
  [ -d "$_lock" ] || return 0
  [ ! -L "$_lock" ] || { echo "ERROR: lock path is a symlink: $_lock"; return 1; }
  [ -f "$_lock/pid" ] && [ ! -L "$_lock/pid" ] || {
    echo "ERROR: lock owner marker is missing or unsafe: $_lock/pid"
    return 1
  }
  _lock_pid=$(cat "$_lock/pid" 2>/dev/null)
  case "$_lock_pid" in
    ''|*[!0-9]*) echo "ERROR: malformed lock owner marker: $_lock/pid"; return 1 ;;
  esac
  if hb_active "$_lock_pid"; then
    echo "ERROR: lock $_lock still has active PID $_lock_pid; refusing to remove it."
    return 1
  fi
  rm -rf "$_lock"
}

hb_stop_script() {
  _pid=$1 _path=$2 _label=$3
  case "$_pid" in ''|*[!0-9]*) return 0 ;; esac
  hb_active "$_pid" || return 0
  hb_script_matches "$_pid" "$_path" || {
    echo "$_label PID $_pid identity mismatch; refusing to signal it."
    return 1
  }
  _start=$(hb_proc_starttime "$_pid") || { echo "$_label PID $_pid has no stable /proc identity; refusing signal."; return 1; }
  if ! hb_same_process_instance "$_pid" "$_start"; then return 0; fi
  if ! hb_script_matches "$_pid" "$_path"; then
    hb_same_process_instance "$_pid" "$_start" && return 1
    return 0
  fi
  kill -TERM "$_pid" 2>/dev/null || :
  _wait=0
  while [ "$_wait" -lt 100 ] && hb_same_process_instance "$_pid" "$_start"; do
    if ! hb_script_matches "$_pid" "$_path"; then
      hb_same_process_instance "$_pid" "$_start" && return 1
      break
    fi
    sleep 0.1
    _wait=$((_wait + 1))
  done
  if hb_same_process_instance "$_pid" "$_start"; then
    hb_script_matches "$_pid" "$_path" || { hb_same_process_instance "$_pid" "$_start" && return 1; }
    if hb_same_process_instance "$_pid" "$_start"; then
      echo "$_label PID $_pid did not exit on TERM; sending validated KILL fallback."
      kill -KILL "$_pid" 2>/dev/null || :
    fi
    _wait=0
    while [ "$_wait" -lt 50 ] && hb_same_process_instance "$_pid" "$_start"; do sleep 0.1; _wait=$((_wait + 1)); done
  fi
  if hb_same_process_instance "$_pid" "$_start"; then
    echo "ERROR: $_label PID $_pid remains active; device-state restoration aborted."
    return 1
  fi
  return 0
}

hb_core_matches() {
  _pid=$1 _bin=$2
  [ -r "/proc/$_pid/cmdline" ] || return 1
  set -- $(tr '\000' '\n' < "/proc/$_pid/cmdline" 2>/dev/null)
  [ "$#" -eq 5 ] && [ "$1" = "$_bin" ] && [ "$2" = --mode ] &&
    [ "$3" = shadow ] && [ "$4" = --state-dir ] && [ "$5" = "$DATA_DIR/core" ] || return 1
  _exe=$(readlink "/proc/$_pid/exe" 2>/dev/null) || return 1
  case "$_exe" in "$_bin"|"$_bin (deleted)") return 0 ;; esac
  return 1
}

hb_stop_core_pid() {
  _pid=$1
  case "$_pid" in ''|*[!0-9]*) return 0 ;; esac
  hb_active "$_pid" || return 0
  _bin=
  for _candidate in "$MODDIR/bin/hanni-core-next" "$MODDIR/bin/hanni-core"; do
    if hb_core_matches "$_pid" "$_candidate"; then _bin=$_candidate; break; fi
  done
  [ -n "$_bin" ] || { echo "Core PID $_pid is live but cannot be matched to either packaged Core; refusing signal and preserving evidence."; return 1; }
  _start=$(hb_proc_starttime "$_pid") || { echo "Core PID $_pid has no stable /proc identity; refusing signal."; return 1; }
  if hb_same_process_instance "$_pid" "$_start"; then
    if ! hb_core_matches "$_pid" "$_bin"; then
      hb_same_process_instance "$_pid" "$_start" && return 1
      return 0
    fi
    "$_bin" --request SHUTDOWN --state-dir "$DATA_DIR/core" >/dev/null 2>&1 || :
  fi
  _wait=0
  while [ "$_wait" -lt 50 ] && hb_same_process_instance "$_pid" "$_start"; do
    if ! hb_core_matches "$_pid" "$_bin"; then
      hb_same_process_instance "$_pid" "$_start" && { echo "Core PID $_pid identity changed during shutdown; refusing further signal."; return 1; }
      break
    fi
    sleep 0.1
    _wait=$((_wait + 1))
  done
  if hb_same_process_instance "$_pid" "$_start"; then
    hb_core_matches "$_pid" "$_bin" || { hb_same_process_instance "$_pid" "$_start" && return 1; }
    if hb_same_process_instance "$_pid" "$_start"; then kill -TERM "$_pid" 2>/dev/null || :; fi
    _wait=0
    while [ "$_wait" -lt 30 ] && hb_same_process_instance "$_pid" "$_start"; do
      if ! hb_core_matches "$_pid" "$_bin"; then
        hb_same_process_instance "$_pid" "$_start" && return 1
        break
      fi
      sleep 0.1
      _wait=$((_wait + 1))
    done
  fi
  if hb_same_process_instance "$_pid" "$_start"; then
    hb_core_matches "$_pid" "$_bin" || { hb_same_process_instance "$_pid" "$_start" && return 1; }
    if hb_same_process_instance "$_pid" "$_start"; then kill -KILL "$_pid" 2>/dev/null || :; fi
    _wait=0
    while [ "$_wait" -lt 30 ] && hb_same_process_instance "$_pid" "$_start"; do sleep 0.1; _wait=$((_wait + 1)); done
  fi
  if hb_same_process_instance "$_pid" "$_start"; then
    echo "ERROR: Core PID $_pid remains active; device-state restoration aborted."
    return 1
  fi
  [ "$(cat "$DATA_DIR/core/core.pid" 2>/dev/null)" = "$_pid" ] && rm -f "$DATA_DIR/core/core.pid"
  return 0
}

hb_stop_core_child() {
  _pid=$(cat "$DATA_DIR/core/core.pid" 2>/dev/null)
  if [ -e "$DATA_DIR/core/core.pid" ] || [ -L "$DATA_DIR/core/core.pid" ]; then
    [ -f "$DATA_DIR/core/core.pid" ] && [ ! -L "$DATA_DIR/core/core.pid" ] || {
      echo "ERROR: core.pid marker is unsafe; refusing to continue restore."
      return 1
    }
    case "$_pid" in ''|*[!0-9]*) echo "ERROR: core.pid marker is malformed; refusing to continue restore."; return 1 ;; esac
    hb_stop_core_pid "$_pid" || return 1
  fi

  # PID marker loss is recoverable only for the exact packaged binary and argv.
  for _cmdfile in /proc/[0-9]*/cmdline; do
    [ -r "$_cmdfile" ] || continue
    _scan_pid=${_cmdfile#/proc/}; _scan_pid=${_scan_pid%/cmdline}
    case "$_scan_pid" in ''|*[!0-9]*) continue ;; esac
    hb_active "$_scan_pid" || continue
    for _candidate in "$MODDIR/bin/hanni-core-next" "$MODDIR/bin/hanni-core"; do
      if hb_core_matches "$_scan_pid" "$_candidate"; then
        hb_stop_core_pid "$_scan_pid" || return 1
        break
      fi
    done
  done
  return 0
}

hb_shutdown_engines() {
  # Give marker-aware startup hooks a bounded grace period to exit cleanly
  # before TERM/KILL escalation. This prevents service apply/recovery from
  # racing the centralized uninstall restoration transactions below.
  hb_wait_script_instances "$MODDIR/service.sh" 50 || :
  hb_stop_script_instances "$MODDIR/service.sh" service || return 1
  hb_wait_script_instances "$MODDIR/post-fs-data.sh" 30 || :
  hb_stop_script_instances "$MODDIR/post-fs-data.sh" post-fs-data || return 1

  _manager_install=$(cat "$DATA_DIR/manager_install.pid" 2>/dev/null)
  case "$_manager_install" in ''|*[!0-9]*) _manager_install= ;; esac
  [ -z "$_manager_install" ] || hb_stop_script "$_manager_install" "$MODDIR/service.sh" manager-install || return 1

  _watcher=$(cat "$DATA_DIR/watcher.pid" 2>/dev/null)
  _watcher_lock=$(cat "$DATA_DIR/watcher.lock/pid" 2>/dev/null)
  case "$_watcher" in ''|*[!0-9]*) _watcher= ;; esac
  case "$_watcher_lock" in ''|*[!0-9]*) _watcher_lock= ;; esac
  hb_wait_script_instances "$MODDIR/watcher.sh" 100 || :
  [ -z "$_watcher" ] || hb_stop_script "$_watcher" "$MODDIR/watcher.sh" watcher || return 1
  if [ -n "$_watcher_lock" ] && [ "$_watcher_lock" != "$_watcher" ]; then
    hb_stop_script "$_watcher_lock" "$MODDIR/watcher.sh" watcher-lock-owner || return 1
  fi

  _supervisor=$(cat "$DATA_DIR/core/supervisor.pid" 2>/dev/null)
  _supervisor_lock=$(cat "$DATA_DIR/core/supervisor.lock/pid" 2>/dev/null)
  case "$_supervisor" in ''|*[!0-9]*) _supervisor= ;; esac
  case "$_supervisor_lock" in ''|*[!0-9]*) _supervisor_lock= ;; esac
  hb_wait_script_instances "$MODDIR/core-supervisor.sh" 120 || :
  [ -z "$_supervisor" ] || hb_stop_script "$_supervisor" "$MODDIR/core-supervisor.sh" supervisor || return 1
  if [ -n "$_supervisor_lock" ] && [ "$_supervisor_lock" != "$_supervisor" ]; then
    hb_stop_script "$_supervisor_lock" "$MODDIR/core-supervisor.sh" supervisor-lock-owner || return 1
  fi
  hb_stop_script_instances "$MODDIR/watcher.sh" watcher-orphan || return 1
  hb_stop_script_instances "$MODDIR/core-supervisor.sh" supervisor-orphan || return 1
  _fps_runner=$(cat "$DATA_DIR/kamigo_fpsgo/runner.pid" 2>/dev/null)
  _fps_queued=$(cat "$DATA_DIR/kamigo_fpsgo/queued.pid" 2>/dev/null)
  case "$_fps_runner" in ''|*[!0-9]*) _fps_runner= ;; esac
  case "$_fps_queued" in ''|*[!0-9]*) _fps_queued= ;; esac
  hb_wait_script_instances "$MODDIR/fpsgo-runner.sh" 20 || :
  [ -z "$_fps_runner" ] || hb_stop_script "$_fps_runner" "$MODDIR/fpsgo-runner.sh" fpsgo-runner || return 1
  if [ -n "$_fps_queued" ] && [ "$_fps_queued" != "$_fps_runner" ]; then
    hb_stop_script "$_fps_queued" "$MODDIR/fpsgo-runner.sh" fpsgo-queued-worker || return 1
  fi
  hb_stop_script_instances "$MODDIR/fpsgo-runner.sh" fpsgo-runner-orphan || return 1
  hb_stop_core_child || return 1

  hb_clear_dead_pid_marker "$DATA_DIR/service.pid" || return 1
  hb_clear_dead_pid_marker "$DATA_DIR/manager_install.pid" || return 1
  hb_clear_dead_pid_marker "$DATA_DIR/post-fs-data.pid" || return 1
  hb_clear_dead_pid_marker "$DATA_DIR/watcher.pid" || return 1
  hb_clear_dead_pid_marker "$DATA_DIR/core/supervisor.pid" || return 1
  hb_clear_dead_pid_marker "$DATA_DIR/core/core.pid" || return 1
  hb_clear_dead_lock "$DATA_DIR/service.lock" || return 1
  hb_clear_dead_lock "$DATA_DIR/watcher.lock" || return 1
  hb_clear_dead_lock "$DATA_DIR/core/supervisor.lock" || return 1
  [ ! -e "$DATA_DIR/core/core.sock" ] || {
    echo "ERROR: Core socket remains after validated shutdown; refusing to continue restore."
    return 1
  }
  return 0
}

if ! hb_shutdown_engines; then
  echo "ERROR: engines could not be stopped safely; no tuning restore was attempted and journals were retained under $DATA_DIR."
  exit 1
fi
# Scan once immediately before uninstall restores. If another active module owns
# the same control domain, do not write or restore that shared domain at all.
if [ "${ENABLE_CONFLICT_PROTECTION:-1}" = 1 ]; then
  scan_module_conflicts >/dev/null 2>&1 || :
fi
if domain_conflicted cpu; then
  echo "CPU conflict detected: governor values and recovery journal were left untouched."
else
  restore_governor_profile
fi
if domain_conflicted gpu; then
  echo "GPU devfreq conflict detected: Hanni GPU governor state and recovery journal were left untouched."
else
  hanni_gpu_game_restore || echo "GPU devfreq restore incomplete; journal retained under $DATA_DIR."
fi
if domain_conflicted wifi; then
  echo "Wi-Fi conflict detected: scan-throttle state and recovery journal were left untouched."
else
  restore_wifi_scan_throttle
fi
if domain_conflicted memory; then
  echo "Memory/LMKD conflict detected: LMK, VM and whitelist journals were left untouched."
else
  hanni_memory_controller_restore || echo "HanniMemory restore incomplete; journals retained under $DATA_DIR."
fi
if domain_conflicted display; then
  echo "Display conflict detected: legacy TouchEnhancer refresh journal remains pending for safe manual recovery."
else
  hanni_legacy_touch_refresh_restore || echo "Legacy TouchEnhancer refresh migration incomplete; journal retained under $DATA_DIR."
  hanni_display_refresh_restore || echo "Hanni Legacy Refresh Unlock recovery incomplete; journal retained under $DATA_DIR."
fi
if domain_conflicted charging; then
  echo "Charging conflict detected: Auto Cut state and recovery journal were left untouched."
else
  hanni_autocut_restore "uninstall" || echo "Auto Cut restore incomplete; recovery journal retained under $DATA_DIR."
  hanni_bypass_charge_restore || echo "Bypass charging restore incomplete; recovery journal retained under $DATA_DIR."
fi
if domain_conflicted touch; then
  echo "Touch conflict detected: runtime-PM state and recovery journal were left untouched."
else
  restore_touch_runtime
fi
# Restore only the per-game Android Game Mode previously applied by HanniBomb.
hanni_go_game_mode_restore uninstall || echo "HanniGO Game Mode restore incomplete; journal retained under $DATA_DIR."
# If uninstall happens during a temporary game override, restore only the saved
# mode/profile metadata. Do not call restore_game_override here because its normal
# path runs apply() again, which would reapply controls during uninstall.
if [ -f "$DATA_DIR/game_override" ]; then
  saved_mode=$(sed -n '1p' "$DATA_DIR/game_override" 2>/dev/null)
  saved_profile=$(sed -n '2p' "$DATA_DIR/game_override" 2>/dev/null)
  load_config
  if [ "$MODE" = manual ] && [ "$PROFILE" = performance ]; then
    case "$saved_mode" in hybrid|manual) set_config MODE "$saved_mode" ;; esac
    case "$saved_profile" in balanced|multitasking|performance|battery) set_config PROFILE "$saved_profile" ;; esac # legacy multitasking normalizes to balanced
  fi
  rm -f "$DATA_DIR/game_override"
fi
# Watcher, supervisor, and Core shutdown was completed before any restore.
set_config ENABLE_KAMIGO_FPSGO 0 >/dev/null 2>&1 || :
# Restore native Game Mode FPS intervention before module files are removed.
# Exact-match ownership checks preserve any overlay changed by the user/OEM/another module.
if [ -f "$DATA_DIR/frame_pacing/active.state" ]; then
  hanni_frame_pacing_restore || echo "Native Frame Pacing restore incomplete; recovery files retained under $DATA_DIR/frame_pacing."
fi
hanni_frame_pacing_recover_pending || echo "Interrupted native Frame Pacing transaction remains pending; recovery files retained."
# Unseal only the manifest stored under HanniBomb's private state directory.
kamigo_unseal
fpsgo_legacy_restore
if domain_conflicted network; then
  echo "Network conflict detected: TCP, qdisc, DSCP, per-app QoS/isolation values and recovery journals were left untouched."
else
  # Restore the saved pre-game preset first. If that transaction cannot complete,
  # preserve all TCP journals instead of deleting the evidence or layering a second restore.
  if restore_game_network_override; then
    restore_tc_shaping
    restore_dscp_profile
    app_qos_restore ALL
    app_isolate_restore ALL
    if restore_network_profile; then
      rm -f "$DATA_DIR/game_network_override"
    else
      echo "Base TCP restore incomplete; backup journals retained for recovery."
    fi
  else
    echo "Temporary game TCP preset restore incomplete; network recovery journals retained."
  fi
fi
if domain_conflicted display; then
  echo "Display-color conflict detected: SurfaceFlinger/native saturation values and recovery journals were left untouched."
else
  restore_display_color
fi
if domain_conflicted dns; then
  echo "DNS conflict detected: Android Private DNS and recovery journals were left untouched."
else
  restore_private_dns
fi
# Keep logs/backups when an external change prevents a safe restore.
rm -f "$DATA_DIR/watcher.pid" "$DATA_DIR/core/supervisor.pid" "$DATA_DIR/core/core.pid" "$DATA_DIR/active_state" "$DATA_DIR/game_override" "$DATA_DIR/boot_guard.pending" "$DATA_DIR/ai_battery_guard.latch" "$DATA_DIR/ai_thermal_guard.latch" "$DATA_DIR/game_safety_hold.state"
printf '0\n' > "$DATA_DIR/boot_guard.failures" 2>/dev/null || :
printf 'uninstalled\n' > "$DATA_DIR/boot_guard.status" 2>/dev/null || :
printf 'CORE_STATUS=uninstalled\nCORE_MODE=shadow\n' > "$DATA_DIR/core/core.status" 2>/dev/null || :
# Ensure a final OFF event exists (the watcher normally committed it during
# shutdown), then retain the durable queue for the Manager's persistent bridge.
if ! grep -l 'HanniBomb OFF' "$DATA_DIR"/manager_notifications/event.* >/dev/null 2>&1; then
  notify_event "HanniBomb OFF: modul dilepas; proses tuning dihentikan dan jurnal pemulihan dipertahankan." hannibomb-state "HanniBomb · Status" >/dev/null 2>&1 || :
fi
rm -f /data/local/tmp/hannibomb_notification_girl.jpg 2>/dev/null || :
rm -f "$DATA_DIR/manager_foreground" "$DATA_DIR"/manager_foreground.tmp.* 2>/dev/null || :
# Do not delete manager_notifications: the standalone notification-only bridge
# drains this final event after KernelSU removes the module directory.
exit 0
