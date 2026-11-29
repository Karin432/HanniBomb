#!/system/bin/sh
umask 077
MODDIR=${0%/*}
export MODDIR HANNIBOMB_MODDIR="$MODDIR"
DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
CONFIG="$DATA_DIR/config.conf"
SERVICE_PID="$DATA_DIR/service.pid"
SERVICE_LOCK="$DATA_DIR/service.lock"
service_shutdown_requested() {
  [ ! -d "$MODDIR" ] || [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]
}
service_abort_if_requested() {
  if service_shutdown_requested; then
    if [ -n "${LOG:-}" ]; then log "startup cancelled: module disable/remove marker detected"; fi
    exit 0
  fi
}
service_process_matches() {
  _spid=$1
  case "$_spid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$_spid" 2>/dev/null || return 1
  [ -r "/proc/$_spid/cmdline" ] || return 1
  set -- $(tr '\000' '\n' < "/proc/$_spid/cmdline" 2>/dev/null)
  case "$#" in
    1) [ "$1" = "$MODDIR/service.sh" ] ;;
    2)
      case "$1" in sh|/system/bin/sh|/bin/sh|/system/bin/mksh) [ "$2" = "$MODDIR/service.sh" ] ;; *) return 1 ;; esac
      ;;
    *) return 1 ;;
  esac
}
service_release_lock() {
  _service_owner=$(cat "$SERVICE_PID" 2>/dev/null)
  [ "$_service_owner" = "$$" ] && rm -f "$SERVICE_PID"
  _manager_owner=$(cat "$DATA_DIR/manager_install.pid" 2>/dev/null)
  case "$_manager_owner" in ''|*[!0-9]*) _manager_owner= ;; esac
  if [ -n "$_manager_owner" ] && ! kill -0 "$_manager_owner" 2>/dev/null; then
    rm -f "$DATA_DIR/manager_install.pid"
  fi
  _service_lock_owner=$(cat "$SERVICE_LOCK/pid" 2>/dev/null)
  if [ "$_service_lock_owner" = "$$" ]; then rm -rf "$SERVICE_LOCK" 2>/dev/null || :; fi
}
service_abort_if_requested
mkdir -p "$DATA_DIR" 2>/dev/null || exit 0
chmod 700 "$DATA_DIR" 2>/dev/null || :
service_abort_if_requested
if ! mkdir "$SERVICE_LOCK" 2>/dev/null; then
  _service_owner=$(cat "$SERVICE_LOCK/pid" 2>/dev/null)
  case "$_service_owner" in ''|*[!0-9]*) _service_owner= ;; esac
  _service_wait=0
  while [ -z "$_service_owner" ] && [ "$_service_wait" -lt 10 ]; do
    sleep 0.1
    _service_owner=$(cat "$SERVICE_LOCK/pid" 2>/dev/null)
    case "$_service_owner" in ''|*[!0-9]*) _service_owner= ;; esac
    _service_wait=$((_service_wait + 1))
  done
  if [ -n "$_service_owner" ] && service_process_matches "$_service_owner"; then
    exit 0
  fi
  _service_stale="$SERVICE_LOCK.stale.$$"
  if ! mv "$SERVICE_LOCK" "$_service_stale" 2>/dev/null; then exit 0; fi
  rm -rf "$_service_stale" 2>/dev/null || :
  mkdir "$SERVICE_LOCK" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "$SERVICE_LOCK/pid" 2>/dev/null || { rmdir "$SERVICE_LOCK" 2>/dev/null || :; exit 0; }
if ! printf '%s\n' "$$" > "$SERVICE_PID.tmp.$$" 2>/dev/null || ! chmod 600 "$SERVICE_PID.tmp.$$" 2>/dev/null || ! mv -f "$SERVICE_PID.tmp.$$" "$SERVICE_PID" 2>/dev/null; then
  rm -f "$SERVICE_PID.tmp.$$"; service_release_lock; exit 0
fi
trap service_release_lock EXIT
trap 'service_release_lock; exit 0' HUP INT TERM
service_abort_if_requested
[ -f "$CONFIG" ] || cp "$MODDIR/config.conf" "$CONFIG"
# Load safety helpers. Build176 preserves user-selected optional feature preferences.
. "$MODDIR/common.sh"
manager_notification_bridge_install || log "persistent notification bridge install deferred; active module RootBridge remains available"
load_config
# Build198 retires the optional loopback LLM path. Migrate an existing ON
# preference to OFF once; Hanni AI now uses the offline diagnostic/control layer.
HANNI_LOCAL_LLM_RETIRE_MARKER="$DATA_DIR/hanni_local_llm_retired_v198"
if [ ! -f "$HANNI_LOCAL_LLM_RETIRE_MARKER" ]; then
  if set_config ENABLE_HANNI_LOCAL_LLM 0; then
    printf '%s\n' '198' > "$HANNI_LOCAL_LLM_RETIRE_MARKER.tmp.$$" &&
      chmod 600 "$HANNI_LOCAL_LLM_RETIRE_MARKER.tmp.$$" 2>/dev/null &&
      mv -f "$HANNI_LOCAL_LLM_RETIRE_MARKER.tmp.$$" "$HANNI_LOCAL_LLM_RETIRE_MARKER" || :
    log "Build198 retired the optional local LLM preference; Hanni AI offline diagnostics are active"
  else
    log "Build198 could not save the local LLM OFF preference; the Manager no longer exposes the endpoint"
  fi
fi
service_abort_if_requested
# Legacy FPSGO is recovery-only in Build180; no native execution path is shipped.
notification_upgrade_migrate || log "notification style migration failed; Manager toggle remains available"
retire_legacy_feature_flags_v171 || log "feature preference compatibility check failed; saved preferences were preserved"
hanni_profile_unification_migrate_v1 || log "Balance+ profile migration incomplete; legacy config remains readable and will retry next boot"
load_config
# Wait for Android boot completion. This service runs in the background.
# Do not abandon startup when vendor ROMs report boot_completed late.
# No profile actions or daemon startup occur before boot is complete.
n=0
late_wait_ticks=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
  service_abort_if_requested
  if [ "$n" -lt 180 ]; then
    sleep 2
    n=$((n + 1))
  else
    if [ "$n" -eq 180 ]; then
      log "Android boot still incomplete after 360 seconds; service remains in safe wait state"
      n=181
    fi
    late_wait_ticks=$((late_wait_ticks + 1))
    if [ "$late_wait_ticks" -ge 30 ]; then
      log "Android boot is still incomplete; continuing safe wait without startup tuning"
      late_wait_ticks=0
    fi
    sleep 10
  fi
done
service_abort_if_requested
load_config
boot_completed=$(getprop sys.boot_completed 2>/dev/null)
log "service started; boot_completed=$boot_completed"
notification_manager_optin_v196_migrate || log "Manager notification opt-in migration incomplete; user can retry from Manager settings"
# Retry the bundled Manager install after PackageManager is fully available.
# The install helper is hash-verified, version-aware and never uninstalls an app.
if [ -f "$MODDIR/companion/install_manager.sh" ]; then
  (
    sh "$MODDIR/companion/install_manager.sh" "$MODDIR" boot >> "$LOG" 2>&1
    manager_install_rc=$?
    case "$manager_install_rc" in
      0) log "Manager install/check completed or bundled APK already matches the installed app" ;;
      3) log "Manager signature conflict reported; existing app/data preserved; no automatic uninstall" ;;
      *) log "Manager install deferred; transient PackageManager failure will be retried on next boot" ;;
    esac
  ) </dev/null >/dev/null 2>&1 &
  log "Manager PackageManager install/recheck scheduled in background; module startup will not wait for APK installation"
else
  log "bundled Manager installer is missing; install Manager APK manually"
fi
service_abort_if_requested
# Recover a native Frame Pacing transaction interrupted by power loss/reboot.
# A fully committed active state is preserved; incomplete writes are rolled back.
hanni_frame_pacing_recover_pending >> "$LOG" 2>&1 || log "native Frame Pacing recovery remains pending; saved journal retained"
# Do not mark success at boot_completed. The only success marker is written by
# boot_guard_mark_success() after the full stability window below.
if [ "$boot_completed" != 1 ]; then
  log "startup tuning skipped because Android boot did not complete within 360 seconds; boot guard attempt remains pending"
  exit 0
fi
service_abort_if_requested
power_safety_migrate || log "power-safety migration incomplete; next service start will retry"
# Discover cpufreq policies only after Android boot has completed; early-boot
# sysfs discovery can be incomplete on vendor kernels and must not consume the
# one-time profile migration marker prematurely.
service_abort_if_requested
hanni_profile_governor_migrate_v176 || log "Build180 non-destructive compatibility migration failed; saved values retained for next boot"
hanni_build183_enable_supported_features_migrate || log "Build183 supported-feature migration incomplete; it will retry next service start"
hanni_build184_touch_runtime_manual_optin_migrate || log "Build184 Touch Runtime migration incomplete; it will retry next service start"
load_config
service_abort_if_requested
scan_module_conflicts >> "$LOG" 2>&1
# Recovery-only: restore exact legacy charging journals from older module builds;
# Build193 no longer exposes or re-arms charging controls.
service_abort_if_requested
hanni_autocut_restore "service-start-legacy-recovery" >> "$LOG" 2>&1 || log "Legacy charging threshold recovery remains pending; journal retained"
hanni_bypass_charge_restore >> "$LOG" 2>&1 || log "Legacy bypass charging recovery remains pending; journal retained"
load_config
service_abort_if_requested
if [ -f "$TOUCH_BACKUP" ] && [ "$ENABLE_TOUCH_RUNTIME_ON" != 1 ]; then restore_touch_runtime >> "$LOG" 2>&1 || log "Touch Runtime-PM recovery remains pending; journal retained"; fi
restore_retired_feature_journals_v171 >> "$LOG" 2>&1 || log "feature preference recovery deferred; saved recovery records retained"
# Reapply only previously opted-in domains with exact Hanni-owned journals.
service_abort_if_requested
if [ "$ENABLE_WIFI_SCAN_THROTTLE" = 1 ]; then apply_wifi_scan_throttle >> "$LOG" 2>&1 || log "Wi-Fi scan throttle reapply deferred"; fi
service_abort_if_requested
if [ "$ENABLE_DSCP" = 1 ]; then
  if [ -f "$DSCP_STATE" ]; then
    # Rules can be lost when Android rebuilds netfilter during boot. Remove only
    # verified Hanni-owned state before recreating it; unknown chains are preserved.
    clear_dscp_rules >> "$LOG" 2>&1 || log "DSCP recovery conflict; existing state retained"
  fi
  service_abort_if_requested
  [ -f "$DSCP_STATE" ] || apply_dscp_profile >> "$LOG" 2>&1 || log "DSCP reapply deferred"
fi
service_abort_if_requested
if [ -f "$APP_QOS_STATE" ] || [ -f "$APP_ISOLATE_STATE" ]; then
  app_network_reapply >> "$LOG" 2>&1 || log "per-app network reapply deferred; UID and ownership checks retained"
fi
service_abort_if_requested
if [ "$ENABLE_TC_SHAPING" = 1 ]; then
  saved_tc_iface=$TC_INTERFACE saved_tc_rate=$TC_RATE tc_recover_rc=0
  if [ -f "$TC_STATE" ]; then
    [ -n "$saved_tc_iface" ] || saved_tc_iface=$(sed -n '1p' "$TC_STATE" 2>/dev/null)
    [ -n "$saved_tc_rate" ] || saved_tc_rate=$(sed -n '2p' "$TC_STATE" 2>/dev/null)
    restore_tc_shaping >> "$LOG" 2>&1 || tc_recover_rc=1
  fi
  service_abort_if_requested
  if [ "$tc_recover_rc" = 0 ]; then
    set_config TC_INTERFACE "$saved_tc_iface" && set_config TC_RATE "$saved_tc_rate" && set_config ENABLE_TC_SHAPING 1 || tc_recover_rc=1
    [ "$tc_recover_rc" = 0 ] && apply_tc_shaping "$saved_tc_iface" "$saved_tc_rate" >> "$LOG" 2>&1 || log "traffic shaping reapply deferred; no foreign qdisc was replaced"
  else
    log "traffic shaping restore/reapply deferred; recovery journal retained"
  fi
fi
# Restore only a legacy boost_ta journal left by an older HanniBomb build.
service_abort_if_requested
kamigo_unseal >> "$LOG" 2>&1 || log "legacy FPSGO mount recovery remains pending; seal manifest retained"
service_abort_if_requested
fpsgo_legacy_restore >> "$LOG" 2>&1 || log "legacy boost_ta state could not be restored; journal retained"
service_abort_if_requested
reapply_display_color >> "$LOG" 2>&1 || log "display color reapply was skipped or failed; saved feature state retained"
service_abort_if_requested
detect >> "$LOG" 2>&1
RECOVERY_BLOCK_APPLY=0
service_abort_if_requested
if [ -f "$DATA_DIR/game_override" ]; then
  restore_game_override no_apply >> "$LOG" 2>&1 || {
    log "game profile recovery deferred; journal retained"
    RECOVERY_BLOCK_APPLY=1
  }
elif [ -f "$DATA_DIR/game_network_override" ]; then
  restore_game_network_override >> "$LOG" 2>&1 || {
    log "game network recovery deferred; journal retained"
    RECOVERY_BLOCK_APPLY=1
  }
fi

# HANNIBOMB_TCP_PENDING_BOOT_RECOVERY_V1
if [ "$RECOVERY_BLOCK_APPLY" = 0 ] &&
   { [ -e "$NETWORK_PENDING" ] || [ -L "$NETWORK_PENDING" ]; }; then
  if [ -f "$NETWORK_PENDING" ] && [ ! -L "$NETWORK_PENDING" ]; then
    if [ ! -s "$NETWORK_PENDING" ]; then
      if rm -f "$NETWORK_PENDING"; then
        log "empty TCP pending journal cleared; no TCP node write was recorded"
      else
        log "empty TCP pending journal could not be cleared; startup apply deferred"
        RECOVERY_BLOCK_APPLY=1
      fi
    elif [ -f "$NETWORK_BACKUP" ] && [ ! -L "$NETWORK_BACKUP" ] && [ -s "$NETWORK_BACKUP" ]; then
      if load_config; then
        recovery_network_enabled=${ENABLE_NETWORK_TWEAKS:-0}
      else
        recovery_network_enabled=invalid
      fi
      log "interrupted TCP transaction detected; running guarded recovery"
      if restore_network_profile >> "$LOG" 2>&1; then
        tcp_boot_restore_rc=0
      else
        tcp_boot_restore_rc=1
      fi
      case "$recovery_network_enabled" in
        1)
          if set_config ENABLE_NETWORK_TWEAKS 1; then
            ENABLE_NETWORK_TWEAKS=1
          else
            tcp_boot_restore_rc=1
            log "saved network preference could not be restored"
          fi
          ;;
        0) ENABLE_NETWORK_TWEAKS=0 ;;
        *)
          tcp_boot_restore_rc=1
          log "saved TCP enable preference is invalid"
          ;;
      esac
      if [ "$tcp_boot_restore_rc" -ne 0 ] ||
         [ -e "$NETWORK_PENDING" ] || [ -L "$NETWORK_PENDING" ] ||
         [ -e "$NETWORK_BACKUP" ] || [ -L "$NETWORK_BACKUP" ] ||
         [ -e "$NETWORK_APPLIED" ] || [ -L "$NETWORK_APPLIED" ]; then
        log "TCP recovery incomplete; journals retained and startup apply deferred"
        RECOVERY_BLOCK_APPLY=1
      else
        log "interrupted TCP transaction recovered; saved network preference preserved"
      fi
    else
      log "TCP pending journal exists but backup is missing, empty, or unsafe; startup apply deferred"
      RECOVERY_BLOCK_APPLY=1
    fi
  else
    log "TCP pending journal is not a regular file; startup apply deferred"
    RECOVERY_BLOCK_APPLY=1
  fi
fi
service_abort_if_requested
if [ "$RECOVERY_BLOCK_APPLY" = 1 ]; then
  log "startup apply deferred until game recovery succeeds"
else
  if apply >> "$LOG" 2>&1; then
    log "startup apply completed"
  else
    apply_rc=$?
    log "startup apply incomplete (rc=$apply_rc); inspect per-domain diagnostics; no automatic rollback was attempted"
  fi
fi
service_abort_if_requested
network_advanced_report >> "$LOG" 2>&1
# Optional PackageManager cache and capability-gated Touch Runtime-PM controls are restored in Build174; unrelated retired domains remain recovery-only.
# Launch long-lived root workers independently of the service-hook shell.
# They do not depend on Manager Activity/Recents and remain guarded by module
# disable/remove markers plus their existing identity-safe PID/lock protocols.
service_launch_root_worker() {
  _slrw_script=$1
  _slrw_label=$2
  service_abort_if_requested
  if command -v nohup >/dev/null 2>&1; then
    nohup /system/bin/sh "$_slrw_script" </dev/null >/dev/null 2>&1 &
  else
    /system/bin/sh "$_slrw_script" </dev/null >/dev/null 2>&1 &
  fi
  _slrw_pid=$!
  log "$_slrw_label detached root worker launch requested pid=$_slrw_pid"
}

# Low-frequency profile/game watcher (hybrid heuristics; optional foreground game list).
service_abort_if_requested
oldpid=$(cat "$DATA_DIR/watcher.pid" 2>/dev/null)
case "$oldpid" in *[!0-9]*|'') oldpid= ;; esac
watcher_alive=0
if [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null; then
  oldcmd=$(tr '\000' ' ' < "/proc/$oldpid/cmdline" 2>/dev/null)
  case "$oldcmd" in *"$MODDIR/watcher.sh"*) watcher_alive=1 ;; esac
fi
if [ "$watcher_alive" = 1 ]; then
  log "watcher already running pid=$oldpid"
else
  rm -f "$DATA_DIR/watcher.pid"
  service_launch_root_worker "$MODDIR/watcher.sh" watcher
fi
# A small root-side watchdog keeps the Shell Engine alive if an OEM process
# manager terminates its detached worker. It is independent of Manager/Recents.
service_abort_if_requested
service_launch_root_worker "$MODDIR/runtime-supervisor.sh" "Hanni background runtime supervisor"
service_notice_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); [ -n "$service_notice_boot" ] || service_notice_boot=unknown
if [ "$(cat "$DATA_DIR/module_on_notice.boot" 2>/dev/null)" != "$service_notice_boot" ]; then
  printf '%s\n' "$service_notice_boot" > "$DATA_DIR/module_on_notice.boot.tmp" && chmod 600 "$DATA_DIR/module_on_notice.boot.tmp" 2>/dev/null && mv -f "$DATA_DIR/module_on_notice.boot.tmp" "$DATA_DIR/module_on_notice.boot" 2>/dev/null || :
  notify_event_async "HanniBomb ON: service dan watcher startup dijadwalkan; buka Manager untuk status aktual." hannibomb-state "HanniBomb · Status" >/dev/null 2>&1 || :
fi

# Hanni Unified Core enters shadow mode only. The Core observes telemetry; the
# existing Shell Engine/watcher remains authoritative for every tuning action.
# Missing/unverified ARM64 binaries are handled as a no-op with explicit status.
service_abort_if_requested
core_supervisor_pid=$(cat "$DATA_DIR/core/supervisor.pid" 2>/dev/null)
case "$core_supervisor_pid" in *[!0-9]*|'') core_supervisor_pid= ;; esac
core_supervisor_alive=0
if [ -n "$core_supervisor_pid" ] && kill -0 "$core_supervisor_pid" 2>/dev/null; then
  core_supervisor_cmd=$(tr '\000' ' ' < "/proc/$core_supervisor_pid/cmdline" 2>/dev/null)
  case "$core_supervisor_cmd" in *"$MODDIR/core-supervisor.sh"*) core_supervisor_alive=1 ;; esac
fi
if [ "$core_supervisor_alive" = 1 ]; then
  log "Hanni Unified Core supervisor already running pid=$core_supervisor_pid"
else
  service_launch_root_worker "$MODDIR/core-supervisor.sh" "Hanni Unified Core shadow supervisor"
fi

# Shell watcher remains the production controller until Rust Core parity tests
# and live-device rollback checks pass. No daemon migration is implied by shadow mode.
# Clear the pending marker only after Android boot completes and the full stability
# window elapses. A restart before that point is counted as an incomplete boot.
load_config
if [ "$ENABLE_BOOT_GUARD" = 1 ]; then
  boot_guard_elapsed=0
  while [ "$boot_guard_elapsed" -lt "$BOOT_GUARD_STABILITY_SECONDS" ]; do
    service_abort_if_requested
    sleep 1
    boot_guard_elapsed=$((boot_guard_elapsed + 1))
  done
  service_abort_if_requested
  boot_guard_mark_success || log "boot guard stability confirmation could not be recorded; pending marker retained"
fi
