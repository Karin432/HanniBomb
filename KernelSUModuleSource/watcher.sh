#!/system/bin/sh
# Post one game-detection notification per package per boot/session.
notify_game_session_once() {
  _hgn_pkg=$1
  _hgn_message=$2
  _hgn_title=${3:-HanniBomb · Game Mode}
  load_config
  [ "$ENABLE_NOTIFICATIONS" = 1 ] || return 0
  [ -n "$_hgn_pkg" ] || return 1
  _hgn_file="$DATA_DIR/game_notification_session.state"
  _hgn_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  [ -n "$_hgn_boot" ] || _hgn_boot=unknown
  _hgn_old_pkg=$(sed -n '1p' "$_hgn_file" 2>/dev/null)
  _hgn_old_boot=$(sed -n '2p' "$_hgn_file" 2>/dev/null)
  if [ "$_hgn_old_pkg" = "$_hgn_pkg" ] && [ "$_hgn_old_boot" = "$_hgn_boot" ]; then
    return 0
  fi
  # A persistent sequence makes two launches of the same game within one
  # second distinct; time/PID alone is not sufficient for repeated sessions.
  _hgn_seq_file="$DATA_DIR/game_notification_sequence.state"
  _hgn_seq=$(cat "$_hgn_seq_file" 2>/dev/null)
  case "$_hgn_seq" in ''|*[!0-9]*) _hgn_seq=0 ;; esac
  _hgn_seq=$((_hgn_seq + 1))
  [ "$_hgn_seq" -le 999999999 ] 2>/dev/null || _hgn_seq=1
  _hgn_epoch=$(date +%s 2>/dev/null); case "$_hgn_epoch" in ''|*[!0-9]*) _hgn_epoch=0 ;; esac
  _hgn_session="${_hgn_epoch}${_hgn_seq}"
  _hgn_old_session=$(sed -n '3p' "$_hgn_file" 2>/dev/null)
  [ "$_hgn_session" != "$_hgn_old_session" ] || { _hgn_seq=$((_hgn_seq + 1)); _hgn_session="${_hgn_epoch}${_hgn_seq}"; }
  _hgn_seq_tmp="$_hgn_seq_file.tmp.$$"
  _hgn_tmp="$_hgn_file.tmp.$$"
  if ! printf '%s\n' "$_hgn_seq" > "$_hgn_seq_tmp" || ! chmod 600 "$_hgn_seq_tmp" 2>/dev/null || ! mv -f "$_hgn_seq_tmp" "$_hgn_seq_file" 2>/dev/null; then
    rm -f "$_hgn_seq_tmp"; log "game notification sequence could not be committed"; return 1
  fi
  if printf '%s\n%s\n%s\n' "$_hgn_pkg" "$_hgn_boot" "$_hgn_session" > "$_hgn_tmp" &&
     chmod 600 "$_hgn_tmp" 2>/dev/null && mv -f "$_hgn_tmp" "$_hgn_file" 2>/dev/null; then
    rm -f "$DATA_DIR/game_exit_latched.state"
    notify_event_async "Game $_hgn_pkg terdeteksi · Hanni mengaktifkan Performance." hannibomb-game "HanniBomb · Game Mode" 0 game_enter >/dev/null 2>&1 || :
    return 0
  fi
  rm -f "$_hgn_tmp"
  log "game notification session marker could not be written for $_hgn_pkg"
  return 1
}

# One game-exit Toast per completed foreground session. A latch prevents repeats
# while recovery journals are retried on subsequent watcher iterations.
notify_game_session_exit_once() {
  _hgx_pkg=${1:-unknown}
  load_config
  case "$_hgx_pkg" in ''|*[!A-Za-z0-9.]*|*..*|.*|*.) _hgx_pkg=unknown ;; esac
  _hgx_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); [ -n "$_hgx_boot" ] || _hgx_boot=unknown
  _hgx_session=$(sed -n '3p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)
  case "$_hgx_session" in ''|*[!0-9]*)
    _hgx_old_pkg=$(sed -n '1p' "$DATA_DIR/game_exit_latched.state" 2>/dev/null)
    _hgx_old_boot=$(sed -n '2p' "$DATA_DIR/game_exit_latched.state" 2>/dev/null)
    _hgx_session=$(sed -n '3p' "$DATA_DIR/game_exit_latched.state" 2>/dev/null)
    if [ "$_hgx_old_pkg" != "$_hgx_pkg" ] || [ "$_hgx_old_boot" != "$_hgx_boot" ] || [ -z "$_hgx_session" ]; then _hgx_session=$(date +%s 2>/dev/null); fi
    ;;
  esac
  case "$_hgx_session" in ''|*[!0-9]*) _hgx_session=0 ;; esac
  _hgx_exit_file="$DATA_DIR/game_notification_exit.state"
  [ "$(sed -n '1p' "$_hgx_exit_file" 2>/dev/null)" = "$_hgx_pkg" ] &&
  [ "$(sed -n '2p' "$_hgx_exit_file" 2>/dev/null)" = "$_hgx_boot" ] &&
  [ "$(sed -n '3p' "$_hgx_exit_file" 2>/dev/null)" = "$_hgx_session" ] && return 0
  _hgx_tmp="$_hgx_exit_file.tmp.$$"
  if ! printf '%s\n%s\n%s\n' "$_hgx_pkg" "$_hgx_boot" "$_hgx_session" > "$_hgx_tmp" ||
     ! chmod 600 "$_hgx_tmp" 2>/dev/null || ! mv -f "$_hgx_tmp" "$_hgx_exit_file" 2>/dev/null; then
    rm -f "$_hgx_tmp"; log "game-exit Toast latch could not be committed"; return 1
  fi
  printf '%s\n%s\n%s\n' "$_hgx_pkg" "$_hgx_boot" "$_hgx_session" > "$DATA_DIR/game_exit_latched.state.tmp.$$" 2>/dev/null &&
    chmod 600 "$DATA_DIR/game_exit_latched.state.tmp.$$" 2>/dev/null && mv -f "$DATA_DIR/game_exit_latched.state.tmp.$$" "$DATA_DIR/game_exit_latched.state" 2>/dev/null || rm -f "$DATA_DIR/game_exit_latched.state.tmp.$$"
  [ "$ENABLE_NOTIFICATIONS" = 1 ] && notify_event_async "Game $_hgx_pkg selesai · Hanni memulihkan profil." hannibomb-game "HanniBomb · Game selesai" 0 game_exit >/dev/null 2>&1 || :
  return 0
}

