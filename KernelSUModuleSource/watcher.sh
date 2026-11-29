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
  _hgn_tmp="$_hgn_file.tmp.$$"
  if printf '%s\n%s\n' "$_hgn_pkg" "$_hgn_boot" > "$_hgn_tmp" &&
     chmod 600 "$_hgn_tmp" 2>/dev/null && mv -f "$_hgn_tmp" "$_hgn_file" 2>/dev/null; then
    notify_event_async "$_hgn_message" hannibomb-game "$_hgn_title" 0 1 >/dev/null 2>&1 || :
    return 0
  fi
  rm -f "$_hgn_tmp"
  log "game notification session marker could not be written for $_hgn_pkg"
  return 1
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
log "watcher started (3-second Game Auto discovery cadence; activity snapshot first, WindowManager and ActivityTaskManager as fallbacks; 30-second idle fallback when Game Auto is OFF; 60-second opt-in cache threshold check; cached sensors; no CPU/GPU frequency polling)"
hanni_apply_recommended_settings_once || log "recommended settings baseline not applied; existing config remains active"
watcher_write_heartbeat || log "watcher heartbeat initialization failed"
thermal_elapsed=0
governor_reconcile_elapsed=0
conflict_scan_elapsed=0
cache_elapsed=0
memory_elapsed=0
last_event_game=
last_event_network=
last_game_heartbeat=0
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
  game_user_hold_active=0
  if [ -n "$current_event_game" ] && hanni_game_user_hold_matches "$current_event_game"; then
    game_user_hold_active=1
  elif [ -f "$GAME_USER_HOLD_STATE" ]; then
    # A different foreground game or a stale boot invalidates the old user's hold.
    rm -f "$GAME_USER_HOLD_STATE"
  fi
  current_event_network=$(core_network_event_state)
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
    if [ -n "$current_event_game" ]; then
      # End any non-game adaptive governor boost before handing this session to
      # Android/OEM GameManager/PowerHAL. The helper compare-restores Hanni's
      # journaled value and preserves external owner changes.
      hanni_workload_game_handoff >> "$LOG" 2>&1 || log "workload handoff recovery reported an error; journal retained when ownership is uncertain"
      if [ -f "$GAME_OVERRIDE" ]; then
        _hga_active_profile=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
      else
        _hga_active_profile=$(hanni_game_app_profile_get "$current_event_game")
      fi
      case "$_hga_active_profile" in performance|balanced|battery) ;; *) _hga_active_profile=performance ;; esac
      if [ "$game_user_hold_active" = 1 ] || [ "$_hga_active_profile" != performance ]; then
        unset HANNIBOMB_AUTO_GAME_SESSION
      else
        HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
      fi
      if [ "$game_user_hold_active" = 1 ]; then
        log "honoring explicit in-game user profile selection for $current_event_game; Game Auto Performance promotion held until game exit"
      elif [ ! -f "$GAME_OVERRIDE" ]; then
        load_config
        case "$MODE" in
          manual|hybrid)
            # Always journal the pre-game mode/profile, including an already-
            # selected Performance profile. This guarantees a deterministic
            # Hybrid return when the foreground game exits.
            game_old_mode=$MODE
            game_old_profile=$PROFILE
            game_target_profile=$(hanni_game_app_profile_get "$current_event_game")
            game_tmp="$GAME_OVERRIDE.tmp.$$"
            if ! printf '%s\n%s\n%s\n%s\n' "$game_old_mode" "$game_old_profile" "$AI_ADAPTIVE" "$game_target_profile" > "$game_tmp" ||
               ! chmod 600 "$game_tmp" 2>/dev/null ||
               ! mv "$game_tmp" "$GAME_OVERRIDE" 2>/dev/null; then
              rm -f "$game_tmp"
              log "game profile journal could not be committed; automatic game transition skipped"
            else
              # Hybrid's optional network and Android Game Mode integrations
              # must capture their original state before MODE changes to manual.
              if [ "$game_old_mode" = hybrid ]; then
                if [ "$game_target_profile" = performance ]; then
                  begin_game_network_override || log "AI TCP game override could not start; leaving TCP as-is"
                  if [ "$game_target_profile" = performance ]; then
                  hanni_go_game_mode_apply_cached "$fg" >> "$LOG" 2>&1 || :
                else
                  hanni_go_game_mode_restore per-app-non-performance >> "$LOG" 2>&1 || :
                fi
                else
                  hanni_go_game_mode_restore per-app-non-performance >> "$LOG" 2>&1 || :
                fi
              else
                hanni_go_game_mode_restore manual-profile >> "$LOG" 2>&1 || log "HanniGO Game Mode restore pending because pre-game mode is manual"
              fi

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
                if [ "$game_apply_rc" = 0 ]; then
                  notify_game_session_once "$fg" "Game $fg terdeteksi. HanniBomb menerapkan kebijakan profil $game_target_profile untuk aplikasi ini. Proteksi termal Android/OEM/kernel tetap berlaku." "HanniBomb · Game Mode"
                else
                  log "game profile apply incomplete for $game_target_profile (rc=$game_apply_rc); temporary profile journal retained for normal game-exit recovery"
                  notify_game_session_once "$fg" "Game $fg terdeteksi; profil $game_target_profile dipilih, tetapi sebagian penerapan tertunda. Jurnal pemulihan tetap disimpan." "HanniBomb · Game Mode"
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
        _hgo_saved_mode=$(sed -n '1p' "$GAME_OVERRIDE" 2>/dev/null)
        _hgo_target_profile=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
        case "$_hgo_target_profile" in performance|balanced|battery) ;; *) _hgo_target_profile=performance ;; esac
        if [ "$_hgo_saved_mode" = hybrid ] && [ "$_hgo_target_profile" = performance ]; then
          hanni_go_game_mode_apply_cached "$fg" >> "$LOG" 2>&1 || :
        fi
      fi
      # Reconcile partial Game Auto applies. The old watcher kept GAME_OVERRIDE
      # after a failed apply but never retried it, leaving the display at Balance.
      if [ "$game_user_hold_active" != 1 ] && [ -f "$GAME_OVERRIDE" ]; then
        load_config
        _hgr_active=$(cat "$ACTIVE_STATE" 2>/dev/null)
        _hgr_target=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
        case "$_hgr_target" in performance|balanced|battery) ;; *) _hgr_target=performance ;; esac
        if [ "$MODE:$PROFILE" != "manual:$_hgr_target" ] || [ "$_hgr_active" != "manual|$_hgr_target|$_hgr_target" ]; then
          _hgr_now=$(date +%s 2>/dev/null); _hgr_last=$(cat "$GAME_PROFILE_RETRY_STATE" 2>/dev/null)
          case "$_hgr_now:$_hgr_last" in *[!0-9:]*|:*) _hgr_last=0 ;; esac
          if [ "$_hgr_now" -ge "$_hgr_last" ] 2>/dev/null && [ $((_hgr_now - _hgr_last)) -ge 15 ] 2>/dev/null; then
            date +%s > "$GAME_PROFILE_RETRY_STATE.tmp.$$" 2>/dev/null && chmod 600 "$GAME_PROFILE_RETRY_STATE.tmp.$$" 2>/dev/null && mv -f "$GAME_PROFILE_RETRY_STATE.tmp.$$" "$GAME_PROFILE_RETRY_STATE" 2>/dev/null || rm -f "$GAME_PROFILE_RETRY_STATE.tmp.$$"
            if [ "$MODE:$PROFILE" != "manual:$_hgr_target" ]; then
              set_config_pair MODE manual PROFILE "$_hgr_target" || log "Game Auto retry could not commit manual/$_hgr_target profile"
              load_config
            fi
            if [ "$_hgr_target" = performance ]; then HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION; else unset HANNIBOMB_AUTO_GAME_SESSION; fi
            apply_selected_profile >> "$LOG" 2>&1 || log "Game Auto $_hgr_target retry still incomplete; will retry after 15 seconds"
          fi
        else
          rm -f "$GAME_PROFILE_RETRY_STATE"
        fi
      fi
    elif [ -f "$GAME_OVERRIDE" ] || [ -f "$GAME_NETWORK_OVERRIDE" ] || [ -f "$HANNI_GO_GAME_MODE_STATE" ] || [ -f "$GAME_USER_HOLD_STATE" ] || { [ -f "$DATA_DIR/game_notification_session.state" ] && [ "$(sed -n '2p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" ]; }; then
      HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
      log "detected game left foreground: ${fg:-unknown}"
      game_notice_pkg=$(sed -n '1p' "$DATA_DIR/game_notification_session.state" 2>/dev/null)
      if [ ! -f "$GAME_OVERRIDE" ]; then
        [ "$ENABLE_NOTIFICATIONS" = 1 ] && notify_event_async "Game ${game_notice_pkg:-yang terdeteksi} selesai. Profil manual/Hybrid yang terakhir dipilih tetap aktif." hannibomb-game "HanniBomb · Game selesai" 0 1 >/dev/null 2>&1 || :
      fi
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
        # A TCP-only override can remain after the user turns off game-profile mode.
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

  # GPU is controlled only through a detected standard devfreq governor, with ownership journal and exact restore.
  if [ -n "$current_event_game" ]; then
    hanni_gpu_game_apply "$current_event_game" >> "$LOG" 2>&1 || log "Adaptive GPU governor deferred; capability/conflict/recovery state preserved"
  else
    hanni_gpu_game_restore >> "$LOG" 2>&1 || log "Adaptive GPU restore pending; ownership journal retained"
  fi
  # Observe manual TCP selection drift without forcing the sysctl back. Linux procfs
  # does not reveal the writer PID, so the report identifies drift, not a fake owner.
  tcp_watch_check >> "$LOG" 2>&1
  # Hybrid mode is refreshed at a low frequency. Apply only when selected state changes.
  load_config
  if [ "$MODE" = hybrid ] && [ -z "$current_event_game" ] && [ ! -f "$GAME_OVERRIDE" ]; then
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
  # Game Auto checks at a bounded three-second cadence in both idle and active
  # sessions. The foreground parser short-circuits expensive fallback dumpsys
  # calls once a configured/recognized game is found; no frame-rate polling is used.
  if [ "$ENABLE_GAME_AUTO_PROFILE" = 1 ]; then
    nap=3
  elif [ "$MODE" = hybrid ] && [ "$PROFILE" = balanced ] &&
       [ "$AI_ADAPTIVE" = 1 ] && [ "$ENABLE_GOVERNOR_CONTROL" = 1 ] &&
       hanni_workload_governor_capable; then
    nap=5
  else
    nap=30
  fi
  thermal_elapsed=$((thermal_elapsed + nap))
  conflict_scan_elapsed=$((conflict_scan_elapsed + nap))
  cache_elapsed=$((cache_elapsed + nap))
  memory_elapsed=$((memory_elapsed + nap))
  governor_reconcile_elapsed=$((governor_reconcile_elapsed + nap))
  # Reconcile an enabled governor preference even when the selected profile did
  # not change. apply_governor_profile uses the existing ownership journal and
  # preserves values that no longer match Hanni's ownership. It writes only
  # scaling_governor; CPU frequency limits and CPU/GPU frequency nodes are untouched.
  if [ "$governor_reconcile_elapsed" -ge 30 ]; then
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
  watcher_write_heartbeat || log "watcher heartbeat refresh failed"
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