umask 077
# Low-frequency local watcher for hybrid adaptive profiles and optional game detection.
MODDIR=${0%/*}
export MODDIR HANNIBOMB_MODDIR="$MODDIR"
DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
if [ ! -d "$MODDIR" ] || [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]; then
  exit 0
fi
. "$MODDIR/common.sh"
WATCHER_LOCK="$DATA_DIR/watcher.lock"
WATCHER_PID="$DATA_DIR/watcher.pid"
WATCHER_HEARTBEAT="$DATA_DIR/watcher.heartbeat"
watcher_lock_owned=0

watcher_lock_owner_alive() {
  owner=$1
  case "$owner" in
    ""|*[!0-9]*) return 1 ;;
  esac
  kill -0 "$owner" 2>/dev/null || return 1
  [ -r "/proc/$owner/cmdline" ] || return 1
  set -- $(tr "\000" "\n" < "/proc/$owner/cmdline" 2>/dev/null)
  case "$#" in
    1) [ "$1" = "$MODDIR/watcher.sh" ] ;;
    2)
      case "$1" in sh|/system/bin/sh|/bin/sh|/system/bin/mksh) [ "$2" = "$MODDIR/watcher.sh" ] ;; *) return 1 ;; esac
      ;;
    *) return 1 ;;
  esac
}

watcher_acquire_lock() {
  if mkdir "$WATCHER_LOCK" 2>/dev/null; then
    printf "%s\n" "$$" > "$WATCHER_LOCK/pid"
    watcher_lock_owned=1
    printf "%s\n" "$$" > "$WATCHER_PID"
    return 0
  fi

  owner=
  lock_pid_ready=0
  lock_wait=0
  while [ "$lock_wait" -lt 3 ]; do
    if [ -s "$WATCHER_LOCK/pid" ]; then
      owner=$(cat "$WATCHER_LOCK/pid" 2>/dev/null)
      case "$owner" in
        ""|*[!0-9]*) owner= ;;
        *) lock_pid_ready=1; break ;;
      esac
    fi
    sleep 1
    lock_wait=$((lock_wait + 1))
  done
  if [ "$lock_pid_ready" != 1 ]; then
    owner=
  fi
  if watcher_lock_owner_alive "$owner"; then
    log "watcher already owned by live pid=$owner; exiting duplicate"
    return 1
  fi

  stale="$DATA_DIR/watcher.lock.stale.$$"
  rm -rf "$stale" 2>/dev/null || :
  if mv "$WATCHER_LOCK" "$stale" 2>/dev/null; then
    rm -rf "$stale" 2>/dev/null || :
  else
    log "watcher lock exists but could not be reclaimed; exiting"
    return 1
  fi

  if ! mkdir "$WATCHER_LOCK" 2>/dev/null; then
    log "watcher lock reclaim race lost; exiting duplicate"
    return 1
  fi

  printf "%s\n" "$$" > "$WATCHER_LOCK/pid"
  watcher_lock_owned=1
  printf "%s\n" "$$" > "$WATCHER_PID"
  return 0
}

watcher_write_heartbeat() {
  _hwh_now=$(date +%s 2>/dev/null)
  case "$_hwh_now" in ''|*[!0-9]*) return 1 ;; esac
  _hwh_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  _hwh_tmp="$WATCHER_HEARTBEAT.tmp.$$"
  if ! {
    printf 'TIMESTAMP=%s\n' "$_hwh_now"
    printf 'BOOT_ID=%s\nPID=%s\n' "${_hwh_boot:-unknown}" "$$"
  } > "$_hwh_tmp" || ! chmod 600 "$_hwh_tmp" 2>/dev/null || ! mv -f "$_hwh_tmp" "$WATCHER_HEARTBEAT" 2>/dev/null; then
    rm -f "$_hwh_tmp"
    return 1
  fi
  return 0
}

watcher_cleanup() {
  [ "$watcher_lock_owned" = 1 ] || return 0

  lock_owner=
  if [ -f "$WATCHER_LOCK/pid" ]; then
    lock_owner=$(cat "$WATCHER_LOCK/pid" 2>/dev/null)
  fi

  if [ "$lock_owner" = "$$" ]; then
    if [ ! -e "$MODDIR/remove" ] && [ ! -L "$MODDIR/remove" ]; then
      [ ! -f "$AUTOCUT_STATE" ] || { HB_DOMAIN_GUARD_CACHE=; hanni_autocut_restore "watcher-exit-legacy-recovery" >> "$LOG" 2>&1 || log "Legacy charging threshold recovery deferred; journal retained"; }
      [ ! -f "$HBC_STATE" ] || { HB_DOMAIN_GUARD_CACHE=; hanni_bypass_charge_restore >> "$LOG" 2>&1 || log "Legacy bypass charging recovery deferred; journal retained"; }
    elif [ -f "$AUTOCUT_STATE" ] || [ -f "$HBC_STATE" ]; then
      log "uninstall marker present; leaving legacy charging journals for uninstall.sh single-owner restoration"
    fi
    hb_owner=$(sed -n 's/^PID=//p' "$WATCHER_HEARTBEAT" 2>/dev/null | head -n 1)
    [ "$hb_owner" = "$$" ] && rm -f "$WATCHER_HEARTBEAT" 2>/dev/null || :
    rm -f "$WATCHER_PID" 2>/dev/null || :
    rm -rf "$WATCHER_LOCK" 2>/dev/null || :
    watcher_lock_owned=0
  fi
}

trap "watcher_cleanup; exit 0" HUP INT TERM
trap "watcher_cleanup" EXIT

if ! watcher_acquire_lock; then
  exit 0
fi
log "watcher started (2-second Game Auto discovery cadence; activity snapshot first, WindowManager and ActivityTaskManager as fallbacks; 30-second idle fallback when Game Auto is OFF; 60-second opt-in cache threshold check; cached sensors; no CPU/GPU frequency polling)"
hanni_apply_recommended_settings_once || log "recommended settings baseline not applied; existing config remains active"
hanni_migrate_sustained_performance_governor || log "sustained Performance governor migration could not complete; saved configuration preserved"
watcher_write_heartbeat || log "watcher heartbeat initialization failed"
thermal_elapsed=0
governor_reconcile_elapsed=0
conflict_scan_elapsed=0
cache_elapsed=0
memory_elapsed=0
workload_elapsed=0
heartbeat_elapsed=0
last_event_game=
last_event_network=
last_game_heartbeat=0
last_tcp_watch=0
last_network_probe=0
gpu_retry_stamp="$DATA_DIR/gpu_game_apply.retry"
core_game_state_synced=0

foreground_package_candidates() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    _fg_test=${TEST_FOREGROUND_PACKAGES:-${TEST_FOREGROUND_PACKAGE:-com.example.home}}
    printf '%s\n' "$_fg_test" | tr ',;' '\n'
    return 0
  fi
  # ActivityManager exposes active resumed/focused records even when Hanni is
  # a floating overlay. Ignore generic task/history ACTIVITY rows so a game
  # left in the back stack cannot trigger Game Auto while another app is active.
  # WindowManager and ActivityTaskManager remain parser-empty fallbacks only.
  _fg_activity=$(dumpsys activity activities 2>/dev/null | hanni_extract_activity_packages)
  if [ -n "$_fg_activity" ]; then
    printf '%s\n' "$_fg_activity" | awk 'NF && !seen[$0]++'
    return 0
  fi
  _fg_windows=$(dumpsys window windows 2>/dev/null | hanni_extract_activity_packages)
  if [ -n "$_fg_windows" ]; then
    printf '%s\n' "$_fg_windows" | awk 'NF && !seen[$0]++'
    return 0
  fi
  _fg_top=$(dumpsys activity top 2>/dev/null | hanni_extract_top_activity_package)
  printf '%s\n' "$_fg_top" | awk 'NF && !seen[$0]++'
}

foreground_package() {
  foreground_package_candidates | sed -n '1p'
}

core_network_event_state() {
  net_iface=$(ip route show default 2>/dev/null | awk 'NR==1 {for (i=1; i<=NF; i++) if ($i=="dev") {print $(i+1); exit}}')
  [ -n "$net_iface" ] || net_iface=$(ip -6 route show default 2>/dev/null | awk 'NR==1 {for (i=1; i<=NF; i++) if ($i=="dev") {print $(i+1); exit}}')
  case "$net_iface" in
    '' ) printf 'offline\n'; return 0 ;;
    *[!A-Za-z0-9_.-]* ) printf 'unknown\n'; return 0 ;;
  esac
  case "$net_iface" in
    wlan*|wifi*) printf 'wifi-%s\n' "$net_iface" ;;
    rmnet*|ccmni*|pdp*|wwan*) printf 'mobile-%s\n' "$net_iface" ;;
    tun*|wg*|vpn*) printf 'vpn-%s\n' "$net_iface" ;;
    *) printf 'connected-%s\n' "$net_iface" ;;
  esac
}

while :; do
  # Stop if the module is removed or disabled; do not leave a hidden daemon running.
  [ -d "$MODDIR" ] || break
  { [ -f "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]; } && break
  load_config
  fg=
  fg_candidates=
  current_event_game=
  if [ "$ENABLE_GAME_AUTO_PROFILE" = 1 ]; then
    fg_candidates=$(foreground_package_candidates)
    fg=$(printf '%s\n' "$fg_candidates" | sed -n '1p')
    current_event_game=$(hanni_game_package_from_candidates "$fg_candidates" "$GAME_PACKAGES" 2>/dev/null || :)
    # Use the positively identified game package for Android Game Mode and
    # the profile journal even when HanniBomb's overlay is the top-resumed app.
    [ -n "$current_event_game" ] && fg=$current_event_game
  fi
  hanni_write_game_detection_state "$fg_candidates" "$current_event_game" || log "game detection diagnostic snapshot could not be updated"
  hanni_write_game_active_state "$current_event_game" || log "game detector state snapshot could not be updated"
  # Legacy per-game user holds are retired: detected games always use Performance.
  [ ! -f "$GAME_USER_HOLD_STATE" ] || rm -f "$GAME_USER_HOLD_STATE"
  network_probe_now=$(date +%s 2>/dev/null)
  case "$network_probe_now" in ''|*[!0-9]*) network_probe_now=0 ;; esac
  if [ "$last_network_probe" = 0 ] || [ "$network_probe_now" -ge "$last_network_probe" ] 2>/dev/null && [ $((network_probe_now - last_network_probe)) -ge 15 ] 2>/dev/null; then
    current_event_network=$(core_network_event_state)
    last_network_probe=$network_probe_now
  else
    current_event_network=$last_event_network
  fi
  if [ "$current_event_network" != "$last_event_network" ]; then
    if hanni_core_notify_event NETWORK_CHANGE "$current_event_network"; then
      notify_feature_transition "Koneksi jaringan berubah: $current_event_network." hannibomb-network "HanniBomb · Koneksi"
      last_event_network=$current_event_network
    fi
  fi
  if [ "$core_game_state_synced" != 1 ]; then
    # Clear a stale pre-reboot game marker, then seed the currently foreground game.
    if hanni_core_notify_event GAME_END ""; then
      if [ -z "$current_event_game" ] || hanni_core_notify_event GAME_START "$current_event_game"; then
        last_event_game=$current_event_game
        heartbeat_now=$(date +%s 2>/dev/null)
        case "$heartbeat_now" in ''|*[!0-9]*) heartbeat_now=0 ;; esac
        last_game_heartbeat=$heartbeat_now
        core_game_state_synced=1
      fi
    fi
  elif [ "$current_event_game" != "$last_event_game" ]; then
    transition_ok=1
    if [ -n "$last_event_game" ]; then
      hanni_core_notify_event GAME_END "$last_event_game" || transition_ok=0
    fi
    if [ "$transition_ok" = 1 ] && [ -n "$current_event_game" ]; then
      hanni_core_notify_event GAME_START "$current_event_game" || transition_ok=0
    fi
    if [ "$transition_ok" = 1 ]; then
      last_event_game=$current_event_game
      heartbeat_now=$(date +%s 2>/dev/null)
      case "$heartbeat_now" in ''|*[!0-9]*) heartbeat_now=0 ;; esac
      last_game_heartbeat=$heartbeat_now
    fi
  fi
  # Keep Core's boot-scoped game context fresh without high-frequency IPC.
  # A 60-second heartbeat pairs with the Core's 180-second stale-event TTL.
  if [ "$core_game_state_synced" = 1 ] && [ -n "$current_event_game" ]; then
    heartbeat_now=$(date +%s 2>/dev/null)
    case "$heartbeat_now" in ''|*[!0-9]*) heartbeat_now=0 ;; esac
    if [ "$heartbeat_now" -gt 0 ] &&
       [ "$heartbeat_now" -ge "$last_game_heartbeat" ] &&
       [ $((heartbeat_now - last_game_heartbeat)) -ge 60 ]; then
      if hanni_core_notify_event GAME_START "$current_event_game"; then
        last_game_heartbeat=$heartbeat_now
      fi
    fi
  else
    last_game_heartbeat=0
  fi
  if [ "$ENABLE_GAME_AUTO_PROFILE" = 1 ]; then
    if [ -n "$current_event_game" ] && [ -f "$GAME_OVERRIDE" ]; then
      _hgs_notice_pkg=$(sed -n '1p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)
      _hgs_notice_boot=$(sed -n '2p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)
      _hgs_live_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
      if [ -n "$_hgs_notice_pkg" ] && [ "$_hgs_notice_pkg" != "$current_event_game" ] && [ "$_hgs_notice_boot" = "$_hgs_live_boot" ]; then
        notify_game_session_exit_once "$_hgs_notice_pkg"
        rm -f "$DATA_DIR/game_notification_session.state"
      fi
      _hgs_go_pkg=$(sed -n 's/^PACKAGE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)
      if [ -n "$_hgs_go_pkg" ] && [ "$_hgs_go_pkg" != "$current_event_game" ]; then
        hanni_go_game_mode_restore game-switch >> "$LOG" 2>&1 || log "previous game's Android Game Mode restore pending; journal retained and no new per-game Game Mode write will overwrite it"
        [ -f "$HANNI_GO_GAME_MODE_STATE" ] || rm -f "$DATA_DIR/hanni_go_game_mode_attempt"
      fi
    fi
    if [ -n "$current_event_game" ]; then
      # End any non-game adaptive governor boost before handing this session to
      # Android/OEM GameManager/PowerHAL. The helper compare-restores Hanni's
      # journaled value and preserves external owner changes.
      if [ ! -f "$GAME_OVERRIDE" ]; then
        hanni_workload_game_handoff >> "$LOG" 2>&1 || log "workload handoff recovery reported an error; journal retained when ownership is uncertain"
      fi
      _hga_active_profile=performance
      if [ -f "$GAME_OVERRIDE" ]; then
        _hga_saved_target=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
        if [ "$_hga_saved_target" != performance ]; then
          _hga_tmp="$GAME_OVERRIDE.tmp.$$"
          if [ "$(wc -l < "$GAME_OVERRIDE" 2>/dev/null)" -ge 3 ] && { sed -n '1,3p' "$GAME_OVERRIDE"; printf 'performance\n'; } > "$_hga_tmp" && chmod 600 "$_hga_tmp" 2>/dev/null && mv -f "$_hga_tmp" "$GAME_OVERRIDE" 2>/dev/null; then
            log "migrated legacy per-game target to mandatory Performance for $current_event_game"
          else
            rm -f "$_hga_tmp"
            log "could not safely migrate an old game journal; retaining it for recovery and retry"
          fi
        fi
      fi
      HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
      if [ ! -f "$GAME_OVERRIDE" ]; then
        load_config
        case "$MODE" in
          manual|hybrid)
            # Always journal the pre-game mode/profile, including an already-
            # selected Performance profile. This guarantees a deterministic
            # Hybrid return when the foreground game exits.
            game_old_mode=$MODE
            game_old_profile=$PROFILE
            game_target_profile=$(hanni_game_profile_target)
            game_tmp="$GAME_OVERRIDE.tmp.$$"
            if ! printf '%s\n%s\n%s\n%s\n' "$game_old_mode" "$game_old_profile" "$AI_ADAPTIVE" "$game_target_profile" > "$game_tmp" ||
               ! chmod 600 "$game_tmp" 2>/dev/null ||
               ! mv "$game_tmp" "$GAME_OVERRIDE" 2>/dev/null; then
              rm -f "$game_tmp"
              log "game profile journal could not be committed; automatic game transition skipped"
            else
              # Hybrid's optional network integration must capture its
              # original state before MODE changes to manual.
              if [ "$game_old_mode" = hybrid ] && [ "$game_target_profile" = performance ]; then
                begin_game_network_override || log "AI TCP game override could not start; leaving TCP as-is"
              fi
              # Android Game Mode is optional; do not delay Hanni CPU Performance.
              log "configured game detected in foreground: $fg; switching temporarily to manual $game_target_profile (saved $game_old_mode/$game_old_profile)"
              date +%s > "$GAME_PROFILE_RETRY_STATE.tmp.$$" 2>/dev/null && chmod 600 "$GAME_PROFILE_RETRY_STATE.tmp.$$" 2>/dev/null && mv -f "$GAME_PROFILE_RETRY_STATE.tmp.$$" "$GAME_PROFILE_RETRY_STATE" 2>/dev/null || rm -f "$GAME_PROFILE_RETRY_STATE.tmp.$$"
              if set_config_pair MODE manual PROFILE "$game_target_profile"; then
                game_apply_rc=0
                if [ "$game_target_profile" = performance ]; then
                  HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
                  apply_selected_profile >> "$LOG" 2>&1 || game_apply_rc=$?
                else
                  unset HANNIBOMB_AUTO_GAME_SESSION
                  apply_selected_profile >> "$LOG" 2>&1 || game_apply_rc=$?
                fi
                # Apply OEM Android Game Mode only after Hanni has attempted
                # its mandatory Performance profile transition.
                hanni_go_game_mode_apply_cached "$fg" >> "$LOG" 2>&1 || log "Android Game Mode PERFORMANCE unavailable; Hanni CPU/GPU guarded fallback remains active"
                if [ "$game_apply_rc" = 0 ]; then
                  notify_game_session_once "$fg" "Game $fg terdeteksi. HanniBomb wajib menerapkan Performance. Proteksi termal Android/OEM/kernel tetap aktif." "HanniBomb · Game Mode"
                else
                  log "game profile apply incomplete for $game_target_profile (rc=$game_apply_rc); temporary profile journal retained for normal game-exit recovery"
                  notify_game_session_once "$fg" "Game $fg terdeteksi; Performance sedang diselaraskan. Jurnal pemulihan tetap disimpan." "HanniBomb · Game Mode"
                fi
              else
                log "game profile config commit failed; attempting network and Android Game Mode rollback"
                hanni_go_game_mode_restore game-entry-failed >> "$LOG" 2>&1 || log "Android Game Mode rollback pending; journal retained"
                if restore_game_network_override; then
                  rm -f "$GAME_OVERRIDE"
                else
                  log "game profile journal retained because network rollback is incomplete"
                fi
              fi
            fi
            ;;
          *)
            log "game $fg detected while MODE=$MODE; automatic profile transition is unavailable for this mode"
            notify_game_session_once "$fg" "Game $fg terdeteksi, tetapi mode profil HanniBomb saat ini tidak mendukung pergantian otomatis." "HanniBomb · Game Mode"
            ;;
        esac
      elif [ ! -f "$HANNI_GO_GAME_MODE_STATE" ]; then
        # Recover Android Game Mode integration for a game session inherited
        # across an update. A verified package/mode check still gates every write.
        hanni_go_game_mode_apply_cached "$fg" >> "$LOG" 2>&1 || log "Android Game Mode re-attach unavailable; mandatory Hanni Performance remains active"
      fi
      # Reconcile partial Game Auto applies. The old watcher kept GAME_OVERRIDE
      # after a failed apply but never retried it, leaving the display at Balance.
      if [ -f "$GAME_OVERRIDE" ]; then
        load_config
        _hgr_active=$(cat "$ACTIVE_STATE" 2>/dev/null)
        _hgr_target=performance
        _hgr_saved_target=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
        if [ "$_hgr_saved_target" != performance ]; then
          _hgr_tmp="$GAME_OVERRIDE.tmp.$$"
          if [ "$(wc -l < "$GAME_OVERRIDE" 2>/dev/null)" -ge 3 ] && { sed -n '1,3p' "$GAME_OVERRIDE"; printf 'performance\n'; } > "$_hgr_tmp" && chmod 600 "$_hgr_tmp" 2>/dev/null && mv -f "$_hgr_tmp" "$GAME_OVERRIDE" 2>/dev/null; then :; else rm -f "$_hgr_tmp"; fi
        fi
        if [ "$MODE:$PROFILE" != "manual:$_hgr_target" ] || [ "$_hgr_active" != "manual|$_hgr_target|$_hgr_target" ]; then
          _hgr_now=$(date +%s 2>/dev/null); _hgr_last=$(cat "$GAME_PROFILE_RETRY_STATE" 2>/dev/null)
          case "$_hgr_now:$_hgr_last" in *[!0-9:]*|:*) _hgr_last=0 ;; esac
          if [ "$_hgr_now" -ge "$_hgr_last" ] 2>/dev/null && [ $((_hgr_now - _hgr_last)) -ge 5 ] 2>/dev/null; then
            date +%s > "$GAME_PROFILE_RETRY_STATE.tmp.$$" 2>/dev/null && chmod 600 "$GAME_PROFILE_RETRY_STATE.tmp.$$" 2>/dev/null && mv -f "$GAME_PROFILE_RETRY_STATE.tmp.$$" "$GAME_PROFILE_RETRY_STATE" 2>/dev/null || rm -f "$GAME_PROFILE_RETRY_STATE.tmp.$$"
            if [ "$MODE:$PROFILE" != "manual:$_hgr_target" ]; then
              set_config_pair MODE manual PROFILE "$_hgr_target" || log "Game Auto retry could not commit manual/$_hgr_target profile"
              load_config
            fi
            if [ "$_hgr_target" = performance ]; then HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION; else unset HANNIBOMB_AUTO_GAME_SESSION; fi
            apply_selected_profile >> "$LOG" 2>&1 || log "Game Auto $_hgr_target retry still incomplete; will retry after 5 seconds"
          fi
        else
          rm -f "$GAME_PROFILE_RETRY_STATE"
        fi
      fi
      _hga_notice_pkg=$(sed -n '1p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)
      if [ "$current_event_game" != "$_hga_notice_pkg" ]; then
        notify_game_session_once "$current_event_game" "Game $current_event_game terdeteksi · Hanni mengaktifkan Performance." "HanniBomb · Game Mode"
      fi
    elif [ -f "$GAME_OVERRIDE" ] || [ -f "$GAME_NETWORK_OVERRIDE" ] || [ -f "$HANNI_GO_GAME_MODE_STATE" ] || [ -f "$GAME_USER_HOLD_STATE" ] || { [ -f "$DATA_DIR/game_notification_session.state" ] && [ "$(sed -n '2p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" ]; }; then
      HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
      log "detected game left foreground: ${fg:-unknown}"
      game_notice_pkg=$(sed -n '1p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)
      [ -n "$game_notice_pkg" ] || game_notice_pkg=$(sed -n '1p' "$GAME_OVERRIDE" 2>/dev/null)
      [ -n "$game_notice_pkg" ] || game_notice_pkg=$(sed -n '1p' "$GAME_NETWORK_OVERRIDE" 2>/dev/null)
      notify_game_session_exit_once "${game_notice_pkg:-unknown}"
      rm -f "$DATA_DIR/game_notification_session.state" "$GAME_USER_HOLD_STATE" "$GAME_PROFILE_RETRY_STATE"
      hanni_go_game_mode_restore game-exit >> "$LOG" 2>&1 || log "HanniGO Game Mode recovery pending after game exit; journal retained"
      rm -f "$DATA_DIR/hanni_go_game_mode_attempt"
      if [ -f "$GAME_OVERRIDE" ]; then
        # restore_game_override owns both profile and linked TCP restoration.
        # It restores configuration only; explicitly re-apply the saved profile
        # so a temporary Performance governor cannot remain after game exit.
        if restore_game_override; then
          unset HANNIBOMB_AUTO_GAME_SESSION
          HANNIBOMB_GAME_RETURN=1; export HANNIBOMB_GAME_RETURN
          load_config
          HANNIBOMB_FAST_SENSORS=1 select_profile
          if apply_selected_profile; then
            log "game-exit profile reconciled: MODE=$MODE PROFILE=$PROFILE SELECTED=$SELECTED_PROFILE"
          else
            log "game-exit profile apply incomplete; original governor journal retained for recovery"
            notify_event_async "Game selesai, tetapi penerapan ulang Hybrid belum lengkap. Jurnal pemulihan HanniBomb tetap disimpan." hannibomb-warning "HanniBomb · Pemulihan profil" >/dev/null 2>&1 || :
          fi
          unset HANNIBOMB_GAME_RETURN
        else
          log "game-exit profile restore did not complete; recovery journal retained"
        fi
      else
        # A TCP-only override can remain after the game Performance feature is disabled.
        restore_game_network_override
      fi
    fi
  elif [ -f "$GAME_OVERRIDE" ] || [ -f "$GAME_NETWORK_OVERRIDE" ] || [ -f "$HANNI_GO_GAME_MODE_STATE" ] || [ -f "$GAME_USER_HOLD_STATE" ]; then
    HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
    hanni_go_game_mode_restore game-auto-disabled >> "$LOG" 2>&1 || log "HanniGO Game Mode recovery pending while game auto is disabled"
    rm -f "$DATA_DIR/hanni_go_game_mode_attempt" "$GAME_USER_HOLD_STATE" "$GAME_PROFILE_RETRY_STATE"
    if [ -f "$GAME_OVERRIDE" ]; then
      if restore_game_override; then
        unset HANNIBOMB_AUTO_GAME_SESSION
        load_config
        HANNIBOMB_FAST_SENSORS=1 select_profile
        apply_selected_profile >> "$LOG" 2>&1 || log "game-auto-disabled profile reconciliation failed; recovery state retained"
      fi
    else
      restore_game_network_override
    fi
  fi

  # A safety-hold marker belongs only to the current foreground game session.
  # Clear it after game exit (or when Game Auto Profile is disabled) so a future
  # session can emit its own state transition and notification.
  [ -n "$current_event_game" ] || rm -f "$GAME_SAFETY_HOLD_STATE"

  # GPU capability scans are not part of the 2-second foreground-detection path.
  # Apply on game entry and retry unsupported/failed probes at most once per 60 seconds.
  if [ -n "$current_event_game" ] && [ "$ENABLE_GPU_ADAPTIVE" = 1 ]; then
    if [ ! -f "$GPU_DEVFREQ_STATE" ]; then
      gpu_now=$(date +%s 2>/dev/null); gpu_last=$(cat "$gpu_retry_stamp" 2>/dev/null)
      case "$gpu_now:$gpu_last" in *[!0-9:]*|:*) gpu_last=0 ;; esac
      if [ "$gpu_now" -ge "$gpu_last" ] 2>/dev/null && [ $((gpu_now - gpu_last)) -ge 60 ] 2>/dev/null || [ ! -s "$gpu_retry_stamp" ]; then
        printf '%s\n' "$gpu_now" > "$gpu_retry_stamp.tmp.$$" 2>/dev/null && chmod 600 "$gpu_retry_stamp.tmp.$$" 2>/dev/null && mv -f "$gpu_retry_stamp.tmp.$$" "$gpu_retry_stamp" 2>/dev/null || rm -f "$gpu_retry_stamp.tmp.$$"
        hanni_gpu_game_apply "$current_event_game" >> "$LOG" 2>&1 || log "Adaptive GPU governor deferred; capability/conflict/recovery state preserved"
      fi
    fi
  elif [ -f "$GPU_DEVFREQ_STATE" ]; then
    hanni_gpu_game_restore >> "$LOG" 2>&1 || log "Adaptive GPU restore pending; ownership journal retained"
  else
    rm -f "$gpu_retry_stamp"
  fi
  # TCP drift audit is status-only and sampled once per 30 seconds, not on every game poll.
  tcp_now=$(date +%s 2>/dev/null); case "$tcp_now" in ''|*[!0-9]*) tcp_now=0 ;; esac
  if [ "$last_tcp_watch" = 0 ] || { [ "$tcp_now" -ge "$last_tcp_watch" ] 2>/dev/null && [ $((tcp_now - last_tcp_watch)) -ge 30 ] 2>/dev/null; }; then
    tcp_watch_check >> "$LOG" 2>&1
    last_tcp_watch=$tcp_now
  fi
  # Balance+ workload telemetry is sampled every two seconds; only a confirmed state change is applied.
  load_config
  if [ "$MODE" = hybrid ] && [ -z "$current_event_game" ] && [ ! -f "$GAME_OVERRIDE" ] && [ "$workload_elapsed" -ge 2 ]; then
    workload_elapsed=0
    # Refresh hard safety state before collecting workload samples. Adaptive
    # selection supports the unified Hybrid Balance+ profile with its shared
    # base governor and an explicitly enabled supported pair.
    HANNIBOMB_FAST_SENSORS=1 select_profile
    if [ "${AI_SAFETY_GUARD_ACTIVE:-0}" = 1 ]; then
      hanni_workload_adaptive_reset hard_safety_guard || log "workload state reset failed under safety guard"
    else
      hanni_workload_adaptive_tick || log "workload adaptive sample failed; no new boost authorized"
    fi
    HANNIBOMB_FAST_SENSORS=1 select_profile
    desired="$MODE|$PROFILE|$SELECTED_PROFILE"
    active=$(cat "$ACTIVE_STATE" 2>/dev/null)
    if [ "$desired" != "$active" ]; then
      log "adaptive watcher detected state change: $active -> $desired"
      if apply_selected_profile; then
        hanni_core_notify_event PROFILE_CHANGE "$SELECTED_PROFILE" || :
      else
        apply_rc=$?
        log "adaptive profile apply failed (rc=$apply_rc); clearing boost and attempting journaled rollback to the configured profile"
        _hwa_failed_mode=$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE" 2>/dev/null | head -n 1)
        if [ "$_hwa_failed_mode" = boost ]; then
          hanni_workload_adaptive_reset governor_apply_failed || log "adaptive failure state reset failed"
          apply_selected_profile || log "adaptive Balance rollback incomplete; CPU ownership journal retained for recovery"
        fi
      fi
    fi
  fi
  unset HANNIBOMB_AUTO_GAME_SESSION
  # Game Auto checks at a bounded two-second cadence in both idle and active
  # sessions. The foreground parser short-circuits expensive fallback dumpsys
  # calls once a configured/recognized game is found; no frame-rate polling is used.
  if [ "$ENABLE_GAME_AUTO_PROFILE" = 1 ]; then
    nap=2
  elif [ "$MODE" = hybrid ] && [ "$PROFILE" = balanced ] &&
       [ "$AI_ADAPTIVE" = 1 ] && [ "$ENABLE_GOVERNOR_CONTROL" = 1 ] &&
       hanni_workload_governor_capable; then
    nap=2
  else
    nap=30
  fi
  thermal_elapsed=$((thermal_elapsed + nap))
  conflict_scan_elapsed=$((conflict_scan_elapsed + nap))
  workload_elapsed=$((workload_elapsed + nap))
  heartbeat_elapsed=$((heartbeat_elapsed + nap))
  cache_elapsed=$((cache_elapsed + nap))
  memory_elapsed=$((memory_elapsed + nap))
  governor_reconcile_elapsed=$((governor_reconcile_elapsed + nap))
  # Reconcile an enabled governor preference even when the selected profile did
  # not change. apply_governor_profile uses the existing ownership journal and
  # preserves values that no longer match Hanni's ownership. It writes only
  # scaling_governor; CPU frequency limits and CPU/GPU frequency nodes are untouched.
  # Reconcile more often only while a game is active. The governor backend's
  # read-only fast path avoids conflict scans and sysfs writes when already correct.
  governor_reconcile_interval=30
  if [ -n "$current_event_game" ] || [ -f "$GAME_OVERRIDE" ]; then
    governor_reconcile_interval=10
  fi
  if [ "$governor_reconcile_elapsed" -ge "$governor_reconcile_interval" ]; then
    governor_reconcile_elapsed=0
    load_config
    if [ "$ENABLE_GOVERNOR_CONTROL" = 1 ] && [ ! -f "$GAME_OVERRIDE" ]; then
      HANNIBOMB_FAST_SENSORS=1 select_profile
      apply_governor_profile "$SELECTED_PROFILE" >> "$LOG" 2>&1 || log "periodic governor reconciliation deferred; ownership journal preserved"
    fi
  fi
  # PackageManager cache pruning is opt-in, threshold-based and rate-limited by
  # cache_auto_maintenance() to at most once per 24 hours. No app data is deleted.
  if [ "$cache_elapsed" -ge 60 ]; then
    # Cache pruning is background maintenance. Never start it during an active
    # game session; defer until the user returns to idle to avoid storage I/O jank.
    if [ -n "$current_event_game" ] || [ -f "$GAME_OVERRIDE" ]; then
      log "automatic PackageManager cache maintenance deferred during active game session"
    else
      cache_auto_maintenance >> "$LOG" 2>&1 || log "automatic PackageManager cache maintenance reported an error"
    fi
    hanni_memory_controller_tick >> "$LOG" 2>&1 || log "HanniMemory PSI maintenance check failed"
    cache_elapsed=0
  fi
  if [ "$memory_elapsed" -ge 20 ]; then
    hanni_memory_whitelist_tick >> "$LOG" 2>&1 || log "HanniMemory whitelist tick failed"
    memory_elapsed=0
  fi
  thermal_interval=30
  if [ -n "$current_event_game" ] || [ -f "$GAME_OVERRIDE" ]; then thermal_interval=15; fi
  if [ "$thermal_elapsed" -ge "$thermal_interval" ]; then
    HANNIBOMB_FORCE_SENSOR_REFRESH=1
    record_thermal_transition
    unset HANNIBOMB_FORCE_SENSOR_REFRESH
    thermal_elapsed=0
  fi
  # Conflict inventory is expensive and rarely changes; guarded writes still force
  # a fresh scan immediately before mutation, so background refresh can be slower.
  if [ "$conflict_scan_elapsed" -ge 300 ]; then
    scan_module_conflicts >> "$LOG" 2>&1
    conflict_scan_elapsed=0
  fi
  # Durable process heartbeat is independent of game state. This lets the Core
  # supervisor distinguish an idle watcher from a dead watcher without fabricating GAME_START.
  if [ "$heartbeat_elapsed" -ge 10 ]; then
    watcher_write_heartbeat || log "watcher heartbeat refresh failed"
    heartbeat_elapsed=0
  fi
  # A one-iteration switch exists only for deterministic source-level simulation tests.
  [ "${HANNIBOMB_TEST_ONCE:-0}" = 1 ] && break
  sleep "$nap"
done
hanni_gpu_game_restore >> "$LOG" 2>&1 || log "GPU devfreq restore remains pending after watcher shutdown"
if [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]; then
  # Commit synchronously before watcher cleanup so disable/uninstall cannot
  # remove the module-side writer before the final event reaches the durable queue.
  notify_event "HanniBomb OFF: pengawas berhenti; nilai yang masih dimiliki Hanni dipulihkan atau dijurnal." hannibomb-state "HanniBomb · Status" >/dev/null 2>&1 || :
fi
watcher_cleanup
log "watcher stopped"
exit 0
