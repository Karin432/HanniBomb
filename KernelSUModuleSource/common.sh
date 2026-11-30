#!/system/bin/sh
umask 077
# HanniBomb shared functions. Source this file; do not execute it as a command.
MODDIR=${HANNIBOMB_MODDIR:-${MODDIR:-${0%/*}}}
hanni_module_shutdown_requested() {
  _hms_moddir=${MODDIR:-${HANNIBOMB_MODDIR:-}}
  [ -n "$_hms_moddir" ] || return 1
  [ ! -d "$_hms_moddir" ] || [ -e "$_hms_moddir/disable" ] || [ -L "$_hms_moddir/disable" ] || [ -e "$_hms_moddir/remove" ] || [ -L "$_hms_moddir/remove" ]
}

DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
CONFIG="$DATA_DIR/config.conf"
# Source-only status/restore code may still load this file during uninstall.
# Do not recreate or chmod private state after the remove/disable barrier.
if ! hanni_module_shutdown_requested; then
  mkdir -p "$DATA_DIR" 2>/dev/null
  chmod 700 "$DATA_DIR" 2>/dev/null || :
fi
LOG="$DATA_DIR/service.log"
HB_DOMAIN_GUARD_CACHE=
CPU_BACKUP="$DATA_DIR/governor_backup.tsv"
CPU_APPLIED="$DATA_DIR/governor_applied.tsv"
GPU_DEVFREQ_STATE="$DATA_DIR/gpu_devfreq.state"
WIFI_BACKUP="$DATA_DIR/wifi_scan_throttle_original"
TOUCH_BACKUP="$DATA_DIR/touch_power_backup.tsv"
NETWORK_BACKUP="$DATA_DIR/network_sysctl_backup.tsv"
NETWORK_APPLIED="$DATA_DIR/network_sysctl_applied.tsv"
NETWORK_PENDING="$DATA_DIR/network_sysctl_pending.tsv"
TCP_MONITOR_STATE="$DATA_DIR/tcp_monitor_state"
TCP_MONITOR_LOG="$DATA_DIR/tcp_monitor.log"
APP_QOS_STATE="$DATA_DIR/app_qos_state.tsv"
APP_ISOLATE_STATE="$DATA_DIR/app_isolate_state.tsv"
DNS_BACKUP="$DATA_DIR/private_dns_backup"
DNS_LAST="$DATA_DIR/private_dns_last"
DNS_PENDING="$DATA_DIR/private_dns_pending"
DNS_AUDIT_STATE="$DATA_DIR/dns_audit_state"
ACTIVE_STATE="$DATA_DIR/active_state"
WORKLOAD_ADAPTIVE_STATE="$DATA_DIR/workload_adaptive.state"
WORKLOAD_CPU_SAMPLE_STATE="$DATA_DIR/workload_cpu_sample.state"
GAME_OVERRIDE="$DATA_DIR/game_override"
GAME_ACTIVE_STATE="$DATA_DIR/game_active.state"
GAME_DETECTION_STATE="$DATA_DIR/game_detection.state"
GAME_USER_HOLD_STATE="$DATA_DIR/game_user_hold.state"
GAME_PROFILE_RETRY_STATE="$DATA_DIR/game_profile_retry.state"
RECOMMENDED_SETTINGS_MARKER="$DATA_DIR/recommended_settings_v1.applied"
HANNI_GO_GAME_MODE_STATE="$DATA_DIR/hanni_go_game_mode.state"
GAME_NETWORK_OVERRIDE="$DATA_DIR/game_network_override"
TC_STATE="$DATA_DIR/tc_state"
DSCP_STATE="$DATA_DIR/dscp_state"
CACHE_LAST_RUN="$DATA_DIR/cache_clean_last_run"
CACHE_AUTO_LAST_RUN="$DATA_DIR/cache_auto_last_run"
THERMAL_ALERT_STATE="$DATA_DIR/thermal_alert_state"
AI_GUARD_STATE="$DATA_DIR/ai_battery_guard.state"
AI_BATTERY_GUARD_LATCH="$DATA_DIR/ai_battery_guard.latch"
AI_THERMAL_GUARD_LATCH="$DATA_DIR/ai_thermal_guard.latch"
GAME_SAFETY_HOLD_STATE="$DATA_DIR/game_safety_hold.state"
BOOT_GUARD_PENDING="$DATA_DIR/boot_guard.pending"
BOOT_GUARD_REACHED="$DATA_DIR/boot_guard.reached"
BOOT_GUARD_FAILURES="$DATA_DIR/boot_guard.failures"
BOOT_GUARD_STATUS="$DATA_DIR/boot_guard.status"
MODULE_CONFLICTS="$DATA_DIR/module_conflicts.tsv"
SF_COLOR_BACKUP="$DATA_DIR/sf_color_original"
MANAGER_HISTORY="$DATA_DIR/manager_change_history.log"
SF_COLOR_LAST="$DATA_DIR/sf_color_last"
NATIVE_COLOR_BACKUP="$DATA_DIR/native_color_original"
NATIVE_COLOR_LAST="$DATA_DIR/native_color_last"
if ! hanni_module_shutdown_requested; then
  mkdir -p "$DATA_DIR" 2>/dev/null
  [ -f "$CONFIG" ] || cp "$MODDIR/config.conf" "$CONFIG" 2>/dev/null
fi

hanni_core_binary() {
  # CoreNext is the only launchable Core. A legacy marker from an older
  # installation must fail closed; do not execute the stripped legacy ELF.
  _hcb_selected=$(cat "$DATA_DIR/core/core.selected" 2>/dev/null)
  case "$_hcb_selected" in
    next)
      [ -x "$MODDIR/bin/hanni-core-next" ] || return 1
      printf '%s\n' "$MODDIR/bin/hanni-core-next"
      return 0
      ;;
    legacy|'') return 1 ;;
    *) return 1 ;;
  esac
}

# HANNIBOMB_CORE_EVENT_BRIDGE_V1
# Keep Core IPC separate from notify_event(), which is the Android notification
# queue API later in this file. Core remains advisory/shadow-only: these calls
# persist telemetry and never apply CPU/GPU frequency or thermal settings.
hanni_core_notify_event() {
  [ "$#" -ge 1 ] && [ "$#" -le 2 ] || return 2
  _hcne_event=$1
  _hcne_value=${2-}
  hanni_module_shutdown_requested && return 1

  # Core can be disabled independently; treat missing keys as the shipped
  # enabled/shadow defaults for upgrades from earlier config revisions.
  _hcne_ai=$(awk -F= '$1=="ENABLE_HANNI_AI_CORE" {v=$2} END {print v}' "$CONFIG" 2>/dev/null)
  _hcne_enabled=$(awk -F= '$1=="ENABLE_UNIFIED_CORE" {v=$2} END {print v}' "$CONFIG" 2>/dev/null)
  _hcne_mode=$(awk -F= '$1=="UNIFIED_CORE_MODE" {v=$2} END {print v}' "$CONFIG" 2>/dev/null)
  [ -n "$_hcne_ai" ] || _hcne_ai=1
  [ -n "$_hcne_enabled" ] || _hcne_enabled=1
  [ -n "$_hcne_mode" ] || _hcne_mode=shadow
  [ "$_hcne_ai" = 1 ] && [ "$_hcne_enabled" = 1 ] && [ "$_hcne_mode" = shadow ] || return 1

  # Explicit event/value contract matches both shipped Core protocols.
  case "$_hcne_event" in
    GAME_START)
      [ -n "$_hcne_value" ] || return 2
      ;;
    GAME_END)
      ;;
    NETWORK_CHANGE)
      [ -n "$_hcne_value" ] || return 2
      ;;
    PROFILE_CHANGE)
      case "$_hcne_value" in balanced|performance|battery) ;; *) return 2 ;; esac
      ;;
    THERMAL_GUARD)
      case "$_hcne_value" in hot|normal) ;; *) return 2 ;; esac
      ;;
    BOOT_READY)
      case "$_hcne_value" in ready|1) ;; *) return 2 ;; esac
      ;;
    SAMPLE)
      ;;
    *) return 2 ;;
  esac

  # Core accepts bounded ASCII tokens only. Empty is permitted solely for
  # GAME_END (clear current context) and SAMPLE (no payload).
  case "$_hcne_value" in
    *[!A-Za-z0-9._-]*) [ -z "$_hcne_value" ] || return 2 ;;
  esac
  [ "${#_hcne_value}" -le 200 ] || return 2
  [ -d "$DATA_DIR/core" ] && [ ! -L "$DATA_DIR/core" ] || return 1
  _hcne_bin=$(hanni_core_binary) || return 1
  "$_hcne_bin" --event "$_hcne_event" --value "$_hcne_value" --state-dir "$DATA_DIR/core" >/dev/null 2>&1
}

manager_toast_bridge_token_ensure() {
  [ -d "$DATA_DIR" ] && [ ! -L "$DATA_DIR" ] || return 1
  _mtb_file="$DATA_DIR/manager_toast_bridge.token"
  [ ! -L "$_mtb_file" ] || return 1
  if [ -f "$_mtb_file" ]; then
    _mtb_old=$(cat "$_mtb_file" 2>/dev/null)
    case "$_mtb_old" in *[!0-9a-f]*|'') _mtb_old= ;; esac
    if [ "${#_mtb_old}" -eq 64 ]; then
      chmod 0600 "$_mtb_file" 2>/dev/null || return 1
      return 0
    fi
  fi
  _mtb_token=$(od -An -N32 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
  case "$_mtb_token" in *[!0-9a-f]*|'') return 1 ;; esac
  [ "${#_mtb_token}" -eq 64 ] || return 1
  _mtb_tmp="$_mtb_file.tmp.$$"
  if ! printf '%s\n' "$_mtb_token" > "$_mtb_tmp" || ! chmod 0600 "$_mtb_tmp" 2>/dev/null || ! mv -f "$_mtb_tmp" "$_mtb_file" 2>/dev/null; then
    rm -f "$_mtb_tmp" 2>/dev/null || :
    return 1
  fi
  return 0
}

manager_notification_bridge_install() {
  _mnb_src="$MODDIR/companion/manager_notification_bridge.sh"
  _mnb_dst="$DATA_DIR/manager_notification_bridge.sh"
  [ -f "$_mnb_src" ] && [ ! -L "$_mnb_src" ] || return 1
  [ ! -L "$DATA_DIR" ] || return 1
  mkdir -p "$DATA_DIR" 2>/dev/null || return 1
  [ -d "$DATA_DIR" ] && [ ! -L "$DATA_DIR" ] || return 1
  [ ! -L "$_mnb_dst" ] || return 1
  _mnb_tmp="$_mnb_dst.tmp.$$"
  rm -f "$_mnb_tmp" 2>/dev/null || :
  cp "$_mnb_src" "$_mnb_tmp" 2>/dev/null || { rm -f "$_mnb_tmp"; return 1; }
  chmod 0700 "$_mnb_tmp" 2>/dev/null || { rm -f "$_mnb_tmp"; return 1; }
  mv -f "$_mnb_tmp" "$_mnb_dst" 2>/dev/null || { rm -f "$_mnb_tmp"; return 1; }
  manager_toast_bridge_token_ensure || log "background Toast bridge token is not ready; Manager will retry token provisioning"
  return 0
}


manager_notification_queue_prune() {
  _mnq_dir=$1
  _mnq_now=$2
  _mnq_ttl=2592000   # 30 days; expired events are removed, pending recent events are never evicted.
  _mnq_max=1024      # hard disk bound; overflow is reported rather than silently discarding events.
  [ -d "$_mnq_dir" ] || return 1
  for _mnq_file in "$_mnq_dir"/event.*; do
    case "$_mnq_file" in *.tmp) continue ;; esac
    [ -f "$_mnq_file" ] || continue
    _mnq_record=$(cat "$_mnq_file" 2>/dev/null)
    _mnq_stamp=${_mnq_record%%\|*}
    case "$_mnq_stamp:$_mnq_now" in *[!0-9:]*|:*) continue ;; esac
    if [ "$_mnq_stamp" -le 0 ] 2>/dev/null || [ "$_mnq_now" -lt "$_mnq_stamp" ] 2>/dev/null; then
      continue
    fi
    if [ $((_mnq_now - _mnq_stamp)) -gt "$_mnq_ttl" ] 2>/dev/null; then
      rm -f "$_mnq_file" 2>/dev/null || return 1
    fi
  done
  _mnq_count=0
  for _mnq_file in "$_mnq_dir"/event.*; do
    case "$_mnq_file" in *.tmp) continue ;; esac
    [ -f "$_mnq_file" ] && _mnq_count=$((_mnq_count + 1))
  done
  if [ "$_mnq_count" -ge "$_mnq_max" ]; then
    log "notification queue full ($_mnq_count); refusing to discard unacknowledged events"
    return 1
  fi
  return 0
}


load_config() {
  MODE=hybrid PROFILE=balanced AI_ADAPTIVE=1 AI_LOW_BATTERY=20 AI_THERMAL_STATUS_LIMIT=4
  ENABLE_BOOT_GUARD=1 BOOT_GUARD_MAX_FAILURES=2 BOOT_GUARD_STABILITY_SECONDS=90
  ENABLE_HANNI_AI_CORE=1 ENABLE_UNIFIED_CORE=1 UNIFIED_CORE_MODE=shadow ENABLE_HANNI_LOCAL_LLM=0 HANNI_LOCAL_LLM_PORT=8080 HANNI_LOCAL_LLM_MODEL=local-model
  AI_BATTERY_RELEASE=25 AI_BATTERY_TEMP_ENTER=450 AI_BATTERY_TEMP_RELEASE=420 AI_THERMAL_RELEASE_LIMIT=2
  ENABLE_GOVERNOR_CONTROL=1 ENABLE_GAME_AUTO_PROFILE=1 GAME_AUTO_DETECT_ALL=1 ENABLE_HANNI_GO_ANDROID_MODE=1 ENABLE_KAMIGO_FPSGO=0 ENABLE_NOTIFICATIONS=1 NOTIFICATION_STYLE=short_cute GAME_PACKAGES=com.dts.freefiremax
  ENABLE_AUTO_CACHE_CLEAN=0 CACHE_AUTO_MIN_FREE_GB=2 CACHE_AUTO_TARGET_FREE_GB=4
  ENABLE_MEMORY_CONTROLLER=0 MEMORY_PROFILE=auto ENABLE_MEMORY_WHITELIST=0
  ENABLE_DSCP=0 DSCP_PORT=27015 DSCP_VALUE=46 DSCP_PROTOCOL=udp
  ENABLE_TC_SHAPING=0 TC_INTERFACE= TC_RATE=10
  GOVERNOR_BALANCED=schedutil GOVERNOR_PERFORMANCE=schedutil GOVERNOR_WORKLOAD_BOOST=performance GOVERNOR_BATTERY=conservative ENABLE_GPU_ADAPTIVE=1
  _hcfg_balance_governor_seen=0
  ENABLE_WIFI_SCAN_THROTTLE=0 ENABLE_TOUCH_RUNTIME_ON=0 ENABLE_HANNI_REFRESH_UNLOCK=0 ENABLE_NETWORK_TWEAKS=1 ENABLE_NETWORK_AUTO_PROFILE=0 NETWORK_PRESET=balanced NETWORK_CUSTOM_CC=auto NETWORK_CUSTOM_BUFFER=2097152 NETWORK_PING_TARGET=one.one.one.one NETWORK_IP_FAMILY=dual ENABLE_CONFLICT_PROTECTION=1 LANGUAGE=id COLOR_SCALE=1.2 LOG_MAX_LINES=300
  while IFS='=' read -r key value; do
    case "$key" in
      MODE) case "$value" in hybrid|manual) MODE=$value ;; esac ;;
      PROFILE) case "$value" in balanced|performance|battery) PROFILE=$value ;; multitasking) PROFILE=balanced ;; esac ;;
      AI_ADAPTIVE) case "$value" in 0|1) AI_ADAPTIVE=$value ;; esac ;;
      AI_LOW_BATTERY) case "$value" in *[!0-9]*|'') ;; *) [ "$value" -ge 5 ] 2>/dev/null && [ "$value" -le 50 ] 2>/dev/null && AI_LOW_BATTERY=$value ;; esac ;;
      AI_THERMAL_STATUS_LIMIT) case "$value" in 3|4|5|6) AI_THERMAL_STATUS_LIMIT=$value ;; esac ;;
      ENABLE_GOVERNOR_CONTROL) case "$value" in 0|1) ENABLE_GOVERNOR_CONTROL=$value ;; esac ;;
      ENABLE_BOOT_GUARD) case "$value" in 0|1) ENABLE_BOOT_GUARD=$value ;; esac ;;
      ENABLE_HANNI_AI_CORE) case "$value" in 0|1) ENABLE_HANNI_AI_CORE=$value ;; esac ;;
      ENABLE_UNIFIED_CORE) case "$value" in 0|1) ENABLE_UNIFIED_CORE=$value ;; esac ;;
      ENABLE_HANNI_LOCAL_LLM) case "$value" in 0|1) ENABLE_HANNI_LOCAL_LLM=$value ;; esac ;;
      HANNI_LOCAL_LLM_PORT) [ "$value" = 8080 ] && HANNI_LOCAL_LLM_PORT=8080 ;;
      HANNI_LOCAL_LLM_MODEL) case "$value" in ''|*[!A-Za-z0-9._:-]*) ;; *) [ "${#value}" -le 64 ] && HANNI_LOCAL_LLM_MODEL=$value ;; esac ;;
      UNIFIED_CORE_MODE) case "$value" in shadow) UNIFIED_CORE_MODE=shadow ;; esac ;;
      BOOT_GUARD_MAX_FAILURES) case "$value" in 1|2|3) BOOT_GUARD_MAX_FAILURES=$value ;; esac ;;
      BOOT_GUARD_STABILITY_SECONDS) case "$value" in 30|60|90|120|180|240|300) BOOT_GUARD_STABILITY_SECONDS=$value ;; esac ;;
      AI_BATTERY_RELEASE) case "$value" in *[!0-9]*|'') ;; *) [ "$value" -ge 21 ] 2>/dev/null && [ "$value" -le 40 ] 2>/dev/null && AI_BATTERY_RELEASE=$value ;; esac ;;
      AI_BATTERY_TEMP_ENTER) case "$value" in 430|440|450|460|470|480) AI_BATTERY_TEMP_ENTER=$value ;; esac ;;
      AI_BATTERY_TEMP_RELEASE) case "$value" in 390|400|410|420|430|440) AI_BATTERY_TEMP_RELEASE=$value ;; esac ;;
      AI_THERMAL_RELEASE_LIMIT) case "$value" in 0|1|2|3) AI_THERMAL_RELEASE_LIMIT=$value ;; esac ;;
      ENABLE_AUTO_CACHE_CLEAN) case "$value" in 0|1) ENABLE_AUTO_CACHE_CLEAN=$value ;; esac ;;
      CACHE_AUTO_MIN_FREE_GB) case "$value" in 1|2|3|4|5|6|7) CACHE_AUTO_MIN_FREE_GB=$value ;; esac ;;
      CACHE_AUTO_TARGET_FREE_GB) case "$value" in 2|3|4|5|6|7|8) CACHE_AUTO_TARGET_FREE_GB=$value ;; esac ;;
      ENABLE_GAME_AUTO_PROFILE) case "$value" in 0|1) ENABLE_GAME_AUTO_PROFILE=$value ;; esac ;;
      GAME_AUTO_DETECT_ALL) case "$value" in 0|1) GAME_AUTO_DETECT_ALL=$value ;; esac ;;
      ENABLE_HANNI_GO_ANDROID_MODE) case "$value" in 0|1) ENABLE_HANNI_GO_ANDROID_MODE=$value ;; esac ;;
      ENABLE_MEMORY_CONTROLLER) case "$value" in 0|1) ENABLE_MEMORY_CONTROLLER=$value ;; esac ;;
      MEMORY_PROFILE) case "$value" in auto|performance|multitasking|stability|default) MEMORY_PROFILE=$value ;; esac ;;
      ENABLE_MEMORY_WHITELIST) case "$value" in 0|1) ENABLE_MEMORY_WHITELIST=$value ;; esac ;;
      ENABLE_KAMIGO_FPSGO) ENABLE_KAMIGO_FPSGO=0 ;; # native engine removed in Build180
      ENABLE_NOTIFICATIONS) case "$value" in 0|1) ENABLE_NOTIFICATIONS=$value ;; esac ;;
      NOTIFICATION_STYLE) case "$value" in cute|short_cute) NOTIFICATION_STYLE=short_cute ;; esac ;;
      GAME_PACKAGES) case "$value" in ''|*[!A-Za-z0-9._,]*|,*|*,|*,,*) ;; *) GAME_PACKAGES=$value ;; esac ;;
      ENABLE_DSCP) case "$value" in 0|1) ENABLE_DSCP=$value ;; esac ;;
      DSCP_PORT) case "$value" in *[!0-9]*|'') ;; *) [ "$value" -ge 1 ] 2>/dev/null && [ "$value" -le 65535 ] 2>/dev/null && DSCP_PORT=$value ;; esac ;;
      DSCP_VALUE) case "$value" in *[!0-9]*|'') ;; *) [ "$value" -ge 0 ] 2>/dev/null && [ "$value" -le 63 ] 2>/dev/null && DSCP_VALUE=$value ;; esac ;;
      DSCP_PROTOCOL) case "$value" in tcp|udp|both) DSCP_PROTOCOL=$value ;; esac ;;
      ENABLE_TC_SHAPING) case "$value" in 0|1) ENABLE_TC_SHAPING=$value ;; esac ;;
      TC_INTERFACE) case "$value" in *[!A-Za-z0-9_.:-]*|'') ;; *) TC_INTERFACE=$value ;; esac ;;
      TC_RATE) case "$value" in *[!0-9]*|'') ;; *) [ "$value" -ge 2 ] 2>/dev/null && [ "$value" -le 100 ] 2>/dev/null && TC_RATE=$value ;; esac ;;
      GOVERNOR_MULTITASKING)
        # Legacy CPU governor key: import through the one-time Balance+ migration.
        case "$value" in ''|*[!A-Za-z0-9_.-]*) ;; *)
          if [ "${_hcfg_balance_governor_seen:-0}" != 1 ] && [ ${#value} -le 64 ]; then GOVERNOR_BALANCED=$value; fi ;;
        esac ;;
      GOVERNOR_BALANCED) case "$value" in ''|*[!A-Za-z0-9_.-]*) ;; *) [ ${#value} -le 64 ] && GOVERNOR_BALANCED=$value && _hcfg_balance_governor_seen=1 ;; esac ;;
      GOVERNOR_PERFORMANCE) case "$value" in ''|*[!A-Za-z0-9_.-]*) ;; *) [ ${#value} -le 64 ] && GOVERNOR_PERFORMANCE=$value ;; esac ;;
      GOVERNOR_WORKLOAD_BOOST) case "$value" in ''|*[!A-Za-z0-9_.-]*) ;; *) [ ${#value} -le 64 ] && GOVERNOR_WORKLOAD_BOOST=$value ;; esac ;;
      GOVERNOR_BATTERY) case "$value" in ''|*[!A-Za-z0-9_.-]*) ;; *) [ ${#value} -le 64 ] && GOVERNOR_BATTERY=$value ;; esac ;;
      ENABLE_GPU_ADAPTIVE) case "$value" in 0|1) ENABLE_GPU_ADAPTIVE=$value ;; esac ;;
      ENABLE_WIFI_SCAN_THROTTLE) case "$value" in 0|1) ENABLE_WIFI_SCAN_THROTTLE=$value ;; esac ;;
      ENABLE_TOUCH_RUNTIME_ON) case "$value" in 0|1) ENABLE_TOUCH_RUNTIME_ON=$value ;; esac ;;
      ENABLE_HANNI_REFRESH_UNLOCK) case "$value" in 0|1) ENABLE_HANNI_REFRESH_UNLOCK=$value ;; esac ;;
      ENABLE_NETWORK_TWEAKS) case "$value" in 0|1) ENABLE_NETWORK_TWEAKS=$value ;; esac ;;
      NETWORK_PRESET) case "$value" in balanced|game|streaming|download|custom) NETWORK_PRESET=$value ;; multitasking) NETWORK_PRESET=balanced ;; esac ;;
      ENABLE_NETWORK_AUTO_PROFILE) case "$value" in 0|1) ENABLE_NETWORK_AUTO_PROFILE=$value ;; esac ;;
      NETWORK_CUSTOM_CC) case "$value" in auto|*[!A-Za-z0-9_.-]*|'') ;; *) NETWORK_CUSTOM_CC=$value ;; esac ;;
      NETWORK_CUSTOM_BUFFER) case "$value" in *[!0-9]*|'') ;; *) [ "$value" -ge 262144 ] 2>/dev/null && [ "$value" -le 16777216 ] 2>/dev/null && NETWORK_CUSTOM_BUFFER=$value ;; esac ;;
      NETWORK_PING_TARGET) case "$value" in *[!A-Za-z0-9._:-]*|'') ;; *) NETWORK_PING_TARGET=$value ;; esac ;;
      NETWORK_IP_FAMILY) case "$value" in ipv4|ipv6|dual) NETWORK_IP_FAMILY=$value ;; esac ;;
      ENABLE_CONFLICT_PROTECTION) case "$value" in 0|1) ENABLE_CONFLICT_PROTECTION=$value ;; esac ;;
      LANGUAGE) case "$value" in id|en) LANGUAGE=$value ;; esac ;;
      COLOR_SCALE) case "$value" in 1.0|1.1|1.2|1.3|1.4|1.5|1.6|1.7|1.8|1.9|2.0) COLOR_SCALE=$value ;; esac ;;
      LOG_MAX_LINES) case "$value" in *[!0-9]*|'') ;; *) LOG_MAX_LINES=$value ;; esac ;;
    esac
  done < "$CONFIG"
}


# HanniBomb Universal Game Detection. Explicitly selected package IDs take
# precedence; otherwise use Android ApplicationInfo CATEGORY_GAME metadata.
# Dumpsys is only queried on cache misses, then cached for one day.
hanni_is_game_package() {
  # Explicit allowlist wins. Android CATEGORY_GAME is positive evidence;
  # CATEGORY_UNDEFINED (-1) is inconclusive and must fall through to GameManager.
  _hgp_pkg=${1:-}
  _hgp_manual=${2:-${GAME_PACKAGES:-}}
  [ -n "$_hgp_pkg" ] || return 1
  case "$_hgp_pkg" in *[!A-Za-z0-9.]*|*..*|.*|*.) return 1 ;; *.*) ;; *) return 1 ;; esac
  case ",$_hgp_manual," in *,"$_hgp_pkg,"*) return 0 ;; esac
  [ "${GAME_AUTO_DETECT_ALL:-1}" = 1 ] || return 1

  _hgp_dir="$DATA_DIR/game_category_cache"
  _hgp_file="$_hgp_dir/$_hgp_pkg.state"
  _hgp_now=$(date +%s 2>/dev/null)
  _hgp_now_valid=1
  case "$_hgp_now" in ''|*[!0-9]*) _hgp_now=0; _hgp_now_valid=0 ;; esac
  if [ "$_hgp_now_valid" = 1 ] && [ -r "$_hgp_file" ]; then
    _hgp_result=$(sed -n '1p' "$_hgp_file" 2>/dev/null)
    _hgp_stamp=$(sed -n '2p' "$_hgp_file" 2>/dev/null)
    case "$_hgp_stamp" in ''|*[!0-9]*) _hgp_stamp=0 ;; esac
    case "$_hgp_result" in game|not_game) _hgp_ttl=86400 ;; unknown) _hgp_ttl=60 ;; *) _hgp_ttl=0 ;; esac
    if [ "$_hgp_ttl" -gt 0 ] && [ "$_hgp_now" -ge "$_hgp_stamp" ] 2>/dev/null &&
       [ $((_hgp_now - _hgp_stamp)) -lt "$_hgp_ttl" ] 2>/dev/null; then
      [ "$_hgp_result" = game ] && return 0
      return 1
    fi
  fi

  _hgp_dump=
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_GAME_PACKAGE_DUMP_ROOT:-}" ]; then
    [ -r "$HB_GAME_PACKAGE_DUMP_ROOT/$_hgp_pkg.txt" ] && _hgp_dump=$(cat "$HB_GAME_PACKAGE_DUMP_ROOT/$_hgp_pkg.txt" 2>/dev/null)
  elif command -v dumpsys >/dev/null 2>&1; then
    _hgp_dump=$(dumpsys package "$_hgp_pkg" 2>/dev/null)
  fi
  mkdir -p "$_hgp_dir" 2>/dev/null || :
  _hgp_category_unknown=1
  if [ -n "$_hgp_dump" ]; then
    if printf '%s\n' "$_hgp_dump" | grep -Eiq '(^|[^A-Za-z0-9_])category[=:][[:space:]]*(0|GAME|CATEGORY_GAME)([^A-Za-z0-9_]|$)'; then
      if [ "$_hgp_now_valid" = 1 ]; then
        _hgp_tmp="$_hgp_file.tmp.$$"
        if (umask 077; printf 'game\n%s\n' "$_hgp_now" > "$_hgp_tmp") 2>/dev/null && chmod 600 "$_hgp_tmp" 2>/dev/null && mv -f "$_hgp_tmp" "$_hgp_file" 2>/dev/null; then :; else rm -f "$_hgp_tmp"; fi
      fi
      return 0
    fi
    if printf '%s\n' "$_hgp_dump" | grep -Eiq '(^|[^A-Za-z0-9_])category[=:][[:space:]]*(-1|UNDEFINED)([^A-Za-z0-9_]|$)'; then
      _hgp_category_unknown=1
    elif printf '%s\n' "$_hgp_dump" | grep -Eiq '(^|[^A-Za-z0-9_])category[=:][[:space:]]*([1-9][0-9]*|SOCIAL|PRODUCTIVITY|AUDIO|VIDEO|IMAGE|NEWS|MAPS|ACCESSIBILITY)([^A-Za-z0-9_]|$)'; then
      if [ "$_hgp_now_valid" = 1 ]; then
        _hgp_tmp="$_hgp_file.tmp.$$"
        if (umask 077; printf 'not_game\n%s\n' "$_hgp_now" > "$_hgp_tmp") 2>/dev/null && chmod 600 "$_hgp_tmp" 2>/dev/null && mv -f "$_hgp_tmp" "$_hgp_file" 2>/dev/null; then :; else rm -f "$_hgp_tmp"; fi
      fi
      return 1
    fi
  fi

  # GameManager fallback is required for UNDEFINED package categories and is
  # accepted only when its complete mode response validates strictly.
  _hgp_modes=$(hanni_go_game_modes "$_hgp_pkg" 2>/dev/null || :)
  if [ -n "$_hgp_modes" ] && hanni_go_game_mode_parse "$_hgp_modes" >/dev/null 2>&1; then
    if [ "$_hgp_now_valid" = 1 ]; then
      _hgp_tmp="$_hgp_file.tmp.$$"
      if (umask 077; printf 'game\n%s\n' "$_hgp_now" > "$_hgp_tmp") 2>/dev/null && chmod 600 "$_hgp_tmp" 2>/dev/null && mv -f "$_hgp_tmp" "$_hgp_file" 2>/dev/null; then :; else rm -f "$_hgp_tmp"; fi
    fi
    return 0
  fi

  _hgp_cache_value=
  if printf '%s\n' "$_hgp_modes" | grep -Eiq 'not of game type|must specify game category'; then
    _hgp_cache_value=not_game
  elif [ "$_hgp_category_unknown" = 1 ] || printf '%s\n' "$_hgp_modes" | grep -Eiq 'current mode:[[:space:]]*unsupported,[[:space:]]*available game modes:[[:space:]]*\[[[:space:]]*\]|available game modes:[[:space:]]*\[[[:space:]]*\]'; then
    _hgp_cache_value=unknown
  fi
  if [ -n "$_hgp_cache_value" ] && [ "$_hgp_now_valid" = 1 ]; then
    _hgp_tmp="$_hgp_file.tmp.$$"
    if (umask 077; printf '%s\n%s\n' "$_hgp_cache_value" "$_hgp_now" > "$_hgp_tmp") 2>/dev/null && chmod 600 "$_hgp_tmp" 2>/dev/null && mv -f "$_hgp_tmp" "$_hgp_file" 2>/dev/null; then :; else rm -f "$_hgp_tmp"; fi
  fi
  return 1
}

# Select the first positively identified game from all visible/resumed package
# candidates. This lets the detector look past HanniBomb's own floating overlay
# and other top-resumed utility windows without treating an arbitrary app as a game.
hanni_game_package_from_candidates() {
  _hgpc_candidates=${1:-}
  _hgpc_manual=${2:-${GAME_PACKAGES:-}}
  for _hgpc_pkg in $_hgpc_candidates; do
    case "$_hgpc_pkg" in
      com.hannibomb.manager|com.hannibomb.manager.*) continue ;;
    esac
    if hanni_is_game_package "$_hgpc_pkg" "$_hgpc_manual"; then
      printf '%s\n' "$_hgpc_pkg"
      return 0
    fi
  done
  return 1
}

# Parse only positively foreground/resumed Android activity records.
# Do not consume generic "ACTIVITY package/.Class" task/history rows from
# `dumpsys activity activities`: those can describe a game behind the launcher
# or another app and caused false Game Auto promotions while idle. The
# abbreviated Android component form "package/.MainActivity" remains valid.
hanni_extract_activity_packages() {
  awk '
    /(^|[[:space:]])(topResumedActivity|mResumedActivity|ResumedActivity|mCurrentFocus|mFocusedApp)[=:]/ {
      line=$0
      while (match(line, /[A-Za-z_][A-Za-z0-9_.]*\/[A-Za-z0-9_.$]+/)) {
        token=substr(line, RSTART, RLENGTH)
        sub(/\/.*/, "", token)
        if (token ~ /^[A-Za-z_][A-Za-z0-9_.]*$/ && token ~ /\./ && !seen[token]++) print token
        line=substr(line, RSTART+RLENGTH)
      }
    }
  '
}

# `dumpsys activity top` has a dedicated ACTIVITY header. Parse only its first
# header record, and never apply this broad form to the complete task list.
hanni_extract_top_activity_package() {
  awk '
    /^ACTIVITY[[:space:]]+/ && !found {
      found=1
      line=$0
      if (match(line, /[A-Za-z_][A-Za-z0-9_.]*\/[A-Za-z0-9_.$]+/)) {
        token=substr(line, RSTART, RLENGTH)
        sub(/\/.*/, "", token)
        if (token ~ /^[A-Za-z_][A-Za-z0-9_.]*$/ && token ~ /\./) print token
      }
    }
  '
}

# Publish the watcher-observed game separately from the temporary profile
# override journal. Manager status accepts this only for the current boot and
# a short freshness window, so a killed/stale watcher cannot claim a live game.
hanni_write_game_active_state() {
  _hwas_pkg=${1:-none}
  case "$_hwas_pkg" in
    none|'') _hwas_pkg=none ;;
    *[!A-Za-z0-9.]*|*..*|.*|*.) return 1 ;;
    *.*) ;;
    *) return 1 ;;
  esac
  _hwas_now=$(date +%s 2>/dev/null)
  case "$_hwas_now" in ''|*[!0-9]*) return 1 ;; esac
  _hwas_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  case "$_hwas_boot" in ''|*[!A-Za-z0-9-]*) _hwas_boot=unknown ;; esac
  _hwas_tmp="$GAME_ACTIVE_STATE.tmp.$$"
  if (umask 077; printf '%s\n%s\n%s\n' "$_hwas_pkg" "$_hwas_now" "$_hwas_boot" > "$_hwas_tmp") 2>/dev/null &&
     chmod 600 "$_hwas_tmp" 2>/dev/null && mv -f "$_hwas_tmp" "$GAME_ACTIVE_STATE" 2>/dev/null; then
    return 0
  fi
  rm -f "$_hwas_tmp" 2>/dev/null || :
  return 1
}

# Persist the exact package candidates seen by the watcher for diagnosis.
# This is diagnostic-only: candidates are never promoted to games without
# explicit allowlist or positive Android CATEGORY_GAME evidence.
hanni_write_game_detection_state() {
  _hgds_candidates=${1:-}
  _hgds_game=${2:-none}
  _hgds_now=$(date +%s 2>/dev/null)
  case "$_hgds_now" in ''|*[!0-9]*) return 1 ;; esac
  _hgds_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  case "$_hgds_boot" in ''|*[!A-Za-z0-9-]*) _hgds_boot=unknown ;; esac
  _hgds_csv=
  _hgds_count=0
  for _hgds_pkg in $_hgds_candidates; do
    case "$_hgds_pkg" in
      ''|*[!A-Za-z0-9.]*|*..*|.*|*.) continue ;;
      *.*) ;;
      *) continue ;;
    esac
    case ",$_hgds_csv," in *,"$_hgds_pkg",*) continue ;; esac
    [ -z "$_hgds_csv" ] && _hgds_csv=$_hgds_pkg || _hgds_csv="$_hgds_csv,$_hgds_pkg"
    _hgds_count=$((_hgds_count + 1))
    [ "$_hgds_count" -lt 12 ] || break
  done
  case "$_hgds_game" in none|'') _hgds_game=none ;; *[!A-Za-z0-9.]*|*..*|.*|*.) _hgds_game=none ;; esac
  _hgds_tmp="$GAME_DETECTION_STATE.tmp.$$"
  if (umask 077; printf 'STAMP=%s\nBOOT_ID=%s\nGAME=%s\nCANDIDATES=%s\n' "$_hgds_now" "$_hgds_boot" "$_hgds_game" "${_hgds_csv:-none}" > "$_hgds_tmp") 2>/dev/null &&
     chmod 600 "$_hgds_tmp" 2>/dev/null && mv -f "$_hgds_tmp" "$GAME_DETECTION_STATE" 2>/dev/null; then
    return 0
  fi
  rm -f "$_hgds_tmp" 2>/dev/null || :
  return 1
}

# Return success only when the watcher published a package for this boot
# recently. Also exports the validated package as HANNI_GAME_ACTIVE_PACKAGE.
hanni_game_active_state_is_fresh() {
  [ -r "$GAME_ACTIVE_STATE" ] || return 1
  _hgas_pkg=$(sed -n '1p' "$GAME_ACTIVE_STATE" 2>/dev/null)
  _hgas_stamp=$(sed -n '2p' "$GAME_ACTIVE_STATE" 2>/dev/null)
  _hgas_boot=$(sed -n '3p' "$GAME_ACTIVE_STATE" 2>/dev/null)
  _hgas_now=$(date +%s 2>/dev/null)
  _hgas_current_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  case "$_hgas_pkg" in ''|none|*[!A-Za-z0-9.]*|*..*|.*|*.) return 1 ;; esac
  case "$_hgas_stamp:$_hgas_now" in *[!0-9:]*|:*) return 1 ;; esac
  [ -n "$_hgas_current_boot" ] && [ "$_hgas_boot" = "$_hgas_current_boot" ] || return 1
  [ "$_hgas_now" -ge "$_hgas_stamp" ] 2>/dev/null || return 1
  [ $((_hgas_now - _hgas_stamp)) -le 30 ] 2>/dev/null || return 1
  HANNI_GAME_ACTIVE_PACKAGE=$_hgas_pkg
  return 0
}

# Preserve a deliberate profile tap made while a game is open. Without this
# session hold, watcher.sh would remove GAME_OVERRIDE for the user command and
# immediately recreate it on the next poll, forcing Performance again.
# Legacy game-user-hold functions are intentionally retired; Game Auto is mandatory Performance.
hanni_game_detection_status() {
  echo "GAME_AUTO_DETECT_ALL=$GAME_AUTO_DETECT_ALL"
  echo "GAME_MANUAL_PACKAGES=${GAME_PACKAGES:-none}"
  echo 'GAME_DETECTION_BACKEND=short_and_full_activity_component_parser_plus_Android_CATEGORY_GAME_and_manual_fallback'
  echo 'GAME_DETECTION_COMPONENT_FORMATS=package/.Activity,package/package.Activity'
  echo 'GAME_DETECTION_CACHE_TTL_SECONDS=86400_positive_or_non_game_60_unknown'
  echo 'GAME_DETECTION_IDLE_INTERVAL_SECONDS=2'
  echo 'GAME_DETECTION_ACTIVE_INTERVAL_SECONDS=2'
}

# Diagnostic only. Hanni reports each policy's current min/max/hardware max;
# it never writes scaling_min_freq or scaling_max_freq.
hanni_cpu_frequency_status() {
  _hcf_root=${HB_CPUFREQ_ROOT:-/sys/devices/system/cpu/cpufreq}; _hcf_count=0; _hcf_locked=0
  for _hcf_dir in "$_hcf_root"/policy*; do
    [ -d "$_hcf_dir" ] || continue
    _hcf_values=$(awk -v minpath="$_hcf_dir/scaling_min_freq" -v maxpath="$_hcf_dir/scaling_max_freq" -v hwpath="$_hcf_dir/cpuinfo_max_freq" 'BEGIN {
      if ((getline min < minpath) < 0) min=""; close(minpath)
      if ((getline max < maxpath) < 0) max=""; close(maxpath)
      if ((getline hw < hwpath) < 0) hw=""; close(hwpath)
      printf "%s\t%s\t%s\n", min, max, hw
    }' /dev/null 2>/dev/null)
    _hcf_old_ifs=$IFS; IFS=$(printf '\t'); set -- $_hcf_values; IFS=$_hcf_old_ifs
    _hcf_min=${1:-}; _hcf_max=${2:-}; _hcf_hw=${3:-}
    case "$_hcf_min:$_hcf_max:$_hcf_hw" in *[!0-9:]*) continue ;; esac
    _hcf_count=$((_hcf_count + 1))
    [ "$_hcf_min" = "$_hcf_max" ] && [ "$_hcf_max" = "$_hcf_hw" ] && _hcf_locked=$((_hcf_locked + 1))
    echo "CPU_FREQ_${_hcf_dir##*/}_MIN=$_hcf_min"; echo "CPU_FREQ_${_hcf_dir##*/}_MAX=$_hcf_max"; echo "CPU_FREQ_${_hcf_dir##*/}_HW_MAX=$_hcf_hw"
  done
  echo "CPU_FREQ_POLICY_COUNT=$_hcf_count"; echo "CPU_FREQ_LOCKED_AT_MAX_COUNT=$_hcf_locked"
  echo 'CPU_FREQ_WRITE_POLICY=HanniBomb_never_writes_scaling_min_or_scaling_max'
}

# HanniMemory is deliberately telemetry-only: Android LMKD remains authoritative.
# Missing PSI files/proc fields are reported as unknown rather than aborting a Manager
# status request under `set -e` or on kernels built without PSI.
hanni_memory_quick_status() {
  _hm_proc_root=/proc
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_PROC_ROOT:-}" ]; then _hm_proc_root=$HB_PROC_ROOT; fi
  _hm_meminfo="$_hm_proc_root/meminfo"; _hm_pressure_mem="$_hm_proc_root/pressure/memory"; _hm_pressure_io="$_hm_proc_root/pressure/io"; _hm_vmstat="$_hm_proc_root/vmstat"
  # Parse one coherent /proc snapshot in a single process. The former path
  # spawned separate awk instances for each counter on every Manager refresh.
  _hm_snapshot=$(awk -v mem="$_hm_meminfo" -v pm="$_hm_pressure_mem" -v pi="$_hm_pressure_io" -v vm="$_hm_vmstat" '
    function avg10( i, field) {
      for (i=2; i<=NF; i++) if ($i ~ /^avg10=/) { field=$i; sub(/^avg10=/,"",field); return field }
      return "unknown"
    }
    FILENAME==mem {
      if ($1=="MemTotal:") total=$2
      else if ($1=="MemAvailable:") available=$2
      else if ($1=="SwapTotal:") swap_total=$2
      else if ($1=="SwapFree:") swap_free=$2
      next
    }
    FILENAME==pm {
      if ($1=="some") mem_some=avg10()
      else if ($1=="full") mem_full=avg10()
      next
    }
    FILENAME==pi { if ($1=="some") io_some=avg10(); next }
    FILENAME==vm { if ($1=="oom_kill") oom=$2; next }
    END {
      if (total !~ /^[0-9]+$/) total="unknown"
      if (available !~ /^[0-9]+$/) available="unknown"
      if (swap_total !~ /^[0-9]+$/) swap_total="unknown"
      if (swap_free !~ /^[0-9]+$/) swap_free="unknown"
      if (oom !~ /^[0-9]+$/) oom="unknown"
      if (mem_some !~ /^[0-9]+([.][0-9]+)?$/) mem_some="unknown"
      if (mem_full !~ /^[0-9]+([.][0-9]+)?$/) mem_full="unknown"
      if (io_some !~ /^[0-9]+([.][0-9]+)?$/) io_some="unknown"
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", total, available, mem_some, mem_full, io_some, oom, swap_total, swap_free
    }
  ' "$_hm_meminfo" "$_hm_pressure_mem" "$_hm_pressure_io" "$_hm_vmstat" 2>/dev/null)
  _hm_old_ifs=$IFS; IFS=$(printf '\t'); set -- $_hm_snapshot; IFS=$_hm_old_ifs
  _hm_total=${1:-unknown}; _hm_avail=${2:-unknown}; _hm_some=${3:-unknown}; _hm_full=${4:-unknown}
  _hm_io_some=${5:-unknown}; _hm_oom=${6:-unknown}; _hm_swap_total=${7:-unknown}; _hm_swap_free=${8:-unknown}
  _hm_lmkd=$(getprop init.svc.lmkd 2>/dev/null || :); _hm_pid=$(pidof lmkd 2>/dev/null || :)
  [ -n "$_hm_lmkd" ] || _hm_lmkd=unknown; [ -n "$_hm_pid" ] || _hm_pid=not_found
  echo "HANNI_MEMORY_TOTAL_KB=$_hm_total"; echo "HANNI_MEMORY_AVAILABLE_KB=$_hm_avail"
  echo "HANNI_MEMORY_PSI_SOME_AVG10=${_hm_some:-unknown}"; echo "HANNI_MEMORY_PSI_FULL_AVG10=${_hm_full:-unknown}"
  echo "HANNI_MEMORY_IO_PSI_SOME_AVG10=${_hm_io_some:-unknown}"; echo "HANNI_MEMORY_LMKD_SERVICE=$_hm_lmkd"; echo "HANNI_MEMORY_LMKD_PID=$_hm_pid"
  echo "HANNI_MEMORY_OOM_KILL_COUNT=$_hm_oom"; echo "HANNI_MEMORY_SWAP_TOTAL_KB=$_hm_swap_total"; echo "HANNI_MEMORY_SWAP_FREE_KB=$_hm_swap_free"
  echo 'HANNI_MEMORY_POLICY=Android_native_LMKD_observe_only_no_oom_score_adj_or_kill'
}


# Hanni Responsiveness Lab: read-only workload pressure and best-effort Android
# gfxinfo frame-completion sampling. This is diagnostic evidence, not a tuning
# backend and not a substitute for SurfaceFlinger/game-engine FPS telemetry.
hanni_responsiveness_report() {
  _hr_proc_root=/proc
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_PROC_ROOT:-}" ]; then _hr_proc_root=$HB_PROC_ROOT; fi
  _hr_meminfo="$_hr_proc_root/meminfo"
  _hr_loadavg="$_hr_proc_root/loadavg"
  _hr_stat="$_hr_proc_root/stat"

  _hr_mem_total=$(awk '/^MemTotal:/ {print $2; exit}' "$_hr_meminfo" 2>/dev/null || :)
  _hr_mem_available=$(awk '/^MemAvailable:/ {print $2; exit}' "$_hr_meminfo" 2>/dev/null || :)
  case "$_hr_mem_total" in ''|*[!0-9]*) _hr_mem_total=unknown ;; esac
  case "$_hr_mem_available" in ''|*[!0-9]*) _hr_mem_available=unknown ;; esac
  _hr_mem_used_pct=unknown
  if [ "$_hr_mem_total" != unknown ] && [ "$_hr_mem_available" != unknown ] && [ "$_hr_mem_total" -gt 0 ] 2>/dev/null; then
    _hr_mem_used_pct=$(awk -v t="$_hr_mem_total" -v a="$_hr_mem_available" 'BEGIN {p=(t-a)*100/t; if(p<0)p=0; if(p>100)p=100; printf "%.1f",p}')
  fi

  _hr_cpu_count=$(awk '$1 ~ /^cpu[0-9]+$/ {n++} END {print n+0}' "$_hr_stat" 2>/dev/null)
  case "$_hr_cpu_count" in ''|*[!0-9]*|0) _hr_cpu_count=$(getconf _NPROCESSORS_ONLN 2>/dev/null);; esac
  case "$_hr_cpu_count" in ''|*[!0-9]*|0) _hr_cpu_count=unknown ;; esac
  _hr_load1=$(awk '{print $1; exit}' "$_hr_loadavg" 2>/dev/null || :)
  case "$_hr_load1" in ''|*[!0-9.]* ) _hr_load1=unknown ;; esac
  _hr_load_per_cpu=unknown
  if [ "$_hr_load1" != unknown ] && [ "$_hr_cpu_count" != unknown ]; then
    _hr_load_per_cpu=$(awk -v l="$_hr_load1" -v c="$_hr_cpu_count" 'BEGIN {if(c>0) printf "%.2f",l/c}')
  fi

  _hr_psi_value() {
    _hr_file=$1 _hr_kind=$2
    [ -r "$_hr_file" ] || { printf 'unknown'; return; }
    _hr_value=$(awk -v k="$_hr_kind" '$1==k {for(i=2;i<=NF;i++) if($i ~ /^avg10=/){sub(/^avg10=/,"",$i); print $i; exit}}' "$_hr_file" 2>/dev/null)
    case "$_hr_value" in ''|*[!0-9.]*) printf 'unknown' ;; *) printf '%s' "$_hr_value" ;; esac
  }
  _hr_cpu_some=$(_hr_psi_value "$_hr_proc_root/pressure/cpu" some cpu)
  _hr_cpu_full=$(_hr_psi_value "$_hr_proc_root/pressure/cpu" full cpu)
  _hr_mem_some=$(_hr_psi_value "$_hr_proc_root/pressure/memory" some memory)
  _hr_mem_full=$(_hr_psi_value "$_hr_proc_root/pressure/memory" full memory)
  _hr_io_some=$(_hr_psi_value "$_hr_proc_root/pressure/io" some io)
  _hr_io_full=$(_hr_psi_value "$_hr_proc_root/pressure/io" full io)

  _hr_pkg=${1:-}
  if [ -z "$_hr_pkg" ]; then
    if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_FOREGROUND_PACKAGE:-}" ]; then
      _hr_pkg=$HB_FOREGROUND_PACKAGE
    elif command -v dumpsys >/dev/null 2>&1; then
      _hr_raw=$(dumpsys activity activities 2>/dev/null | grep -E 'mResumedActivity|topResumedActivity' | tail -n 1)
      _hr_pkg=$(printf '%s\n' "$_hr_raw" | sed -n -E 's/.*u[0-9]+[[:space:]]+([A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*)\/.*/\1/p')
    fi
  fi
  case "$_hr_pkg" in *[!A-Za-z0-9._]*|*..*|.*|*.) _hr_pkg= ;; esac

  _hr_frame_status=no_foreground_package
  _hr_frame_count=0
  _hr_p50=unknown _hr_p95=unknown _hr_p99=unknown _hr_1low=unknown
  if [ -n "$_hr_pkg" ]; then
    _hr_tmp="$DATA_DIR/responsiveness_gfxinfo.$$"
    _hr_intervals="$DATA_DIR/responsiveness_intervals.$$"
    _hr_sorted="$DATA_DIR/responsiveness_sorted.$$"
    rm -f "$_hr_tmp" "$_hr_intervals" "$_hr_sorted" 2>/dev/null || :
    if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_GFXINFO_DUMP:-}" ] && [ -r "$HB_GFXINFO_DUMP" ]; then
      cp "$HB_GFXINFO_DUMP" "$_hr_tmp" 2>/dev/null || :
      _hr_capture_rc=$?
    elif command -v dumpsys >/dev/null 2>&1; then
      dumpsys gfxinfo "$_hr_pkg" framestats > "$_hr_tmp" 2>/dev/null
      _hr_capture_rc=$?
    else
      _hr_capture_rc=127
    fi
    chmod 600 "$_hr_tmp" 2>/dev/null || :
    if [ "$_hr_capture_rc" -eq 0 ] && [ -s "$_hr_tmp" ]; then
      # FrameCompleted deltas are app-renderer completion intervals. Some games
      # render through SurfaceView/other pipelines that gfxinfo may not represent.
      awk -F, '
        function clean(v){gsub(/\r/,"",v); sub(/^[ \t]+/,"",v); sub(/[ \t]+$/,"",v); return v}
        {
          if (!header) {
            for (i=1;i<=NF;i++) if (clean($i)=="FrameCompleted") col=i
            if (col>0) {header=1; next}
          } else {
            v=clean($col)
            if (v ~ /^[0-9]+$/ && v+0>0) {
              current=v+0
              if (previous>0 && current>previous) {
                delta=(current-previous)/1000000
                if (delta>0 && delta<=1000) printf "%.3f\n",delta
              }
              previous=current
            }
          }
        }
      ' "$_hr_tmp" > "$_hr_intervals" 2>/dev/null
      _hr_frame_count=$(wc -l < "$_hr_intervals" 2>/dev/null)
      case "$_hr_frame_count" in ''|*[!0-9]*) _hr_frame_count=0 ;; esac
      if [ "$_hr_frame_count" -gt 0 ]; then
        sort -n "$_hr_intervals" > "$_hr_sorted" 2>/dev/null || :
        _hr_sorted_count=$(wc -l < "$_hr_sorted" 2>/dev/null); case "$_hr_sorted_count" in ''|*[!0-9]*) _hr_sorted_count=0 ;; esac
        if [ "$_hr_sorted_count" -ge 30 ]; then
          _hr_i50=$(((_hr_sorted_count * 50 + 99) / 100))
          _hr_i95=$(((_hr_sorted_count * 95 + 99) / 100))
          _hr_i99=$(((_hr_sorted_count * 99 + 99) / 100))
          _hr_p50=$(sed -n "${_hr_i50}p" "$_hr_sorted")
          _hr_p95=$(sed -n "${_hr_i95}p" "$_hr_sorted")
          _hr_p99=$(sed -n "${_hr_i99}p" "$_hr_sorted")
          case "$_hr_p50:$_hr_p95:$_hr_p99" in *[!0-9.:]*) _hr_p50=unknown _hr_p95=unknown _hr_p99=unknown ;; esac
          if [ "$_hr_p99" != unknown ] && awk -v x="$_hr_p99" 'BEGIN{exit !(x>0)}'; then
            _hr_1low=$(awk -v x="$_hr_p99" 'BEGIN {printf "%.1f",1000/x}')
          fi
          _hr_frame_status=available
        else
          _hr_frame_status=insufficient_samples
        fi
      else
        _hr_frame_status=not_exposed
      fi
    else
      _hr_frame_status=unavailable
    fi
    rm -f "$_hr_tmp" "$_hr_intervals" "$_hr_sorted" 2>/dev/null || :
  fi

  echo 'HANNI_RESPONSIVENESS_MODE=read_only_diagnostics'
  echo "HANNI_RESPONSIVENESS_FOREGROUND_PACKAGE=${_hr_pkg:-unknown}"
  echo "HANNI_RESPONSIVENESS_CPU_COUNT=$_hr_cpu_count"
  echo "HANNI_RESPONSIVENESS_LOAD_1M=${_hr_load1:-unknown}"
  echo "HANNI_RESPONSIVENESS_LOAD_PER_CPU=$_hr_load_per_cpu"
  echo "HANNI_RESPONSIVENESS_CPU_PSI_SOME_AVG10=$_hr_cpu_some"
  echo "HANNI_RESPONSIVENESS_CPU_PSI_FULL_AVG10=$_hr_cpu_full"
  echo "HANNI_RESPONSIVENESS_MEMORY_TOTAL_KB=$_hr_mem_total"
  echo "HANNI_RESPONSIVENESS_MEMORY_AVAILABLE_KB=$_hr_mem_available"
  echo "HANNI_RESPONSIVENESS_MEMORY_USED_ESTIMATE_PERCENT=$_hr_mem_used_pct"
  echo "HANNI_RESPONSIVENESS_MEMORY_PSI_SOME_AVG10=$_hr_mem_some"
  echo "HANNI_RESPONSIVENESS_MEMORY_PSI_FULL_AVG10=$_hr_mem_full"
  echo "HANNI_RESPONSIVENESS_IO_PSI_SOME_AVG10=$_hr_io_some"
  echo "HANNI_RESPONSIVENESS_IO_PSI_FULL_AVG10=$_hr_io_full"
  echo "HANNI_RESPONSIVENESS_FRAME_STATS_STATUS=$_hr_frame_status"
  echo "HANNI_RESPONSIVENESS_FRAME_SAMPLES=$_hr_frame_count"
  echo "HANNI_RESPONSIVENESS_FRAME_INTERVAL_P50_MS=$_hr_p50"
  echo "HANNI_RESPONSIVENESS_FRAME_INTERVAL_P95_MS=$_hr_p95"
  echo "HANNI_RESPONSIVENESS_FRAME_INTERVAL_P99_MS=$_hr_p99"
  echo "HANNI_RESPONSIVENESS_APP_1PCT_LOW_FPS_ESTIMATE=$_hr_1low"
  echo 'HANNI_RESPONSIVENESS_FRAME_STATS_SCOPE=Android gfxinfo frame intervals; may omit SurfaceView or parts of the game rendering pipeline'
  echo 'HANNI_RESPONSIVENESS_POLICY=no_kernel_writes_no_cache_clearing_no_process_killing'
  return 0
}

log() {
  mkdir -p "$DATA_DIR" 2>/dev/null
  printf '[%s] %s\n' "$(date '+%F %T' 2>/dev/null)" "$*" >> "$LOG"
  lines=$(wc -l < "$LOG" 2>/dev/null)
  case "$lines" in ''|*[!0-9]*) lines=0 ;; esac
  max=$LOG_MAX_LINES
  case "$max" in ''|*[!0-9]*) max=300 ;; esac
  [ "$max" -ge 50 ] 2>/dev/null || max=50
  if [ "$lines" -gt "$max" ]; then
    tail -n "$max" "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
  fi
}

# Build197 Manager activity ledger. Descriptive only; it never drives policy.
manager_history_append() {
  _mh_key=$(printf '%s' "${1:-event}" | tr -d '\r\n\t|' | cut -c1-48)
  _mh_old=$(printf '%s' "${2:--}" | tr -d '\r\n\t|' | cut -c1-72)
  _mh_new=$(printf '%s' "${3:--}" | tr -d '\r\n\t|' | cut -c1-120)
  _mh_now=$(date +%s 2>/dev/null)
  case "$_mh_now" in ''|*[!0-9]*) return 1 ;; esac
  mkdir -p "$DATA_DIR" 2>/dev/null || return 1
  printf '%s|%s|%s|%s\n' "$_mh_now" "$_mh_key" "$_mh_old" "$_mh_new" >> "$MANAGER_HISTORY" 2>/dev/null || return 1
  chmod 600 "$MANAGER_HISTORY" 2>/dev/null || :
  _mh_lines=$(wc -l < "$MANAGER_HISTORY" 2>/dev/null); case "$_mh_lines" in ''|*[!0-9]*) _mh_lines=0 ;; esac
  if [ "$_mh_lines" -gt 120 ]; then tail -n 120 "$MANAGER_HISTORY" > "$MANAGER_HISTORY.tmp.$$" 2>/dev/null && mv -f "$MANAGER_HISTORY.tmp.$$" "$MANAGER_HISTORY" || rm -f "$MANAGER_HISTORY.tmp.$$"; fi
  return 0
}

# HB_ALL_FEATURE_NOTIFY_V1: post-commit notification bridge for feature changes.
notify_feature_transition() {
  _hbf_message=$1
  _hbf_tag=${2:-hannibomb-state}
  _hbf_title=${3:-HanniBomb · Fitur}
  _hbf_enabled=$(awk -F= '$1=="ENABLE_NOTIFICATIONS" {print $2; exit}' "$CONFIG" 2>/dev/null)
  [ -n "$_hbf_enabled" ] || _hbf_enabled=1
  [ "$_hbf_enabled" = 1 ] || return 0
  notify_event_async "$_hbf_message" "$_hbf_tag" "$_hbf_title" >/dev/null 2>&1 || :
  return 0
}

notify_config_transition() {
  _hbc_key=$1 _hbc_old=$2 _hbc_new=$3
  [ "$_hbc_old" != "$_hbc_new" ] || return 0
  # The OFF transition itself must still be delivered by the app-owned relay.
  # Subsequent feature events remain suppressed while the notification feature is OFF.
  if [ "$_hbc_key" = ENABLE_NOTIFICATIONS ] && [ "$_hbc_new" = 0 ]; then
    notify_event_async "Notifikasi HanniBomb dinonaktifkan. Perubahan berikutnya tidak akan dikirim sampai fitur ini diaktifkan lagi." hannibomb-state "HanniBomb · Notifikasi" 1 >/dev/null 2>&1 || :
    return 0
  fi
  case "$_hbc_key" in
    MODE|PROFILE) return 0 ;; # record_mode_transition reports the applied profile after apply.
    AI_ADAPTIVE)
      _hbc_label="AI Adaptive"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · AI Adaptive" ;;
    ENABLE_GAME_AUTO_PROFILE)
      _hbc_label="Game Auto Profile"; _hbc_tag=hannibomb-game; _hbc_title="HanniBomb · Game Mode" ;;
    ENABLE_NETWORK_AUTO_PROFILE)
      _hbc_label="Network Auto Profile"; _hbc_tag=hannibomb-network; _hbc_title="HanniBomb · Network" ;;
    ENABLE_AUTO_CACHE_CLEAN)
      _hbc_label="Auto Cache Cleaner"; _hbc_tag=hannibomb-cache; _hbc_title="HanniBomb · Cache" ;;
    ENABLE_GOVERNOR_CONTROL|GOVERNOR_BALANCED|GOVERNOR_PERFORMANCE|GOVERNOR_WORKLOAD_BOOST|GOVERNOR_BATTERY)
      _hbc_label="CPU Governor configuration"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Performance" ;;
    ENABLE_KAMIGO_FPSGO)
      _hbc_label="HanniGO legacy FPSGO"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · HanniGO" ;;
    ENABLE_BOOT_GUARD)
      _hbc_label="Boot Guard"; _hbc_tag=hannibomb-warning; _hbc_title="HanniBomb · Boot Guard" ;;
    ENABLE_CONFLICT_PROTECTION)
      _hbc_label="Conflict Protection"; _hbc_tag=hannibomb-warning; _hbc_title="HanniBomb · Conflict" ;;
    ENABLE_NOTIFICATIONS)
      _hbc_label="Notifikasi HanniBomb"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Notifikasi" ;;
    COLOR_SCALE)
      _hbc_label="Display color scale"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Display" ;;
    AI_LOW_BATTERY|AI_BATTERY_RELEASE|AI_BATTERY_TEMP_ENTER|AI_BATTERY_TEMP_RELEASE|AI_THERMAL_STATUS_LIMIT|AI_THERMAL_RELEASE_LIMIT)
      _hbc_label="AI Battery/Thermal threshold"; _hbc_tag=hannibomb-thermal; _hbc_title="HanniBomb · AI Safety Threshold" ;;
    BOOT_GUARD_MAX_FAILURES|BOOT_GUARD_STABILITY_SECONDS)
      _hbc_label="Boot Guard policy"; _hbc_tag=hannibomb-warning; _hbc_title="HanniBomb · Boot Guard" ;;
    ENABLE_WIFI_SCAN_THROTTLE)
      _hbc_label="Wi-Fi scan throttle"; _hbc_tag=hannibomb-network; _hbc_title="HanniBomb · Wi-Fi" ;;
    ENABLE_TOUCH_RUNTIME_ON)
      _hbc_label="HanniTouch Runtime-PM"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Touch" ;;
    ENABLE_HANNI_REFRESH_UNLOCK)
      _hbc_label="Legacy Refresh Unlock"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Display" ;;
    ENABLE_GPU_ADAPTIVE)
      _hbc_label="Hanni Adaptive GPU (devfreq governor)"; _hbc_tag=hannibomb-game; _hbc_title="HanniBomb · GPU" ;;
    ENABLE_NETWORK_TWEAKS|NETWORK_PRESET|NETWORK_CUSTOM_CC|NETWORK_CUSTOM_BUFFER|NETWORK_PING_TARGET|NETWORK_IP_FAMILY)
      _hbc_label="Network profile/settings"; _hbc_tag=hannibomb-network; _hbc_title="HanniBomb · Network" ;;
    GAME_PACKAGES)
      _hbc_label="Configured game packages"; _hbc_tag=hannibomb-game; _hbc_title="HanniBomb · Game Detection" ;;
    ENABLE_DSCP|DSCP_PORT|DSCP_VALUE|DSCP_PROTOCOL)
      _hbc_label="DSCP settings"; _hbc_tag=hannibomb-network; _hbc_title="HanniBomb · DSCP" ;;
    ENABLE_TC_SHAPING|TC_INTERFACE|TC_RATE)
      _hbc_label="Traffic shaping settings"; _hbc_tag=hannibomb-network; _hbc_title="HanniBomb · Traffic" ;;
    CACHE_AUTO_MIN_FREE_GB|CACHE_AUTO_TARGET_FREE_GB)
      _hbc_label="Auto Cache Cleaner thresholds"; _hbc_tag=hannibomb-cache; _hbc_title="HanniBomb · Cache" ;;
    GOVERNOR_BALANCED|GOVERNOR_PERFORMANCE|GOVERNOR_BATTERY)
      _hbc_label="Governor profile settings"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Performance" ;;
    NOTIFICATION_STYLE)
      _hbc_label="Notification style"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Notification" ;;
    LANGUAGE)
      _hbc_label="HanniBomb language"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Settings" ;;
    ENABLE_HANNI_AI_CORE|ENABLE_UNIFIED_CORE|ENABLE_HANNI_LOCAL_LLM)
      _hbc_label="HanniCoreX / Unified Core"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · HanniCoreX" ;;
    UNIFIED_CORE_MODE)
      _hbc_label="Unified Core mode"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · HanniCoreX" ;;
    *)
      case "$_hbc_key" in
        ENABLE_*)
          _hbc_label="Fitur $(printf '%s' "${_hbc_key#ENABLE_}" | tr '_' ' ')"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Feature" ;;
        AI_*)
          _hbc_label="Pengaturan AI $(printf '%s' "${_hbc_key#AI_}" | tr '_' ' ')"; _hbc_tag=hannibomb-thermal; _hbc_title="HanniBomb · AI" ;;
        *_MODE|*_PRESET|*_PROFILE)
          _hbc_label="Mode/preset $(printf '%s' "$_hbc_key" | tr '_' ' ')"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Mode" ;;
        *) _hbc_label="Pengaturan $(printf '%s' "$_hbc_key" | tr '_' ' ')"; _hbc_tag=hannibomb-state; _hbc_title="HanniBomb · Settings" ;;
      esac ;;
  esac
  case "$_hbc_new" in
    1) _hbc_message="Preferensi $_hbc_label ON tersimpan; runtime menunggu dukungan dan Safety Guard." ;;
    0) _hbc_message="Preferensi $_hbc_label OFF tersimpan; pemulihan mengikuti jurnal kepemilikan." ;;
    *) _hbc_message="Pengaturan $_hbc_label disimpan: $_hbc_old → $_hbc_new. Runtime dapat menunda penerapan bila perlu." ;;
  esac
  notify_feature_transition "$_hbc_message" "$_hbc_tag" "$_hbc_title"
}

notify_config_pair_transition() {
  _hbcp_k1=$1 _hbcp_old1=$2 _hbcp_new1=$3 _hbcp_k2=$4 _hbcp_old2=$5 _hbcp_new2=$6
  case "$_hbcp_k1:$_hbcp_k2" in
    MODE:PROFILE) return 0 ;; # emitted only after successful profile apply
    NETWORK_PRESET:ENABLE_NETWORK_TWEAKS)
      [ "$_hbcp_old1:$_hbcp_old2" != "$_hbcp_new1:$_hbcp_new2" ] || return 0
      # A newly enabled preset is reported after verified apply_network_profile.
      # A restore/disable path may not apply another preset, so report it here.
      if [ "$_hbcp_new2" = 0 ]; then
        notify_feature_transition "TCP tuning dinonaktifkan/dipulihkan; preset tersimpan=$_hbcp_new1." hannibomb-network "HanniBomb · Network dipulihkan"
      fi
      ;;
    GOVERNOR_BALANCED:GOVERNOR_WORKLOAD_BOOST)
      [ "$_hbcp_old1:$_hbcp_old2" != "$_hbcp_new1:$_hbcp_new2" ] || return 0
      notify_feature_transition "Pasangan governor adaptif diperbarui: Balance+=$_hbcp_new1, Workload Boost=$_hbcp_new2. Governor Performance game/manual tetap terpisah. Penerapan menunggu pemeriksaan policy CPU dan Safety Guard." hannibomb-state "HanniBomb · CPU Policy"
      ;;
    CACHE_AUTO_MIN_FREE_GB:CACHE_AUTO_TARGET_FREE_GB)
      [ "$_hbcp_old1:$_hbcp_old2" != "$_hbcp_new1:$_hbcp_new2" ] || return 0
      notify_feature_transition "Ambang Auto Cache diperbarui: mulai di bawah $_hbcp_new1 GB, target $_hbcp_new2 GB." hannibomb-cache "HanniBomb · Memory Policy"
      ;;
  esac
}


# One-time safe Gale daily baseline. This is intentionally explicit and
# reversible: keep a byte-for-byte backup, preserve unrelated/custom keys,
# and retain the user's manually configured game package list. It only changes
# advanced options with documented conservative recommendations.
hanni_apply_recommended_settings_once() {
  [ -f "$RECOMMENDED_SETTINGS_MARKER" ] && return 0
  [ -f "$CONFIG" ] || return 1
  # log() uses LOG_MAX_LINES; load the existing config before first boot migration.
  load_config
  _hars_backup="$CONFIG.pre-recommended-v1.bak"
  if [ ! -e "$_hars_backup" ]; then
    cp -p "$CONFIG" "$_hars_backup" 2>/dev/null || { log "recommended settings skipped: could not create config backup"; return 1; }
  fi
  _hars_tmp="$CONFIG.recommended.tmp.$$"
  if ! awk -F= '
    BEGIN {
      order="MODE PROFILE AI_ADAPTIVE ENABLE_BOOT_GUARD ENABLE_GOVERNOR_CONTROL ENABLE_GPU_ADAPTIVE ENABLE_AUTO_CACHE_CLEAN ENABLE_MEMORY_CONTROLLER ENABLE_MEMORY_WHITELIST ENABLE_GAME_AUTO_PROFILE GAME_AUTO_DETECT_ALL ENABLE_HANNI_GO_ANDROID_MODE ENABLE_WIFI_SCAN_THROTTLE ENABLE_TOUCH_RUNTIME_ON ENABLE_HANNI_REFRESH_UNLOCK ENABLE_HANNI_AI_CORE ENABLE_UNIFIED_CORE UNIFIED_CORE_MODE ENABLE_KAMIGO_FPSGO ENABLE_NOTIFICATIONS ENABLE_NETWORK_TWEAKS ENABLE_NETWORK_AUTO_PROFILE NETWORK_PRESET ENABLE_CONFLICT_PROTECTION ENABLE_DSCP ENABLE_TC_SHAPING"
      rec["MODE"]="hybrid"; rec["PROFILE"]="balanced"; rec["AI_ADAPTIVE"]="1"
      rec["ENABLE_BOOT_GUARD"]="1"; rec["ENABLE_GOVERNOR_CONTROL"]="1"; rec["ENABLE_GPU_ADAPTIVE"]="1"
      rec["ENABLE_AUTO_CACHE_CLEAN"]="0"; rec["ENABLE_MEMORY_CONTROLLER"]="0"; rec["ENABLE_MEMORY_WHITELIST"]="0"
      rec["ENABLE_GAME_AUTO_PROFILE"]="1"; rec["GAME_AUTO_DETECT_ALL"]="1"; rec["ENABLE_HANNI_GO_ANDROID_MODE"]="1"
      rec["ENABLE_WIFI_SCAN_THROTTLE"]="0"; rec["ENABLE_TOUCH_RUNTIME_ON"]="0"; rec["ENABLE_HANNI_REFRESH_UNLOCK"]="0"
      rec["ENABLE_HANNI_AI_CORE"]="1"; rec["ENABLE_UNIFIED_CORE"]="1"; rec["UNIFIED_CORE_MODE"]="shadow"
      rec["ENABLE_KAMIGO_FPSGO"]="0"; rec["ENABLE_NOTIFICATIONS"]="1"; rec["ENABLE_NETWORK_TWEAKS"]="1"
      rec["ENABLE_NETWORK_AUTO_PROFILE"]="0"; rec["NETWORK_PRESET"]="balanced"; rec["ENABLE_CONFLICT_PROTECTION"]="1"
      rec["ENABLE_DSCP"]="0"; rec["ENABLE_TC_SHAPING"]="0"
      n=split(order, keys, " ")
    }
    {
      key=$1
      if (key in rec) {
        if (!(key in seen)) print key "=" rec[key]
        seen[key]=1
      } else if (key == "GAME_PACKAGES") {
        if (!(key in seen)) {
          value=substr($0,index($0,"=")+1)
          if (value == "") value="com.dts.freefiremax"
          print "GAME_PACKAGES=" value
          seen[key]=1
        }
      } else print
    }
    END {
      for (i=1; i<=n; i++) {
        key=keys[i]
        if (!(key in seen)) print key "=" rec[key]
      }
      if (!("GAME_PACKAGES" in seen)) print "GAME_PACKAGES=com.dts.freefiremax"
    }
  ' "$CONFIG" > "$_hars_tmp" 2>/dev/null; then
    rm -f "$_hars_tmp"; log "recommended settings migration failed during config generation"; return 1
  fi
  chmod 600 "$_hars_tmp" 2>/dev/null || { rm -f "$_hars_tmp"; return 1; }
  mv -f "$_hars_tmp" "$CONFIG" 2>/dev/null || { rm -f "$_hars_tmp"; return 1; }
  _hars_now=$(date +%s 2>/dev/null)
  printf '%s\n' "${_hars_now:-unknown}" > "$RECOMMENDED_SETTINGS_MARKER.tmp.$$" 2>/dev/null || return 1
  chmod 600 "$RECOMMENDED_SETTINGS_MARKER.tmp.$$" 2>/dev/null || return 1
  mv -f "$RECOMMENDED_SETTINGS_MARKER.tmp.$$" "$RECOMMENDED_SETTINGS_MARKER" 2>/dev/null || return 1
  log "conservative recommended daily settings applied once; backup=$_hars_backup; custom GAME_PACKAGES retained"
  notify_event_async "Rekomendasi harian diterapkan sekali: Hybrid Balance+, Game Auto, GPU devfreq adaptif yang capability/thermal/conflict-gated, notifikasi ON, Conflict Protection ON; Memory Controller/whitelist dan traffic shaping tetap OFF. Cadangan konfigurasi lama tersimpan." hannibomb-state "HanniBomb · Rekomendasi" >/dev/null 2>&1 || :
  return 0
}

# Sustained Performance migration: keep schedutil as the persisted baseline for
# normal/long sessions. Game Auto may separately request the common performance
# governor only after all-policy capability checks; Android/OEM thermal control
# remains authoritative and Hanni never writes CPU frequency limits.
hanni_migrate_sustained_performance_governor() {
  _hpsg_marker="$DATA_DIR/performance_governor_schedutil_v1"
  [ -f "$_hpsg_marker" ] && return 0
  load_config
  if [ "$GOVERNOR_PERFORMANCE" != performance ]; then
    printf 'preserved:%s\n' "$GOVERNOR_PERFORMANCE" > "$_hpsg_marker.tmp.$$" 2>/dev/null || return 1
    chmod 600 "$_hpsg_marker.tmp.$$" 2>/dev/null && mv -f "$_hpsg_marker.tmp.$$" "$_hpsg_marker" 2>/dev/null || { rm -f "$_hpsg_marker.tmp.$$"; return 1; }
    return 0
  fi
  if ! hanni_profile_governor_option_supported schedutil; then
    log "sustained Performance governor migration deferred: schedutil is not verified on every CPU policy"
    return 0
  fi
  _hpsg_backup="$CONFIG.pre-performance-schedutil-v1.bak"
  if [ ! -e "$_hpsg_backup" ]; then
    cp -p "$CONFIG" "$_hpsg_backup" 2>/dev/null || { log "sustained Performance migration skipped: config backup failed"; return 1; }
  fi
  set_config GOVERNOR_PERFORMANCE schedutil || { log "sustained Performance governor migration failed; original setting retained"; return 1; }
  printf 'migrated:schedutil\n' > "$_hpsg_marker.tmp.$$" 2>/dev/null || return 1
  chmod 600 "$_hpsg_marker.tmp.$$" 2>/dev/null && mv -f "$_hpsg_marker.tmp.$$" "$_hpsg_marker" 2>/dev/null || { rm -f "$_hpsg_marker.tmp.$$"; return 1; }
  log "schedutil retained as sustained governor baseline; Game Auto performance governor remains separately capability-gated; no frequency limits or thermal bypass were added"
  return 0
}

# Return the kernel starttime (field 22 in /proc/PID/stat) for a process.
# Strip through the final ") " first because comm may contain spaces or parentheses.
config_pid_starttime() {
  _hcfg_pid=${1:-}
  case "$_hcfg_pid" in ''|*[!0-9]*) return 1 ;; esac
  [ -r "/proc/$_hcfg_pid/stat" ] || return 1
  _hcfg_start=$(sed 's/^.*) //' "/proc/$_hcfg_pid/stat" 2>/dev/null | awk '{print $20}')
  case "$_hcfg_start" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$_hcfg_start"
}

# Read the identity of the shell process that is actually executing this
# function. Unlike $$, /proc/self also identifies a subshell's own PID.
config_current_process_identity() {
  _hcfg_self_stat=
  IFS= read -r _hcfg_self_stat < /proc/self/stat || return 1
  _hcfg_self_pid=${_hcfg_self_stat%% *}
  _hcfg_self_start=$(printf '%s\n' "$_hcfg_self_stat" | sed 's/^.*) //' | awk '{print $20}')
  case "$_hcfg_self_pid" in ''|*[!0-9]*) return 1 ;; esac
  case "$_hcfg_self_start" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_hcfg_self_pid" -gt 1 ] 2>/dev/null || return 1
}

# A PID alone is not a durable lock identity: Android may reuse it. New locks
# record both PID and process starttime; PID-only locks from older builds remain
# compatible while their process is still alive.
config_lock_owner_alive() {
  _hcfg_pid=${1:-}
  _hcfg_expected_start=${2:-}
  case "$_hcfg_pid" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_hcfg_pid" -gt 1 ] 2>/dev/null || return 1
  kill -0 "$_hcfg_pid" 2>/dev/null || return 1
  [ -n "$_hcfg_expected_start" ] || return 0
  case "$_hcfg_expected_start" in *[!0-9]*) return 1 ;; esac
  _hcfg_current_start=$(config_pid_starttime "$_hcfg_pid") || return 1
  [ "$_hcfg_current_start" = "$_hcfg_expected_start" ]
}

set_config() {
  cfg_key=$1 cfg_value=$2
  [ "$cfg_key" != GOVERNOR_MULTITASKING ] || cfg_key=GOVERNOR_BALANCED
  [ "$cfg_key" != PROFILE ] || { [ "$cfg_value" != multitasking ] || cfg_value=balanced; }
  cfg_old_value=$(awk -F= -v k="$cfg_key" '$1==k {v=substr($0,index($0,"=")+1)} END {print v}' "$CONFIG" 2>/dev/null)
  case "$cfg_key" in
    MODE) case "$cfg_value" in hybrid|manual) ;; *) return 1 ;; esac ;;
    PROFILE) case "$cfg_value" in multitasking) cfg_value=balanced ;; esac; case "$cfg_value" in balanced|performance|battery) ;; *) return 1 ;; esac ;;
    AI_ADAPTIVE|ENABLE_BOOT_GUARD|ENABLE_UNIFIED_CORE|ENABLE_HANNI_AI_CORE|ENABLE_HANNI_LOCAL_LLM|ENABLE_GOVERNOR_CONTROL|ENABLE_GPU_ADAPTIVE|ENABLE_WIFI_SCAN_THROTTLE|ENABLE_TOUCH_RUNTIME_ON|ENABLE_HANNI_REFRESH_UNLOCK|ENABLE_MEMORY_CONTROLLER|ENABLE_MEMORY_WHITELIST|ENABLE_NETWORK_TWEAKS|ENABLE_NETWORK_AUTO_PROFILE|ENABLE_GAME_AUTO_PROFILE|GAME_AUTO_DETECT_ALL|ENABLE_HANNI_GO_ANDROID_MODE|ENABLE_NOTIFICATIONS|ENABLE_DSCP|ENABLE_TC_SHAPING|ENABLE_AUTO_CACHE_CLEAN|ENABLE_CONFLICT_PROTECTION) case "$cfg_value" in 0|1) ;; *) return 1 ;; esac ;;
    ENABLE_KAMIGO_FPSGO) [ "$cfg_value" = 0 ] || return 1 ;;
    UNIFIED_CORE_MODE) case "$cfg_value" in shadow) ;; *) return 1 ;; esac ;;
    HANNI_LOCAL_LLM_PORT) [ "$cfg_value" = 8080 ] || return 1 ;;
    HANNI_LOCAL_LLM_MODEL) case "$cfg_value" in ''|*[!A-Za-z0-9._:-]*) return 1 ;; esac; [ "${#cfg_value}" -le 64 ] || return 1 ;;
    GAME_PACKAGES) case "$cfg_value" in *[!A-Za-z0-9._,]*|,*|*,|*,,*) return 1 ;; esac ;;
    DSCP_PORT) case "$cfg_value" in *[!0-9]*|'') return 1 ;; esac; [ "$cfg_value" -ge 1 ] 2>/dev/null && [ "$cfg_value" -le 65535 ] 2>/dev/null || return 1 ;;
    DSCP_VALUE) case "$cfg_value" in *[!0-9]*|'') return 1 ;; esac; [ "$cfg_value" -ge 0 ] 2>/dev/null && [ "$cfg_value" -le 63 ] 2>/dev/null || return 1 ;;
    DSCP_PROTOCOL) case "$cfg_value" in tcp|udp|both) ;; *) return 1 ;; esac ;;
    TC_INTERFACE) case "$cfg_value" in '') ;; *[!A-Za-z0-9_.:-]*) return 1 ;; esac ;;
    TC_RATE) case "$cfg_value" in *[!0-9]*|'') return 1 ;; esac; [ "$cfg_value" -ge 2 ] 2>/dev/null && [ "$cfg_value" -le 100 ] 2>/dev/null || return 1 ;;
    NOTIFICATION_STYLE) case "$cfg_value" in cute|short_cute) ;; *) return 1 ;; esac ;;
    NETWORK_PRESET) case "$cfg_value" in multitasking) cfg_value=balanced ;; esac; case "$cfg_value" in balanced|game|streaming|download|custom) ;; *) return 1 ;; esac ;;
    NETWORK_CUSTOM_CC) case "$cfg_value" in auto) ;; ''|*[!A-Za-z0-9_.-]*) return 1 ;; *) ;; esac ;;
    NETWORK_CUSTOM_BUFFER) case "$cfg_value" in *[!0-9]*|'') return 1 ;; esac; [ "$cfg_value" -ge 262144 ] 2>/dev/null && [ "$cfg_value" -le 16777216 ] 2>/dev/null || return 1 ;;
    NETWORK_PING_TARGET) case "$cfg_value" in *[!A-Za-z0-9._:-]*|'') return 1 ;; esac ;;
    NETWORK_IP_FAMILY) case "$cfg_value" in ipv4|ipv6|dual) ;; *) return 1 ;; esac ;;
    LANGUAGE) case "$cfg_value" in id|en) ;; *) return 1 ;; esac ;;
    COLOR_SCALE) case "$cfg_value" in 1.0|1.1|1.2|1.3|1.4|1.5|1.6|1.7|1.8|1.9|2.0) ;; *) return 1 ;; esac ;;
    CACHE_AUTO_MIN_FREE_GB) case "$cfg_value" in 1|2|3|4|5|6|7) ;; *) return 1 ;; esac ;;
    MEMORY_PROFILE) case "$cfg_value" in auto|performance|multitasking|stability|default) ;; *) return 1 ;; esac ;;
    CACHE_AUTO_TARGET_FREE_GB) case "$cfg_value" in 2|3|4|5|6|7|8) ;; *) return 1 ;; esac ;;
    LOG_MAX_LINES) case "$cfg_value" in *[!0-9]*|'') return 1 ;; esac; [ "$cfg_value" -ge 50 ] 2>/dev/null && [ "$cfg_value" -le 2000 ] 2>/dev/null || return 1 ;;
    AI_LOW_BATTERY) case "$cfg_value" in *[!0-9]*|'') return 1 ;; esac; [ "$cfg_value" -ge 5 ] 2>/dev/null && [ "$cfg_value" -le 50 ] 2>/dev/null || return 1 ;;
    BOOT_GUARD_MAX_FAILURES) case "$cfg_value" in 1|2|3) ;; *) return 1 ;; esac ;;
    BOOT_GUARD_STABILITY_SECONDS) case "$cfg_value" in 30|60|90|120|180|240|300) ;; *) return 1 ;; esac ;;
    AI_BATTERY_RELEASE) case "$cfg_value" in *[!0-9]*|'') return 1 ;; esac; [ "$cfg_value" -ge 21 ] 2>/dev/null && [ "$cfg_value" -le 40 ] 2>/dev/null || return 1 ;;
    AI_BATTERY_TEMP_ENTER) case "$cfg_value" in 430|440|450|460|470|480) ;; *) return 1 ;; esac ;;
    AI_BATTERY_TEMP_RELEASE) case "$cfg_value" in 390|400|410|420|430|440) ;; *) return 1 ;; esac ;;
    AI_THERMAL_RELEASE_LIMIT) case "$cfg_value" in 0|1|2|3) ;; *) return 1 ;; esac ;;
    AI_THERMAL_STATUS_LIMIT) case "$cfg_value" in 3|4|5|6) ;; *) return 1 ;; esac ;;
    GOVERNOR_BALANCED|GOVERNOR_PERFORMANCE|GOVERNOR_WORKLOAD_BOOST|GOVERNOR_BATTERY)
      case "$cfg_value" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; esac
      [ ${#cfg_value} -le 64 ] || return 1 ;;
    *) echo "Rejected unknown configuration key: $cfg_key"; return 1 ;;
  esac
  # Serialize read-modify-write updates. The watcher, service and Manager are
  # separate root processes; a shared CONFIG.tmp could otherwise lose updates.
  cfg_lock="$CONFIG.lock"
  cfg_wait=0
  while ! mkdir "$cfg_lock" 2>/dev/null; do
    cfg_owner=$(sed -n '1p' "$cfg_lock/pid" 2>/dev/null)
    cfg_owner_start=$(sed -n '2p' "$cfg_lock/pid" 2>/dev/null)
    case "$cfg_owner" in
      ''|*[!0-9]*)
        # mkdir and owner-file creation are two operations; allow a fresh lock
        # a short grace period before treating an ownerless lock as stale.
        if [ "$cfg_wait" -ge 10 ]; then
          cfg_stale="$CONFIG.lock.stale.$$"
          if mv "$cfg_lock" "$cfg_stale" 2>/dev/null; then rm -rf "$cfg_stale"; continue; fi
        fi
        ;;
      *)
        if ! config_lock_owner_alive "$cfg_owner" "$cfg_owner_start"; then
          cfg_stale="$CONFIG.lock.stale.$$"
          if mv "$cfg_lock" "$cfg_stale" 2>/dev/null; then rm -rf "$cfg_stale"; continue; fi
        fi
        ;;
    esac
    cfg_wait=$((cfg_wait + 1))
    if [ "$cfg_wait" -ge 60 ]; then
      log "config update busy for 6 seconds; rejected $cfg_key update without changing the file"
      return 1
    fi
    sleep 0.1
  done
  config_current_process_identity || {
    rmdir "$cfg_lock" 2>/dev/null || :
    log "config lock owner identity unavailable; rejected $cfg_key update safely"
    return 1
  }
  if ! printf '%s\n%s\n' "$_hcfg_self_pid" "$_hcfg_self_start" > "$cfg_lock/pid" 2>/dev/null; then
    rmdir "$cfg_lock" 2>/dev/null || :
    log "config lock owner could not be recorded; rejected $cfg_key update"
    return 1
  fi
  cfg_tmp="$CONFIG.tmp.$$"
  if ! awk -F= -v k="$cfg_key" -v v="$cfg_value" '$1 != k {print} END {print k "=" v}' "$CONFIG" > "$cfg_tmp"; then
    rm -f "$cfg_tmp" "$cfg_lock/pid"
    rmdir "$cfg_lock" 2>/dev/null || :
    log "config write failed for $cfg_key; original config preserved"
    return 1
  fi
  chmod 600 "$cfg_tmp" 2>/dev/null || :
  if ! mv "$cfg_tmp" "$CONFIG"; then
    rm -f "$cfg_tmp" "$cfg_lock/pid"
    rmdir "$cfg_lock" 2>/dev/null || :
    log "config commit failed for $cfg_key; original config preserved"
    return 1
  fi
  rm -f "$cfg_lock/pid"
  rmdir "$cfg_lock" 2>/dev/null || :
  log "config changed: $cfg_key=$cfg_value"
  manager_history_append "$cfg_key" "${cfg_old_value:--}" "$cfg_value" || :
  notify_config_transition "$cfg_key" "$cfg_old_value" "$cfg_value" || :
}

# Atomically restore the two settings that form a temporary profile override.
# A pair update prevents a lock/write failure between two independent set_config calls
# from leaving a half-restored game or TCP profile with its recovery marker removed.
set_config_pair() {
  pair_key1=$1 pair_value1=$2 pair_key2=$3 pair_value2=$4
  case "$pair_key1:$pair_key2" in
    MODE:PROFILE)
      case "$pair_value1" in hybrid|manual) ;; *) return 1 ;; esac
      case "$pair_value2" in multitasking) pair_value2=balanced ;; esac
      case "$pair_value2" in balanced|performance|battery) ;; *) return 1 ;; esac
      ;;
    NETWORK_PRESET:ENABLE_NETWORK_TWEAKS)
      case "$pair_value1" in multitasking) pair_value1=balanced ;; esac
      case "$pair_value1" in balanced|game|streaming|download|custom) ;; *) return 1 ;; esac
      case "$pair_value2" in 0|1) ;; *) return 1 ;; esac
      ;;
    GOVERNOR_BALANCED:GOVERNOR_WORKLOAD_BOOST)
      hanni_governor_token_safe "$pair_value1" || return 1
      hanni_governor_token_safe "$pair_value2" || return 1
      case "$pair_value1" in performance|powersave) return 1 ;; esac
      [ "$pair_value2" != powersave ] || return 1
      hanni_workload_governor_option_supported "$pair_value1" || return 1
      hanni_workload_governor_option_supported "$pair_value2" || return 1
      ;;
    CACHE_AUTO_MIN_FREE_GB:CACHE_AUTO_TARGET_FREE_GB)
      case "$pair_value1" in 1|2|3|4|5|6|7) ;; *) return 1 ;; esac
      case "$pair_value2" in 2|3|4|5|6|7|8) ;; *) return 1 ;; esac
      [ "$pair_value2" -gt "$pair_value1" ] 2>/dev/null || return 1
      ;;
    *) return 1 ;;
  esac
  pair_old_value1=$(awk -F= -v k="$pair_key1" '$1==k {v=substr($0,index($0,"=")+1)} END {print v}' "$CONFIG" 2>/dev/null)
  pair_old_value2=$(awk -F= -v k="$pair_key2" '$1==k {v=substr($0,index($0,"=")+1)} END {print v}' "$CONFIG" 2>/dev/null)
  pair_lock="$CONFIG.lock"
  pair_wait=0
  while ! mkdir "$pair_lock" 2>/dev/null; do
    pair_owner=$(sed -n '1p' "$pair_lock/pid" 2>/dev/null)
    pair_owner_start=$(sed -n '2p' "$pair_lock/pid" 2>/dev/null)
    case "$pair_owner" in
      ''|*[!0-9]*)
        if [ "$pair_wait" -ge 10 ]; then
          pair_stale="$CONFIG.lock.stale.$$"
          if mv "$pair_lock" "$pair_stale" 2>/dev/null; then rm -rf "$pair_stale"; continue; fi
        fi
        ;;
      *)
        if ! config_lock_owner_alive "$pair_owner" "$pair_owner_start"; then
          pair_stale="$CONFIG.lock.stale.$$"
          if mv "$pair_lock" "$pair_stale" 2>/dev/null; then rm -rf "$pair_stale"; continue; fi
        fi
        ;;
    esac
    pair_wait=$((pair_wait + 1))
    if [ "$pair_wait" -ge 60 ]; then
      log "config pair update busy for 6 seconds; rejected $pair_key1/$pair_key2 without changing the file"
      return 1
    fi
    sleep 0.1
  done
  config_current_process_identity || {
    rmdir "$pair_lock" 2>/dev/null || :
    log "config pair lock owner identity unavailable; rejected update safely"
    return 1
  }
  if ! printf '%s\n%s\n' "$_hcfg_self_pid" "$_hcfg_self_start" > "$pair_lock/pid" 2>/dev/null; then
    rmdir "$pair_lock" 2>/dev/null || :
    return 1
  fi
  pair_tmp="$CONFIG.tmp.$$"
  if ! awk -F= -v k1="$pair_key1" -v v1="$pair_value1" -v k2="$pair_key2" -v v2="$pair_value2" '$1 != k1 && $1 != k2 {print} END {print k1 "=" v1; print k2 "=" v2}' "$CONFIG" > "$pair_tmp"; then
    rm -f "$pair_tmp" "$pair_lock/pid"
    rmdir "$pair_lock" 2>/dev/null || :
    return 1
  fi
  chmod 600 "$pair_tmp" 2>/dev/null || :
  if ! mv "$pair_tmp" "$CONFIG"; then
    rm -f "$pair_tmp" "$pair_lock/pid"
    rmdir "$pair_lock" 2>/dev/null || :
    return 1
  fi
  rm -f "$pair_lock/pid"
  rmdir "$pair_lock" 2>/dev/null || :
  log "config pair changed: $pair_key1=$pair_value1 $pair_key2=$pair_value2"
  manager_history_append "$pair_key1/$pair_key2" "${pair_old_value1:--}/${pair_old_value2:--}" "$pair_value1/$pair_value2" || :
  notify_config_pair_transition "$pair_key1" "$pair_old_value1" "$pair_value1" "$pair_key2" "$pair_old_value2" "$pair_value2" || :
  return 0
}

# Read-only conflict detector. It never disables, edits, or signals third-party modules.
# HanniBomb suspends only its own writes to a domain when an active module appears to own it.
scan_module_conflicts() {
  load_config
  [ "$ENABLE_CONFLICT_PROTECTION" = 1 ] || { : > "$MODULE_CONFLICTS"; return 0; }
  scan_scope=${1:-all}
  case "$scan_scope" in all|cpu|gpu|network|dns|wifi|display|touch|charging|memory) ;; *) echo "Invalid conflict scan scope: $scan_scope" >&2; return 2 ;; esac
  modules_root=${HANNIBOMB_MODULES_ROOT:-/data/adb/modules}
  # A missing/unreadable module root is not proof that no conflicts exist.
  # Keep the last snapshot and fail so guarded writes stop safely.
  [ -d "$modules_root" ] && [ -r "$modules_root" ] || {
    log "module conflict scan failed: module root unavailable ($modules_root); previous snapshot preserved"
    return 1
  }
  tmp="$MODULE_CONFLICTS.tmp.$$"
  file_list="$tmp.files"
  : > "$tmp" || return 1
  : > "$file_list" || { rm -f "$tmp"; return 1; }

  # Scan the requested control domain only for guarded writes. Explicit inventory
  # scans still use `all` and refresh every domain. One awk process reads all
  # eligible files in each module, replacing six separate grep processes per file.
  for module_dir in "$modules_root"/*; do
    [ -d "$module_dir" ] || continue
    [ -f "$module_dir/module.prop" ] || continue
    [ ! -e "$module_dir/disable" ] && [ ! -e "$module_dir/remove" ] || continue
    module_id=$(sed -n 's/^id=//p' "$module_dir/module.prop" 2>/dev/null | head -n 1)
    [ -n "$module_id" ] || module_id=${module_dir##*/}
    [ "$module_id" = hannibomb ] && continue
    module_name=$(sed -n 's/^name=//p' "$module_dir/module.prop" 2>/dev/null | head -n 1)
    [ -n "$module_name" ] || module_name=$module_id
    module_id=$(printf '%s' "$module_id" | tr -cd 'A-Za-z0-9_.-')
    module_name=$(printf '%s' "$module_name" | tr '\t\r\n' '   ' | cut -c1-64)
    [ -n "$module_id" ] || continue

    : > "$file_list" || { rm -f "$tmp" "$file_list"; return 1; }
    find "$module_dir" -maxdepth 3 -type f \( -name '*.sh' -o -name '*.prop' -o -name '*.conf' \) -print > "$file_list" 2>/dev/null || {
      rm -f "$tmp" "$file_list"
      log "module conflict scan failed while reading $module_dir; previous snapshot preserved"
      return 1
    }
    set --
    while IFS= read -r f; do
      [ -f "$f" ] || continue
      case "$f" in */disable|*/remove|*/module.prop) continue ;; esac
      set -- "$@" "$f"
    done < "$file_list"
    [ "$#" -gt 0 ] || continue

    awk -v module_id="$module_id" -v module_name="$module_name" \
        -v module_root="$modules_root" -v scope="$scan_scope" '
      function emit( rel) {
        if (current_file == "") return
        rel = substr(current_file, length(module_root) + 2)
        if (cpu) printf "cpu\t%s\t%s\t%s\n", module_id, module_name, rel
        if (network) printf "network\t%s\t%s\t%s\n", module_id, module_name, rel
        if (dns) printf "dns\t%s\t%s\t%s\n", module_id, module_name, rel
        if (wifi) printf "wifi\t%s\t%s\t%s\n", module_id, module_name, rel
        if (display) printf "display\t%s\t%s\t%s\n", module_id, module_name, rel
        if (touch) printf "touch\t%s\t%s\t%s\n", module_id, module_name, rel
        if (charging) printf "charging\t%s\t%s\t%s\n", module_id, module_name, rel
        if (memory) printf "memory\t%s\t%s\t%s\n", module_id, module_name, rel
        if (gpu) printf "gpu\t%s\t%s\t%s\n", module_id, module_name, rel
      }
      FNR == 1 {
        if (NR > 1) emit()
        current_file = FILENAME
        cpu = gpu = network = dns = wifi = display = touch = charging = memory = 0
      }
      {
        line = tolower($0)
        if (scope == "all" || scope == "cpu")
          if (line ~ /(echo|printf|tee|sysctl|cpufreq-set).*(scaling_governor|scaling_min_freq|scaling_max_freq|\/cpufreq)|(scaling_governor|scaling_min_freq|scaling_max_freq).*(>|sysctl|write)/) cpu = 1
        if (scope == "all" || scope == "gpu")
          if (line ~ /(echo|printf|tee).*(\/sys\/class\/devfreq|\/devfreq\/.*(gpu|mali|adreno|kgsl)|gpu.*governor)|(\/sys\/class\/devfreq|\/devfreq\/.*(gpu|mali|adreno|kgsl)|gpu.*governor).*(>|write)/) gpu = 1
        if (scope == "all" || scope == "network")
          if (line ~ /(sysctl[[:space:]]+-w|echo|printf|tee).*(tcp_congestion_control|tcp_(rmem|wmem|sack|ecn|fastopen|timestamps|keepalive)|net\.core\.(rmem|wmem|netdev_max_backlog|somaxconn)|\/proc\/sys\/net\/(ipv4|ipv6|core))|(tcp_congestion_control|tcp_(rmem|wmem|sack|ecn|fastopen|timestamps|keepalive)).*(>|write)/) network = 1
        if (scope == "all" || scope == "dns")
          if (line ~ /settings[[:space:]]+(put|delete)[[:space:]]+global[[:space:]]+private_dns|setprop[[:space:]]+net\.dns|cmd[[:space:]]+settings[[:space:]]+(put|delete).*private_dns/) dns = 1
        if (scope == "all" || scope == "wifi")
          if (line ~ /settings[[:space:]]+(put|delete)[[:space:]]+global[[:space:]]+wifi_scan_throttle_enabled|cmd[[:space:]]+settings[[:space:]]+(put|delete).*wifi_scan_throttle_enabled/) wifi = 1
        if (scope == "all" || scope == "display")
          if (line ~ /cmd[[:space:]]+color_display[[:space:]]+set-saturation|service[[:space:]]+call[[:space:]]+surfaceflinger[[:space:]]+1022|setprop[[:space:]]+[^[:space:]]*(color|saturat)|settings[[:space:]]+(put|delete)[[:space:]]+system[[:space:]]+peak_refresh_rate|peak_refresh_rate.*(settings|put)/) display = 1
        if (scope == "all" || scope == "touch")
          if (line ~ /(echo|printf|tee).*(\/sys\/touchpanel|\/sys\/bus\/spi\/drivers\/fts_ts|double_tap)|(\/sys\/touchpanel|\/sys\/bus\/spi\/drivers\/fts_ts|double_tap).*(>|write)/) touch = 1
        if (scope == "all" || scope == "charging")
          if (line ~ /(charging_enabled|charge_control_end_threshold|charge_control_start_threshold|charger_disable|charge_disable|input_suspend|bypass_charger)/) charging = 1
        if (scope == "all" || scope == "memory")
          if (line ~ /(oom_score_adj|lowmemorykiller\/parameters\/(minfree|adj)|\/proc\/sys\/vm\/(swappiness|dirty_ratio|dirty_background_ratio|vfs_cache_pressure)|ro\.lmk\.)/ && line ~ /(echo|printf|tee|resetprop|sysctl|write|>)/) memory = 1
      }
      END { if (NR > 0) emit() }
    ' "$@" >> "$tmp" || {
      rm -f "$tmp" "$file_list"
      log "module conflict scan failed while parsing $module_dir; previous snapshot preserved"
      return 1
    }
  done
  rm -f "$file_list"

  # A scoped scan replaces only that domain's findings and retains the latest
  # snapshot for other domains. This prevents a fast DNS guard from erasing a
  # previously detected CPU/network/display conflict.
  if [ "$scan_scope" != all ] && [ -f "$MODULE_CONFLICTS" ]; then
    awk -F '\t' -v d="$scan_scope" '$1 != d { print }' "$MODULE_CONFLICTS" >> "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  fi
  sort -u "$tmp" -o "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  old="$MODULE_CONFLICTS.previous"
  [ -f "$MODULE_CONFLICTS" ] && cp "$MODULE_CONFLICTS" "$old" 2>/dev/null || :
  mv "$tmp" "$MODULE_CONFLICTS" 2>/dev/null || { rm -f "$tmp"; return 1; }
  if [ -s "$MODULE_CONFLICTS" ] && ! cmp -s "$MODULE_CONFLICTS" "$old" 2>/dev/null; then
    conflict_summary=$(awk -F '\t' '!seen[$1]++ {printf "%s%s: %s", sep, $1, $3; sep="; "}' "$MODULE_CONFLICTS" | cut -c1-320)
    log "module conflicts detected: $conflict_summary"
    notify_feature_transition "Konflik modul terdeteksi pada domain: $conflict_summary. Periksa kepemilikan domain sebelum perubahan berikutnya." hannibomb-warning "HanniBomb · Konflik"
  elif [ ! -s "$MODULE_CONFLICTS" ] && [ -s "$old" ]; then
    log "module conflict scan clear; previously overlapping controls are no longer detected"
    notify_feature_transition "Konflik modul sebelumnya sudah tidak terdeteksi; domain terkait kembali bersih." hannibomb-warning "HanniBomb · Konflik pulih"
  fi
  rm -f "$old"
  return 0
}
domain_conflicted() {
  domain=$1
  [ "$ENABLE_CONFLICT_PROTECTION" = 1 ] || return 1
  [ -f "$MODULE_CONFLICTS" ] || return 1
  awk -F '\t' -v d="$domain" '$1==d {found=1} END {exit found ? 0 : 1}' "$MODULE_CONFLICTS" 2>/dev/null
}

# Re-scan immediately before any operation that changes or restores a shared domain.
# This is used below the UI/boot-service layer so alternate entry points cannot bypass the guard.
domain_conflict_guard() {
  guard_domain=$1
  guard_label=${2:-$1}
  load_config
  [ "$ENABLE_CONFLICT_PROTECTION" = 1 ] || return 0
  # Several helpers may restore then re-apply the same domain inside one Manager
  # command. Reuse only a successful scan from this exact shell process; the
  # next independent action always starts with a fresh inventory scan.
  case "|${HB_DOMAIN_GUARD_CACHE:-}|" in *"|$guard_domain|"*) return 0 ;; esac
  if ! scan_module_conflicts "$guard_domain" >/dev/null 2>&1; then
    echo "Hanni safety stop: unable to refresh the $guard_domain module-conflict scan for $guard_label; no change or restore was attempted."
    return 1
  fi
  if domain_conflicted "$guard_domain"; then
    guard_summary=$(conflict_domain_summary "$guard_domain")
    echo "Hanni safety stop: $guard_label change/restore paused because another active module may control the same domain ($guard_summary). Existing values and recovery journal were preserved."
    return 1
  fi
  HB_DOMAIN_GUARD_CACHE="${HB_DOMAIN_GUARD_CACHE:-}|$guard_domain|"
  return 0
}

conflict_domain_summary() {
  domain=$1
  awk -F '\t' -v d="$domain" '$1==d {printf "%s%s (%s)", sep, $3, $2; sep=", "}' "$MODULE_CONFLICTS" 2>/dev/null
}

toggle_mode() {
  load_config
  if [ "$MODE" = hybrid ]; then set_config MODE manual; else set_config MODE hybrid; fi
}

# Read only recognized CPU/SoC/GPU thermal zones. The result is expressed in
# tenths of a degree Celsius; unknown vendor formats are ignored rather than guessed.
read_soc_thermal() {
  SOC_TEMP_TENTHS=unknown
  SOC_TEMP_TYPE=unknown
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    case "${TEST_SOC_TEMP:-unknown}" in
      ''|unknown|*[!0-9]*) ;;
      *) SOC_TEMP_TENTHS=$TEST_SOC_TEMP; SOC_TEMP_TYPE=${TEST_SOC_TEMP_TYPE:-test-soc} ;;
    esac
    return 0
  fi
  thermal_root=/sys/class/thermal
  if [ -n "${HB_THERMAL_SYSFS_ROOT:-}" ]; then thermal_root=$HB_THERMAL_SYSFS_ROOT; fi
  soc_max=-1
  soc_type=unknown
  zone_count=0
  for zone in "$thermal_root"/thermal_zone*; do
    [ -d "$zone" ] && [ -r "$zone/temp" ] && [ -r "$zone/type" ] || continue
    kind=$(cat "$zone/type" 2>/dev/null | tr 'A-Z' 'a-z' | tr '\r\n\t' '   ' | cut -c1-80 | sed 's/[[:space:]]*$//')
    case "$kind" in
      *cpu*|*soc*|*gpu*|*processor*|*cluster*|*junction*|*ap_therm*|*ap-therm*|*mtktsap*|*mtktscpu*|*mtktsgpu*) ;;
      *) continue ;;
    esac
    raw=$(cat "$zone/temp" 2>/dev/null)
    case "$raw" in ''|*[!0-9]*) continue ;; esac
    [ "$raw" -gt 0 ] 2>/dev/null || continue
    if [ "$raw" -ge 10000 ] 2>/dev/null; then
      tenths=$((raw / 100))
    elif [ "$raw" -ge 100 ] 2>/dev/null; then
      tenths=$raw
    else
      tenths=$((raw * 10))
    fi
    # Reject implausible/unsupported encodings instead of creating false hot alarms.
    [ "$tenths" -ge 0 ] 2>/dev/null && [ "$tenths" -le 1300 ] 2>/dev/null || continue
    if [ "$tenths" -gt "$soc_max" ] 2>/dev/null; then
      soc_max=$tenths
      soc_type=$kind
    fi
    zone_count=$((zone_count + 1))
    [ "$zone_count" -lt 32 ] || break
  done
  if [ "$soc_max" -ge 0 ] 2>/dev/null; then
    SOC_TEMP_TENTHS=$soc_max
    SOC_TEMP_TYPE=$soc_type
  fi
}

read_signals() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    LOW_POWER=${TEST_LOW_POWER:-0}
    BATTERY_LEVEL=${TEST_BATTERY_LEVEL:-80}
    BATTERY_STATUS=${TEST_BATTERY_STATUS:-3}
    THERMAL_STATUS=${TEST_THERMAL_STATUS:-0}
    BATTERY_TEMP=${TEST_BATTERY_TEMP:-350}
    read_soc_thermal
  else
    # Battery and ThermalService snapshots plus recognized CPU/SoC zones are cached
    # in volatile /dev for 30 seconds. No sensor samples are written to /data.
    cache_file=/dev/hannibomb_ai_sensor_cache_v2
    now=$(date +%s 2>/dev/null); case "$now" in ''|*[!0-9]*) now=0 ;; esac
    cached_at=$(sed -n '1p' "$cache_file" 2>/dev/null)
    case "$cached_at" in ''|*[!0-9]*) cached_at=0 ;; esac
    cache_age=999
    [ "$now" -ge "$cached_at" ] 2>/dev/null && cache_age=$((now - cached_at))
    if [ "$cache_age" -le 30 ] && [ "$cached_at" -gt 0 ] 2>/dev/null && [ "${HANNIBOMB_FORCE_SENSOR_REFRESH:-0}" != 1 ]; then
      LOW_POWER=$(sed -n '2p' "$cache_file" 2>/dev/null)
      BATTERY_LEVEL=$(sed -n '3p' "$cache_file" 2>/dev/null)
      BATTERY_STATUS=$(sed -n '4p' "$cache_file" 2>/dev/null)
      BATTERY_TEMP=$(sed -n '5p' "$cache_file" 2>/dev/null)
      THERMAL_STATUS=$(sed -n '6p' "$cache_file" 2>/dev/null)
      SOC_TEMP_TENTHS=$(sed -n '7p' "$cache_file" 2>/dev/null)
      SOC_TEMP_TYPE=$(sed -n '8p' "$cache_file" 2>/dev/null)
    elif [ "${HANNIBOMB_FAST_SENSORS:-0}" = 1 ]; then
      # Manager actions/status must not wait for dumpsys. Prefer direct sysfs and
      # report unknown where this ROM exposes no inexpensive sensor source.
      LOW_POWER=$(settings get global low_power 2>/dev/null)
      BATTERY_LEVEL=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
      BATTERY_TEMP=$(cat /sys/class/power_supply/battery/temp 2>/dev/null)
      BATTERY_STATUS=unknown
      THERMAL_STATUS=unknown
      read_soc_thermal
      case "$BATTERY_LEVEL" in ''|*[!0-9]*) BATTERY_LEVEL=unknown ;; esac
      case "$BATTERY_TEMP" in ''|*[!0-9]*) BATTERY_TEMP=unknown ;; esac
    else
      LOW_POWER=$(settings get global low_power 2>/dev/null)
      BATTERY_DUMP=$(dumpsys battery 2>/dev/null)
      BATTERY_LEVEL=$(printf '%s\n' "$BATTERY_DUMP" | awk -F: '/^[[:space:]]*level:/ {gsub(/[[:space:]]/,"",$2); print $2; exit}')
      BATTERY_STATUS=$(printf '%s\n' "$BATTERY_DUMP" | awk -F: '/^[[:space:]]*status:/ {gsub(/[[:space:]]/,"",$2); print $2; exit}')
      BATTERY_TEMP=$(printf '%s\n' "$BATTERY_DUMP" | awk -F: '/^[[:space:]]*temperature:/ {gsub(/[[:space:]]/,"",$2); print $2; exit}')
      THERMAL_DUMP=$(dumpsys thermalservice 2>/dev/null)
      THERMAL_STATUS=$(printf '%s\n' "$THERMAL_DUMP" | sed -n -E 's/.*Thermal Status:[[:space:]]*([0-6]).*/\1/p; s/.*mStatus=[[:space:]]*([0-6]).*/\1/p' | head -n 1)
      read_soc_thermal
      if [ "$now" -gt 0 ]; then
        cache_tmp="$cache_file.tmp.$$"
        printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n' "$now" "${LOW_POWER:-unknown}" "${BATTERY_LEVEL:-unknown}" "${BATTERY_STATUS:-unknown}" "${BATTERY_TEMP:-unknown}" "${THERMAL_STATUS:-unknown}" "${SOC_TEMP_TENTHS:-unknown}" "${SOC_TEMP_TYPE:-unknown}" > "$cache_tmp" 2>/dev/null && mv "$cache_tmp" "$cache_file" 2>/dev/null || rm -f "$cache_tmp"
      fi
    fi
  fi
  case "$LOW_POWER" in 0|1) ;; *) LOW_POWER=unknown ;; esac
  case "$BATTERY_LEVEL" in ''|*[!0-9]*) BATTERY_LEVEL=unknown ;; esac
  case "$BATTERY_STATUS" in ''|*[!0-9]*) BATTERY_STATUS=unknown ;; esac
  case "$BATTERY_TEMP" in ''|*[!0-9]*) BATTERY_TEMP=unknown ;; esac
  case "$THERMAL_STATUS" in 0|1|2|3|4|5|6) ;; *) THERMAL_STATUS=unknown ;; esac
  case "${SOC_TEMP_TENTHS:-unknown}" in ''|*[!0-9]*) SOC_TEMP_TENTHS=unknown ;; esac
  [ -n "${SOC_TEMP_TYPE:-}" ] || SOC_TEMP_TYPE=unknown
}

ai_guard_csv_has() {
  _hbg_list=$1 _hbg_item=$2
  case ",${_hbg_list}," in *",${_hbg_item},"*) return 0 ;; *) return 1 ;; esac
}

ai_guard_state_write() {
  _hbg_path=$1 _hbg_value=$2
  _hbg_tmp="${_hbg_path}.tmp.$$"
  if printf '%s\n' "$_hbg_value" > "$_hbg_tmp" 2>/dev/null &&
     chmod 600 "$_hbg_tmp" 2>/dev/null && mv -f "$_hbg_tmp" "$_hbg_path" 2>/dev/null; then
    return 0
  fi
  rm -f "$_hbg_tmp" 2>/dev/null
  return 1
}

# Latch only known safety signals. Unknown sensor readings never clear an
# already asserted guard; separate sources allow each to use its own release
# threshold without one missing sensor pinning every other source forever.
update_ai_safety_guard_state() {
  _hbg_prev_battery=$(cat "$AI_BATTERY_GUARD_LATCH" 2>/dev/null)
  _hbg_battery_active=0
  # Android Battery Saver (LOW_POWER) is an OS preference/advisory, not a
  # Hanni hard-battery condition. Only the measured low-charge threshold may
  # latch this guard. This lets Manual/Hybrid profiles remain user-selected
  # while Android Battery Saver stays enabled; Android itself still enforces
  # its own power restrictions.
  if [ "$_hbg_prev_battery" = active ]; then
    if [ "$BATTERY_LEVEL" != unknown ] && [ "$BATTERY_LEVEL" -gt "$AI_BATTERY_RELEASE" ] 2>/dev/null; then
      _hbg_battery_active=0
    else
      _hbg_battery_active=1
    fi
  elif [ "$BATTERY_LEVEL" != unknown ] && [ "$BATTERY_LEVEL" -le "$AI_LOW_BATTERY" ] 2>/dev/null; then
    _hbg_battery_active=1
  fi

  _hbg_prev_thermal=$(cat "$AI_THERMAL_GUARD_LATCH" 2>/dev/null)
  _hbg_thermal_sources=

  # Android ThermalService guard.
  if [ "$THERMAL_STATUS" = unknown ]; then
    ai_guard_csv_has "$_hbg_prev_thermal" android && _hbg_thermal_sources=android
  elif [ "$THERMAL_STATUS" -ge "$AI_THERMAL_STATUS_LIMIT" ] 2>/dev/null; then
    _hbg_thermal_sources=android
  elif [ "$THERMAL_STATUS" -gt "$AI_THERMAL_RELEASE_LIMIT" ] 2>/dev/null; then
    ai_guard_csv_has "$_hbg_prev_thermal" android && _hbg_thermal_sources=android
  fi

  # Battery temperature guard (raw values are tenths of a degree Celsius).
  if [ "$BATTERY_TEMP" = unknown ]; then
    ai_guard_csv_has "$_hbg_prev_thermal" battery_temp && _hbg_thermal_sources="${_hbg_thermal_sources}${_hbg_thermal_sources:+,}battery_temp"
  elif [ "$BATTERY_TEMP" -ge "$AI_BATTERY_TEMP_ENTER" ] 2>/dev/null; then
    _hbg_thermal_sources="${_hbg_thermal_sources}${_hbg_thermal_sources:+,}battery_temp"
  elif [ "$BATTERY_TEMP" -ge "$AI_BATTERY_TEMP_RELEASE" ] 2>/dev/null; then
    ai_guard_csv_has "$_hbg_prev_thermal" battery_temp && _hbg_thermal_sources="${_hbg_thermal_sources}${_hbg_thermal_sources:+,}battery_temp"
  fi

  # CPU/SoC thermal guard. A recognized 75C reading enters; below 70C releases.
  if [ "${SOC_TEMP_TENTHS:-unknown}" = unknown ]; then
    ai_guard_csv_has "$_hbg_prev_thermal" soc_temp && _hbg_thermal_sources="${_hbg_thermal_sources}${_hbg_thermal_sources:+,}soc_temp"
  elif [ "$SOC_TEMP_TENTHS" -ge 750 ] 2>/dev/null; then
    _hbg_thermal_sources="${_hbg_thermal_sources}${_hbg_thermal_sources:+,}soc_temp"
  elif [ "$SOC_TEMP_TENTHS" -ge 700 ] 2>/dev/null; then
    ai_guard_csv_has "$_hbg_prev_thermal" soc_temp && _hbg_thermal_sources="${_hbg_thermal_sources}${_hbg_thermal_sources:+,}soc_temp"
  fi

  AI_BATTERY_GUARD_ACTIVE=$_hbg_battery_active
  [ -n "$_hbg_thermal_sources" ] && AI_THERMAL_GUARD_ACTIVE=1 || AI_THERMAL_GUARD_ACTIVE=0
  if [ "$AI_BATTERY_GUARD_ACTIVE" = 1 ] || [ "$AI_THERMAL_GUARD_ACTIVE" = 1 ]; then
    AI_SAFETY_GUARD_ACTIVE=1
  else
    AI_SAFETY_GUARD_ACTIVE=0
  fi

  if [ "$AI_BATTERY_GUARD_ACTIVE" = 1 ]; then
    ai_guard_state_write "$AI_BATTERY_GUARD_LATCH" active || log "warning: battery guard latch could not be persisted"
  else
    ai_guard_state_write "$AI_BATTERY_GUARD_LATCH" normal || log "warning: battery guard release could not be persisted"
  fi
  ai_guard_state_write "$AI_THERMAL_GUARD_LATCH" "$_hbg_thermal_sources" || log "warning: thermal guard latch could not be persisted"

  case "$AI_BATTERY_GUARD_ACTIVE:$AI_THERMAL_GUARD_ACTIVE" in
    1:1) _hbg_summary=battery+thermal ;;
    1:0) _hbg_summary=battery ;;
    0:1) _hbg_summary=thermal ;;
    *) _hbg_summary=normal ;;
  esac
  ai_guard_state_write "$AI_GUARD_STATE" "$_hbg_summary" || log "warning: combined guard state could not be persisted"
  AI_SAFETY_GUARD_REASON=
  [ "$AI_BATTERY_GUARD_ACTIVE" = 1 ] && AI_SAFETY_GUARD_REASON="actual low battery"
  if [ "$AI_THERMAL_GUARD_ACTIVE" = 1 ]; then
    [ -n "$AI_SAFETY_GUARD_REASON" ] && AI_SAFETY_GUARD_REASON="$AI_SAFETY_GUARD_REASON; "
    AI_SAFETY_GUARD_REASON="${AI_SAFETY_GUARD_REASON}thermal source(s): $_hbg_thermal_sources"
  fi
  return 0
}

# Hanni Workload Adaptive Controller (Build162): CPU-contention-only governor
# selection with sustained-sample hysteresis. It never changes CPU frequency
# limits, scheduler knobs, GPU/DDR, LMKD, or thermal protections. It can only
# select the already-configured, supported CPU governor through the existing
# ownership-journaled governor backend.
# Hanni Adaptive GPU Governor (Build195): optional devfreq governor-only control.
# Never writes frequency min/max, vendor knobs, DDR/DVFSRC, thermal or GPU registers.
hanni_gpu_game_apply() {
  _hgg_game=${1:-}
  load_config
  [ "$ENABLE_GPU_ADAPTIVE" = 1 ] || { hanni_gpu_game_restore; return 0; }
  [ -n "$_hgg_game" ] || return 0
  hanni_module_shutdown_requested && return 2
  HANNIBOMB_FAST_SENSORS=1 select_profile
  _hgg_hold_reason=
  if [ "${AI_SAFETY_GUARD_ACTIVE:-0}" = 1 ] || [ "${SELECTED_PROFILE:-balanced}" = battery ]; then
    _hgg_hold_reason=battery_or_hard_safety_guard
  fi
  # Use the same early-warning boundaries as Hanni's Hybrid advisory path.
  # These do not disable Android thermal services; they simply hold this optional GPU governor request.
  case "${BATTERY_TEMP:-unknown}" in ''|*[!0-9]*) ;; *) [ "$BATTERY_TEMP" -ge 420 ] 2>/dev/null && _hgg_hold_reason=battery_temperature_advisory ;; esac
  case "${SOC_TEMP_TENTHS:-unknown}" in ''|*[!0-9]*) ;; *) [ "$SOC_TEMP_TENTHS" -ge 700 ] 2>/dev/null && _hgg_hold_reason=soc_temperature_advisory ;; esac
  case "${THERMAL_STATUS:-unknown}" in ''|*[!0-9]*) ;; *) [ "$THERMAL_STATUS" -ge 3 ] 2>/dev/null && _hgg_hold_reason=android_thermal_status_advisory ;; esac
  if [ -n "$_hgg_hold_reason" ]; then
    echo "HANNI_GPU_STATUS=held_by_$_hgg_hold_reason"
    hanni_gpu_game_restore
    return 0
  fi
  domain_conflict_guard gpu 'GPU devfreq governor' || { echo 'HANNI_GPU_STATUS=blocked_conflict'; return 1; }
  _hgg_sys=/sys
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SYS_ROOT:-}" ]; then _hgg_sys=$HB_SYS_ROOT; fi
  _hgg_node= _hgg_current= _hgg_target=
  for _hgg_dir in "$_hgg_sys"/class/devfreq/*; do
    [ -d "$_hgg_dir" ] || continue
    _hgg_name=${_hgg_dir##*/}
    case "$(printf '%s' "$_hgg_name" | tr 'A-Z' 'a-z')" in *gpu*|*mali*|*adreno*|*kgsl*|*ged*|*gpufreq*|*mfg*) ;; *) continue ;; esac
    _hgg_governor="$_hgg_dir/governor"
    _hgg_available="$_hgg_dir/available_governors"
    [ -r "$_hgg_governor" ] && [ -w "$_hgg_governor" ] && [ -r "$_hgg_available" ] || continue
    _hgg_available_values=$(cat "$_hgg_available" 2>/dev/null)
    for _hgg_try in simple_ondemand ondemand mali_ondemand; do
      case " $_hgg_available_values " in *" $_hgg_try "*) _hgg_target=$_hgg_try; break ;; esac
    done
    [ -n "$_hgg_target" ] || continue
    _hgg_node="/sys/class/devfreq/$_hgg_name/governor"
    _hgg_current=$(tr -d '\r\n' < "$_hgg_governor" 2>/dev/null)
    break
  done
  [ -n "$_hgg_node" ] || { echo 'HANNI_GPU_STATUS=telemetry_only_no_supported_dynamic_devfreq_governor'; return 0; }
  if [ -f "$GPU_DEVFREQ_STATE" ]; then
    _hgg_saved_node=$(sed -n 's/^NODE=//p' "$GPU_DEVFREQ_STATE" | head -n 1)
    _hgg_original=$(sed -n 's/^ORIGINAL=//p' "$GPU_DEVFREQ_STATE" | head -n 1)
    _hgg_applied=$(sed -n 's/^APPLIED=//p' "$GPU_DEVFREQ_STATE" | head -n 1)
    case "$_hgg_saved_node" in /sys/class/devfreq/*/governor) ;; *) echo 'HANNI_GPU_STATUS=invalid_recovery_journal'; return 1 ;; esac
    case "$_hgg_original" in ''|*[!A-Za-z0-9_.-]*) echo 'HANNI_GPU_STATUS=invalid_recovery_journal'; return 1 ;; esac
    case "$_hgg_applied" in ''|*[!A-Za-z0-9_.-]*) echo 'HANNI_GPU_STATUS=invalid_recovery_journal'; return 1 ;; esac
    _hgg_saved_dir=${_hgg_saved_node%/governor}
    _hgg_saved_name=${_hgg_saved_dir##*/}
    case "$_hgg_saved_name" in ''|*/*|*[!A-Za-z0-9_.:-]*) echo 'HANNI_GPU_STATUS=invalid_recovery_journal'; return 1 ;; esac
    _hgg_saved_path="$_hgg_sys/class/devfreq/$_hgg_saved_name/governor"
    _hgg_saved_current=$(tr -d '\r\n' < "$_hgg_saved_path" 2>/dev/null)
    if [ "$_hgg_saved_node" != "$_hgg_node" ]; then
      echo 'HANNI_GPU_STATUS=existing_journal_for_other_gpu_preserved'
      return 1
    fi
    if [ "$_hgg_saved_current" != "$_hgg_applied" ] && [ "$_hgg_saved_current" != "$_hgg_original" ]; then
      echo 'HANNI_GPU_STATUS=external_governor_change_preserved'
      return 1
    fi
    _hgg_current=$_hgg_saved_current
  else
    _hgg_original=$_hgg_current
  fi
  [ "$_hgg_current" = "$_hgg_target" ] && { echo "HANNI_GPU_STATUS=dynamic_governor_already_active"; echo "HANNI_GPU_GOVERNOR=$_hgg_target"; return 0; }
  _hgg_tmp="$GPU_DEVFREQ_STATE.tmp.$$"
  if ! { printf 'VERSION=1\nNODE=%s\nORIGINAL=%s\nAPPLIED=%s\n' "$_hgg_node" "$_hgg_original" "$_hgg_target" > "$_hgg_tmp" && chmod 600 "$_hgg_tmp" 2>/dev/null && mv -f "$_hgg_tmp" "$GPU_DEVFREQ_STATE"; }; then
    rm -f "$_hgg_tmp"
    echo 'HANNI_GPU_STATUS=journal_write_failed'
    return 1
  fi
  hanni_module_shutdown_requested && { echo 'HANNI_GPU_STATUS=cancelled_before_write'; return 2; }
  _hgg_write_path="$_hgg_sys/class/devfreq/${_hgg_node#/sys/class/devfreq/}"
  printf '%s\n' "$_hgg_target" > "$_hgg_write_path" 2>/dev/null || {
    _hgg_after=$(cat "$_hgg_write_path" 2>/dev/null)
    if [ "$_hgg_after" = "$_hgg_target" ]; then printf '%s\n' "$_hgg_original" > "$_hgg_write_path" 2>/dev/null || :; fi
    [ "$(cat "$_hgg_write_path" 2>/dev/null)" = "$_hgg_original" ] && rm -f "$GPU_DEVFREQ_STATE"
    echo 'HANNI_GPU_STATUS=write_failed_recovery_retained_if_unverified'
    return 1
  }
  _hgg_check=$(tr -d '\r\n' < "$_hgg_write_path" 2>/dev/null)
  if [ "$_hgg_check" != "$_hgg_target" ]; then
    [ "$_hgg_check" = "$_hgg_target" ] && printf '%s\n' "$_hgg_original" > "$_hgg_write_path" 2>/dev/null || :
    [ "$(cat "$_hgg_write_path" 2>/dev/null)" = "$_hgg_original" ] && rm -f "$GPU_DEVFREQ_STATE"
    echo 'HANNI_GPU_STATUS=readback_failed_recovery_retained_if_unverified'
    return 1
  fi
  echo 'HANNI_GPU_STATUS=dynamic_governor_applied'
  echo "HANNI_GPU_GOVERNOR=$_hgg_target"
  echo 'HANNI_GPU_CONTROL_SCOPE=governor_only_no_frequency_or_thermal_writes'
  log "Hanni Adaptive GPU: selected dynamic devfreq governor $_hgg_target for $_hgg_game"
  return 0
}

hanni_gpu_game_restore() {
  [ -f "$GPU_DEVFREQ_STATE" ] || return 0
  # During disable/uninstall the shutdown marker is already set; restoration is allowed.
  domain_conflict_guard gpu 'GPU devfreq governor restore' || { echo 'HANNI_GPU_RESTORE=conflict_pending'; return 1; }
  _hgr_node=$(sed -n 's/^NODE=//p' "$GPU_DEVFREQ_STATE" | head -n 1)
  _hgr_original=$(sed -n 's/^ORIGINAL=//p' "$GPU_DEVFREQ_STATE" | head -n 1)
  _hgr_applied=$(sed -n 's/^APPLIED=//p' "$GPU_DEVFREQ_STATE" | head -n 1)
  case "$_hgr_node" in /sys/class/devfreq/*/governor) ;; *) echo 'HANNI_GPU_RESTORE=invalid_journal'; return 1 ;; esac
  case "$_hgr_original" in ''|*[!A-Za-z0-9_.-]*) echo 'HANNI_GPU_RESTORE=invalid_journal'; return 1 ;; esac
  case "$_hgr_applied" in ''|*[!A-Za-z0-9_.-]*) echo 'HANNI_GPU_RESTORE=invalid_journal'; return 1 ;; esac
  _hgr_name=${_hgr_node#/sys/class/devfreq/}; _hgr_name=${_hgr_name%/governor}
  case "$_hgr_name" in ''|*/*|*[!A-Za-z0-9_.:-]*) echo 'HANNI_GPU_RESTORE=invalid_journal'; return 1 ;; esac
  _hgr_sys=/sys
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SYS_ROOT:-}" ]; then _hgr_sys=$HB_SYS_ROOT; fi
  _hgr_path="$_hgr_sys/class/devfreq/$_hgr_name/governor"
  [ -r "$_hgr_path" ] && [ -w "$_hgr_path" ] || { echo 'HANNI_GPU_RESTORE=node_unavailable_journal_retained'; return 1; }
  _hgr_current=$(tr -d '\r\n' < "$_hgr_path" 2>/dev/null)
  if [ "$_hgr_current" = "$_hgr_original" ]; then
    rm -f "$GPU_DEVFREQ_STATE"
    echo 'HANNI_GPU_RESTORE=already_original'
    return 0
  fi
  [ "$_hgr_current" = "$_hgr_applied" ] || { echo 'HANNI_GPU_RESTORE=external_change_preserved_journal_retained'; return 1; }
  printf '%s\n' "$_hgr_original" > "$_hgr_path" 2>/dev/null || { echo 'HANNI_GPU_RESTORE=write_failed'; return 1; }
  [ "$(tr -d '\r\n' < "$_hgr_path" 2>/dev/null)" = "$_hgr_original" ] || { echo 'HANNI_GPU_RESTORE=readback_failed_journal_retained'; return 1; }
  rm -f "$GPU_DEVFREQ_STATE"
  echo 'HANNI_GPU_RESTORE=restored_verified'
  log "Hanni Adaptive GPU governor restored original=$_hgr_original"
  return 0
}

# Hanni Gaming Hardware Capability Lab (Build163).
# Inventory only: never opens vendor command nodes for writes, never changes a
# governor/frequency/thermal limit, and never treats a present node as a proven ABI.
hanni_gaming_capability_audit() {
  _hga_sys=/sys _hga_proc=/proc
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    [ -n "${HB_SYS_ROOT:-}" ] && _hga_sys=$HB_SYS_ROOT
    [ -n "${HB_PROC_ROOT:-}" ] && _hga_proc=$HB_PROC_ROOT
  fi
  _hga_cpu_count=0 _hga_cpu_governor_intersection=''
  _hga_gpu_count=0 _hga_ddr_count=0 _hga_devfreq_count=0
  _hga_thermal_count=0 _hga_thermal_cpu=0 _hga_thermal_gpu=0 _hga_thermal_battery=0
  _hga_gpu_summary='' _hga_ddr_summary='' _hga_thermal_summary=''

  # CPU policies: report current/min/max and the governors shared by all policies.
  _hga_cpu_root="$_hga_sys/devices/system/cpu/cpufreq"
  _hga_common=''
  _hga_first=1
  for _hga_d in "$_hga_cpu_root"/policy*; do
    [ -d "$_hga_d" ] || continue
    _hga_cpu_count=$((_hga_cpu_count + 1))
    _hga_avail=$(cat "$_hga_d/scaling_available_governors" 2>/dev/null | tr '\n\t' '  ' | sed 's/[[:space:]][[:space:]]*/ /g' | cut -c1-180)
    _hga_cur=$(cat "$_hga_d/scaling_governor" 2>/dev/null | tr -cd 'A-Za-z0-9_.-')
    _hga_min=$(cat "$_hga_d/scaling_min_freq" 2>/dev/null | tr -cd '0-9')
    _hga_max=$(cat "$_hga_d/scaling_max_freq" 2>/dev/null | tr -cd '0-9')
    _hga_hw=$(cat "$_hga_d/cpuinfo_max_freq" 2>/dev/null | tr -cd '0-9')
    [ -n "$_hga_cur" ] || _hga_cur=unknown
    [ -n "$_hga_avail" ] || _hga_avail=unknown
    echo "HANNI_GAMING_CPU_POLICY_${_hga_cpu_count}=${_hga_d##*/};current=$_hga_cur;available=$_hga_avail;min=${_hga_min:-unknown};max=${_hga_max:-unknown};hardware_max=${_hga_hw:-unknown}"
    if [ "$_hga_first" = 1 ]; then _hga_common=" $_hga_avail "; _hga_first=0
    else
      _hga_next=''
      for _hga_g in $_hga_common; do
        case " $_hga_avail " in *" $_hga_g "*) _hga_next="$_hga_next $_hga_g" ;; esac
      done
      _hga_common=$_hga_next
    fi
  done
  _hga_cpu_governor_intersection=$(printf '%s\n' "$_hga_common" | tr ' ' '\n' | sed '/^$/d' | sort -u | tr '\n' ' ' | sed 's/[[:space:]]*$//')

  # Generic devfreq entries are classified by their directory/name metadata.
  # We read only standard status attributes; no vendor tuning command is invoked.
  for _hga_d in "$_hga_sys"/class/devfreq/*; do
    [ -d "$_hga_d" ] || continue
    _hga_devfreq_count=$((_hga_devfreq_count + 1))
    _hga_base=${_hga_d##*/}
    _hga_name=$(cat "$_hga_d/name" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//' | cut -c1-90)
    [ -n "$_hga_name" ] || _hga_name=$_hga_base
    _hga_id=$(printf '%s %s' "$_hga_base" "$_hga_name" | tr '[:upper:]' '[:lower:]')
    _hga_class=other
    case "$_hga_id" in *gpu*|*mali*|*ged*|*gpufreq*|*graphics*|*3d*) _hga_class=gpu ;; esac
    case "$_hga_id" in *ddr*|*dram*|*dvfsrc*|*emi*|*memlat*|*memory*) [ "$_hga_class" = gpu ] || _hga_class=ddr ;; esac
    _hga_gov=$(cat "$_hga_d/governor" 2>/dev/null | tr -cd 'A-Za-z0-9_.-')
    _hga_cur=$(cat "$_hga_d/cur_freq" 2>/dev/null | tr -cd '0-9')
    _hga_min=$(cat "$_hga_d/min_freq" 2>/dev/null | tr -cd '0-9')
    _hga_max=$(cat "$_hga_d/max_freq" 2>/dev/null | tr -cd '0-9')
    _hga_avail=$(cat "$_hga_d/available_frequencies" 2>/dev/null | tr '\n\t' '  ' | sed 's/[[:space:]][[:space:]]*/ /g' | cut -c1-150)
    [ -n "$_hga_gov" ] || _hga_gov=unknown
    [ -n "$_hga_cur" ] || _hga_cur=unknown
    [ -n "$_hga_min" ] || _hga_min=unknown
    [ -n "$_hga_max" ] || _hga_max=unknown
    [ -n "$_hga_avail" ] || _hga_avail=unknown
    _hga_entry="$_hga_base($_hga_name):gov=$_hga_gov;cur=$_hga_cur;min=$_hga_min;max=$_hga_max;available=$_hga_avail"
    case "$_hga_class" in
      gpu)
        _hga_gpu_count=$((_hga_gpu_count + 1))
        [ "$_hga_gpu_count" -le 6 ] && _hga_gpu_summary="$_hga_gpu_summary${_hga_gpu_summary:+ | }$_hga_entry" ;;
      ddr)
        _hga_ddr_count=$((_hga_ddr_count + 1))
        [ "$_hga_ddr_count" -le 6 ] && _hga_ddr_summary="$_hga_ddr_summary${_hga_ddr_summary:+ | }$_hga_entry" ;;
    esac
    echo "HANNI_GAMING_DEVFREQ_${_hga_devfreq_count}=$_hga_class;$_hga_entry"
  done

  # MediaTek-specific interfaces are existence/readability inventory only.
  _hga_ppm=0; [ -r "$_hga_proc/ppm/policy_status" ] && _hga_ppm=1
  _hga_gpufreq_legacy=0; [ -r "$_hga_proc/gpufreq/gpufreq_opp_dump" ] && _hga_gpufreq_legacy=1
  _hga_gpufreq_v2=0; [ -d "$_hga_proc/gpufreqv2" ] && _hga_gpufreq_v2=1
  _hga_dramboost=0; [ -r "$_hga_sys/devices/platform/boot_dramboost/dramboost/dramboost" ] && _hga_dramboost=1
  _hga_dvfsrc=0; [ -r "$_hga_sys/kernel/helio-dvfsrc/dvfsrc_force_vcore_dvfs_opp" ] && _hga_dvfsrc=1
  _hga_fpsgo=0; [ -e "$_hga_sys/kernel/fpsgo/common/force_onoff" ] && _hga_fpsgo=1
  _hga_fpsgo_nodes=0
  for _hga_n in common/force_onoff common/fpsgo_enable fbt/switch_idleprefer fbt/ultra_rescue minitop/enable fstb/margin_mode fbt/limit_cfreq; do
    [ -e "$_hga_sys/kernel/fpsgo/$_hga_n" ] && _hga_fpsgo_nodes=$((_hga_fpsgo_nodes + 1))
  done

  # Expanded, read-only hardware discovery. Presence/readability is evidence
  # for diagnostics only; writable mode bits are never treated as an ABI.
  _hga_gpu_opp_readable=0 _hga_gpu_opp_count=0 _hga_gpu_var_readable=0
  _hga_gpu_power_readable=0 _hga_gpu_opp_freq_readable=0 _hga_gpu_snapshot=none
  _hga_gpu_opp_node="$_hga_proc/gpufreq/gpufreq_opp_dump"
  _hga_gpu_var_node="$_hga_proc/gpufreq/gpufreq_var_dump"
  _hga_gpu_power_node="$_hga_proc/gpufreq/gpufreq_power_limited"
  _hga_gpu_opp_freq_node="$_hga_proc/gpufreq/gpufreq_opp_freq"
  if [ -r "$_hga_gpu_opp_node" ]; then
    _hga_gpu_opp_readable=1
    _hga_gpu_opp_count=$(awk '/OPP[[:space:]]*[0-9]+/ {n++} END {print n+0}' "$_hga_gpu_opp_node" 2>/dev/null)
    case "$_hga_gpu_opp_count" in ''|*[!0-9]*) _hga_gpu_opp_count=0 ;; esac
  fi
  [ -r "$_hga_gpu_var_node" ] && _hga_gpu_var_readable=1
  [ -r "$_hga_gpu_power_node" ] && _hga_gpu_power_readable=1
  [ -r "$_hga_gpu_opp_freq_node" ] && _hga_gpu_opp_freq_readable=1
  if [ "$_hga_gpu_var_readable" = 1 ]; then
    _hga_gpu_snapshot=$(grep -E 'g_cur_opp_idx|g_cur_opp_freq|g_max_limited_idx|gpu_loading' "$_hga_gpu_var_node" 2>/dev/null | tr '\n' ';' | tr -cd 'A-Za-z0-9_=; .,-' | cut -c1-220)
    [ -n "$_hga_gpu_snapshot" ] || _hga_gpu_snapshot=readable_no_known_fields
  fi
  _hga_gpu_sysfs_count=0 _hga_gpu_sysfs_summary=none
  for _hga_root in "$_hga_sys/devices/platform/gpufreq" "$_hga_sys/kernel/ged" "$_hga_sys/module/ged/parameters"; do
    for _hga_file in "$_hga_root"/* "$_hga_root"/*/* "$_hga_root"/*/*/*; do
      [ -f "$_hga_file" ] || continue
      _hga_base=${_hga_file##*/}
      case "$_hga_base" in
        gpu_freq|gpufreq_opp_freq|opp_freq|fix_target_oppidx|dvfs_enable|gpu_boost|ged_boost_enable|gpu_freq_target|gpu_min_freq|gpu_max_freq|cur_freq|min_freq|max_freq|available_frequencies|available_opps|current_freq|gpu_loading)
          _hga_gpu_sysfs_count=$((_hga_gpu_sysfs_count + 1))
          [ "$_hga_gpu_sysfs_count" -le 12 ] && _hga_gpu_sysfs_summary="$_hga_gpu_sysfs_summary${_hga_gpu_sysfs_summary:+,}${_hga_base}" ;;
      esac
    done
  done
  _hga_gpu_telemetry_state=not_detected
  if [ "$_hga_gpu_opp_readable" = 1 ] || [ "$_hga_gpu_var_readable" = 1 ]; then _hga_gpu_telemetry_state=readable_telemetry_abi_unverified; fi

  _hga_dvfsrc_roots="$_hga_sys/devices/platform/10012000.dvfsrc/helio-dvfsrc $_hga_sys/kernel/helio-dvfsrc"
  _hga_dvfsrc_roots_count=0 _hga_dvfsrc_req_count=0 _hga_dvfsrc_req_readable=0
  _hga_dvfsrc_req_path=none _hga_dvfsrc_metadata=none
  for _hga_root in $_hga_dvfsrc_roots; do
    [ -d "$_hga_root" ] && _hga_dvfsrc_roots_count=$((_hga_dvfsrc_roots_count + 1))
    for _hga_file in "$_hga_root/dvfsrc_req_ddr_opp" "$_hga_root/dvfsrc_req_vcore_opp" "$_hga_root/dvfsrc_dump" "$_hga_root/dvfsrc_dump_opp_table" "$_hga_root/dvfsrc_debug"; do
      [ -e "$_hga_file" ] || continue
      case "$_hga_dvfsrc_metadata" in none) _hga_dvfsrc_metadata=${_hga_file##*/} ;; *) _hga_dvfsrc_metadata="$_hga_dvfsrc_metadata,${_hga_file##*/}" ;; esac
      case "$_hga_file" in */dvfsrc_req_ddr_opp)
        _hga_dvfsrc_req_count=$((_hga_dvfsrc_req_count + 1))
        _hga_dvfsrc_req_path=$_hga_file
        [ -r "$_hga_file" ] && _hga_dvfsrc_req_readable=1 ;;
      esac
    done
  done
  _hga_ddr_control_state=not_detected
  [ "$_hga_dvfsrc_req_count" -gt 0 ] && _hga_ddr_control_state=request_node_present_abi_unverified
  [ "$_hga_dvfsrc_req_readable" = 1 ] && _hga_ddr_control_state=request_node_readable_abi_unverified

  _hga_fpsgo_roots_count=0 _hga_fpsgo_ext_count=0 _hga_fpsgo_force_any=0
  for _hga_root in "$_hga_sys/kernel/fpsgo" "$_hga_sys/kernel/mtk_fpsgo" "$_hga_sys/module/fpsgo/parameters" "$_hga_sys/module/mtk_fpsgo/parameters" "$_hga_sys/module/mtk_perfmgr/parameters" "$_hga_sys/kernel/debug/fpsgo" "$_hga_proc/fpsgo"; do
    [ -d "$_hga_root" ] || continue
    _hga_fpsgo_roots_count=$((_hga_fpsgo_roots_count + 1))
    for _hga_n in common/force_onoff common/fpsgo_enable fbt/boost_ta fbt/switch_idleprefer fbt/ultra_rescue fbt/limit_cfreq fstb/margin_mode fstb/target_fps minitop/enable enable force_onoff; do
      [ -e "$_hga_root/$_hga_n" ] || continue
      _hga_fpsgo_ext_count=$((_hga_fpsgo_ext_count + 1))
      case "$_hga_n" in common/force_onoff|force_onoff) _hga_fpsgo_force_any=1 ;; esac
    done
  done
  _hga_fpsgo_status=not_exposed_known_paths
  [ "$_hga_fpsgo_ext_count" -gt 0 ] && _hga_fpsgo_status=candidate_nodes_present_abi_unverified

  # Thermal zones: report raw kernel units and labels, never write trip points.
  for _hga_t in "$_hga_sys"/class/thermal/thermal_zone*; do
    [ -r "$_hga_t/type" ] && [ -r "$_hga_t/temp" ] || continue
    _hga_type=$(cat "$_hga_t/type" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//' | cut -c1-70)
    _hga_temp=$(cat "$_hga_t/temp" 2>/dev/null | tr -cd '0-9-')
    [ -n "$_hga_type" ] || _hga_type=unknown
    [ -n "$_hga_temp" ] || _hga_temp=unknown
    _hga_thermal_count=$((_hga_thermal_count + 1))
    _hga_lowtype=$(printf '%s' "$_hga_type" | tr '[:upper:]' '[:lower:]')
    case "$_hga_lowtype" in *cpu*|*soc*|*ap*|*cluster*) _hga_thermal_cpu=$((_hga_thermal_cpu + 1)) ;; esac
    case "$_hga_lowtype" in *gpu*|*mali*|*ged*) _hga_thermal_gpu=$((_hga_thermal_gpu + 1)) ;; esac
    case "$_hga_lowtype" in *batt*|*battery*) _hga_thermal_battery=$((_hga_thermal_battery + 1)) ;; esac
    [ "$_hga_thermal_count" -le 24 ] && _hga_thermal_summary="$_hga_thermal_summary${_hga_thermal_summary:+ | }${_hga_t##*/}:$_hga_type=$_hga_temp"
    echo "HANNI_GAMING_THERMAL_ZONE_${_hga_thermal_count}=${_hga_t##*/};type=$_hga_type;raw_temp=$_hga_temp"
  done

  _hga_board=$(getprop ro.board.platform 2>/dev/null | tr -cd 'A-Za-z0-9_.-')
  _hga_hardware=$(getprop ro.hardware 2>/dev/null | tr -cd 'A-Za-z0-9_.-')
  _hga_model=$(getprop ro.soc.model 2>/dev/null | tr '\r\n\t' '   ' | cut -c1-90)
  echo 'HANNI_GAMING_AUDIT_VERSION=1'
  echo 'HANNI_GAMING_AUDIT_SCOPE=read_only_capability_inventory'
  echo "HANNI_GAMING_BOARD_PROPERTY=${_hga_board:-unknown}"
  echo "HANNI_GAMING_HARDWARE_PROPERTY=${_hga_hardware:-unknown}"
  echo "HANNI_GAMING_SOC_MODEL_PROPERTY=${_hga_model:-unknown}"
  echo "HANNI_GAMING_CPU_POLICY_COUNT=$_hga_cpu_count"
  echo "HANNI_GAMING_CPU_GOVERNOR_INTERSECTION=${_hga_cpu_governor_intersection:-none}"
  echo "HANNI_GAMING_DEVFREQ_COUNT=$_hga_devfreq_count"
  echo "HANNI_GAMING_GPU_CANDIDATE_COUNT=$_hga_gpu_count"
  echo "HANNI_GAMING_GPU_SUMMARY=${_hga_gpu_summary:-none_detected}"
  echo "HANNI_GAMING_DDR_CANDIDATE_COUNT=$_hga_ddr_count"
  echo "HANNI_GAMING_DDR_SUMMARY=${_hga_ddr_summary:-none_detected}"
  echo "HANNI_GAMING_THERMAL_ZONE_COUNT=$_hga_thermal_count"
  echo "HANNI_GAMING_THERMAL_CPU_LIKE_COUNT=$_hga_thermal_cpu"
  echo "HANNI_GAMING_THERMAL_GPU_LIKE_COUNT=$_hga_thermal_gpu"
  echo "HANNI_GAMING_THERMAL_BATTERY_LIKE_COUNT=$_hga_thermal_battery"
  echo "HANNI_GAMING_THERMAL_SUMMARY=${_hga_thermal_summary:-none_readable}"
  echo "HANNI_GAMING_MTK_PPM_READABLE=$_hga_ppm"
  echo "HANNI_GAMING_MTK_GPUFREQ_LEGACY_READABLE=$_hga_gpufreq_legacy"
  echo "HANNI_GAMING_MTK_GPUFREQ_V2_PRESENT=$_hga_gpufreq_v2"
  echo "HANNI_GAMING_MTK_DRAMBOOST_READABLE=$_hga_dramboost"
  echo "HANNI_GAMING_MTK_DVFSRC_READABLE=$_hga_dvfsrc"
  echo "HANNI_GAMING_FPSGO_FORCE_NODE_PRESENT=$_hga_fpsgo"
  echo "HANNI_GAMING_FPSGO_KNOWN_NODE_COUNT=$_hga_fpsgo_nodes"
  echo "HANNI_GAMING_GPU_OPP_TABLE_READABLE=$_hga_gpu_opp_readable"
  echo "HANNI_GAMING_GPU_OPP_COUNT=$_hga_gpu_opp_count"
  echo "HANNI_GAMING_GPU_VAR_DUMP_READABLE=$_hga_gpu_var_readable"
  echo "HANNI_GAMING_GPU_POWER_LIMITS_READABLE=$_hga_gpu_power_readable"
  echo "HANNI_GAMING_GPU_OPP_FREQ_NODE_READABLE=$_hga_gpu_opp_freq_readable"
  echo "HANNI_GAMING_GPU_SYSFS_CANDIDATE_COUNT=$_hga_gpu_sysfs_count"
  echo "HANNI_GAMING_GPU_SYSFS_CANDIDATES=$_hga_gpu_sysfs_summary"
  echo "HANNI_GAMING_GPU_RUNTIME_SNAPSHOT=$_hga_gpu_snapshot"
  echo "HANNI_GAMING_GPU_CONTROL_GATE=$_hga_gpu_telemetry_state"
  echo "HANNI_GAMING_DVFSRC_ROOT_COUNT=$_hga_dvfsrc_roots_count"
  echo "HANNI_GAMING_DVFSRC_DDR_REQUEST_NODE_COUNT=$_hga_dvfsrc_req_count"
  echo "HANNI_GAMING_DVFSRC_DDR_REQUEST_READABLE=$_hga_dvfsrc_req_readable"
  echo "HANNI_GAMING_DVFSRC_DDR_REQUEST_PATH=$_hga_dvfsrc_req_path"
  echo "HANNI_GAMING_DVFSRC_METADATA_NODES=$_hga_dvfsrc_metadata"
  echo "HANNI_GAMING_DDR_CONTROL_GATE=$_hga_ddr_control_state"
  echo "HANNI_GAMING_FPSGO_ROOT_COUNT=$_hga_fpsgo_roots_count"
  echo "HANNI_GAMING_FPSGO_EXTENDED_NODE_COUNT=$_hga_fpsgo_ext_count"
  echo "HANNI_GAMING_FPSGO_FORCE_CANDIDATE=$_hga_fpsgo_force_any"
  echo "HANNI_GAMING_FPSGO_CONTROL_GATE=$_hga_fpsgo_status"
  echo 'HANNI_GAMING_GPU_DDR_WRITE_POLICY=read_only_until_device_ABI_readback_and_rollback_are_verified'
  echo 'HANNI_GAMING_THERMAL_WRITE_POLICY=never_disable_or_raise_vendor_thermal_limits'
  echo 'HANNI_GAMING_FPSGO_POLICY=fail_closed'
  echo 'HANNI_GAMING_AUDIT_RESULT=inventory_only_no_device_settings_changed'
  return 0
}

hanni_workload_num_valid() {
  awk -v v="$1" 'BEGIN { if (v ~ /^[0-9]+([.][0-9]+)?$/) exit 0; exit 1 }'
}

hanni_workload_psi_avg10() {
  _hwa_file=$1 _hwa_kind=${2:-full}
  [ -r "$_hwa_file" ] || { printf 'unknown'; return 0; }
  _hwa_value=$(awk -v k="$_hwa_kind" '$1==k {for(i=2;i<=NF;i++) if($i ~ /^avg10=/){sub(/^avg10=/,"",$i); print $i; exit}}' "$_hwa_file" 2>/dev/null)
  if hanni_workload_num_valid "$_hwa_value"; then printf '%s' "$_hwa_value"; else printf 'unknown'; fi
}

hanni_governor_token_safe() {
  case "$1" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; esac
  [ ${#1} -le 64 ]
}

hanni_workload_governor_option_supported() {
  _hwa_want=$1
  hanni_governor_token_safe "$_hwa_want" || return 1
  if [ "${HANNIBOMB_GOVERNOR_OPTIONS_CACHED:-0}" != 1 ]; then
    # Call directly (not through command substitution) so the cache is retained
    # in the current profile/status shell for subsequent capability queries.
    hanni_profile_governor_options >/dev/null 2>&1 || :
  fi
  case " ${HANNIBOMB_GOVERNOR_OPTIONS:-} " in *" $_hwa_want "*) return 0 ;; *) return 1 ;; esac
}

# Manual profile governor candidates include the kernel's performance governor.
# The per-process cache avoids rescanning every cpufreq policy several times
# while the same status/profile request is being assembled. A new shell command
# starts with an empty cache and therefore re-discovers hardware capability.
hanni_profile_governor_option_supported() {
  hanni_workload_governor_option_supported "$1"
}

hanni_profile_governor_options() {
  if [ "${HANNIBOMB_GOVERNOR_OPTIONS_CACHED:-0}" = 1 ]; then
    printf '%s\n' "${HANNIBOMB_GOVERNOR_OPTIONS:-}"
    return 0
  fi
  _hpg_policy_dirs=$(cpu_policy_dirs)
  _hpg_first=
  _hpg_policy_count=0
  for _hpg_policy in $_hpg_policy_dirs; do
    [ -d "$_hpg_policy" ] || continue
    _hpg_policy_count=$((_hpg_policy_count + 1))
    [ -r "$_hpg_policy/scaling_available_governors" ] &&
      [ -r "$_hpg_policy/scaling_governor" ] &&
      [ -w "$_hpg_policy/scaling_governor" ] || { _hpg_first=; break; }
    _hpg_available=$(cat "$_hpg_policy/scaling_available_governors" 2>/dev/null)
    [ -n "$_hpg_first" ] || _hpg_first=$_hpg_available
  done
  _hpg_options=
  if [ "$_hpg_policy_count" -gt 0 ] && [ -n "$_hpg_first" ]; then
    for _hpg_candidate in $_hpg_first; do
      [ "$_hpg_candidate" = powersave ] && continue
      hanni_governor_token_safe "$_hpg_candidate" || continue
      _hpg_common=1
      for _hpg_policy in $_hpg_policy_dirs; do
        [ -d "$_hpg_policy" ] || continue
        [ -r "$_hpg_policy/scaling_available_governors" ] &&
          [ -r "$_hpg_policy/scaling_governor" ] &&
          [ -w "$_hpg_policy/scaling_governor" ] || { _hpg_common=0; break; }
        _hpg_available=$(cat "$_hpg_policy/scaling_available_governors" 2>/dev/null)
        case " $_hpg_available " in *" $_hpg_candidate "*) ;; *) _hpg_common=0; break ;; esac
      done
      if [ "$_hpg_common" = 1 ]; then
        case " $_hpg_options " in *" $_hpg_candidate "*) ;; *) _hpg_options="$_hpg_options${_hpg_options:+ }$_hpg_candidate" ;; esac
      fi
    done
  fi
  HANNIBOMB_GOVERNOR_OPTIONS=$_hpg_options
  HANNIBOMB_GOVERNOR_OPTIONS_CACHED=1
  export HANNIBOMB_GOVERNOR_OPTIONS HANNIBOMB_GOVERNOR_OPTIONS_CACHED
  printf '%s\n' "$_hpg_options"
}
# Build180: migration is intentionally non-destructive. It no longer re-enables
# user-disabled features or rewrites selected governor preferences. Dynamic
# capability discovery supplies supported options; Shell Engine remains owner.
hanni_profile_governor_migrate_v176() {
  load_config
  _hpm_marker="$DATA_DIR/profile_governor_migration_v180"
  [ -f "$_hpm_marker" ] && return 0
  # Normalize only the retired native FPSGO flag. Charging controls are no
  # longer part of this release; their old journals have separate recovery paths.
  set_config ENABLE_KAMIGO_FPSGO 0 || return 1
  log "Build193 migration: native FPSGO retired; legacy charging journals remain recovery-only"
  _hpm_options=$(hanni_profile_governor_options 2>/dev/null)
  [ -n "$_hpm_options" ] || log "Build180 note: no common writable governor option found; governor controls remain capability-gated and existing settings are preserved"
  _hpm_tmp="$_hpm_marker.tmp.$$"
  if ! printf 'build180_non_destructive_migration\n' > "$_hpm_tmp" 2>/dev/null || ! chmod 600 "$_hpm_tmp" 2>/dev/null || ! mv -f "$_hpm_tmp" "$_hpm_marker" 2>/dev/null; then
    rm -f "$_hpm_tmp"
    return 1
  fi
  log "Build180 migration complete: user feature flags and governor selections preserved; discovered governor options=${_hpm_options:-none}; native FPSGO retired"
  return 0
}

# One-time migration from the former independent Balance/Multitasking CPU profiles.
# The former Multitasking profile is now a compatibility alias for Balance+; the
# optional HanniMemory MEMORY_PROFILE=multitasking remains a separate memory preset.
hanni_profile_unification_migrate_v1() {
  _hpum_marker="$DATA_DIR/profile_unification_v1.applied"
  [ -f "$_hpum_marker" ] && return 0
  [ -f "$CONFIG" ] && [ ! -L "$CONFIG" ] || return 1
  _hpum_saved_profile=$(awk -F= '$1=="PROFILE" {v=substr($0,index($0,"=")+1)} END {print v}' "$CONFIG" 2>/dev/null)
  _hpum_saved_balance=$(awk -F= '$1=="GOVERNOR_BALANCED" {v=substr($0,index($0,"=")+1)} END {print v}' "$CONFIG" 2>/dev/null)
  _hpum_saved_legacy=$(awk -F= '$1=="GOVERNOR_MULTITASKING" {v=substr($0,index($0,"=")+1)} END {print v}' "$CONFIG" 2>/dev/null)
  if hanni_governor_token_safe "$_hpum_saved_legacy" &&
     { [ "$_hpum_saved_profile" = multitasking ] || [ -z "$_hpum_saved_balance" ]; }; then
    set_config GOVERNOR_BALANCED "$_hpum_saved_legacy" || return 1
    log "Balance+ migration preserved the active legacy profile governor in the shared baseline"
  fi
  if [ "$_hpum_saved_profile" = multitasking ]; then
    set_config PROFILE balanced || return 1
    log "Balance+ migration normalized legacy PROFILE=multitasking to PROFILE=balanced"
  fi
  _hpum_tmp="$_hpum_marker.tmp.$$"
  if ! printf 'balance_plus_profile_unification_v1\n' > "$_hpum_tmp" 2>/dev/null ||
     ! chmod 600 "$_hpum_tmp" 2>/dev/null || ! mv -f "$_hpum_tmp" "$_hpum_marker" 2>/dev/null; then
    rm -f "$_hpum_tmp" 2>/dev/null || :
    return 1
  fi
  return 0
}

# Report only the safe governor intersection shared by every CPU policy.
hanni_workload_governor_options() {
  _hwa_options=
  _hwa_all=$(hanni_profile_governor_options)
  for _hwa_candidate in $_hwa_all; do
    case "$_hwa_candidate" in performance|powersave) continue ;; esac
    _hwa_options="$_hwa_options${_hwa_options:+ }$_hwa_candidate"
  done
  printf '%s\n' "$_hwa_options"
}

hanni_workload_performance_governor_options() {
  _hwa_options=
  _hwa_all=$(hanni_profile_governor_options)
  for _hwa_candidate in $_hwa_all; do
    [ "$_hwa_candidate" = powersave ] && continue
    _hwa_options="$_hwa_options${_hwa_options:+ }$_hwa_candidate"
  done
  printf '%s\n' "$_hwa_options"
}

hanni_workload_governor_capable() {
  [ "${ENABLE_GOVERNOR_CONTROL:-0}" = 1 ] || return 1
  [ -n "${GOVERNOR_WORKLOAD_BOOST:-}" ] || return 1
  _hwa_base_governor=${GOVERNOR_BALANCED:-}
  [ -n "$_hwa_base_governor" ] || return 1
  [ "$_hwa_base_governor" != "$GOVERNOR_WORKLOAD_BOOST" ] || return 1
  hanni_governor_token_safe "$_hwa_base_governor" || return 1
  hanni_governor_token_safe "$GOVERNOR_WORKLOAD_BOOST" || return 1
  case "$_hwa_base_governor" in performance|powersave) return 1 ;; esac
  [ "$GOVERNOR_WORKLOAD_BOOST" != powersave ] || return 1
  hanni_workload_governor_option_supported "$_hwa_base_governor" || return 1
  hanni_workload_governor_option_supported "$GOVERNOR_WORKLOAD_BOOST"
}

hanni_workload_state_write() {
  _hwa_mode=$1 _hwa_high=$2 _hwa_low=$3 _hwa_last=$4 _hwa_boot=$5 _hwa_reason=$6
  _hwa_cpu=${7:-unknown} _hwa_load=${8:-unknown} _hwa_mem=${9:-unknown} _hwa_io=${10:-unknown} _hwa_headroom=${11:-unknown}
  _hwa_source=${12:-unknown}
  case "$_hwa_source" in psi|proc_fallback|unknown) ;; *) _hwa_source=unknown ;; esac
  case "$_hwa_mode" in normal|boost) ;; *) return 1 ;; esac
  case "$_hwa_high:$_hwa_low:$_hwa_last" in *[!0-9:]*) return 1 ;; esac
  case "$_hwa_boot" in ''|*[!A-Fa-f0-9-]*) _hwa_boot=unknown ;; esac
  case "$_hwa_reason" in ''|*[!A-Za-z0-9_.-]*) _hwa_reason=unknown ;; esac
  _hwa_tmp="$WORKLOAD_ADAPTIVE_STATE.tmp.$$"
  if ! {
    printf 'VERSION=1\nMODE=%s\nHIGH_COUNT=%s\nLOW_COUNT=%s\nLAST_SAMPLE_UNIX=%s\nBOOT_ID=%s\nREASON=%s\nSOURCE=%s\nCPU_PSI_SOME_AVG10=%s\nLOAD_PER_CPU=%s\nMEMORY_PSI_FULL_AVG10=%s\nIO_PSI_FULL_AVG10=%s\nMEMORY_HEADROOM_PERCENT=%s\n' \
      "$_hwa_mode" "$_hwa_high" "$_hwa_low" "$_hwa_last" "$_hwa_boot" "$_hwa_reason" "$_hwa_source" "$_hwa_cpu" "$_hwa_load" "$_hwa_mem" "$_hwa_io" "$_hwa_headroom"
  } > "$_hwa_tmp" || ! chmod 600 "$_hwa_tmp" 2>/dev/null || ! mv -f "$_hwa_tmp" "$WORKLOAD_ADAPTIVE_STATE" 2>/dev/null; then
    rm -f "$_hwa_tmp" 2>/dev/null || :
    return 1
  fi
  return 0
}

hanni_workload_adaptive_reset() {
  _hwa_reason=${1:-not_eligible}
  _hwa_proc=/proc
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_PROC_ROOT:-}" ]; then _hwa_proc=$HB_PROC_ROOT; fi
  _hwa_boot=$(cat "$_hwa_proc/sys/kernel/random/boot_id" 2>/dev/null)
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_BOOT_ID:-}" ]; then _hwa_boot=$HB_BOOT_ID; fi
  [ -n "$_hwa_boot" ] || _hwa_boot=unknown
  _hwa_now=$(date +%s 2>/dev/null)
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_NOW_UNIX:-}" ]; then _hwa_now=$HB_NOW_UNIX; fi
  case "$_hwa_now" in ''|*[!0-9]*) _hwa_now=0 ;; esac
  hanni_workload_state_write normal 0 0 "$_hwa_now" "$_hwa_boot" "$_hwa_reason" unknown unknown unknown unknown unknown || return 1
  # Do not calculate a post-game/after-safety CPU delta across an unrelated
  # interval. The next sample seeds a fresh baseline before it can authorize boost.
  rm -f "$WORKLOAD_CPU_SAMPLE_STATE" "$WORKLOAD_CPU_SAMPLE_STATE.tmp.$$" 2>/dev/null || return 1
  return 0
}

# When a game enters foreground, give Android/OEM PowerHAL a clean handoff.
# Restore only a live governor value that still matches Hanni's applied journal;
# an external governor change or conflict remains untouched and recoverable.
hanni_workload_game_handoff() {
  load_config
  [ "$MODE" = hybrid ] && [ "$PROFILE" = balanced ] && [ "$AI_ADAPTIVE" = 1 ] &&
    [ "$ENABLE_GOVERNOR_CONTROL" = 1 ] || return 0
  _hwa_mode=$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE" 2>/dev/null | head -n 1)
  [ "$_hwa_mode" = boost ] || return 0
  log "Adaptive workload game handoff: restoring only Hanni-owned governor state before Android/OEM game control"
  if [ -f "$CPU_BACKUP" ]; then
    restore_governor_profile >> "$LOG" 2>&1 || log "Adaptive workload governor handoff incomplete; ownership journal retained for safe recovery"
  fi
  hanni_workload_adaptive_reset game_session || {
    log "Adaptive workload state reset failed during game handoff; the current boost will not be extended"
    return 1
  }
  return 0
}

hanni_workload_adaptive_tick() {
  load_config
  if [ "$MODE" != hybrid ] || [ "$PROFILE" != balanced ] || [ "$AI_ADAPTIVE" != 1 ] ||
     [ "${HANNIBOMB_AUTO_GAME_SESSION:-0}" = 1 ] || [ "${AI_SAFETY_GUARD_ACTIVE:-0}" = 1 ] ||
     [ "${LOW_POWER:-unknown}" = unknown ] || [ "${BATTERY_LEVEL:-unknown}" = unknown ] ||
     [ "${BATTERY_TEMP:-unknown}" = unknown ] ||
     { [ "${SOC_TEMP_TENTHS:-unknown}" = unknown ] && [ "${THERMAL_STATUS:-unknown}" = unknown ]; } ||
     ! hanni_workload_governor_capable; then
    hanni_workload_adaptive_reset not_eligible
    return 0
  fi

  _hwa_proc=/proc
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_PROC_ROOT:-}" ]; then _hwa_proc=$HB_PROC_ROOT; fi
  _hwa_now=$(date +%s 2>/dev/null)
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_NOW_UNIX:-}" ]; then _hwa_now=$HB_NOW_UNIX; fi
  case "$_hwa_now" in ''|*[!0-9]*) return 1 ;; esac
  _hwa_boot=$(cat "$_hwa_proc/sys/kernel/random/boot_id" 2>/dev/null)
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_BOOT_ID:-}" ]; then _hwa_boot=$HB_BOOT_ID; fi
  case "$_hwa_boot" in ''|*[!A-Fa-f0-9-]*) _hwa_boot=unknown ;; esac

  # Read adaptive state and all workload inputs as one bounded proc snapshot.
  # The old implementation launched ~20 short-lived sed/awk processes every
  # 10 seconds; on low/mid-tier devices that sampling overhead could compete
  # with the foreground workload it was trying to observe.
  _hwa_state_file=$WORKLOAD_ADAPTIVE_STATE
  _hwa_sample_file=$WORKLOAD_CPU_SAMPLE_STATE
  [ -f "$_hwa_state_file" ] || : > "$_hwa_state_file"
  [ -f "$_hwa_sample_file" ] || : > "$_hwa_sample_file"
  _hwa_snapshot=$(awk \
    -v state="$_hwa_state_file" -v sample="$_hwa_sample_file" -v bootid="$_hwa_boot" \
    -v pcpu="$_hwa_proc/pressure/cpu" -v pmem="$_hwa_proc/pressure/memory" -v pio="$_hwa_proc/pressure/io" \
    -v loadfile="$_hwa_proc/loadavg" -v statfile="$_hwa_proc/stat" \
    -v meminfo="$_hwa_proc/meminfo" '
      function read_avg10_line(text, fields, count, i) {
        count=split(text,fields,/ +/)
        for (i=2; i<=count; i++) if (fields[i] ~ /^avg10=/) {
          sub(/^avg10=/,"",fields[i]); return fields[i]
        }
        return "unknown"
      }
      FILENAME==state {
        eq=index($0,"="); key=substr($0,1,eq-1); value=substr($0,eq+1)
        if (key=="MODE") mode=value
        else if (key=="BOOT_ID") saved_boot=value
        else if (key=="HIGH_COUNT") high=value
        else if (key=="LOW_COUNT") low=value
        else if (key=="LAST_SAMPLE_UNIX") last=value
        next
      }
      FILENAME==sample {
        eq=index($0,"="); key=substr($0,1,eq-1); value=substr($0,eq+1)
        if (key=="BOOT_ID") previous_boot=value
        else if (key=="TOTAL") previous_total=value+0
        else if (key=="IDLE") previous_idle=value+0
        else if (key=="IOWAIT") previous_iowait=value+0
        next
      }
      FILENAME==loadfile { if (load1=="") load1=$1; next }
      FILENAME==statfile {
        if ($1=="cpu") {
          cpu_total=0
          for (i=2; i<=9 && i<=NF; i++) cpu_total += $i
          cpu_idle=$5+0; cpu_iowait=$6+0
        }
        if ($1 ~ /^cpu[0-9]+$/) cpu_count++
        next
      }
      FILENAME==meminfo {
        if ($1=="MemTotal:") total=$2
        else if ($1=="MemAvailable:") available=$2
        next
      }
      END {
        while ((getline pressure_line < pcpu)>0) { n=split(pressure_line,pressure_fields,/ +/); if (pressure_fields[1]=="some") cpu=read_avg10_line(pressure_line) }
        close(pcpu)
        while ((getline pressure_line < pmem)>0) { n=split(pressure_line,pressure_fields,/ +/); if (pressure_fields[1]=="full") mem=read_avg10_line(pressure_line) }
        close(pmem)
        while ((getline pressure_line < pio)>0) { n=split(pressure_line,pressure_fields,/ +/); if (pressure_fields[1]=="full") io=read_avg10_line(pressure_line) }
        close(pio)
        if (mode!="normal" && mode!="boost") mode="normal"
        if (saved_boot !~ /^[A-Fa-f0-9-]+$/) saved_boot="unknown"
        if (high !~ /^[0-9]+$/) high=0; if (high>2) high=2
        if (low !~ /^[0-9]+$/) low=0; if (low>2) low=2
        if (last !~ /^[0-9]+$/) last=0
        if (cpu !~ /^[0-9]+([.][0-9]+)?$/) cpu="unknown"
        if (mem !~ /^[0-9]+([.][0-9]+)?$/) mem="unknown"
        if (io !~ /^[0-9]+([.][0-9]+)?$/) io="unknown"
        load="unknown"
        if (load1 ~ /^[0-9]+([.][0-9]+)?$/ && cpu_count>0)
          load=sprintf("%.3f",load1/cpu_count)
        headroom="unknown"
        if (total ~ /^[0-9]+$/ && available ~ /^[0-9]+$/ && total>0 && available<=total)
          headroom=sprintf("%.1f",(available*100)/total)
        cpu_busy="unknown"; cpu_iowait_pct="unknown"
        if (previous_boot==bootid && cpu_total>previous_total && cpu_idle>=previous_idle && cpu_iowait>=previous_iowait) {
          delta=cpu_total-previous_total
          idle_delta=cpu_idle-previous_idle
          wait_delta=cpu_iowait-previous_iowait
          if (delta>0 && idle_delta+wait_delta<=delta) {
            cpu_busy=sprintf("%.1f",((delta-idle_delta-wait_delta)*100)/delta)
            cpu_iowait_pct=sprintf("%.1f",(wait_delta*100)/delta)
          }
        }
        psi_valid=(cpu!="unknown" && mem!="unknown" && io!="unknown" && load!="unknown" && headroom!="unknown") ? 1 : 0
        proc_valid=(cpu_busy!="unknown" && cpu_iowait_pct!="unknown" && load!="unknown" && headroom!="unknown") ? 1 : 0
        valid=(psi_valid || proc_valid) ? 1 : 0
        source=(psi_valid ? "psi" : (proc_valid ? "proc_fallback" : "unknown"))
        printf "%s\t%s\t%d\t%d\t%d\t%s\t%s\t%s\t%s\t%s\t%d\t%s\t%s\t%.0f\t%.0f\t%.0f\n", mode, saved_boot, high, low, last, cpu, load, mem, io, headroom, valid, source, cpu_busy, cpu_total, cpu_idle, cpu_iowait
      }
    ' "$WORKLOAD_ADAPTIVE_STATE" "$WORKLOAD_CPU_SAMPLE_STATE" "$_hwa_proc/loadavg" "$_hwa_proc/stat" "$_hwa_proc/meminfo" 2>/dev/null)
  _hwa_old_ifs=$IFS; IFS=$(printf '\t'); set -- $_hwa_snapshot; IFS=$_hwa_old_ifs
  _hwa_old_mode=${1:-normal}; _hwa_old_boot=${2:-unknown}; _hwa_high=${3:-0}; _hwa_low=${4:-0}; _hwa_last=${5:-0}
  _hwa_cpu=${6:-unknown}; _hwa_load=${7:-unknown}; _hwa_mem=${8:-unknown}; _hwa_io=${9:-unknown}; _hwa_headroom=${10:-unknown}; _hwa_valid=${11:-0}
  _hwa_source=${12:-unknown}; _hwa_cpu_busy=${13:-unknown}; _hwa_cpu_total=${14:-0}; _hwa_cpu_idle=${15:-0}; _hwa_cpu_iowait=${16:-0}
  case "$_hwa_cpu_total:$_hwa_cpu_idle:$_hwa_cpu_iowait" in *[!0-9:]*) _hwa_cpu_total=0 _hwa_cpu_idle=0 _hwa_cpu_iowait=0 ;; esac
  if [ "$_hwa_cpu_total" -gt 0 ] 2>/dev/null; then
    _hwa_sample_tmp="$WORKLOAD_CPU_SAMPLE_STATE.tmp.$$"
    if ! printf 'BOOT_ID=%s\nTOTAL=%s\nIDLE=%s\nIOWAIT=%s\n' "$_hwa_boot" "$_hwa_cpu_total" "$_hwa_cpu_idle" "$_hwa_cpu_iowait" > "$_hwa_sample_tmp" || ! chmod 600 "$_hwa_sample_tmp" 2>/dev/null || ! mv -f "$_hwa_sample_tmp" "$WORKLOAD_CPU_SAMPLE_STATE" 2>/dev/null; then
      rm -f "$_hwa_sample_tmp"; log "Balance+ CPU sample journal could not be committed; fallback boost will remain disabled"
    fi
  fi
  case "$_hwa_old_boot" in ''|*[!A-Fa-f0-9-]*) _hwa_old_boot=unknown ;; esac
  case "$_hwa_high" in ''|*[!0-9]*) _hwa_high=0 ;; esac
  case "$_hwa_low" in ''|*[!0-9]*) _hwa_low=0 ;; esac
  [ "$_hwa_high" -le 2 ] 2>/dev/null || _hwa_high=2
  [ "$_hwa_low" -le 2 ] 2>/dev/null || _hwa_low=2
  case "$_hwa_last" in ''|*[!0-9]*) _hwa_last=0 ;; esac
  if [ "$_hwa_old_boot" != "$_hwa_boot" ] || [ "$_hwa_now" -lt "$_hwa_last" ] 2>/dev/null; then
    _hwa_old_mode=normal _hwa_high=0 _hwa_low=0 _hwa_last=0
  fi
  # PSI avg10 is preferred when available. Older vendor kernels may omit PSI;
  # those kernels use aggregate /proc/stat busy/iowait deltas plus load and
  # MemAvailable. The fallback is more conservative and never guesses I/O safety.
  if [ "$_hwa_last" -gt 0 ] && [ $((_hwa_now - _hwa_last)) -lt 2 ] 2>/dev/null; then return 0; fi
  if [ "$_hwa_valid" != 1 ]; then
    # Unknown telemetry cannot authorize boost. Drop an old boost immediately.
    hanni_workload_state_write normal 0 0 "$_hwa_now" "$_hwa_boot" insufficient_telemetry "$_hwa_cpu" "$_hwa_load" "$_hwa_mem" "$_hwa_io" "$_hwa_headroom" "$_hwa_source"
    return 0
  fi

  if [ "$_hwa_source" = psi ]; then
    _hwa_class=$(awk -v c="$_hwa_cpu" -v l="$_hwa_load" -v m="$_hwa_mem" -v i="$_hwa_io" -v h="$_hwa_headroom" 'BEGIN {
      if (m>=1.0 || i>=1.0 || h<20.0) print "veto"
      else if (c>=8.0 && l>=0.70 && m<=0.5 && i<=0.5 && h>=20.0) print "cpu"
      else if (c<=4.0 && l<=0.55 && m<=0.5 && i<=0.5 && h>=20.0) print "recovered"
      else print "moderate"
    }')
  else
    _hwa_class=$(awk -v l="$_hwa_load" -v b="$_hwa_cpu_busy" -v w="$_hwa_cpu_iowait" -v h="$_hwa_headroom" 'BEGIN {
      if (h<25.0 || w>=20.0) print "veto"
      else if (l>=0.70 && b>=55.0 && w<=10.0 && h>=25.0) print "cpu"
      else if (l<=0.55 && b<=40.0 && w<=10.0 && h>=25.0) print "recovered"
      else print "moderate"
    }')
  fi
  _hwa_mode=$_hwa_old_mode _hwa_reason=holding_hysteresis
  case "$_hwa_class" in
    veto)
      _hwa_mode=normal _hwa_high=0 _hwa_low=0 _hwa_reason=memory_or_io_pressure_veto
      ;;
    cpu)
      [ "$_hwa_high" -lt 2 ] && _hwa_high=$((_hwa_high + 1))
      _hwa_low=0 _hwa_reason=cpu_contention_candidate
      if [ "$_hwa_high" -ge 2 ]; then _hwa_mode=boost _hwa_reason=cpu_contention_confirmed; fi
      ;;
    recovered)
      [ "$_hwa_low" -lt 2 ] && _hwa_low=$((_hwa_low + 1))
      _hwa_high=0 _hwa_reason=cpu_contention_recovered
      if [ "$_hwa_low" -ge 2 ]; then _hwa_mode=normal _hwa_reason=cpu_contention_released; fi
      ;;
    *)
      # Two consecutive non-boost samples release back to the configured
      # profile; every sample remains guarded by PSI/memory/I/O headroom.
      [ "$_hwa_low" -lt 2 ] && _hwa_low=$((_hwa_low + 1))
      _hwa_high=0 _hwa_reason=cpu_contention_not_sustained
      if [ "$_hwa_low" -ge 2 ]; then _hwa_mode=normal _hwa_reason=cpu_contention_released; fi
      ;;
  esac
  hanni_workload_state_write "$_hwa_mode" "$_hwa_high" "$_hwa_low" "$_hwa_now" "$_hwa_boot" "$_hwa_reason" "$_hwa_cpu" "$_hwa_load" "$_hwa_mem" "$_hwa_io" "$_hwa_headroom" "$_hwa_source"
}

hanni_workload_adaptive_status() {
  _hwa_snapshot=$(awk -F= '
    $1=="MODE" {mode=substr($0,index($0,"=")+1)}
    $1=="REASON" {reason=substr($0,index($0,"=")+1)}
    $1=="SOURCE" {source=substr($0,index($0,"=")+1)}
    $1=="CPU_PSI_SOME_AVG10" {cpu=substr($0,index($0,"=")+1)}
    $1=="LOAD_PER_CPU" {load=substr($0,index($0,"=")+1)}
    $1=="MEMORY_PSI_FULL_AVG10" {mem=substr($0,index($0,"=")+1)}
    $1=="IO_PSI_FULL_AVG10" {io=substr($0,index($0,"=")+1)}
    $1=="MEMORY_HEADROOM_PERCENT" {headroom=substr($0,index($0,"=")+1)}
    $1=="LAST_SAMPLE_UNIX" {last=substr($0,index($0,"=")+1)}
    END {
      if (mode!="normal" && mode!="boost") mode="standby"
      if (reason !~ /^[A-Za-z0-9_.-]+$/) reason="not_sampled"
      if (source!="psi" && source!="proc_fallback" && source!="unknown") source="unknown"
      if (cpu !~ /^[0-9]+([.][0-9]+)?$/) cpu="unknown"
      if (load !~ /^[0-9]+([.][0-9]+)?$/) load="unknown"
      if (mem !~ /^[0-9]+([.][0-9]+)?$/) mem="unknown"
      if (io !~ /^[0-9]+([.][0-9]+)?$/) io="unknown"
      if (headroom !~ /^[0-9]+([.][0-9]+)?$/) headroom="unknown"
      if (last !~ /^[0-9]+$/) last="unknown"
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", mode, reason, source, cpu, load, mem, io, headroom, last
    }
  ' "$WORKLOAD_ADAPTIVE_STATE" 2>/dev/null)
  _hwa_old_ifs=$IFS; IFS=$(printf '\t'); set -- $_hwa_snapshot; IFS=$_hwa_old_ifs
  _hwa_mode=${1:-standby}; _hwa_reason=${2:-not_sampled}; _hwa_source=${3:-unknown}; _hwa_cpu=${4:-unknown}; _hwa_load=${5:-unknown}
  _hwa_mem=${6:-unknown}; _hwa_io=${7:-unknown}; _hwa_headroom=${8:-unknown}; _hwa_last=${9:-unknown}
  if hanni_workload_governor_capable; then _hwa_backend=ready_existing_governor_journal; else _hwa_backend=unavailable_or_not_opted_in; fi
  _hwa_options=$(hanni_workload_governor_options)
  _hwa_perf_options=$(hanni_workload_performance_governor_options)
  echo "HANNI_WORKLOAD_GOVERNOR_BALANCED=${GOVERNOR_BALANCED:-unknown}"
  echo "HANNI_WORKLOAD_GOVERNOR_MULTITASKING=${GOVERNOR_BALANCED:-unknown}" # compatibility alias; same Balance+ governor
  echo "HANNI_WORKLOAD_GOVERNOR_PERFORMANCE=${GOVERNOR_WORKLOAD_BOOST:-unknown}"
  echo "HANNI_WORKLOAD_GOVERNOR_OPTIONS=${_hwa_options:-none}"
  echo "HANNI_WORKLOAD_GOVERNOR_PERFORMANCE_OPTIONS=${_hwa_perf_options:-none}"
  echo "HANNI_WORKLOAD_ADAPTIVE_STATE=$_hwa_mode"
  echo "HANNI_WORKLOAD_ADAPTIVE_REASON=$_hwa_reason"
  echo "HANNI_WORKLOAD_SOURCE=$_hwa_source"
  echo "HANNI_WORKLOAD_GOVERNOR_BACKEND=$_hwa_backend"
  echo "HANNI_WORKLOAD_CPU_PSI_SOME_AVG10=${_hwa_cpu:-unknown}"
  echo "HANNI_WORKLOAD_LOAD_PER_CPU=${_hwa_load:-unknown}"
  echo "HANNI_WORKLOAD_MEMORY_PSI_FULL_AVG10=${_hwa_mem:-unknown}"
  echo "HANNI_WORKLOAD_IO_PSI_FULL_AVG10=${_hwa_io:-unknown}"
  echo "HANNI_WORKLOAD_MEMORY_HEADROOM_PERCENT=${_hwa_headroom:-unknown}"
  echo "HANNI_WORKLOAD_LAST_SAMPLE_UNIX=${_hwa_last:-unknown}"
  echo 'HANNI_WORKLOAD_WRITE_SCOPE=existing_journaled_CPU_governor_only_no_frequency_GPU_DDR_or_LMKD_writes'
}

# Game Auto promotion is unconditional at the Hanni profile-policy layer.
# It does not disable Android/OEM thermal throttling, battery protection, or
# write thermal/frequency-limit nodes; it only allows the Performance profile
# to be selected when a verified foreground game is detected.
hanni_game_performance_override_safe() {
  case "${MODE:-}" in manual|hybrid) return 0 ;; *) return 1 ;; esac
}

select_profile() {
  load_config
  SELECTED_PROFILE=$PROFILE
  AI_REASON="Configured profile: $PROFILE."
  if [ "$MODE" = manual ]; then
    read_signals
    update_ai_safety_guard_state
    if [ "${HANNIBOMB_AUTO_GAME_SESSION:-0}" = 1 ] && [ -f "$GAME_OVERRIDE" ] && hanni_game_performance_override_safe; then
      SELECTED_PROFILE=performance
      AI_REASON="Game Auto Performance is active. Hanni does not downshift this explicit game profile; Android/OEM thermal and battery protections remain authoritative."
    elif [ "$PROFILE" = performance ]; then
      SELECTED_PROFILE=performance
      AI_REASON="Manual Performance is explicitly selected. Hanni does not downshift it for its advisory Battery/Thermal Guard; Android/OEM thermal and battery protections remain authoritative."
    else
      # Manual is an explicit user choice. Hanni's advisory Battery/Thermal
      # guard must not silently replace a selected Balance+,
      # Performance, or Battery Saver profile. Android,
      # kernel and OEM thermal/battery protections remain authoritative.
      SELECTED_PROFILE=$PROFILE
      AI_REASON="Manual mode: the explicitly selected $PROFILE profile is active. Hanni does not silently replace manual choices; Android/kernel/OEM safety protections remain authoritative."
      if [ "${AI_BATTERY_GUARD_ACTIVE:-0}" = 1 ] || [ "${AI_THERMAL_GUARD_ACTIVE:-0}" = 1 ]; then
        AI_REASON="$AI_REASON Hanni advisory guard signal: ${AI_SAFETY_GUARD_REASON:-safety signal active}."
      fi
      if [ "$LOW_POWER" = 1 ]; then
        AI_REASON="$AI_REASON Android Battery Saver remains enabled and is controlled by Android."
      fi
    fi
    return 0
  fi

  read_signals
  update_ai_safety_guard_state
  if [ "${HANNIBOMB_AUTO_GAME_SESSION:-0}" = 1 ] && [ -f "$GAME_OVERRIDE" ] && hanni_game_performance_override_safe; then
    SELECTED_PROFILE=performance
    AI_REASON="Game Auto Performance is active. Hanni does not downshift this explicit game profile; Android/OEM thermal and battery protections remain authoritative."
    AI_WORKLOAD_ELIGIBLE=0
    return 0
  fi
  if [ "$PROFILE" = performance ]; then
    SELECTED_PROFILE=performance
    AI_REASON="Hybrid Performance is explicitly selected. Hanni does not downshift it for its advisory Battery/Thermal Guard; Android/OEM thermal and battery protections remain authoritative."
    AI_WORKLOAD_ELIGIBLE=0
    return 0
  fi
  advisory=
  if [ "$BATTERY_LEVEL" != unknown ] && [ "$BATTERY_LEVEL" -le "$AI_LOW_BATTERY" ] 2>/dev/null; then
    advisory="battery level is ${BATTERY_LEVEL}%"
  elif [ "$BATTERY_TEMP" != unknown ] && [ "$BATTERY_TEMP" -ge "$AI_BATTERY_TEMP_ENTER" ] 2>/dev/null; then
    advisory="battery temperature is elevated (${BATTERY_TEMP} tenths °C)"
  elif [ "$SOC_TEMP_TENTHS" != unknown ] && [ "$SOC_TEMP_TENTHS" -ge 750 ] 2>/dev/null; then
    advisory="CPU/SoC temperature is elevated (${SOC_TEMP_TENTHS} tenths °C; ${SOC_TEMP_TYPE})"
  elif [ "$THERMAL_STATUS" != unknown ] && [ "$THERMAL_STATUS" -ge "$AI_THERMAL_STATUS_LIMIT" ] 2>/dev/null; then
    advisory="Android thermal status is elevated ($THERMAL_STATUS)"
  elif [ "$BATTERY_LEVEL" != unknown ] && [ "$BATTERY_LEVEL" -le 28 ] 2>/dev/null; then
    advisory="battery level is in the efficiency range (${BATTERY_LEVEL}%)"
  elif [ "$BATTERY_TEMP" != unknown ] && [ "$BATTERY_TEMP" -ge 420 ] 2>/dev/null; then
    advisory="battery temperature is approaching the guard threshold (${BATTERY_TEMP} tenths °C)"
  elif [ "$SOC_TEMP_TENTHS" != unknown ] && [ "$SOC_TEMP_TENTHS" -ge 700 ] 2>/dev/null; then
    advisory="CPU/SoC temperature is approaching the guard threshold (${SOC_TEMP_TENTHS} tenths °C; ${SOC_TEMP_TYPE})"
  elif [ "$THERMAL_STATUS" != unknown ] && [ "$THERMAL_STATUS" -ge 3 ] 2>/dev/null; then
    advisory="Android thermal status is elevated ($THERMAL_STATUS)"
  fi

  AI_WORKLOAD_ELIGIBLE=0
  # Hard Battery/Thermal guards are safety policy, not an AI feature toggle.
  # They must take precedence in Hybrid mode even when Smart Auto is disabled.
  if [ "$AI_BATTERY_GUARD_ACTIVE" = 1 ]; then
    SELECTED_PROFILE=battery
    AI_REASON="Hard Battery Guard: $AI_SAFETY_GUARD_REASON; Battery Saver profile selected until recovery hysteresis clears."
  elif [ "$AI_THERMAL_GUARD_ACTIVE" = 1 ]; then
    SELECTED_PROFILE=balanced
    AI_REASON="Hard Thermal Guard: $AI_SAFETY_GUARD_REASON; Balance+ selected until recovery hysteresis clears."
  elif [ "$AI_ADAPTIVE" = 1 ] && [ -n "$advisory" ]; then
    SELECTED_PROFILE=balanced
    AI_REASON="Smart Auto caution: $advisory; Balance+ selected temporarily; configured profile $PROFILE is retained."
  else
    SELECTED_PROFILE=$PROFILE
    if [ "$AI_ADAPTIVE" = 1 ]; then
      AI_REASON="Smart Auto: no battery/thermal caution; configured profile $PROFILE selected."
      [ "$PROFILE" = balanced ] && AI_WORKLOAD_ELIGIBLE=1
    else
      AI_REASON="Smart Auto is OFF; configured profile $PROFILE selected; no hard safety guard is active."
    fi
  fi
  if [ "$LOW_POWER" = 1 ]; then
    AI_REASON="$AI_REASON Android Battery Saver remains enabled; Hanni leaves the OS power-saving setting untouched."
  fi
  if [ "$AI_WORKLOAD_ELIGIBLE" = 1 ] && [ "${HANNIBOMB_AUTO_GAME_SESSION:-0}" != 1 ]; then
    _hwa_state=$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE" 2>/dev/null | head -n 1)
    if [ "$_hwa_state" = boost ]; then
      if hanni_workload_governor_capable; then
        SELECTED_PROFILE=performance
        AI_REASON="Adaptive Balance+ boost: sustained CPU contention is confirmed while memory/I/O headroom and safety signals are clear. Only the configured, supported, journaled CPU governor may change; frequency limits, GPU/DDR and LMKD remain untouched."
      else
        AI_REASON="$AI_REASON CPU contention was observed, but no distinct opted-in supported performance governor is available; no boost was applied."
      fi
    fi
  fi
  return 0
}
cpu_policy_dirs() {
  cpu_root=/sys/devices/system/cpu
  # Alternate roots exist only for deterministic source tests, never normal module operation.
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_CPU_SYSFS_ROOT:-}" ]; then cpu_root=$HB_CPU_SYSFS_ROOT; fi
  found_policy=0
  for d in "$cpu_root"/cpufreq/policy*; do
    [ -d "$d" ] || continue
    printf '%s\n' "$d"
    found_policy=1
  done
  # Older kernels expose only cpuN/cpufreq. Prefer policy* when available so a
  # policy symlink is never applied/restored twice through two different paths.
  if [ "$found_policy" = 0 ]; then
    for d in "$cpu_root"/cpu[0-9]*/cpufreq; do
      [ -d "$d" ] || continue
      printf '%s\n' "$d"
    done
  fi
}

list_cpu_policies() {
  found=0
  for d in $(cpu_policy_dirs); do
    [ -r "$d/scaling_available_governors" ] || continue
    echo "$d governors=$(cat "$d/scaling_available_governors" 2>/dev/null) current=$(cat "$d/scaling_governor" 2>/dev/null)"
    found=1
  done
  [ "$found" = 1 ] || echo "No readable CPU governor policies found."
}

detect() {
  echo "=== HanniBomb capability audit ==="
  echo "Android=$(getprop ro.build.version.release 2>/dev/null) API=$(getprop ro.build.version.sdk 2>/dev/null)"
  echo "Kernel=$(uname -r 2>/dev/null)"
  echo "Model=$(getprop ro.product.model 2>/dev/null)"
  echo "Board=$(getprop ro.board.platform 2>/dev/null)"
  echo "Hardware=$(getprop ro.hardware 2>/dev/null)"
  read_signals
  echo "Power-save=$LOW_POWER battery=${BATTERY_LEVEL}% battery_status=$BATTERY_STATUS battery_temp_raw=$BATTERY_TEMP soc_temp_tenths=${SOC_TEMP_TENTHS:-unknown} soc_temp_type=${SOC_TEMP_TYPE:-unknown} thermal_status=$THERMAL_STATUS"
  echo "CPU policies:"; list_cpu_policies
  echo "Color saturation command: $(color_support_text)"
  echo "Wi-Fi scan throttle setting: $(settings get global wifi_scan_throttle_enabled 2>/dev/null)"
  echo "Available TCP congestion controls: $(cat /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null || echo unavailable)"
  echo "Current TCP congestion control: $(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || echo unavailable)"
  echo "Private DNS mode: $(settings get global private_dns_mode 2>/dev/null); hostname: $(settings get global private_dns_specifier 2>/dev/null)"
  echo "Audit is read-only; network changes require explicit Action menu selection."
}

color_support_text() {
  sf=unavailable
  if command -v service >/dev/null 2>&1 && service list 2>/dev/null | grep -q 'SurfaceFlinger'; then sf=legacy_binder_transaction_1022_candidate; fi
  prop=unavailable
  command -v getprop >/dev/null 2>&1 && prop=persist_property_readback_only
  echo "SurfaceFlinger=$sf; scale=1.0–2.0; property=$prop; runtime_saturation_readback=not_exposed_by_uniform_android_api"
}

valid_sf_color_level() {
  printf '%s' "$1" | awk 'BEGIN { ok=0 } /^[0-9]+([.][0-9]+)?$/ { if (($0+0) >= 0 && ($0+0) <= 2) ok=1 } END { exit ok ? 0 : 1 }'
}

atomic_color_record() {
  color_path=$1 color_value=$2
  color_tmp="$color_path.tmp.$$"
  printf '%s\n' "$color_value" > "$color_tmp" 2>/dev/null || { rm -f "$color_tmp"; return 1; }
  mv "$color_tmp" "$color_path" 2>/dev/null || { rm -f "$color_tmp"; return 1; }
}

sf_color_current() {
  command -v getprop >/dev/null 2>&1 || return 1
  sf_value=$(getprop persist.sys.sf.color_saturation 2>/dev/null)
  [ -n "$sf_value" ] || sf_value=1.0
  valid_sf_color_level "$sf_value" || return 1
  printf '%s\n' "$sf_value"
}

sf_color_set_property() {
  sf_value=$1
  valid_sf_color_level "$sf_value" || return 1
  if command -v setprop >/dev/null 2>&1; then
    setprop persist.sys.sf.color_saturation "$sf_value" >/dev/null 2>&1 || :
    sf_check=$(getprop persist.sys.sf.color_saturation 2>/dev/null)
    [ "$sf_check" = "$sf_value" ] && return 0
  fi
  if command -v resetprop >/dev/null 2>&1; then
    resetprop -n persist.sys.sf.color_saturation "$sf_value" >/dev/null 2>&1 || :
    sf_check=$(getprop persist.sys.sf.color_saturation 2>/dev/null)
    [ "$sf_check" = "$sf_value" ] && return 0
  fi
  return 1
}

sf_color_service_set() {
  sf_value=$1
  valid_sf_color_level "$sf_value" || return 1
  command -v service >/dev/null 2>&1 || return 1
  service list 2>/dev/null | grep -q 'SurfaceFlinger' || { echo "SurfaceFlinger service is not registered; no color write attempted."; return 1; }
  sf_output=$(service call SurfaceFlinger 1022 f "$sf_value" 2>&1)
  sf_rc=$?
  [ "$sf_rc" -eq 0 ] || { echo "SurfaceFlinger rejected scale $sf_value: ${sf_output:-exit $sf_rc}"; return 1; }
  case "$sf_output" in *Exception*|*exception*|*"Permission Denial"*|*"Unknown transaction"*|*"Transaction failed"*|*"not found"*) echo "SurfaceFlinger returned an error: $sf_output"; return 1 ;; esac
  return 0
}

# A failed two-part SurfaceFlinger apply may have changed the persistent property
# even when the runtime Binder call failed. Keep the write-ahead journal until both
# the property and the runtime rollback command are confirmed.
sf_color_finish_failed_apply() {
  rollback_target=$1
  rollback_had_backup=$2
  # First restore and verify the persistent value. Once that succeeds, record
  # that exact value as the last known HanniBomb state before asking SurfaceFlinger
  # to catch up. If the runtime call then fails, restore_surfaceflinger_color can
  # safely retry the runtime half without mistaking the previous Hanni value for
  # an unrelated external edit.
  sf_color_set_property "$rollback_target" >/dev/null 2>&1 || {
    echo "SurfaceFlinger property rollback could not be confirmed; original/last-write journal retained."
    return 1
  }
  rollback_observed=$(sf_color_current 2>/dev/null) || {
    echo "SurfaceFlinger property read-back failed during rollback; recovery journal retained."
    return 1
  }
  [ "$rollback_observed" = "$rollback_target" ] || {
    echo "SurfaceFlinger property rollback mismatch (wanted=$rollback_target actual=$rollback_observed); recovery journal retained."
    return 1
  }
  atomic_color_record "$SF_COLOR_LAST" "$rollback_target" || {
    echo "Persistent property was rolled back, but its recovery marker could not be committed; journal retained."
    return 1
  }
  if ! sf_color_service_set "$rollback_target" >/dev/null 2>&1; then
    echo "SurfaceFlinger runtime rollback was not confirmed; journal retained for retry."
    return 1
  fi
  if [ "$rollback_had_backup" != 1 ] && [ "$rollback_target" = "$(cat "$SF_COLOR_BACKUP" 2>/dev/null)" ]; then
    rm -f "$SF_COLOR_BACKUP" "$SF_COLOR_LAST"
  fi
  return 0
}

apply_surfaceflinger_color() {
  level=$1
  domain_conflict_guard display "SurfaceFlinger color" || return 1
  case "$level" in 1.0|1.1|1.2|1.3|1.4|1.5|1.6|1.7|1.8|1.9|2.0) ;; *) echo "SurfaceFlinger scale must be 1.0–2.0 in steps of 0.1."; return 2 ;; esac
  command -v service >/dev/null 2>&1 || { echo "Android service command unavailable; no color change attempted."; return 1; }
  current=$(sf_color_current) || { echo "Cannot read a valid SurfaceFlinger saturation baseline; no change made."; return 1; }
  had_backup=0
  if [ -f "$SF_COLOR_BACKUP" ]; then
    had_backup=1
    original=$(cat "$SF_COLOR_BACKUP" 2>/dev/null)
    valid_sf_color_level "$original" || { echo "SurfaceFlinger backup is invalid; preserve it for review."; return 1; }
    previous=$(cat "$SF_COLOR_LAST" 2>/dev/null)
    [ -n "$previous" ] || { echo "SurfaceFlinger recovery journal is incomplete; restore/review it before applying another scale."; return 1; }
    if [ "$current" != "$previous" ]; then
      echo "Current persistent SurfaceFlinger saturation differs from HanniBomb's last value ($previous); an external change was detected and preserved."
      return 1
    fi
  else
    original=$current
    atomic_color_record "$SF_COLOR_BACKUP" "$original" || { echo "Unable to save original SurfaceFlinger saturation; no change made."; return 1; }
  fi
  atomic_color_record "$SF_COLOR_LAST" "$level" || { [ "$had_backup" = 1 ] || rm -f "$SF_COLOR_BACKUP"; echo "Unable to save SurfaceFlinger recovery intent; no change made."; return 1; }
  if ! sf_color_set_property "$level"; then
    sf_color_finish_failed_apply "$current" "$had_backup" || :
    echo "This ROM rejected the persistent saturation property; rollback was attempted and any unconfirmed recovery journal was retained."
    return 1
  fi
  if ! sf_color_service_set "$level"; then
    sf_color_finish_failed_apply "$current" "$had_backup" || :
    echo "SurfaceFlinger scale was not accepted; rollback was attempted and any unconfirmed recovery journal was retained."
    return 1
  fi
  log "SurfaceFlinger saturation transaction accepted level=$level original=$original; exact runtime read-back is not exposed"
  notify_feature_transition "Perintah saturasi SurfaceFlinger diterima pada skala $level; efek visual perlu diverifikasi pada layar." hannibomb-state "HanniBomb · Display"
  echo "SURFACEFLINGER_COLOR_APPLIED_UNVERIFIED=$level"
  echo "Binder transaction and persistent property read-back accepted. Android does not expose a uniform exact runtime saturation read-back; verify the visual effect on-device. The original property remains journaled for safe restore."
}

verify_surfaceflinger_color() {
  _sfcv_status=not_applied _sfcv_property=unknown _sfcv_service=unavailable _sfcv_visual=not_exposed
  _sfcv_original=$(cat "$SF_COLOR_BACKUP" 2>/dev/null)
  _sfcv_last=$(cat "$SF_COLOR_LAST" 2>/dev/null)
  if [ -f "$SF_COLOR_BACKUP" ] && [ -f "$SF_COLOR_LAST" ] && valid_sf_color_level "$_sfcv_original" && valid_sf_color_level "$_sfcv_last"; then
    _sfcv_current=$(sf_color_current 2>/dev/null) || _sfcv_current=
    if [ "$_sfcv_current" = "$_sfcv_last" ]; then
      _sfcv_property=match
      _sfcv_status=property_verified_runtime_visual_unverified
    elif [ "$_sfcv_current" = "$_sfcv_original" ]; then
      _sfcv_property=original_value
      _sfcv_status=not_applied_or_already_restored
    else
      _sfcv_property=external_change
      _sfcv_status=external_change_preserved
    fi
  elif [ -f "$SF_COLOR_BACKUP" ] || [ -f "$SF_COLOR_LAST" ]; then
    _sfcv_status=recovery_journal_incomplete
  fi
  if command -v service >/dev/null 2>&1 && service list 2>/dev/null | grep -q 'SurfaceFlinger'; then _sfcv_service=registered; fi
  echo "COLOR_VERIFY_RESULT=$_sfcv_status"
  echo "COLOR_VERIFY_PROPERTY=$_sfcv_property"
  echo "COLOR_VERIFY_SURFACEFLINGER_SERVICE=$_sfcv_service"
  echo "COLOR_VERIFY_RUNTIME_VISUAL=$_sfcv_visual"
  echo "COLOR_VERIFY_SCALE=${_sfcv_last:-unknown}"
  echo "COLOR_VERIFY_NOTE=Read-only verification of Hanni's persistent-property ownership and service availability; exact SurfaceFlinger runtime saturation/visual pixels are not uniformly exposed by Android."
  [ "$_sfcv_status" = property_verified_runtime_visual_unverified ]
}

restore_surfaceflinger_color() {
  [ -f "$SF_COLOR_BACKUP" ] || { echo "No HanniBomb SurfaceFlinger color change to restore."; return 0; }
  domain_conflict_guard display "SurfaceFlinger color restore" || return 1
  original=$(cat "$SF_COLOR_BACKUP" 2>/dev/null)
  last=$(cat "$SF_COLOR_LAST" 2>/dev/null)
  valid_sf_color_level "$original" && valid_sf_color_level "$last" || { echo "SurfaceFlinger recovery journal invalid; keeping it for manual review."; return 1; }
  current=$(sf_color_current) || { echo "Cannot read current SurfaceFlinger value; recovery journal retained."; return 1; }
  case "$current" in
    "$last")
      sf_color_set_property "$original" || { echo "Could not restore the original persistent SurfaceFlinger property; backup retained."; return 1; }
      ;;
    "$original")
      # A previous restore may have written the original property but failed to
      # reach SurfaceFlinger; retry the runtime transaction without losing journal.
      ;;
    *)
      echo "SurfaceFlinger value changed outside HanniBomb (current=$current, last=$last); external value preserved and recovery journal retained."
      return 1
      ;;
  esac
  if ! sf_color_service_set "$original"; then
    echo "Could not restore the original SurfaceFlinger runtime value; recovery journal retained for retry."
    return 1
  fi
  rm -f "$SF_COLOR_BACKUP" "$SF_COLOR_LAST"
  log "SurfaceFlinger saturation restored original=$original"
  notify_feature_transition "Warna layar SurfaceFlinger dipulihkan ke nilai awal $original." hannibomb-state "HanniBomb · Display"
  echo "SURFACEFLINGER_COLOR_RESTORED=$original"
}

native_color_command_available() {
  command -v cmd >/dev/null 2>&1 || return 1
  help=$(cmd color_display help 2>&1)
  printf '%s\n' "$help" | grep -q 'set-saturation'
}

native_color_live_level() {
  # Never invent a neutral baseline: an unreadable native level is not safe to restore.
  command -v dumpsys >/dev/null 2>&1 || return 1
  native_dump=$(dumpsys color_display 2>/dev/null) || return 1
  native_level=$(printf '%s\n' "$native_dump" | sed -nE 's/.*(Saturation level|Global saturation level)[^0-9]*([0-9]{1,3}).*/\2/p' | head -n 1)
  case "$native_level" in *[!0-9]*|'') return 1 ;; esac
  [ "$native_level" -ge 0 ] 2>/dev/null && [ "$native_level" -le 100 ] 2>/dev/null || return 1
  printf '%s\n' "$native_level"
}

native_color_set() {
  native_level=$1
  case "$native_level" in *[!0-9]*|'') return 1 ;; esac
  [ "$native_level" -ge 0 ] 2>/dev/null && [ "$native_level" -le 100 ] 2>/dev/null || return 1
  native_color_command_available || { echo "This ROM does not expose cmd color_display set-saturation."; return 1; }
  native_output=$(cmd color_display set-saturation "$native_level" 2>&1)
  native_rc=$?
  [ "$native_rc" -eq 0 ] || { echo "Android ColorDisplayService rejected saturation $native_level: ${native_output:-exit $native_rc}"; return 1; }
  native_readback=$(native_color_live_level) || { echo "Android accepted saturation $native_level, but the exact native value cannot be read back; recovery journal must be retained."; return 1; }
  [ "$native_readback" = "$native_level" ] || { echo "Native saturation read-back mismatch (wanted=$native_level actual=$native_readback)."; return 1; }
  return 0
}

native_color_baseline() {
  # Baseline is captured only when this ROM exposes an exact numeric read-back.
  native_color_live_level
}

set_color_saturation() {
  level=$1
  domain_conflict_guard display "native color saturation" || return 1
  case "$level" in ''|*[!0-9]*) echo "Level must be an integer from 0 to 100."; return 1 ;; esac
  [ "$level" -ge 0 ] 2>/dev/null && [ "$level" -le 100 ] 2>/dev/null || { echo "Level must be from 0 to 100."; return 1; }
  native_color_command_available || { echo "This ROM does not expose cmd color_display set-saturation; choose SurfaceFlinger Enhancer instead."; return 1; }
  had_backup=0
  native_current=$(native_color_live_level) || { echo "Exact native saturation read-back is unavailable; no native color write was attempted."; return 1; }
  if [ -f "$NATIVE_COLOR_BACKUP" ]; then
    had_backup=1
    original=$(cat "$NATIVE_COLOR_BACKUP" 2>/dev/null)
    last=$(cat "$NATIVE_COLOR_LAST" 2>/dev/null)
    case "$original:$last" in *[!0-9:]*) echo "Native saturation recovery journal invalid; preserve it for review."; return 1 ;; esac
    [ "$original" -ge 0 ] 2>/dev/null && [ "$original" -le 100 ] 2>/dev/null && [ "$last" -ge 0 ] 2>/dev/null && [ "$last" -le 100 ] 2>/dev/null || { echo "Native saturation recovery journal invalid; preserve it for review."; return 1; }
    if [ "$native_current" != "$original" ] && [ "$native_current" != "$last" ]; then
      echo "Native saturation changed outside HanniBomb (current=$native_current original=$original last=$last); external value preserved."
      return 1
    fi
  else
    original=$(native_color_baseline) || { echo "Exact native saturation baseline is unavailable; no native color write was attempted."; return 1; }
    atomic_color_record "$NATIVE_COLOR_BACKUP" "$original" || { echo "Unable to save native saturation baseline; no change made."; return 1; }
  fi
  atomic_color_record "$NATIVE_COLOR_LAST" "$level" || { [ "$had_backup" = 1 ] || rm -f "$NATIVE_COLOR_BACKUP"; echo "Unable to save native saturation recovery intent; no change made."; return 1; }
  if ! native_color_set "$level"; then
    observed=$(native_color_live_level 2>/dev/null || :)
    if [ "$had_backup" = 1 ] && { [ "$observed" = "$last" ] || [ "$observed" = "$original" ]; }; then
      atomic_color_record "$NATIVE_COLOR_LAST" "$last" || :
    elif [ "$had_backup" != 1 ] && [ "$observed" = "$original" ]; then
      rm -f "$NATIVE_COLOR_BACKUP" "$NATIVE_COLOR_LAST"
    fi
    # If the write may have taken effect but read-back failed, retain the new
    # write-ahead journal rather than losing the only recovery record.
    return 1
  fi
  log "native color saturation accepted level=$level baseline=$original"
  notify_feature_transition "Saturasi warna Android berhasil diatur ke $level." hannibomb-state "HanniBomb · Display"
  echo "NATIVE_SATURATION_APPLIED=$level"
  echo "Exact native baseline recorded as $original and the requested saturation was verified by read-back; restore uses compare-and-restore ownership checks."
}

restore_native_color() {
  [ -f "$NATIVE_COLOR_BACKUP" ] || { echo "No HanniBomb native color saturation change to restore."; return 0; }
  domain_conflict_guard display "native color saturation restore" || return 1
  original=$(cat "$NATIVE_COLOR_BACKUP" 2>/dev/null)
  last=$(cat "$NATIVE_COLOR_LAST" 2>/dev/null)
  case "$original:$last" in *[!0-9:]*) echo "Native saturation recovery journal invalid; keeping it for manual review."; return 1 ;; esac
  [ "$original" -ge 0 ] 2>/dev/null && [ "$original" -le 100 ] 2>/dev/null && [ "$last" -ge 0 ] 2>/dev/null && [ "$last" -le 100 ] 2>/dev/null || { echo "Native saturation recovery journal invalid; keeping it for manual review."; return 1; }
  current=$(native_color_live_level) || { echo "Cannot read exact native saturation; recovery journal retained and no restore write was attempted."; return 1; }
  if [ "$current" = "$original" ]; then
    rm -f "$NATIVE_COLOR_BACKUP" "$NATIVE_COLOR_LAST"
    echo "Native saturation already equals its recorded original value; stale journal cleared without a write."
    return 0
  fi
  [ "$current" = "$last" ] || { echo "Native saturation changed outside HanniBomb (current=$current last=$last); external value preserved and recovery journal retained."; return 1; }
  native_color_set "$original" || { echo "Native saturation restore was rejected or could not be read back; recovery journal retained."; return 1; }
  restored=$(native_color_live_level) || { echo "Native saturation restore cannot be read back; recovery journal retained."; return 1; }
  [ "$restored" = "$original" ] || { echo "Native saturation restore mismatch (wanted=$original actual=$restored); journal retained."; return 1; }
  rm -f "$NATIVE_COLOR_BACKUP" "$NATIVE_COLOR_LAST"
  log "native color saturation restore accepted level=$original (last HanniBomb=$last)"
  notify_feature_transition "Saturasi warna Android dipulihkan ke baseline $original." hannibomb-state "HanniBomb · Display"
  echo "NATIVE_SATURATION_RESTORED=$original"
}

restore_display_color() {
  sf_rc=0 native_rc=0
  restore_surfaceflinger_color || sf_rc=$?
  restore_native_color || native_rc=$?
  [ "$sf_rc" -eq 0 ] && [ "$native_rc" -eq 0 ]
}

reapply_display_color() {
  [ -f "$SF_COLOR_LAST" ] || [ -f "$NATIVE_COLOR_LAST" ] || return 0
  domain_conflict_guard display "display color reapply" || return 1
  if [ -f "$SF_COLOR_BACKUP" ] && [ -f "$SF_COLOR_LAST" ]; then
    sf_last=$(cat "$SF_COLOR_LAST" 2>/dev/null)
    sf_now=$(sf_color_current) || { log "SurfaceFlinger color reapply skipped: property unreadable"; sf_now=; }
    if [ -n "$sf_now" ] && [ "$sf_now" = "$sf_last" ]; then
      sf_color_service_set "$sf_last" && log "SurfaceFlinger color reapplied level=$sf_last" || log "SurfaceFlinger color reapply failed level=$sf_last"
    else
      log "SurfaceFlinger color reapply skipped: persistent property differs from HanniBomb journal"
    fi
  fi
  if [ -f "$NATIVE_COLOR_BACKUP" ] && [ -f "$NATIVE_COLOR_LAST" ]; then
    native_original=$(cat "$NATIVE_COLOR_BACKUP" 2>/dev/null)
    native_last=$(cat "$NATIVE_COLOR_LAST" 2>/dev/null)
    case "$native_original:$native_last" in *[!0-9:]*) log "native color saturation reapply skipped: malformed recovery journal retained"; return 1 ;; esac
    [ "$native_original" -ge 0 ] 2>/dev/null && [ "$native_original" -le 100 ] 2>/dev/null && [ "$native_last" -ge 0 ] 2>/dev/null && [ "$native_last" -le 100 ] 2>/dev/null || { log "native color saturation reapply skipped: recovery journal out of range"; return 1; }
    native_current=$(native_color_live_level 2>/dev/null || :)
    if [ -z "$native_current" ]; then
      log "native color saturation reapply skipped: exact live value unavailable; journal retained"
    elif [ "$native_current" = "$native_last" ]; then
      log "native color saturation already equals HanniBomb's last value=$native_last; no write needed"
    elif [ "$native_current" = "$native_original" ]; then
      native_color_set "$native_last" && log "native color saturation safely reapplied level=$native_last" || log "native color saturation reapply failed; journal retained"
    else
      log "native color saturation reapply preserved external value current=$native_current original=$native_original last=$native_last"
    fi
  fi
}

wifi_throttle_status() {
  value=$(settings get global wifi_scan_throttle_enabled 2>/dev/null)
  case "$value" in 1) echo enabled ;; 0) echo disabled ;; *) echo unknown_or_unexposed ;; esac
}

# WifiManager.isScanThrottleEnabled() is the authoritative Android read path (API 30+).
# The module only gets that readback from the Manager; Settings.Global is a legacy best-effort writer.
# WifiManager.setScanThrottleEnabled() is @SystemApi and requires NETWORK_SETTINGS, so never claim
# that a write worked solely because Settings.Global accepted a value.
apply_wifi_scan_throttle() {
  _wfst_android=${1:-unknown}
  hanni_module_shutdown_requested && { echo "Wi-Fi apply cancelled: module disable/remove marker detected"; return 2; }
  load_config
  if [ "$ENABLE_WIFI_SCAN_THROTTLE" != 1 ]; then
    [ -f "$WIFI_BACKUP" ] || { echo 'WIFI_APPLY_STATUS=preference_off_no_hanni_owned_change'; return 0; }
    echo "Wi-Fi scan throttling is OFF; restoring only a value HanniBomb previously changed."
    restore_wifi_scan_throttle || { echo 'WIFI_APPLY_STATUS=restore_pending'; return 0; }
    return 0
  fi
  if ! domain_conflict_guard wifi "Wi-Fi scan throttle"; then
    echo "WIFI_APPLY_STATUS=blocked_conflict"
    echo "Wi-Fi scan throttle remains enabled in preference; this operation is deferred only."
    return 0
  fi
  # Android's own state wins over a hidden/obsolete Settings.Global mirror.
  case "$_wfst_android" in
    enabled) echo 'WIFI_APPLY_STATUS=already_enabled_android'; echo 'Android WifiManager reports scan throttling already ON; Hanni did not change or claim ownership of the Android value.'; return 0 ;;
    disabled) ;;
    *) _wfst_android=unknown ;;
  esac
  current=$(settings get global wifi_scan_throttle_enabled 2>/dev/null)
  case "$current" in
    1)
      if [ "$_wfst_android" = disabled ]; then
        echo 'WIFI_APPLY_STATUS=runtime_mismatch_pending'
        echo 'Legacy Settings.Global is ON but WifiManager still reports OFF; no Android runtime change is claimed.'
      else
        echo 'WIFI_APPLY_STATUS=legacy_value_enabled_unverified'
        echo 'Legacy setting is ON; verify Android WifiManager before treating runtime throttling as active.'
      fi
      return 0 ;;
    0)
      if [ "$_wfst_android" = unknown ]; then
        echo 'WIFI_APPLY_STATUS=unverified_android_state'
        echo 'Android WifiManager state was not supplied; refusing to take ownership of an unverified value.'
        return 0
      fi
      if [ ! -e "$WIFI_BACKUP" ]; then
        wifi_tmp="$WIFI_BACKUP.tmp.$$"
        if ! printf '0\n' > "$wifi_tmp" 2>/dev/null || ! chmod 600 "$wifi_tmp" 2>/dev/null || ! mv "$wifi_tmp" "$WIFI_BACKUP" 2>/dev/null; then
          rm -f "$wifi_tmp"
          echo 'WIFI_APPLY_STATUS=recovery_journal_failed'
          echo 'Unable to persist the original Wi-Fi value; no setting was changed.'
          return 0
        fi
      fi
      wifi_original=$(cat "$WIFI_BACKUP" 2>/dev/null)
      case "$wifi_original" in 0|1) ;; *) echo 'WIFI_APPLY_STATUS=invalid_recovery_journal'; echo 'Invalid Wi-Fi recovery value; preserving it.'; return 0 ;; esac
      if [ "$current" != "$wifi_original" ]; then
        echo 'WIFI_APPLY_STATUS=external_owner_change'
        echo 'Current Wi-Fi value differs from Hanni baseline; preserving external state.'
        return 0
      fi
      hanni_module_shutdown_requested && { echo 'WIFI_APPLY_STATUS=cancelled'; return 2; }
      if settings put global wifi_scan_throttle_enabled 1 >/dev/null 2>&1; then
        after=$(settings get global wifi_scan_throttle_enabled 2>/dev/null)
        if [ "$after" = 1 ]; then
          log 'wrote legacy Settings.Global Wi-Fi scan throttle preference; Android WifiManager readback still required'
          echo 'WIFI_APPLY_STATUS=legacy_setting_written_runtime_unverified'
          echo 'Legacy setting accepted; Hanni waits for WifiManager readback before claiming Android runtime activation.'
        else
          echo 'WIFI_APPLY_STATUS=readback_mismatch'
          echo "Legacy setting read-back mismatch (actual=$after); baseline journal retained."
        fi
      else
        echo 'WIFI_APPLY_STATUS=write_unavailable'
        echo 'ROM rejected the legacy setting. Preference remains ON; Android runtime was not changed.'
      fi
      return 0 ;;
    *)
      echo 'WIFI_APPLY_STATUS=unsupported_unexposed'
      echo 'ROM does not expose the legacy writer; the Android WifiManager getter can still report the real state, but Hanni cannot change it without NETWORK_SETTINGS.'
      return 0 ;;
  esac
}

restore_wifi_scan_throttle() {
  if [ ! -f "$WIFI_BACKUP" ]; then
    load_config
    [ "$ENABLE_WIFI_SCAN_THROTTLE" = 0 ] || set_config ENABLE_WIFI_SCAN_THROTTLE 0
    echo "No HanniBomb Wi-Fi change recorded; nothing to restore."
    return 0
  fi
  domain_conflict_guard wifi "Wi-Fi scan throttle" || return 1
  old=$(cat "$WIFI_BACKUP" 2>/dev/null)
  current=$(settings get global wifi_scan_throttle_enabled 2>/dev/null)
  case "$old" in 0|1) ;; *) echo "Invalid Wi-Fi backup; preserving it for manual review."; set_config ENABLE_WIFI_SCAN_THROTTLE 0; return 1 ;; esac

  # A value already equal to the original is restored (or was reset by Android).
  if [ "$current" = "$old" ]; then
    echo "Wi-Fi scan throttle already equals its original value ($old)."
    rm -f "$WIFI_BACKUP"
    set_config ENABLE_WIFI_SCAN_THROTTLE 0
    return 0
  fi

  # Only undo the exact value HanniBomb wrote. Never overwrite a third-party change.
  if [ "$current" = 1 ] && [ "$old" = 0 ]; then
    settings put global wifi_scan_throttle_enabled "$old" >/dev/null 2>&1 || { echo "Restore rejected; backup preserved."; set_config ENABLE_WIFI_SCAN_THROTTLE 0; return 1; }
    after=$(settings get global wifi_scan_throttle_enabled 2>/dev/null)
    if [ "$after" != "$old" ]; then
      echo "Wi-Fi restore read-back mismatch (wanted=$old actual=$after); backup preserved."
      set_config ENABLE_WIFI_SCAN_THROTTLE 0
      return 1
    fi
    echo "Restored Wi-Fi scan throttle value to $old."
    notify_feature_transition "Wi-Fi scan throttle dipulihkan ke nilai awal $old." hannibomb-network "HanniBomb · Wi-Fi"
    rm -f "$WIFI_BACKUP"
    set_config ENABLE_WIFI_SCAN_THROTTLE 0
    return 0
  fi
  echo "Current Wi-Fi value ($current) differs from HanniBomb's applied value; preserving current value and backup."
  set_config ENABLE_WIFI_SCAN_THROTTLE 0
  return 1
}

# Safe touchscreen runtime-PM helper. This does NOT change touch IC registers, sampling rate or gesture registers.
# It keeps a detected touchscreen controller runtime-power state at "on" only after explicit user opt-in.
touch_power_maintenance() {
  hanni_module_shutdown_requested && { log "touch Runtime-PM apply cancelled: module disable/remove marker detected"; return 2; }
  load_config
  if [ "$ENABLE_TOUCH_RUNTIME_ON" != 1 ]; then
    [ -f "$TOUCH_BACKUP" ] || return 0
    restore_touch_runtime
    return $?
  fi
  touch_candidate_list=$(touch_runtime_candidates 2>/dev/null || :)
  if [ -z "$touch_candidate_list" ]; then
    echo "TOUCH_APPLY_STATUS=unsupported_waiting_for_driver"
    log "Touch preference retained: no compatible touchscreen Runtime-PM node is currently exposed; no sysfs write attempted"
    return 0
  fi
  if ! domain_conflict_guard touch "touch runtime"; then
    echo "TOUCH_APPLY_STATUS=deferred_conflict"
    echo "Touch keep-awake preference remains enabled; no Runtime-PM node was changed."
    return 0
  fi
  touch_found=0
  for touch_path in $(touch_runtime_candidates); do
    [ -r "$touch_path" ] && [ -w "$touch_path" ] || continue
    touch_current=$(cat "$touch_path" 2>/dev/null)
    [ -n "$touch_current" ] || continue
    case "$touch_current" in
      on) touch_found=1; continue ;;
      auto|active|suspended) ;;
      *) log "touch runtime-PM value unknown; skipped path=$touch_path value=$touch_current"; continue ;;
    esac
    if [ -e "$TOUCH_BACKUP" ] && [ ! -f "$TOUCH_BACKUP" ]; then
      log "touch backup path is not a regular file; no touch power write performed"
      continue
    fi
    touch_original=$(awk -F '\t' -v p="$touch_path" '$1==p {v=$2; found=1} END {if(found) print v}' "$TOUCH_BACKUP" 2>/dev/null)
    if [ -n "$touch_original" ] && [ "$touch_current" != "$touch_original" ] && [ "$touch_current" != on ]; then
      log "touch runtime-PM changed externally; preserved path=$touch_path current=$touch_current original=$touch_original"
      continue
    fi
    if [ -z "$touch_original" ]; then
      touch_tmp="$TOUCH_BACKUP.tmp"
      [ -f "$TOUCH_BACKUP" ] && cat "$TOUCH_BACKUP" > "$touch_tmp" || : > "$touch_tmp"
      printf '%s\t%s\n' "$touch_path" "$touch_current" >> "$touch_tmp" || { rm -f "$touch_tmp"; continue; }
      mv "$touch_tmp" "$TOUCH_BACKUP" 2>/dev/null || { rm -f "$touch_tmp"; continue; }
    fi

    # Defense-in-depth: maintenance writes are permitted only to the
    # capability-derived input Runtime-PM path accepted by the allowlist.
    if ! touch_path_is_allowed "$touch_path"; then
      log "touch runtime-PM candidate failed final path validation; no write performed: $touch_path"
      continue
    fi

    hanni_module_shutdown_requested && { log "touch Runtime-PM apply cancelled before sysfs write"; return 2; }
    if printf '%s\n' on > "$touch_path" 2>/dev/null && [ "$(cat "$touch_path" 2>/dev/null)" = on ]; then
      touch_found=1
      log "touch runtime-PM set to on: $touch_path (input driver auto-detected; no register or sampling tweak)"
      notify_feature_transition "Touch Runtime aktif pada controller yang terdeteksi." hannibomb-state "HanniBomb · Touch"
    else
      log "touch runtime-PM write failed: $touch_path"
    fi
  done
  if [ "$touch_found" != 1 ]; then
    log "no touchscreen with ABS_MT_POSITION_X/Y + BTN_TOUCH and writable Runtime-PM node was found; feature skipped"
    return 1
  fi
  return 0
}

# Manual enable entry point: reject an ON preference unless a verified
# multitouch Runtime-PM candidate exists at the moment of the user's request.
touch_runtime_enable_manual() {
  touch_node=$(touch_runtime_node 2>/dev/null || :)
  if [ -z "$touch_node" ]; then
    echo "ERROR=No verified multitouch touchscreen Runtime-PM node is available; Touch Assist remains OFF."
    return 2
  fi
  set_config ENABLE_TOUCH_RUNTIME_ON 1 || return 1
  touch_power_maintenance
}

touch_legacy_path_is_reconcilable() {
  case "$1" in
    "$(touch_sys_root)/bus/spi/drivers/fts_ts/spi0.0/power/control")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

restore_touch_runtime() {
  [ -f "$TOUCH_BACKUP" ] || { echo "No HanniBomb touchscreen runtime-PM change recorded."; return 0; }
  domain_conflict_guard touch "touch runtime" || return 1
  touch_restore_failed=0
  touch_resolved=0
  touch_total=0

  while IFS="$(printf '\t')" read -r touch_path touch_original; do
    [ -n "$touch_path" ] || continue
    touch_total=$((touch_total + 1))

    case "$touch_original" in
      auto|on|active|suspended) ;;
      *)
        log "touch runtime-PM journal value invalid; preserved path=$touch_path"
        touch_restore_failed=1
        continue
        ;;
    esac

    # Only the capability-verified input power/control path is writable.
    # Only the known retired FTS SPI journal path may be reconciled read-only.
    if ! touch_path_is_allowed "$touch_path"; then
      if touch_legacy_path_is_reconcilable "$touch_path"; then
        if [ -r "$touch_path" ]; then
          touch_current=$(cat "$touch_path" 2>/dev/null)
          if [ "$touch_current" = "$touch_original" ]; then
            touch_resolved=$((touch_resolved + 1))
            log "legacy touch runtime-PM journal already restored; no write performed: $touch_path=$touch_original"
          else
            log "legacy touch runtime-PM journal unresolved; preserved path=$touch_path current=$touch_current original=$touch_original"
            touch_restore_failed=1
          fi
        else
          log "legacy touch runtime-PM journal node unavailable; preserved path=$touch_path"
          touch_restore_failed=1
        fi
      else
        log "touch runtime-PM journal path not allowlisted or recognized legacy; preserved path=$touch_path"
        touch_restore_failed=1
      fi
      continue
    fi

    [ -r "$touch_path" ] && [ -w "$touch_path" ] || {
      log "touch runtime-PM allowlisted node unavailable; preserved path=$touch_path"
      touch_restore_failed=1
      continue
    }

    touch_current=$(cat "$touch_path" 2>/dev/null)

    if [ "$touch_current" = "$touch_original" ]; then
      touch_resolved=$((touch_resolved + 1))
      continue
    fi

    if [ "$touch_current" = on ]; then
      if printf '%s\n' "$touch_original" > "$touch_path" 2>/dev/null &&
         [ "$(cat "$touch_path" 2>/dev/null)" = "$touch_original" ]; then
        touch_resolved=$((touch_resolved + 1))
        log "touch runtime-PM restored: $touch_path=$touch_original"
        notify_feature_transition "Touch Runtime dipulihkan ke status sebelumnya." hannibomb-state "HanniBomb · Touch"
      else
        log "touch runtime-PM restore failed; journal retained: $touch_path"
        touch_restore_failed=1
      fi
    else
      log "touch runtime-PM value changed externally; preserved path=$touch_path current=$touch_current"
      touch_restore_failed=1
    fi
  done < "$TOUCH_BACKUP"

  if [ "$touch_total" -gt 0 ] &&
     [ "$touch_resolved" -eq "$touch_total" ] &&
     [ "$touch_restore_failed" -eq 0 ]; then
    rm -f "$TOUCH_BACKUP"
    echo "Touchscreen runtime-PM restore completed."
    return 0
  fi

  echo "Touchscreen runtime-PM partially restored; backup retained for manual review."
  return 1
}

# Compatibility marker retained for upgrades. Build174 preserves the user's
# explicit Touch Runtime-PM opt-in; the capability/ownership guards still gate writes.
power_safety_migrate() {
  load_config
  migration_marker="$DATA_DIR/power_safety_migration_v123"
  [ -f "$migration_marker" ] && return 0
  printf 'done\n' > "$migration_marker.tmp" 2>/dev/null && mv "$migration_marker.tmp" "$migration_marker" 2>/dev/null || {
    rm -f "$migration_marker.tmp"
    log "power safety migration marker could not be written"
    return 1
  }
  log "power safety compatibility migration complete; explicit Touch Runtime-PM preference preserved"
}

# Build175 compatibility: optional, implemented feature preferences are user-owned.
# Earlier builds reset these keys on every boot, silently undoing Manager choices.
# Preserve all supported toggles. The legacy MediaTek current_cmd and FPSGO native
# writers remain non-executable because their active ABI / rollback contract is unknown.
retire_legacy_feature_flags_v171() {
  load_config
  return 0
}

# Build183 one-time opt-in requested by the user. This intentionally updates an
# existing Build182 config once; later Manager choices remain user-owned. Features
# that need additional device-specific parameters or unverified vendor ABIs stay OFF.
hanni_build183_enable_supported_features_migrate() {
  # Compatibility marker only. Never overwrite the user's saved feature switches
  # during an upgrade; preserve the runtime config exactly as selected by user.
  marker="$DATA_DIR/build183_supported_features_enabled"
  [ -f "$marker" ] && return 0
  migration_tmp="$marker.tmp.$$"
  if printf 'preserved-user-config\n' > "$migration_tmp" 2>/dev/null &&
     chmod 0600 "$migration_tmp" 2>/dev/null &&
     mv -f "$migration_tmp" "$marker" 2>/dev/null; then
    log "Build183 compatibility migration complete; existing user feature preferences preserved"
    return 0
  fi
  rm -f "$migration_tmp" 2>/dev/null || :
  log "Build183 compatibility marker could not be committed; migration will retry next service start"
  return 1
}

# Build184 safety migration: Build183 enabled Touch Runtime during its one-time
# feature migration, so that value cannot be distinguished from a manual opt-in.
# Turn it OFF once, restore any HanniBomb-owned Runtime-PM journal, then preserve
# future user choices behind a versioned marker.
hanni_build184_touch_runtime_manual_optin_migrate() {
  migration_marker="$DATA_DIR/touch_runtime_manual_optin_migrated_v184"
  [ -f "$migration_marker" ] && return 0
  load_config || return 1
  set_config ENABLE_TOUCH_RUNTIME_ON 0 || return 1
  load_config || return 1
  if [ -f "$TOUCH_BACKUP" ]; then
    restore_touch_runtime || {
      log "Build184 Touch Runtime migration deferred: original Runtime-PM value not fully restored; journal retained"
      return 1
    }
  fi
  migration_tmp="$migration_marker.tmp.$$"
  if printf 'done\n' > "$migration_tmp" 2>/dev/null &&
     chmod 0600 "$migration_tmp" 2>/dev/null &&
     mv -f "$migration_tmp" "$migration_marker" 2>/dev/null; then
    log "Build184 migration complete: Touch Runtime is OFF pending explicit manual opt-in"
    return 0
  fi
  rm -f "$migration_tmp" 2>/dev/null || :
  log "Build184 Touch Runtime migration marker could not be committed; migration will retry next service start"
  return 1
}

restore_retired_feature_journals_v171() {
  load_config
  migration_marker="$DATA_DIR/feature_compatibility_migration_v175"
  [ -f "$migration_marker" ] && return 0
  migration_failed=0
  # Reconcile to the user's saved switches rather than retiring the feature family.
  if [ -f "$WIFI_BACKUP" ] && [ "$ENABLE_WIFI_SCAN_THROTTLE" != 1 ]; then restore_wifi_scan_throttle || migration_failed=1; fi
  if [ -f "$TOUCH_BACKUP" ] && [ "$ENABLE_TOUCH_RUNTIME_ON" != 1 ]; then restore_touch_runtime || migration_failed=1; fi
  if [ -f "$DSCP_STATE" ] && [ "$ENABLE_DSCP" != 1 ]; then restore_dscp_profile || migration_failed=1; fi
  if [ -f "$TC_STATE" ] && [ "$ENABLE_TC_SHAPING" != 1 ]; then restore_tc_shaping || migration_failed=1; fi
  # Per-app QoS and Isolation are explicit user-owned rules, not retired features.
  # Keep their journals; service startup revalidates package UIDs before reapplying.
  if [ -f "$APP_QOS_STATE" ]; then log "preserving explicit per-app QoS state during Build175 migration"; fi
  if [ -f "$APP_ISOLATE_STATE" ]; then log "preserving explicit per-app isolation state during Build175 migration"; fi
  if [ "$migration_failed" -eq 0 ]; then
    printf 'done\n' > "$migration_marker.tmp" 2>/dev/null && mv "$migration_marker.tmp" "$migration_marker" 2>/dev/null || {
      rm -f "$migration_marker.tmp"
      log "feature preference migration marker could not be written"
      return 1
    }
    log "Build175 feature compatibility migration complete; enabled preferences/journals preserved and only explicitly OFF recoveries restored (versioned v175 marker)"
    return 0
  fi
  log "Build175 feature compatibility migration incomplete; recovery journals retained for retry"
  return 1
}

# Display probing is reserved for explicit Frame Pacing audit/apply.
# Read Android's public refresh settings first; fall back to dumpsys only on demand.
hanni_display_max_refresh() {
  # Prefer the user's selected refresh mode when ColorOS exposes it. Peak is
  # only a fallback; taking the maximum of both can mislabel a selected 90Hz
  # mode as 120Hz and offer an impossible frame cap.
  preferred=$(settings get system user_refresh_rate 2>/dev/null)
  case "$preferred" in *[!0-9.]*|'') preferred= ;; esac
  rounded=$(awk -v n="$preferred" 'BEGIN{if(n>0 && n<1000) printf "%d", int(n+0.5)}')
  [ -n "$rounded" ] && { printf '%s\n' "$rounded"; return 0; }
  peak=$(settings get system peak_refresh_rate 2>/dev/null)
  case "$peak" in *[!0-9.]*|'') peak= ;; esac
  rounded=$(awk -v n="$peak" 'BEGIN{if(n>0 && n<1000) printf "%d", int(n+0.5)}')
  [ -n "$rounded" ] && { printf '%s\n' "$rounded"; return 0; }
  # Last resort only during explicit Audit/Apply; status rendering never calls this.
  dump=$(dumpsys display 2>/dev/null)
  vals=$(printf '%s\n' "$dump" | grep -oE '(refreshRate|mRefreshRate|fps)[=:][[:space:]]*[0-9]+([.][0-9]+)?' | sed -E 's/.*[=:][[:space:]]*//' | awk '$1 > 0 && $1 < 1000 {printf "%d\n", int($1+0.5)}')
  max=0
  for v in $vals; do [ "$v" -gt "$max" ] 2>/dev/null && max=$v; done
  [ "$max" -gt 0 ] 2>/dev/null && printf '%s\n' "$max" || printf 'unknown\n'
}

# Opening the Manager must not invoke dumpsys or the GameManager shell.
hanni_frame_pacing_quick_status() {
  api=$(getprop ro.build.version.sdk 2>/dev/null)
  android=$(getprop ro.build.version.release 2>/dev/null)
  cache="$DATA_DIR/frame_pacing/compat.state"
  cached_status= cached_refresh= cached_reason= cached_package= cached_current= cached_modes= cached_perf= cached_verify_pkg= cached_verified= cached_custom= cached_backend=
  # First-load status must remain safe when no audit cache/journal exists,
  # including when a caller enables shell errexit.
  if [ -r "$cache" ]; then
    cached_status=$(sed -n '1s/^STATUS=//p' "$cache" 2>/dev/null || :)
    cached_refresh=$(sed -n '2s/^REFRESH=//p' "$cache" 2>/dev/null || :)
    cached_reason=$(sed -n '3s/^REASON=//p' "$cache" 2>/dev/null || :)
    cached_package=$(sed -n '4s/^PACKAGE=//p' "$cache" 2>/dev/null || :)
    cached_current=$(sed -n '5s/^CURRENT_MODE=//p' "$cache" 2>/dev/null || :)
    cached_modes=$(sed -n '6s/^AVAILABLE_MODES=//p' "$cache" 2>/dev/null || :)
    cached_perf=$(sed -n '7s/^PERFORMANCE_SUPPORTED=//p' "$cache" 2>/dev/null || :)
    cached_verify_pkg=$(sed -n '8s/^VERIFY_PACKAGE=//p' "$cache" 2>/dev/null || :)
    cached_verified=$(sed -n '9s/^APPLIED_VERIFIED=//p' "$cache" 2>/dev/null || :)
    cached_custom=$(sed -n '10s/^CUSTOM_FPS_SUPPORTED=//p' "$cache" 2>/dev/null || :)
    cached_backend=$(sed -n '11s/^BACKEND=//p' "$cache" 2>/dev/null || :)
  fi
  [ -n "$cached_status" ] || cached_status=not_checked
  [ -n "$cached_refresh" ] || cached_refresh=unknown
  [ -n "$cached_reason" ] || cached_reason='Belum diaudit. Pilih game, lalu tekan Audit untuk memeriksa mode game.'
  [ -n "$cached_current" ] || cached_current=unknown
  [ -n "$cached_modes" ] || cached_modes=unknown
  [ -n "$cached_perf" ] || cached_perf=unknown
  [ -n "$cached_custom" ] || cached_custom=unknown
  [ -n "$cached_backend" ] || cached_backend=unknown
  echo "HANNI_FRAME_PACING_SOURCE=android_native_gamemode_surfaceflinger"
  echo "HANNI_FRAME_PACING_API_CURRENT=${api:-unknown}"
  echo "HANNI_FRAME_PACING_ANDROID_CURRENT=${android:-unknown}"
  echo "HANNI_FRAME_PACING_MAX_REFRESH=$cached_refresh"
  echo "HANNI_FRAME_PACING_STATUS=$cached_status"
  echo "HANNI_FRAME_PACING_REASON=$cached_reason"
  echo "HANNI_FRAME_PACING_AUDIT_PACKAGE=${cached_package:-}"
  echo "HANNI_FRAME_PACING_CURRENT_MODE=$cached_current"
  echo "HANNI_FRAME_PACING_AVAILABLE_MODES=$cached_modes"
  echo "HANNI_FRAME_PACING_PACKAGE_PERFORMANCE_SUPPORTED=$cached_perf"
  echo "HANNI_FRAME_PACING_CUSTOM_FPS_SUPPORTED=$cached_custom"
  echo "HANNI_FRAME_PACING_BACKEND=$cached_backend"
  case "$cached_backend" in
    cmd_game_custom) write_mode=game_manager_custom_fps_override ;;
    device_config_game_overlay) write_mode=game_overlay_fps_intervention ;;
    *) write_mode=none ;;
  esac
  echo "HANNI_FRAME_PACING_WRITE_MODE=$write_mode"
  echo "HANNI_FRAME_PACING_PROPERTIES=GameManagerService,SurfaceFlinger,FPS_intervention"
  fp_active_file="$DATA_DIR/frame_pacing/active.state"
  fp_active_pkg= fp_active_fps=
  if [ -r "$fp_active_file" ]; then
    fp_active_pkg=$(sed -n '1s/^PACKAGE=//p' "$fp_active_file" 2>/dev/null || :)
    fp_active_fps=$(sed -n '2s/^FPS=//p' "$fp_active_file" 2>/dev/null || :)
  fi
  if [ -n "$fp_active_pkg" ] && [ -n "$fp_active_fps" ]; then
    echo "HANNI_FRAME_PACING_JOURNAL_PRESENT=1"
    echo "HANNI_FRAME_PACING_APPLIED=unknown"
    echo "HANNI_FRAME_PACING_PACKAGE=$fp_active_pkg"
    echo "HANNI_FRAME_PACING_FPS=$fp_active_fps"
    if [ "$cached_verify_pkg" = "$fp_active_pkg" ] && { [ "$cached_verified" = 1 ] || [ "$cached_verified" = 0 ]; }; then
      echo "HANNI_FRAME_PACING_APPLIED_VERIFIED=$cached_verified"
    else
      echo 'HANNI_FRAME_PACING_APPLIED_VERIFIED=unknown'
    fi
  else
    echo 'HANNI_FRAME_PACING_JOURNAL_PRESENT=0'
    echo 'HANNI_FRAME_PACING_APPLIED=0'
    echo 'HANNI_FRAME_PACING_APPLIED_VERIFIED=0'
  fi
  echo 'HANNI_FRAME_PACING_EFFECTIVE_FPS=not_measured'
}

hanni_frame_pacing_valid_package() {
  printf '%s\n' "${1:-}" | grep -Eq '^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+$'
}

# Game Auto policy is intentionally global: every positively detected game uses Performance.
# There is no per-package profile store or selector.
hanni_game_profile_target() {
  printf 'performance\n'
}

# Manual, read-only SurfaceFlinger frame-rate snapshot. Two cumulative
# `totalFrames` readings are differenced over the actual wall interval. This
# is a global compositor estimate, not a per-game FPS claim, and is never run
# by the watcher or used to drive profile decisions.
hanni_surfaceflinger_total_frames() {
  command -v dumpsys >/dev/null 2>&1 || return 1
  _hsf_dump=$(dumpsys SurfaceFlinger --timestats -dump 2>/dev/null) || return 1
  _hsf_total=$(printf '%s\n' "$_hsf_dump" | awk -F= '/^[[:space:]]*totalFrames[[:space:]]*=/ {gsub(/[[:space:]]/,"",$2); if($2 ~ /^[0-9]+$/){print $2; exit}}')
  case "$_hsf_total" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$_hsf_total"
}

hanni_surfaceflinger_fps_snapshot() {
  _hsf_start=$(date +%s 2>/dev/null)
  case "$_hsf_start" in ''|*[!0-9]*) echo 'HANNI_SF_FPS_STATUS=clock_unavailable'; return 1 ;; esac
  _hsf_first=$(hanni_surfaceflinger_total_frames) || { echo 'HANNI_SF_FPS_STATUS=unsupported_or_unavailable'; return 1; }
  sleep 1
  _hsf_second=$(hanni_surfaceflinger_total_frames) || { echo 'HANNI_SF_FPS_STATUS=second_sample_unavailable'; return 1; }
  _hsf_end=$(date +%s 2>/dev/null)
  case "$_hsf_end" in ''|*[!0-9]*) echo 'HANNI_SF_FPS_STATUS=clock_unavailable'; return 1 ;; esac
  _hsf_elapsed=$((_hsf_end - _hsf_start))
  case "$_hsf_elapsed" in 1|2|3) ;; *) echo 'HANNI_SF_FPS_STATUS=invalid_sample_window'; return 1 ;; esac
  [ "$_hsf_second" -ge "$_hsf_first" ] 2>/dev/null || { echo 'HANNI_SF_FPS_STATUS=counter_reset'; return 1; }
  _hsf_delta=$((_hsf_second - _hsf_first))
  _hsf_fps=$((_hsf_delta / _hsf_elapsed))
  [ "$_hsf_fps" -le 300 ] 2>/dev/null || { echo 'HANNI_SF_FPS_STATUS=implausible_global_rate'; return 1; }
  echo 'HANNI_SF_FPS_STATUS=available'
  echo "HANNI_SF_FPS_SCOPE=global_compositor_estimate"
  echo "HANNI_SF_FPS=$_hsf_fps"
  echo "HANNI_SF_FPS_FRAMES_DELTA=$_hsf_delta"
  echo "HANNI_SF_FPS_ELAPSED_SECONDS=$_hsf_elapsed"
}

# Parse the package-specific GameManagerService modes. Never infer Performance
# support from the existence of `cmd game` or from Android API level alone.
hanni_frame_pacing_mode_info() {
  pkg=${1:-}
  hanni_frame_pacing_valid_package "$pkg" || return 1
  command -v cmd >/dev/null 2>&1 || return 1
  raw=$(cmd game list-modes "$pkg" 2>&1) || return 1
  raw=$(printf '%s\n' "$raw" | tr -d '\r' | tr '[:upper:]' '[:lower:]')
  current=$(printf '%s\n' "$raw" | sed -n -E 's/.*current mode:[[:space:]]*([a-z0-9_-]+).*/\1/p' | head -n 1)
  available_raw=$(printf '%s\n' "$raw" | sed -n -E 's/.*available game modes:[[:space:]]*\[([^]]*)\].*/\1/p' | head -n 1)
  [ -n "$current" ] && [ -n "$available_raw" ] || return 1
  available=$(printf '%s\n' "$available_raw" | tr ',' ' ' | tr -s '[:space:]' ' ' | sed 's/^ *//;s/ *$//')
  [ -n "$available" ] || return 1
  for token in $available; do
    case "$token" in standard|performance|battery|custom) ;; *) return 1 ;; esac
  done
  case "$current" in standard|performance|battery|custom) ;; *) return 1 ;; esac
  case " $available " in *" $current "*) ;; *) return 1 ;; esac
  available_csv=$(printf '%s\n' "$available" | tr ' ' ',')
  printf 'CURRENT_MODE=%s\nAVAILABLE_MODES=%s\n' "$current" "$available_csv"
}

hanni_frame_pacing_mode_available() {
  mode_list=${1:-}
  wanted=${2:-}
  case ",$mode_list," in *",$wanted,"*) return 0 ;; *) return 1 ;; esac
}

# Android 15 GameManagerService exposes a public custom-mode FPS override via
# `cmd game set --fps`. It is distinct from a game's Performance mode. Use it
# only when the command is actually exposed and the package has no existing
# intervention config to preserve. Reset is safe only under that clean baseline.
hanni_frame_pacing_custom_cli_supported() {
  command -v cmd >/dev/null 2>&1 || return 1
  _hfpc_help=$(cmd game help 2>&1) || return 1
  printf '%s\n' "$_hfpc_help" | grep -qi 'list-configs' || return 1
  printf '%s\n' "$_hfpc_help" | grep -qi 'list-modes' || return 1
  printf '%s\n' "$_hfpc_help" | grep -qi 'set.*intervention configs' || return 1
  printf '%s\n' "$_hfpc_help" | grep -q -- '--fps' || return 1
  printf '%s\n' "$_hfpc_help" | grep -qi 'reset' || return 1
  return 0
}

hanni_frame_pacing_custom_config_snapshot() {
  _hfpc_pkg=${1:-}
  hanni_frame_pacing_valid_package "$_hfpc_pkg" || return 1
  command -v cmd >/dev/null 2>&1 || return 1
  cmd game list-configs "$_hfpc_pkg" 2>&1
}

hanni_frame_pacing_custom_config_empty() {
  _hfpc_text=$(printf '%s\n' "${1:-}" | tr '[:upper:]' '[:lower:]')
  case "$_hfpc_text" in
    *'no intervention found'*|*'no interventions found'*) return 0 ;;
    *) return 1 ;;
  esac
}

hanni_frame_pacing_custom_config_has_fps() {
  _hfpc_text=${1:-}
  _hfpc_fps=${2:-}
  case "$_hfpc_fps" in 30|40|45|60|90|120) ;; *) return 1 ;; esac
  printf '%s\n' "$_hfpc_text" | grep -Eiq "fps[^0-9]*${_hfpc_fps}([^0-9]|$)"
}

# Custom-mode rollback removes only the temporary GameManager override created
# by Hanni. It is allowed only when the live intervention config still matches
# Hanni's exact applied snapshot (or the expected FPS during an interrupted
# apply) and the pre-apply baseline was explicitly empty.
hanni_frame_pacing_custom_restore_transaction() {
  _hfpc_pkg=${1:-}
  hanni_frame_pacing_valid_package "$_hfpc_pkg" || return 1
  _hfpc_safe=$(printf '%s' "$_hfpc_pkg" | tr '.' '_')
  _hfpc_base="$DATA_DIR/frame_pacing/$_hfpc_safe"
  [ -f "$_hfpc_base.state" ] && [ -f "$_hfpc_base.config" ] || {
    echo "Custom Frame Pacing recovery data is incomplete for $_hfpc_pkg; retained."
    return 1
  }
  _hfpc_old=$(sed -n '2s/^MODE=//p' "$_hfpc_base.state" 2>/dev/null)
  _hfpc_backend=$(sed -n '3s/^BACKEND=//p' "$_hfpc_base.state" 2>/dev/null)
  [ "$_hfpc_backend" = cmd_game_custom ] || return 1
  case "$_hfpc_old" in standard|performance|battery|custom) ;; *) return 1 ;; esac
  _hfpc_baseline=$(cat "$_hfpc_base.config" 2>/dev/null)
  _hfpc_current=$(hanni_frame_pacing_custom_config_snapshot "$_hfpc_pkg") || {
    echo "Custom Game Mode config cannot be read for $_hfpc_pkg; journal retained."
    return 1
  }
  _hfpc_mode_info=$(hanni_frame_pacing_mode_info "$_hfpc_pkg" 2>/dev/null) || return 1
  _hfpc_mode=$(printf '%s\n' "$_hfpc_mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
  _hfpc_applied_file="$_hfpc_base.applied.config"
  _hfpc_expected=$(sed -n 's/^FPS=//p' "$_hfpc_base.pending" 2>/dev/null | head -n 1)
  [ -n "$_hfpc_expected" ] || _hfpc_expected=$(sed -n '2s/^FPS=//p' "$DATA_DIR/frame_pacing/active.state" 2>/dev/null)
  if [ "$_hfpc_current" = "$_hfpc_baseline" ]; then
    # The config is already back at baseline; only restore Hanni's mode if it
    # remains on custom. Never replace an unrelated mode selected externally.
    if [ "$_hfpc_mode" = custom ] && [ "$_hfpc_old" != custom ]; then
      cmd game mode "$_hfpc_old" "$_hfpc_pkg" >/dev/null 2>&1 || return 1
      _hfpc_mode_info=$(hanni_frame_pacing_mode_info "$_hfpc_pkg" 2>/dev/null) || return 1
      _hfpc_mode=$(printf '%s\n' "$_hfpc_mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
    fi
    [ "$_hfpc_mode" = "$_hfpc_old" ] || { echo "Custom Game Mode restore not confirmed for $_hfpc_pkg; journal retained."; return 1; }
  else
    if [ -f "$_hfpc_applied_file" ]; then
      _hfpc_applied=$(cat "$_hfpc_applied_file" 2>/dev/null)
      [ "$_hfpc_current" = "$_hfpc_applied" ] || {
        echo "Custom Game Mode config changed outside Hanni for $_hfpc_pkg; external state preserved."
        return 1
      }
    else
      hanni_frame_pacing_custom_config_has_fps "$_hfpc_current" "$_hfpc_expected" || {
        echo "Custom Game Mode config does not match Hanni's pending FPS for $_hfpc_pkg; external state preserved."
        return 1
      }
    fi
    case "$_hfpc_mode" in custom|"$_hfpc_old") ;; *)
      echo "Game Mode changed outside Hanni for $_hfpc_pkg; external state preserved."
      return 1 ;;
    esac
    cmd game reset "$_hfpc_pkg" >/dev/null 2>&1 || {
      echo "Custom Game Mode reset failed for $_hfpc_pkg; journal retained."
      return 1
    }
    _hfpc_after=$(hanni_frame_pacing_custom_config_snapshot "$_hfpc_pkg") || return 1
    [ "$_hfpc_after" = "$_hfpc_baseline" ] || {
      echo "Custom Game Mode baseline read-back differs for $_hfpc_pkg; journal retained."
      return 1
    }
    _hfpc_mode_info=$(hanni_frame_pacing_mode_info "$_hfpc_pkg" 2>/dev/null) || return 1
    _hfpc_mode=$(printf '%s\n' "$_hfpc_mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
    if [ "$_hfpc_mode" = custom ] && [ "$_hfpc_old" != custom ]; then
      cmd game mode "$_hfpc_old" "$_hfpc_pkg" >/dev/null 2>&1 || return 1
      _hfpc_mode_info=$(hanni_frame_pacing_mode_info "$_hfpc_pkg" 2>/dev/null) || return 1
      _hfpc_mode=$(printf '%s\n' "$_hfpc_mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
    fi
    [ "$_hfpc_mode" = "$_hfpc_old" ] || {
      echo "Previous Game Mode read-back failed for $_hfpc_pkg; journal retained."
      return 1
    }
  fi
  rm -f "$_hfpc_base.state" "$_hfpc_base.config" "$_hfpc_applied_file" "$_hfpc_base.pending" "$_hfpc_base.pending.tmp" "$DATA_DIR/frame_pacing/$_hfpc_safe.pending"
  _hfpc_active_pkg=$(sed -n '1s/^PACKAGE=//p' "$DATA_DIR/frame_pacing/active.state" 2>/dev/null)
  [ "$_hfpc_active_pkg" != "$_hfpc_pkg" ] || rm -f "$DATA_DIR/frame_pacing/active.state"
  echo "HANNI_FRAME_PACING_RESTORED=1"
  echo "HANNI_FRAME_PACING_PACKAGE=$_hfpc_pkg"
  echo "HANNI_FRAME_PACING_MODE_RESTORED=$_hfpc_old"
  echo 'HANNI_FRAME_PACING_BACKEND=cmd_game_custom'
  return 0
}

hanni_frame_pacing_apply_custom() {
  _hfpc_pkg=${1:-}; _hfpc_fps=${2:-}; _hfpc_api=${3:-}; _hfpc_old=${4:-}
  hanni_frame_pacing_valid_package "$_hfpc_pkg" || return 2
  hanni_frame_pacing_custom_cli_supported || { echo 'ERROR=Android custom FPS Game Mode CLI is unavailable.'; return 1; }
  _hfpc_baseline=$(hanni_frame_pacing_custom_config_snapshot "$_hfpc_pkg") || { echo 'ERROR=Game Mode config snapshot failed.'; return 1; }
  hanni_frame_pacing_custom_config_empty "$_hfpc_baseline" || {
    echo 'ERROR=Game already has an intervention config. Hanni will not overwrite or reset a pre-existing Game Mode configuration.'
    return 1
  }
  _hfpc_safe=$(printf '%s' "$_hfpc_pkg" | tr '.' '_')
  _hfpc_base="$DATA_DIR/frame_pacing/$_hfpc_safe"
  for _hfpc_file in "$_hfpc_base.state" "$_hfpc_base.config" "$_hfpc_base.applied.config" "$_hfpc_base.pending"; do
    [ ! -e "$_hfpc_file" ] || { echo 'ERROR=Unresolved custom Frame Pacing journal exists; restore it first.'; return 1; }
  done
  printf 'API=%s\nMODE=%s\nBACKEND=cmd_game_custom\n' "$_hfpc_api" "$_hfpc_old" > "$_hfpc_base.state" || return 1
  printf '%s\n' "$_hfpc_baseline" > "$_hfpc_base.config" || { rm -f "$_hfpc_base.state"; return 1; }
  printf 'PACKAGE=%s\nFPS=%s\nBACKEND=cmd_game_custom\n' "$_hfpc_pkg" "$_hfpc_fps" > "$_hfpc_base.pending.tmp" || {
    rm -f "$_hfpc_base.pending.tmp" "$_hfpc_base.state" "$_hfpc_base.config"
    echo 'ERROR=Could not create Custom Game Mode recovery marker; no FPS override was written.'
    return 1
  }
  mv "$_hfpc_base.pending.tmp" "$_hfpc_base.pending" || {
    rm -f "$_hfpc_base.pending.tmp" "$_hfpc_base.pending" "$_hfpc_base.state" "$_hfpc_base.config"
    echo 'ERROR=Could not commit Custom Game Mode recovery marker; no FPS override was written.'
    return 1
  }
  cmd game set --fps "$_hfpc_fps" "$_hfpc_pkg" >/dev/null 2>&1 || {
    hanni_frame_pacing_custom_restore_transaction "$_hfpc_pkg" || echo 'WARNING=Custom Game Mode rollback incomplete; journal retained.'
    echo 'ERROR=ROM rejected cmd game set --fps; rollback attempted.'
    return 1
  }
  _hfpc_mode_info=$(hanni_frame_pacing_mode_info "$_hfpc_pkg" 2>/dev/null) || _hfpc_mode_info=
  _hfpc_mode=$(printf '%s\n' "$_hfpc_mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
  _hfpc_applied=$(hanni_frame_pacing_custom_config_snapshot "$_hfpc_pkg") || _hfpc_applied=
  if [ "$_hfpc_mode" != custom ] || ! hanni_frame_pacing_custom_config_has_fps "$_hfpc_applied" "$_hfpc_fps"; then
    hanni_frame_pacing_custom_restore_transaction "$_hfpc_pkg" || echo 'WARNING=Custom Game Mode rollback incomplete; journal retained.'
    echo 'ERROR=Custom FPS intervention was not confirmed by GameManagerService read-back.'
    return 1
  fi
  printf '%s\n' "$_hfpc_applied" > "$_hfpc_base.applied.config" || {
    hanni_frame_pacing_custom_restore_transaction "$_hfpc_pkg" || echo 'WARNING=Custom Game Mode rollback incomplete; journal retained.'
    echo 'ERROR=Could not save the exact custom FPS read-back; rollback attempted.'
    return 1
  }
  printf 'PACKAGE=%s\nFPS=%s\nBACKEND=cmd_game_custom\n' "$_hfpc_pkg" "$_hfpc_fps" > "$DATA_DIR/frame_pacing/active.state.tmp" || {
    hanni_frame_pacing_custom_restore_transaction "$_hfpc_pkg" || echo 'WARNING=Custom Game Mode rollback incomplete; journal retained.'
    return 1
  }
  mv "$DATA_DIR/frame_pacing/active.state.tmp" "$DATA_DIR/frame_pacing/active.state" || {
    rm -f "$DATA_DIR/frame_pacing/active.state.tmp"
    hanni_frame_pacing_custom_restore_transaction "$_hfpc_pkg" || echo 'WARNING=Custom Game Mode rollback incomplete; journal retained.'
    return 1
  }
  rm -f "$_hfpc_base.pending" "$_hfpc_base.pending.tmp"
  echo 'HANNI_FRAME_PACING_APPLIED=1'
  echo 'HANNI_FRAME_PACING_BACKEND=cmd_game_custom'
  echo "HANNI_FRAME_PACING_PACKAGE=$_hfpc_pkg"
  echo "HANNI_FRAME_PACING_FPS=$_hfpc_fps"
  echo 'HANNI_FRAME_PACING_MODE=custom'
  echo 'HANNI_FRAME_PACING_EFFECTIVE_FPS=unverified'
  echo 'HANNI_FRAME_PACING_NOTE=GameManagerService accepted and read back the Custom Game Mode FPS override. This confirms configuration only, not actual in-game FPS or frametime.'
  return 0
}

# This is a read-only verification. It does not restore or overwrite an
# externally changed DeviceConfig value.
hanni_frame_pacing_verify_active() {
  state_dir="$DATA_DIR/frame_pacing"
  active_file="$state_dir/active.state"
  [ -f "$active_file" ] || { echo 'APPLIED_VERIFIED=0'; echo 'VERIFY_REASON=no_active_journal'; return 0; }
  pkg=$(sed -n '1s/^PACKAGE=//p' "$active_file" 2>/dev/null)
  fps=$(sed -n '2s/^FPS=//p' "$active_file" 2>/dev/null)
  hanni_frame_pacing_valid_package "$pkg" || { echo 'APPLIED_VERIFIED=unknown'; echo 'VERIFY_REASON=invalid_active_package'; return 0; }
  safe_pkg=$(printf '%s' "$pkg" | tr '.' '_')
  backend=$(sed -n '3s/^BACKEND=//p' "$active_file" 2>/dev/null)
  original_file="$state_dir/$safe_pkg.overlay"
  applied_file="$state_dir/$safe_pkg.applied.overlay"
  mode_file="$state_dir/$safe_pkg.state"
  if [ "$backend" = cmd_game_custom ]; then
    [ -f "$state_dir/$safe_pkg.config" ] && [ -f "$state_dir/$safe_pkg.applied.config" ] || {
      echo 'APPLIED_VERIFIED=unknown'; echo 'VERIFY_REASON=incomplete_custom_recovery_journal'; return 0;
    }
    mode_info=$(hanni_frame_pacing_mode_info "$pkg" 2>/dev/null) || {
      echo 'APPLIED_VERIFIED=unknown'; echo 'VERIFY_REASON=game_mode_readback_unavailable'; return 0;
    }
    current_mode=$(printf '%s\n' "$mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
    current_config=$(hanni_frame_pacing_custom_config_snapshot "$pkg") || {
      echo 'APPLIED_VERIFIED=unknown'; echo 'VERIFY_REASON=custom_config_readback_unavailable'; return 0;
    }
    applied_config=$(cat "$state_dir/$safe_pkg.applied.config" 2>/dev/null)
    if [ "$current_config" = "$applied_config" ] && [ "$current_mode" = custom ]; then
      echo 'APPLIED_VERIFIED=1'; echo 'VERIFY_REASON=custom_fps_config_and_mode_match'
    else
      echo 'APPLIED_VERIFIED=0'; echo 'VERIFY_REASON=custom_fps_config_or_mode_changed_externally'
    fi
    echo "VERIFY_PACKAGE=$pkg"; echo "VERIFY_FPS=$fps"; echo "VERIFY_CURRENT_MODE=$current_mode"
    return 0
  fi
  [ -f "$original_file" ] && [ -f "$applied_file" ] && [ -f "$mode_file" ] || {
    echo 'APPLIED_VERIFIED=unknown'; echo 'VERIFY_REASON=incomplete_recovery_journal'; return 0;
  }
  command -v device_config >/dev/null 2>&1 || { echo 'APPLIED_VERIFIED=unknown'; echo 'VERIFY_REASON=device_config_unavailable'; return 0; }
  mode_info=$(hanni_frame_pacing_mode_info "$pkg" 2>/dev/null) || {
    echo 'APPLIED_VERIFIED=unknown'; echo 'VERIFY_REASON=game_mode_readback_unavailable'; return 0;
  }
  current_mode=$(printf '%s\n' "$mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
  current_overlay=$(device_config get game_overlay "$pkg" 2>/dev/null)
  original=$(cat "$original_file" 2>/dev/null)
  applied=$(cat "$applied_file" 2>/dev/null)
  old_mode=$(sed -n '2s/^MODE=//p' "$mode_file" 2>/dev/null)
  if [ "$current_overlay" = "$applied" ] && [ "$current_mode" = performance ]; then
    echo 'APPLIED_VERIFIED=1'
    echo 'VERIFY_REASON=overlay_and_performance_mode_match'
  elif [ "$current_overlay" = "$original" ] && [ "$current_mode" = "$old_mode" ]; then
    echo 'APPLIED_VERIFIED=0'
    echo 'VERIFY_REASON=original_state_is_current_journal_remains'
  else
    echo 'APPLIED_VERIFIED=0'
    echo 'VERIFY_REASON=external_or_partial_state_change_preserved'
  fi
  echo "VERIFY_PACKAGE=$pkg"
  echo "VERIFY_FPS=$fps"
  echo "VERIFY_CURRENT_MODE=$current_mode"
}

hanni_frame_pacing_audit() {
  audit_pkg=${1:-}
  # Reuse the last explicitly audited target for generic status/report refreshes;
  # never guess that the Manager's foreground host is the selected game.
  if [ -z "$audit_pkg" ]; then
    audit_pkg=$(sed -n '4s/^PACKAGE=//p' "$DATA_DIR/frame_pacing/compat.state" 2>/dev/null)
    [ -n "$audit_pkg" ] || audit_pkg=$(sed -n '1s/^PACKAGE=//p' "$DATA_DIR/frame_pacing/active.state" 2>/dev/null)
  fi
  if [ -n "$audit_pkg" ] && ! hanni_frame_pacing_valid_package "$audit_pkg"; then
    echo 'ERROR=Invalid package name; no settings were changed.'
    return 2
  fi
  api=$(getprop ro.build.version.sdk 2>/dev/null)
  android=$(getprop ro.build.version.release 2>/dev/null)
  max_refresh=$(hanni_display_max_refresh)
  game_cmd=0; game_help=''; custom_cli=0
  if command -v cmd >/dev/null 2>&1; then
    game_help=$(cmd game help 2>&1)
    if printf '%s\n' "$game_help" | grep -qi 'mode' && printf '%s\n' "$game_help" | grep -qi 'list-modes'; then game_cmd=1; fi
    if hanni_frame_pacing_custom_cli_supported; then custom_cli=1; fi
  fi
  device_config_cmd=0; command -v device_config >/dev/null 2>&1 && device_config_cmd=1
  supported=0; reason=''; status=unsupported_runtime
  package_modes=unknown; package_current=unknown; package_performance=unknown; package_custom=0; package_backend=none
  case "$api" in
    ''|*[!0-9]*) reason='Android API tidak dapat dibaca dari ROM.' ;;
    *)
      if [ "$api" -lt 33 ] 2>/dev/null; then
        reason='Intervensi FPS native memerlukan Android 13 / API 33 atau lebih baru.'
      elif [ "$game_cmd" = 1 ] && { [ "$device_config_cmd" = 1 ] || [ "$custom_cli" = 1 ]; }; then
        supported=1
        reason='GameManagerService tersedia. Backend FPS akan dipilih berdasarkan kemampuan paket dan perintah ROM.'
      else
        reason='Android API cukup, tetapi GameManagerService Game Mode shell atau device_config tidak diekspos ROM ini.'
      fi ;;
  esac
  if [ "$supported" = 1 ]; then
    load_config
    if hanni_go_native_conflict_active || [ -f "$HANNI_GO_GAME_MODE_STATE" ]; then
      status=native_conflict
      supported=0
      reason='Native Game Mode tersedia, tetapi HanniGO atau engine FPS/frame-pacing lain sedang memiliki sesi. Hanni tidak akan menimpa pengelola tersebut.'
    else
      status=native_android_supported
    fi
  fi
  if [ "$supported" = 1 ] && [ -n "$audit_pkg" ]; then
    mode_info=$(hanni_frame_pacing_mode_info "$audit_pkg" 2>/dev/null) || mode_info=
    if [ -z "$mode_info" ]; then
      status=package_modes_unavailable
      package_performance=unknown
      reason="Mode GameManagerService untuk $audit_pkg tidak dapat dibaca dengan format yang tervalidasi. Tidak ada perubahan yang dilakukan."
    else
      package_current=$(printf '%s\n' "$mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
      package_modes=$(printf '%s\n' "$mode_info" | sed -n 's/^AVAILABLE_MODES=//p' | head -n 1)
      if hanni_frame_pacing_mode_available "$package_modes" performance && [ "$device_config_cmd" = 1 ]; then
        package_performance=1
        package_backend=device_config_game_overlay
        reason="$audit_pkg menyediakan Performance Mode. FPS masih harus diterima oleh game/ROM dan efektivitasnya belum diukur."
      elif hanni_frame_pacing_mode_available "$package_modes" custom && [ "$custom_cli" = 1 ]; then
        package_performance=0
        custom_baseline=$(hanni_frame_pacing_custom_config_snapshot "$audit_pkg" 2>/dev/null) || custom_baseline=
        if [ -n "$custom_baseline" ] && hanni_frame_pacing_custom_config_empty "$custom_baseline"; then
          package_custom=1
          package_backend=cmd_game_custom
          status=native_android_supported
          reason="$audit_pkg tidak menyediakan Performance Mode, tetapi Android Custom Game Mode FPS CLI tersedia dan tidak ada intervensi konfigurasi sebelumnya. Hanni dapat menerapkan FPS cap dengan jurnal pemulihan."
        else
          package_custom=0
          status=custom_config_owned
          reason="$audit_pkg menyediakan Custom Mode, tetapi sudah memiliki intervensi Game Mode. Hanni tidak akan menimpa konfigurasi tersebut."
        fi
      else
        status=unsupported_package_mode
        package_performance=0
        reason="$audit_pkg hanya menyediakan mode [$package_modes]. Tidak ada backend FPS yang kompatibel dan dapat dipulihkan untuk paket ini."
      fi
    fi
  elif [ "$supported" = 1 ]; then
    reason='Interface native terdeteksi. Pilih paket game dari Smart Game Mode lalu audit dukungan mode paket tersebut.'
  fi
  verify_output=$(hanni_frame_pacing_verify_active 2>/dev/null)
  verified=$(printf '%s\n' "$verify_output" | sed -n 's/^APPLIED_VERIFIED=//p' | head -n 1)
  verify_pkg=$(printf '%s\n' "$verify_output" | sed -n 's/^VERIFY_PACKAGE=//p' | head -n 1)
  [ -n "$verified" ] || verified=unknown
  mkdir -p "$DATA_DIR/frame_pacing" 2>/dev/null || :
  cache_tmp="$DATA_DIR/frame_pacing/compat.state.tmp"
  {
    printf 'STATUS=%s\n' "$status"
    printf 'REFRESH=%s\n' "$max_refresh"
    printf 'REASON=%s\n' "$reason"
    printf 'PACKAGE=%s\n' "$audit_pkg"
    printf 'CURRENT_MODE=%s\n' "$package_current"
    printf 'AVAILABLE_MODES=%s\n' "$package_modes"
    printf 'PERFORMANCE_SUPPORTED=%s\n' "$package_performance"
    printf 'VERIFY_PACKAGE=%s\n' "$verify_pkg"
    printf 'APPLIED_VERIFIED=%s\n' "$verified"
    printf 'CUSTOM_FPS_SUPPORTED=%s\n' "$package_custom"
    printf 'BACKEND=%s\n' "$package_backend"
  } > "$cache_tmp" 2>/dev/null && mv "$cache_tmp" "$DATA_DIR/frame_pacing/compat.state" 2>/dev/null || rm -f "$cache_tmp"
  echo 'HANNI_FRAME_PACING_SOURCE=android_native_gamemode_surfaceflinger'
  echo "HANNI_FRAME_PACING_API_CURRENT=${api:-unknown}"
  echo "HANNI_FRAME_PACING_ANDROID_CURRENT=${android:-unknown}"
  echo "HANNI_FRAME_PACING_MAX_REFRESH=${max_refresh:-unknown}"
  echo "HANNI_FRAME_PACING_GAME_CMD=$game_cmd"
  echo "HANNI_FRAME_PACING_DEVICE_CONFIG=$device_config_cmd"
  echo "HANNI_FRAME_PACING_AUDIT_PACKAGE=${audit_pkg:-none}"
  echo "HANNI_FRAME_PACING_CURRENT_MODE=$package_current"
  echo "HANNI_FRAME_PACING_AVAILABLE_MODES=$package_modes"
  echo "HANNI_FRAME_PACING_PACKAGE_PERFORMANCE_SUPPORTED=$package_performance"
  echo "HANNI_FRAME_PACING_CUSTOM_FPS_SUPPORTED=$package_custom"
  echo "HANNI_FRAME_PACING_BACKEND=$package_backend"
  echo "HANNI_FRAME_PACING_STATUS=$status"
  echo "HANNI_FRAME_PACING_REASON=$reason"
  echo 'HANNI_FRAME_PACING_EFFECTIVE_FPS=not_measured'
  printf '%s\n' "$verify_output" | sed 's/^/HANNI_FRAME_PACING_/'
  hanni_frame_pacing_quick_status | grep -E '^HANNI_FRAME_PACING_(APPLIED|JOURNAL_PRESENT|PACKAGE|FPS|APPLIED_VERIFIED)='
}

hanni_frame_pacing_foreground_package() {
  raw=$(dumpsys activity activities 2>/dev/null | grep -E 'mResumedActivity|topResumedActivity' | tail -n 1)
  printf '%s\n' "$raw" | sed -n -E 's/.*u[0-9]+[[:space:]]+([A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*)\/.*/\1/p'
}

hanni_frame_pacing_supported_fps() {
  max=$(hanni_display_max_refresh)
  # Android's documented Game Mode FPS throttling values are 30/40/45/60/90/120.
  # Offer only documented values that divide the detected display cadence exactly.
  case "$max" in
    60) echo '60 30' ;;
    90) echo '90 45 30' ;;
    120) echo '120 60 40 30' ;;
    240) echo '120 60 40 30' ;;
    *) echo '' ;;
  esac
}

# Roll back an in-flight FPS change when any activation/read-back step fails.
# Keep the journal if restoring either the overlay or previous Game Mode fails.
hanni_frame_pacing_rollback_pending() {
  pkg=$1
  hanni_frame_pacing_valid_package "$pkg" || { echo 'Frame Pacing rollback rejected an invalid package name.'; return 1; }
  pending_backend=$(sed -n 's/^BACKEND=//p' "$DATA_DIR/frame_pacing/$(printf '%s' "$pkg" | tr '.' '_').pending" 2>/dev/null | head -n 1)
  if [ "$pending_backend" = cmd_game_custom ]; then
    hanni_frame_pacing_custom_restore_transaction "$pkg"
    return $?
  fi
  safe_pkg=$(printf '%s' "$pkg" | tr '.' '_')
  base="$DATA_DIR/frame_pacing/$safe_pkg"
  original=$(cat "$base.overlay" 2>/dev/null)
  marker="$base.pending"
  expected=$(sed -n 's/^EXPECTED=//p' "$marker" 2>/dev/null | head -n 1)
  current=$(device_config get game_overlay "$pkg" 2>/dev/null)
  case "$original" in ''|null|\(null\)) original_missing=1 ;; *) original_missing=0 ;; esac
  already_original=0
  if [ "$original_missing" = 0 ] && [ "$current" = "$original" ]; then
    already_original=1
  elif [ "$original_missing" = 1 ]; then
    case "$current" in ''|null|\(null\)) already_original=1 ;; esac
  fi
  if [ "$already_original" != 1 ]; then
    # Never overwrite a DeviceConfig value that differs from both the saved
    # original and Hanni's exact expected transaction value.
    [ -n "$expected" ] && [ "$current" = "$expected" ] || {
      echo "Frame Pacing rollback preserved external overlay for $pkg; recovery journal retained."
      return 1
    }
    if [ "$original_missing" = 0 ]; then
      device_config put game_overlay "$pkg" "$original" >/dev/null 2>&1 || return 1
      [ "$(device_config get game_overlay "$pkg" 2>/dev/null)" = "$original" ] || return 1
    else
      device_config delete game_overlay "$pkg" >/dev/null 2>&1 || :
      restored=$(device_config get game_overlay "$pkg" 2>/dev/null)
      case "$restored" in ''|null|\(null\)) ;; *) return 1 ;; esac
    fi
  fi
  old_mode=$(sed -n '2s/^MODE=//p' "$base.state" 2>/dev/null)
  case "$old_mode" in standard|performance|battery|custom) ;; *) echo "Frame Pacing saved mode is invalid for $pkg; journal retained."; return 1 ;; esac
  current_mode=$(cmd game list-modes "$pkg" 2>/dev/null | tr '[:upper:]' '[:lower:]' | sed -n -E 's/.*current mode:[[:space:]]*([a-z0-9_-]+).*/\1/p' | head -n 1)
  case "$current_mode" in
    performance)
      if [ "$old_mode" != performance ]; then
        case "$old_mode" in standard|battery|custom) ;; *) return 1 ;; esac
        cmd game mode "$old_mode" "$pkg" >/dev/null 2>&1 || return 1
        mode_after=$(cmd game list-modes "$pkg" 2>/dev/null | tr '[:upper:]' '[:lower:]')
        printf '%s\n' "$mode_after" | grep -Eq "current mode:[[:space:]]*$old_mode|current.*mode.*$old_mode" || return 1
      fi ;;
    standard|battery|custom)
      # The mode did not remain in Hanni's Performance state (or was changed externally).
      ;;
    *) echo "Frame Pacing rollback could not verify current Game Mode for $pkg; journal retained."; return 1 ;;
  esac
  rm -f "$base.state" "$base.overlay" "$base.applied.overlay" "$base.pending"
  return 0
}

# Recover an interrupted apply transaction after boot. A committed active journal
# is preserved even if the user/OEM later changes the overlay; restore then exact-checks it.
hanni_frame_pacing_recover_pending() {
  state_dir="$DATA_DIR/frame_pacing"
  [ -d "$state_dir" ] || return 0
  active_pkg=
  if [ -r "$state_dir/active.state" ]; then
    active_pkg=$(sed -n '1s/^PACKAGE=//p' "$state_dir/active.state" 2>/dev/null || :)
  fi
  recovered=0 preserved=0
  for marker in "$state_dir"/*.pending; do
    [ -f "$marker" ] || continue
    pkg=$(sed -n 's/^PACKAGE=//p' "$marker" 2>/dev/null | head -n 1)
    if ! hanni_frame_pacing_valid_package "$pkg"; then
      echo "FRAME_PACING_RECOVERY=invalid_marker_preserved:$marker"; preserved=$((preserved + 1)); continue
    fi
    safe_pkg=$(printf '%s' "$pkg" | tr '.' '_')
    pending_backend=$(sed -n 's/^BACKEND=//p' "$marker" 2>/dev/null | head -n 1)
    applied_file="$state_dir/$safe_pkg.applied.overlay"
    if [ "$pending_backend" = cmd_game_custom ] && [ "$active_pkg" = "$pkg" ] && [ -f "$state_dir/$safe_pkg.applied.config" ]; then
      rm -f "$marker"
      echo "FRAME_PACING_RECOVERY=committed_custom_kept:$pkg"
      continue
    fi
    if [ "$active_pkg" = "$pkg" ] && [ -f "$applied_file" ]; then
      # Commit was completed before the interruption. Keep current overlay even
      # if it has since changed; exact-match restore will protect the external edit.
      rm -f "$marker"
      echo "FRAME_PACING_RECOVERY=committed_kept:$pkg"
      continue
    fi
    if hanni_frame_pacing_rollback_pending "$pkg"; then
      echo "FRAME_PACING_RECOVERY=rolled_back:$pkg"
      recovered=$((recovered + 1))
    else
      echo "FRAME_PACING_RECOVERY=rollback_pending:$pkg"
      preserved=$((preserved + 1))
    fi
  done
  echo "FRAME_PACING_RECOVERY_ROLLED_BACK=$recovered"
  echo "FRAME_PACING_RECOVERY_PRESERVED=$preserved"
  [ "$preserved" -eq 0 ]
}

hanni_frame_pacing_apply() {
  pkg=${1:-$(hanni_frame_pacing_foreground_package)}
  fps=${2:-90}
  hanni_frame_pacing_valid_package "$pkg" || { echo 'ERROR=Foreground/game package could not be identified safely.'; return 2; }
  case "$fps" in 30|40|45|60|90|120) ;; *) echo "ERROR=FPS is outside Android's documented Game Mode FPS allowlist. Display choices: $(hanni_frame_pacing_supported_fps)."; return 2 ;; esac
  api=$(getprop ro.build.version.sdk 2>/dev/null)
  case "$api" in ''|*[!0-9]*) echo 'ERROR=Android API could not be read.'; return 2 ;; esac
  [ "$api" -ge 33 ] 2>/dev/null || { echo 'ERROR=Native Game Mode FPS intervention requires Android 13+ (API 33+).'; return 2; }
  max=$(hanni_display_max_refresh)
  if [ "$max" = unknown ]; then
    echo 'ERROR=Refresh rate is unknown on this ROM. Audit cannot verify a cadence divisor, so Hanni will not write an FPS override.'; return 2
  else
    if ! awk -v f="$fps" -v r="$max" 'BEGIN{exit !((r/f)>=1 && int((r/f)+0.000001)==(r/f))}'; then
      echo "ERROR=$fps FPS is not an integer cadence divisor of $max Hz. Choose: $(hanni_frame_pacing_supported_fps)"; return 2
    fi
  fi
  command -v cmd >/dev/null 2>&1 || { echo 'ERROR=GameManagerService shell is not exposed by this ROM.'; return 1; }
  game_help=$(cmd game help 2>&1)
  printf '%s\n' "$game_help" | grep -qi 'list-modes' || { echo 'ERROR=GameManagerService Game Mode commands are unavailable; no legacy SurfaceFlinger fallback is used.'; return 1; }
  custom_cli=0; hanni_frame_pacing_custom_cli_supported && custom_cli=1
  device_config_cmd=0; command -v device_config >/dev/null 2>&1 && device_config_cmd=1
  # Package-specific gate: a generic GameManagerService API does not mean that
  # this game advertises Performance. Refuse before creating journals or writing
  # DeviceConfig/Game Mode, especially for packages exposing standard/custom only.
  mode_info=$(hanni_frame_pacing_mode_info "$pkg" 2>/dev/null) || {
    echo "ERROR=Game modes for $pkg could not be read and validated. No overlay, mode, or recovery state was changed."
    echo 'HANNI_FRAME_PACING_STATUS=package_modes_unavailable'
    echo "HANNI_FRAME_PACING_PACKAGE=$pkg"
    echo 'HANNI_FRAME_PACING_DEVICE_SETTINGS_CHANGED=0'
    return 1
  }
  old_mode=$(printf '%s\n' "$mode_info" | sed -n 's/^CURRENT_MODE=//p' | head -n 1)
  available_modes=$(printf '%s\n' "$mode_info" | sed -n 's/^AVAILABLE_MODES=//p' | head -n 1)
  backend=device_config_game_overlay
  if hanni_frame_pacing_mode_available "$available_modes" performance && [ "$device_config_cmd" = 1 ]; then
    backend=device_config_game_overlay
  elif hanni_frame_pacing_mode_available "$available_modes" custom && [ "$custom_cli" = 1 ]; then
    custom_baseline=$(hanni_frame_pacing_custom_config_snapshot "$pkg" 2>/dev/null) || custom_baseline=
    if [ -z "$custom_baseline" ] || ! hanni_frame_pacing_custom_config_empty "$custom_baseline"; then
      echo "ERROR=Custom Game Mode for $pkg already has interventions or cannot be read. Hanni will not overwrite or reset existing settings."
      echo 'HANNI_FRAME_PACING_STATUS=custom_config_owned'
      echo "HANNI_FRAME_PACING_PACKAGE=$pkg"
      echo "HANNI_FRAME_PACING_AVAILABLE_MODES=$available_modes"
      echo 'HANNI_FRAME_PACING_DEVICE_SETTINGS_CHANGED=0'
      return 1
    fi
    backend=cmd_game_custom
  else
    echo "ERROR=No supported FPS backend for $pkg. Available modes: $available_modes. No settings were changed."
    echo 'HANNI_FRAME_PACING_STATUS=unsupported_package_mode'
    echo "HANNI_FRAME_PACING_PACKAGE=$pkg"
    echo "HANNI_FRAME_PACING_CURRENT_MODE=$old_mode"
    echo "HANNI_FRAME_PACING_AVAILABLE_MODES=$available_modes"
    echo 'HANNI_FRAME_PACING_DEVICE_SETTINGS_CHANGED=0'
    return 1
  fi
  mkdir -p "$DATA_DIR/frame_pacing" 2>/dev/null || return 1
  # Resolve any interrupted transaction before beginning another one. Never
  # layer a new override over recovery data that could still belong to Hanni.
  hanni_frame_pacing_recover_pending >/dev/null 2>&1 || {
    echo 'ERROR=An interrupted Frame Pacing transaction still needs recovery; no new FPS override was written.'
    return 1
  }
  active_file="$DATA_DIR/frame_pacing/active.state"
  active_pkg=
  if [ -r "$active_file" ]; then
    active_pkg=$(sed -n '1s/^PACKAGE=//p' "$active_file" 2>/dev/null || :)
  fi
  if [ -n "$active_pkg" ]; then
    echo "ERROR=Frame Pacing is already active for $active_pkg. Press Pulihkan before applying another target so the previous game mode and overlay are restored safely."; return 1
  fi
  load_config
  _hgo_owner_pkg=$(sed -n 's/^PACKAGE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)
  if [ "$_hgo_owner_pkg" = "$pkg" ]; then
    echo 'ERROR=HanniGO currently owns Android Game Mode for this package. End the game session and allow HanniGO to restore it before applying a separate FPS overlay.'
    return 1
  fi
  if hanni_go_native_conflict_active; then
    echo 'ERROR=A native/third-party FPS engine has a live session or recovery seal. Restore that active engine before using Android Game Mode; a stale legacy config flag alone is not treated as active.'; return 1
  fi
  safe_pkg=$(printf '%s' "$pkg" | tr '.' '_')
  bak="$DATA_DIR/frame_pacing/$safe_pkg.state"
  overlay="$DATA_DIR/frame_pacing/$safe_pkg.overlay"
  applied_overlay="$DATA_DIR/frame_pacing/$safe_pkg.applied.overlay"
  if [ -e "$bak" ] || [ -e "$overlay" ] || [ -e "$applied_overlay" ]; then
    echo "ERROR=Unresolved Frame Pacing recovery data exists for $pkg; restore/audit it before applying a new target. Existing values were not overwritten."
    return 1
  fi
  case "$old_mode" in standard|performance|battery|custom) ;; *) echo 'ERROR=Current Game Mode was not validated; no changes were made.'; return 1 ;; esac
  if [ "$backend" = cmd_game_custom ]; then
    hanni_frame_pacing_apply_custom "$pkg" "$fps" "$api" "$old_mode"
    return $?
  fi
  [ "$device_config_cmd" = 1 ] || { echo 'ERROR=device_config is unavailable for the Performance-mode backend.'; return 1; }
  existing=$(device_config get game_overlay "$pkg" 2>/dev/null)
  printf 'API=%s\nMODE=%s\n' "$api" "$old_mode" > "$bak" 2>/dev/null || return 1
  printf '%s\n' "$existing" > "$overlay" 2>/dev/null || { rm -f "$bak"; return 1; }
  # Android device_config commonly prints the literal string "null" for a missing key.
  # It is not a valid overlay segment and must never be prepended to the new config.
  case "$existing" in ''|null|\(null\)) existing= ;; esac

  # Update only mode=2 (Performance). Battery mode and any vendor options remain byte-for-byte.
  rebuilt=''; mode2_found=0
  oldIFS=$IFS
  case "$-" in *f*) hb_was_noglob=1 ;; *) hb_was_noglob=0; set -f ;; esac
  IFS=':'; set -- $existing; IFS=$oldIFS
  [ "$hb_was_noglob" = 1 ] || set +f
  for seg in "$@"; do
    case "$seg" in
      mode=2,*|mode=2)
        seg=$(printf '%s' "$seg" | sed -E 's/(^|,)fps=[^,]*//g;s/,,/,/g;s/,$//')
        seg="${seg}${seg:+,}fps=$fps"; mode2_found=1 ;;
    esac
    [ -n "$seg" ] || continue
    [ -n "$rebuilt" ] && rebuilt="$rebuilt:$seg" || rebuilt=$seg
  done
  [ "$mode2_found" = 1 ] || rebuilt="${rebuilt}${rebuilt:+:}mode=2,fps=$fps"
  # Persist both the package and exact intended overlay before the first write.
  # Recovery can therefore distinguish Hanni's partial write from a later external edit.
  pending="$DATA_DIR/frame_pacing/$safe_pkg.pending"
  printf 'PACKAGE=%s\nEXPECTED=%s\nFPS=%s\n' "$pkg" "$rebuilt" "$fps" > "$pending.tmp" 2>/dev/null || {
    echo 'ERROR=Could not create Frame Pacing recovery marker; no FPS override was written.'; return 1;
  }
  mv "$pending.tmp" "$pending" 2>/dev/null || {
    rm -f "$pending.tmp"; echo 'ERROR=Could not commit Frame Pacing recovery marker; no FPS override was written.'; return 1;
  }
  device_config put game_overlay "$pkg" "$rebuilt" >/dev/null 2>&1 || {
    hanni_frame_pacing_rollback_pending "$pkg" || echo 'WARNING=Overlay rollback was not confirmed; recovery journal retained.'
    echo 'ERROR=ROM rejected the native game_overlay FPS config.'; return 1
  }
  readback=$(device_config get game_overlay "$pkg" 2>/dev/null)
  [ "$readback" = "$rebuilt" ] || {
    hanni_frame_pacing_rollback_pending "$pkg" || echo 'WARNING=Overlay rollback was not confirmed; recovery journal retained.'
    echo 'ERROR=game_overlay read-back did not match the requested value; recovery attempted.'; return 1
  }
  printf '%s\n' "$readback" > "$applied_overlay" 2>/dev/null || {
    hanni_frame_pacing_rollback_pending "$pkg" || echo 'WARNING=Overlay rollback was not confirmed; recovery journal retained.'
    echo 'ERROR=Could not save the exact applied overlay; original overlay restored where possible.'; return 1
  }

  # A config is only an intervention template. Select Performance mode to activate it.
  cmd game mode performance "$pkg" >/dev/null 2>&1 || {
    hanni_frame_pacing_rollback_pending "$pkg" || echo 'WARNING=Automatic rollback incomplete; recovery journal retained for retry.'
    echo 'ERROR=FPS config was rolled back because this ROM/game rejected Performance Game Mode activation.'; return 1
  }
  mode_readback=$(cmd game list-modes "$pkg" 2>/dev/null | tr '[:upper:]' '[:lower:]')
  printf '%s\n' "$mode_readback" | grep -Eq 'current mode:[[:space:]]*performance|current.*mode.*performance' || {
    hanni_frame_pacing_rollback_pending "$pkg" || echo 'WARNING=Automatic rollback incomplete; recovery journal retained for retry.'
    echo 'ERROR=Performance Game Mode activation was not confirmed; the overlay was rolled back.'; return 1
  }
  printf 'PACKAGE=%s\nFPS=%s\nBACKEND=device_config_game_overlay\n' "$pkg" "$fps" > "$DATA_DIR/frame_pacing/active.state.tmp" 2>/dev/null || {
    hanni_frame_pacing_rollback_pending "$pkg" || echo 'WARNING=Automatic rollback incomplete; recovery journal retained for retry.'
    echo 'ERROR=Active-state journal could not be stored; rollback attempted.'; return 1
  }
  mv "$DATA_DIR/frame_pacing/active.state.tmp" "$DATA_DIR/frame_pacing/active.state" 2>/dev/null || {
    rm -f "$DATA_DIR/frame_pacing/active.state.tmp"
    hanni_frame_pacing_rollback_pending "$pkg" || echo 'WARNING=Automatic rollback incomplete; recovery journal retained for retry.'
    echo 'ERROR=Active-state journal could not be committed; rollback attempted.'; return 1
  }
  # The active marker is the commit record; only now may the pending marker go away.
  rm -f "$pending" "$pending.tmp"
  # A previous audit result must never be reused as verification of this transaction.
  compat_file="$DATA_DIR/frame_pacing/compat.state"
  if [ -f "$compat_file" ]; then
    { sed -n '1,7p' "$compat_file"; printf 'VERIFY_PACKAGE=\nAPPLIED_VERIFIED=unknown\n'; } > "$compat_file.tmp" 2>/dev/null && mv "$compat_file.tmp" "$compat_file" 2>/dev/null || rm -f "$compat_file.tmp"
  fi
  echo 'HANNI_FRAME_PACING_APPLIED=1'
  echo 'HANNI_FRAME_PACING_BACKEND=device_config_game_overlay'
  echo "HANNI_FRAME_PACING_PACKAGE=$pkg"
  echo "HANNI_FRAME_PACING_FPS=$fps"
  echo 'HANNI_FRAME_PACING_MODE=performance_mode_selected'
  echo 'HANNI_FRAME_PACING_EFFECTIVE_FPS=unverified'
  echo "HANNI_FRAME_PACING_NOTE=Android accepted and read back the game_overlay setting and Performance mode. This confirms configuration only, not achieved FPS; a game can override or opt out of platform interventions. Verify real frame rate and frame time in the game."
}

hanni_frame_pacing_restore() {
  active_file="$DATA_DIR/frame_pacing/active.state"
  pkg=${1:-$(sed -n '1s/^PACKAGE=//p' "$active_file" 2>/dev/null)}
  [ -n "$pkg" ] || pkg=$(hanni_frame_pacing_foreground_package)
  hanni_frame_pacing_valid_package "$pkg" || { echo 'ERROR=Package could not be identified safely.'; return 2; }
  safe_pkg=$(printf '%s' "$pkg" | tr '.' '_')
  bak="$DATA_DIR/frame_pacing/$safe_pkg.state"
  overlay="$DATA_DIR/frame_pacing/$safe_pkg.overlay"
  applied_overlay="$DATA_DIR/frame_pacing/$safe_pkg.applied.overlay"
  active_backend=$(sed -n '3s/^BACKEND=//p' "$active_file" 2>/dev/null)
  if [ "$active_backend" = cmd_game_custom ]; then
    hanni_frame_pacing_custom_restore_transaction "$pkg"
    return $?
  fi
  [ -f "$bak" ] && [ -f "$overlay" ] && [ -f "$applied_overlay" ] || { echo "ERROR=Hanni frame-pacing recovery data is incomplete for $pkg; nothing was changed."; return 1; }
  old_mode=$(sed -n '2s/^MODE=//p' "$bak" 2>/dev/null)
  current_mode=$(cmd game list-modes "$pkg" 2>/dev/null | tr '[:upper:]' '[:lower:]' | sed -n -E 's/.*current mode:[[:space:]]*([a-z0-9_-]+).*/\1/p' | head -n 1)
  original=$(cat "$overlay" 2>/dev/null)
  applied=$(cat "$applied_overlay" 2>/dev/null)
  current=$(device_config get game_overlay "$pkg" 2>/dev/null)
  case "$original" in ''|null|\(null\)) original_missing=1 ;; *) original_missing=0 ;; esac
  overlay_already_restored=0
  if [ "$original_missing" = 0 ] && [ "$current" = "$original" ]; then
    overlay_already_restored=1
  elif [ "$original_missing" = 1 ]; then
    case "$current" in ''|null|\(null\)) overlay_already_restored=1 ;; esac
  fi
  if [ "$overlay_already_restored" != 1 ]; then
    [ "$current" = "$applied" ] || { echo 'ERROR=game_overlay changed outside HanniBomb; external value is preserved and recovery data retained.'; return 1; }
    if [ "$original_missing" = 0 ]; then
      device_config put game_overlay "$pkg" "$original" >/dev/null 2>&1 || { echo 'ERROR=Could not restore the original native overlay; recovery data retained.'; return 1; }
      [ "$(device_config get game_overlay "$pkg" 2>/dev/null)" = "$original" ] || { echo 'ERROR=Original overlay read-back failed; recovery data retained.'; return 1; }
    else
      device_config delete game_overlay "$pkg" >/dev/null 2>&1 || :
      restored=$(device_config get game_overlay "$pkg" 2>/dev/null)
      case "$restored" in ''|null|\(null\)) ;; *) echo 'ERROR=Overlay deletion was not confirmed; recovery data retained.'; return 1 ;; esac
    fi
  fi
  # Restore only if Hanni still owns Performance. Unknown mode output is not
  # evidence that it is safe to discard the recovery journal.
  case "$current_mode" in standard|performance|battery|custom) ;; *)
    echo 'ERROR=Current Game Mode could not be verified; recovery data retained.'; return 1 ;;
  esac
  # Verify the old mode; retain the journal on failure so a later retry can finish.
  if [ "$current_mode" = performance ] && [ "$old_mode" != performance ]; then
    case "$old_mode" in standard|battery|custom) ;; *) echo 'ERROR=Saved Game Mode is invalid; recovery data retained.'; return 1 ;; esac
    cmd game mode "$old_mode" "$pkg" >/dev/null 2>&1 || { echo 'ERROR=Could not restore the previous Game Mode; recovery data retained.'; return 1; }
    mode_after=$(cmd game list-modes "$pkg" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    printf '%s\n' "$mode_after" | grep -Eq "current mode:[[:space:]]*$old_mode|current.*mode.*$old_mode" || {
      echo "ERROR=Previous Game Mode read-back did not confirm $old_mode; recovery data retained."; return 1;
    }
  fi
  rm -f "$bak" "$overlay" "$applied_overlay" "$DATA_DIR/frame_pacing/$safe_pkg.pending"
  active_pkg=$(sed -n '1s/^PACKAGE=//p' "$active_file" 2>/dev/null)
  [ "$active_pkg" != "$pkg" ] || rm -f "$active_file"
  echo 'HANNI_FRAME_PACING_RESTORED=1'
  echo "HANNI_FRAME_PACING_PACKAGE=$pkg"
  echo "HANNI_FRAME_PACING_MODE_RESTORED=${old_mode:-unknown}"
}


touch_sys_root() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SYS_ROOT:-}" ]; then
    printf '%s\n' "$HB_SYS_ROOT"
  else
    printf '/sys\n'
  fi
}
touch_dev_root() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_DEV_ROOT:-}" ]; then
    printf '%s\n' "$HB_DEV_ROOT"
  else
    printf '/dev\n'
  fi
}

touch_bitmap_has_bit() {
  bitmap_file=$1 bitmap_bit=$2
  [ -r "$bitmap_file" ] || return 1
  awk -v bit="$bitmap_bit" '
    function hv(c, p) { p=index("0123456789abcdef", c); return p ? p-1 : -1 }
    { gsub(/[ ,\t\r]/, ""); bits=bits tolower($0) }
    END {
      if (bits !~ /^[0-9a-f]+$/) exit 1
      nibble=int(bit/4); charpos=length(bits)-nibble
      if (charpos < 1) exit 1
      value=hv(substr(bits,charpos,1)); offset=bit%4
      if (value < 0) exit 1
      exit (int(value/(2^offset))%2)==1 ? 0 : 1
    }
  ' "$bitmap_file" 2>/dev/null
}

# Resolve the event device through sysfs links. Never infer eventN=inputN:
# Linux input numbering is dynamic, and a wrong association could write to
# the pen or another device's Runtime-PM node.
touch_input_event_node() {
  touch_input_dir=$1
  touch_input_real=$(readlink -f "$touch_input_dir" 2>/dev/null) || return 1
  [ -n "$touch_input_real" ] || return 1
  touch_sys=$(touch_sys_root)
  touch_dev=$(touch_dev_root)
  for touch_event_dir in "$touch_sys"/class/input/event*; do
    [ -e "$touch_event_dir/device" ] || continue
    touch_event_input=$(readlink -f "$touch_event_dir/device" 2>/dev/null) || continue
    [ -n "$touch_event_input" ] && [ "$touch_event_input" = "$touch_input_real" ] || continue
    touch_event_name=${touch_event_dir##*/}
    touch_event_node="$touch_dev/input/$touch_event_name"
    [ -r "$touch_event_node" ] || continue
    printf '%s\n' "$touch_event_node"
    return 0
  done
  return 1
}

touch_getevent_has_multitouch() {
  touch_event_node=$1
  command -v getevent >/dev/null 2>&1 || return 1
  touch_event_report=$(getevent -lp "$touch_event_node" 2>/dev/null) || return 1
  [ -n "$touch_event_report" ] || return 1
  printf '%s\n' "$touch_event_report" | grep -Eq '(^|[[:space:]])BTN_TOUCH([[:space:]]|$)' || return 1
  printf '%s\n' "$touch_event_report" | grep -Eq '(^|[[:space:]])ABS_MT_POSITION_X([[:space:]]|:)' || return 1
  printf '%s\n' "$touch_event_report" | grep -Eq '(^|[[:space:]])ABS_MT_POSITION_Y([[:space:]]|:)' || return 1
  return 0
}

touch_input_has_multitouch() {
  touch_input_dir=$1
  touch_cap_abs="$touch_input_dir/device/capabilities/abs"
  [ -r "$touch_cap_abs" ] || touch_cap_abs="$touch_input_dir/capabilities/abs"
  touch_cap_key="$touch_input_dir/device/capabilities/key"
  [ -r "$touch_cap_key" ] || touch_cap_key="$touch_input_dir/capabilities/key"

  # Prefer kernel-exported bitmaps. Some vendor kernels expose empty bitmap
  # files even though EVIOCGBIT reports the real capabilities; use getevent
  # only as a fallback for that case.
  if touch_bitmap_has_bit "$touch_cap_abs" 53 &&
     touch_bitmap_has_bit "$touch_cap_abs" 54 &&
     touch_bitmap_has_bit "$touch_cap_key" 330; then
    return 0
  fi

  touch_event_node=$(touch_input_event_node "$touch_input_dir" 2>/dev/null) || return 1
  touch_getevent_has_multitouch "$touch_event_node"
}

touch_runtime_candidates() {
  touch_sys=$(touch_sys_root)
  # A candidate must advertise multitouch X/Y and BTN_TOUCH. Sysfs bitmaps
  # are preferred; getevent is a fallback mapped through the exact sysfs link.
  for input_dir in "$touch_sys"/class/input/input*; do
    [ -d "$input_dir" ] || continue
    input_name=$(cat "$input_dir/name" 2>/dev/null)
    [ -n "$input_name" ] || continue
    touch_input_has_multitouch "$input_dir" || continue
    touch_path="$input_dir/device/power/control"
    [ -r "$touch_path" ] && [ -w "$touch_path" ] || continue
    printf '%s\n' "$touch_path"
  done | awk '!seen[$0]++'
}

touch_runtime_node() {
  touch_runtime_candidates | sed -n '1p'
}

touch_runtime_name() {
  touch_node=$(touch_runtime_node 2>/dev/null)
  case "$touch_node" in
    */class/input/input*/device/power/control)
      touch_input_dir=${touch_node%/device/power/control}
      cat "$touch_input_dir/name" 2>/dev/null || echo "Touchscreen controller" ;;
    *) echo "Touchscreen controller" ;;
  esac
}

touch_path_is_allowed() {
  touch_path=$1
  touch_sys=$(touch_sys_root)
  case "$touch_path" in
    "$touch_sys"/class/input/input*/device/power/control)
      touch_rest=${touch_path#"$touch_sys"/class/input/input}
      touch_id=${touch_rest%%/*}
      case "$touch_id" in ''|*[!0-9]*) return 1 ;; esac
      [ "$touch_path" = "$touch_sys/class/input/input$touch_id/device/power/control" ] || return 1

      # Final defense: the canonical path must currently resolve to a
      # readable/writable Runtime-PM node. This keeps nonexistent journal
      # paths and fabricated input IDs out of every write sink.
      [ -e "$touch_path" ] || return 1
      [ -r "$touch_path" ] || return 1
      [ -w "$touch_path" ] || return 1
      return 0 ;;
    *) return 1 ;;
  esac
}

touch_runtime_status() {
  touch_node=$(touch_runtime_node 2>/dev/null) || { echo unavailable; return 0; }
  cat "$touch_node" 2>/dev/null || echo unreadable
}

# HanniBomb network engine: kernel-capability-based TCP tuning with guarded recovery.
# Only allowlisted procfs nodes are writable. DNS is never altered by network presets.
# Legacy v1.2.3 boost_ta restore only. New installs do not write boost_ta;
# this path exists solely to restore a journal created by a previous HanniBomb.
fpsgo_legacy_restore() {
  backup="$DATA_DIR/fpsgo_boost_ta_backup.tsv"
  [ -f "$backup" ] || return 0
  IFS="$(printf '\t')" read -r node original applied < "$backup"
  case "$node" in /sys/kernel/fpsgo/fbt/boost_ta) ;; *) echo "Legacy FPSGo journal path invalid; retained."; return 1 ;; esac
  case "$original:$applied" in 0:1|1:1) ;; *) echo "Legacy FPSGo journal values invalid; retained."; return 1 ;; esac
  [ -r "$node" ] && [ -w "$node" ] || { echo "Legacy boost_ta unavailable; journal retained."; return 1; }
  current=$(cat "$node" 2>/dev/null)
  if [ "$current" = "$original" ]; then rm -f "$backup"; echo "Legacy boost_ta already restored."; return 0; fi
  [ "$current" = "$applied" ] || { echo "Legacy boost_ta changed externally; preserved."; return 1; }
  printf '%s\n' "$original" > "$node" 2>/dev/null || { echo "Legacy boost_ta restore rejected; journal retained."; return 1; }
  [ "$(cat "$node" 2>/dev/null)" = "$original" ] || { echo "Legacy boost_ta read-back failed; journal retained."; return 1; }
  rm -f "$backup"
  log "legacy FPSGo boost_ta restored to $original"
  echo "Legacy boost_ta restored."
}

kamigo_state_dir() { printf '%s\n' "$DATA_DIR/kamigo_fpsgo"; }
kamigo_fpsgo_currently_active() {
  state=$(kamigo_state_dir)
  status=$(cat "$state/boot.status" 2>/dev/null)
  [ -s "$state/seals.manifest" ] && return 0
  case "$status" in queued_root_namespace_worker|running) return 0 ;; esac
  return 1
}
kamigo_external_active() {
  # Conservative shared-gaming-domain guard. Check module ID/name (not just folder
  # names) for known FPS/game optimizers; name matching is a safety heuristic,
  # not proof of their live backend or a guarantee that every conflict is detectable.
  roots=${HB_MODULES_ROOT:-/data/adb/modules}
  for root in $roots /data/adb/modules_update; do
    [ -d "$root" ] || continue
    for d in "$root"/*; do
      [ -d "$d" ] || continue
      [ "${d##*/}" = hannibomb ] && continue
      [ -f "$d/disable" ] && continue
      [ -f "$d/remove" ] && continue
      [ -r "$d/module.prop" ] || continue
      module_id=$(sed -n 's/^id=//p' "$d/module.prop" 2>/dev/null | sed -n '1p')
      module_name=$(sed -n 's/^name=//p' "$d/module.prop" 2>/dev/null | sed -n '1p')
      case "$(printf '%s %s' "$module_id" "$module_name" | tr 'A-Z' 'a-z')" in
        *fpsgo*|*frame*pacing*|*framepac*|*mtk*fps*|*perf*go*|*rairin*|*ririn*|*encore*|*azenith*|*stellar*) return 0 ;;
      esac
    done
  done
  return 1
}
# Native FPSGO was removed in Build180. Treat only a legacy recovery seal/worker
# or another active game/frame-pacing module as a conflict with Android Game Mode.
hanni_go_native_conflict_active() {
  kamigo_fpsgo_currently_active && return 0
  kamigo_external_active && return 0
  return 1
}
kamigo_write_boot_status() {
  state=$(kamigo_state_dir)
  mkdir -p "$state" 2>/dev/null || return 1
  printf '%s\n' "$1" > "$state/boot.status.tmp" 2>/dev/null || return 1
  mv "$state/boot.status.tmp" "$state/boot.status" 2>/dev/null || { rm -f "$state/boot.status.tmp"; return 1; }
  return 0
}
kamigo_log() {
  state=$(kamigo_state_dir)
  if [ -f "$state/kamigo.log" ]; then tail -n 100 "$state/kamigo.log"; else echo "Native FPSGO was removed in Build180. Read-only legacy node inventory and journal recovery remain."; fi
}
kamigo_device_abi() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ "${HB_CPU_ABI+x}" = x ]; then
    printf '%s\n' "$HB_CPU_ABI"
  else
    abi=$(getprop ro.product.cpu.abi 2>/dev/null)
    case "$abi" in *arm64*) printf '%s\n' "$abi"; return 0 ;; esac
    abi=$(getprop ro.product.cpu.abilist64 2>/dev/null)
    case "$abi" in *arm64*) printf '%s\n' "$abi"; return 0 ;; esac
    abi=$(getprop ro.product.cpu.abilist 2>/dev/null)
    case ",$abi," in *,arm64-v8a,*) printf '%s\n' arm64-v8a; return 0 ;; esac
    printf '%s\n' "${abi:-unknown}"
  fi
}
kamigo_mount_namespace_state() {
  root_ns= self_ns=
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    root_ns=${HB_ROOT_MNT_NS:-}
    self_ns=${HB_SELF_MNT_NS:-}
  elif command -v readlink >/dev/null 2>&1; then
    root_ns=$(readlink /proc/1/ns/mnt 2>/dev/null)
    self_ns=$(readlink /proc/self/ns/mnt 2>/dev/null)
  fi
  if [ -n "$root_ns" ] && [ -n "$self_ns" ]; then
    [ "$root_ns" = "$self_ns" ] || { echo private_or_mismatch; return 1; }
    echo "shared_with_pid1"
    return 0
  fi
  # Fail closed: a mount-namespace check that cannot be made is not proof that
  # PID 1's namespace is active. Do not execute the mount-based FPS engine.
  echo "namespace_unverified"
  return 1
}
# Lightweight first-load status. Native FPSGO is retired; legacy seals remain visible.
kamigo_quick_status() {
  state=$(kamigo_state_dir)
  bin_ok=0
  result=$(cat "$state/boot.status" 2>/dev/null); [ -n "$result" ] || result=not_run_this_boot
  manifest="$state/seals.manifest"
  seals=0; [ -f "$manifest" ] && seals=$(wc -l < "$manifest" 2>/dev/null | tr -d ' ')
  case "$seals" in ''|*[!0-9]*) seals=0 ;; esac
  if [ "$seals" -gt 0 ]; then result=recovery_pending
  else result=native_backend_removed
  fi
  abi=$(getprop ro.product.cpu.abi 2>/dev/null)
  case "$abi" in *arm64*) abi_state=arm64 ;; '') abi_state=unknown ;; *) abi_state=unsupported ;; esac
  echo "KAMIGO_BIN_OK=$bin_ok"
  echo "KAMIGO_DEVICE_ABI=${abi:-unknown}"
  echo "KAMIGO_ABI_STATUS=$abi_state"
  echo 'KAMIGO_MOUNT_NAMESPACE_STATUS=not_checked'
  echo "KAMIGO_REQUESTED=$ENABLE_KAMIGO_FPSGO"
  echo 'KAMIGO_ENABLED=0'
  echo 'KAMIGO_ENGINE_EXECUTION=removed'
  echo 'KAMIGO_EXTERNAL_ACTIVE=unknown'
  echo "KAMIGO_BOOT_STATUS=$result"
  echo "KAMIGO_SEAL_MANIFEST_COUNT=$seals"
  echo "KAMIGO_LOG_PATH=$state/kamigo.log"
  echo "HANNI_GO_NATIVE_STATUS=$result"
  echo "HANNI_GO_NATIVE_ENGINE_EXECUTION=removed"
  echo 'HANNI_GO_NATIVE_NOTE=Native FPSGO sudah dihapus pada Build180; hanya pemulihan jurnal lawas dipertahankan. Android Game Mode tetap diaudit per game.'
  echo 'KAMIGO_NOTE=Native FPSGO sudah dihapus; node yang dikenal hanya diinventarisasi read-only. Pemulihan jurnal lama tetap tersedia, dan Android Game Mode digunakan bila game/ROM mendukung.'
}


# HanniGO Android Game Mode backend.
# Uses only the documented cmd game interface and only for games that explicitly
# advertise the PERFORMANCE mode. All changes are per-package, journaled and restored
# only while the live mode still equals the value applied by HanniBomb.
hanni_go_game_cmd() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_GAME_MANAGER_CMD:-}" ]; then
    "$HB_GAME_MANAGER_CMD" "$@"
  else
    command cmd "$@"
  fi
}

hanni_go_game_modes() {
  _hgm_pkg=$1
  case "$_hgm_pkg" in ''|*[!A-Za-z0-9._]*|*..*|.*|*.) return 1 ;; esac
  hanni_go_game_cmd game list-modes "$_hgm_pkg" 2>/dev/null
}

hanni_go_game_mode_parse() {
  # Accept only a recognized current mode and a non-empty, valid mode list.
  # In particular, "unsupported, available game modes: []" is never a match.
  _hgm_text=$(printf '%s\n' "${1:-}" | tr '[:upper:]' '[:lower:]')
  _hgm_line=$(printf '%s\n' "$_hgm_text" | grep -E 'current mode:[[:space:]]*(standard|performance|battery|custom),[[:space:]]*available game modes:[[:space:]]*\[[[:space:]]*(standard|performance|battery|custom)([[:space:]]*,[[:space:]]*(standard|performance|battery|custom))*[[:space:]]*\]' | head -n 1)
  [ -n "$_hgm_line" ] || return 1
  _hgm_current=$(printf '%s\n' "$_hgm_line" | sed -n 's/.*current mode:[[:space:]]*\([a-z][a-z0-9_]*\),.*/\1/p' | head -n 1)
  _hgm_modes=$(printf '%s\n' "$_hgm_line" | sed -n 's/.*available game modes:[[:space:]]*\[\(.*\)\].*/\1/p' | head -n 1 | tr -d '[:space:]')
  [ -n "$_hgm_current" ] && [ -n "$_hgm_modes" ] || return 1
  printf '%s|%s\n' "$_hgm_current" "$_hgm_modes"
}

hanni_go_game_mode_apply() {
  _hgm_pkg=${1:-}
  HANNI_GO_GAME_MODE_ACTIVE=0
  load_config
  [ "$ENABLE_HANNI_GO_ANDROID_MODE" = 1 ] || return 0
  # Game Auto is mandatory in manual and hybrid modes; this helper is called
  # only on a validated foreground game transition and remains journaled.
  # Verified Game Auto Performance is a profile request, not a thermal bypass.
  # Android/OEM thermal services continue to own actual device throttling.
  case "$_hgm_pkg" in ''|*[!A-Za-z0-9._]*|*..*|.*|*.) return 2 ;; esac
  if hanni_go_native_conflict_active; then
    log "HanniGO Android Game Mode skipped for $_hgm_pkg: third-party game-optimizer module name match detected"
    return 2
  fi
  _hgm_fp_pkg=
  if [ -r "$DATA_DIR/frame_pacing/active.state" ]; then
    _hgm_fp_pkg=$(sed -n '1s/^PACKAGE=//p' "$DATA_DIR/frame_pacing/active.state" 2>/dev/null || :)
  fi
  _hgm_fp_safe=$(printf '%s' "$_hgm_pkg" | tr '.' '_')
  if [ "$_hgm_fp_pkg" = "$_hgm_pkg" ] || [ -f "$DATA_DIR/frame_pacing/$_hgm_fp_safe.pending" ]; then
    log "HanniGO Android Game Mode skipped for $_hgm_pkg: explicit Hanni Frame Stability intervention already owns Game Mode"
    return 2
  fi
  if [ -f "$HANNI_GO_GAME_MODE_STATE" ]; then
    _hgm_saved_pkg=$(sed -n 's/^PACKAGE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)
    if [ "$_hgm_saved_pkg" = "$_hgm_pkg" ]; then HANNI_GO_GAME_MODE_ACTIVE=1; return 0; fi
    hanni_go_game_mode_restore package-switch || return 1
  fi
  _hgm_help=$(hanni_go_game_cmd game help 2>&1)
  printf '%s\n' "$_hgm_help" | grep -qi 'list-modes' || { log 'HanniGO Android Game Mode unsupported: cmd game list-modes unavailable'; return 2; }
  printf '%s\n' "$_hgm_help" | grep -qi 'mode' || { log 'HanniGO Android Game Mode unsupported: cmd game mode unavailable'; return 2; }
  _hgm_info=$(hanni_go_game_modes "$_hgm_pkg") || { log "HanniGO Game Mode list-modes failed for $_hgm_pkg"; return 2; }
  _hgm_parsed=$(hanni_go_game_mode_parse "$_hgm_info") || { log "HanniGO Game Mode output was not recognized for $_hgm_pkg"; return 2; }
  _hgm_original=${_hgm_parsed%%\|*}; _hgm_modes=${_hgm_parsed#*\|}
  case ",$_hgm_modes," in *,performance,*) ;; *) log "HanniGO: $_hgm_pkg does not advertise Android PERFORMANCE mode; no command sent"; return 2 ;; esac
  [ "$_hgm_original" = performance ] && { HANNI_GO_GAME_MODE_ACTIVE=1; log "HanniGO: $_hgm_pkg already uses PERFORMANCE mode; no override needed"; return 0; }
  _hgm_tmp="$HANNI_GO_GAME_MODE_STATE.tmp.$$"
  _hgm_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); [ -n "$_hgm_boot" ] || _hgm_boot=unknown
  _hgm_now=$(date +%s 2>/dev/null); case "$_hgm_now" in ''|*[!0-9]*) return 1 ;; esac
  if ! { printf 'PACKAGE=%s\nORIGINAL_MODE=%s\nAPPLIED_MODE=performance\nBOOT_ID=%s\nUPDATED_UNIX=%s\n' "$_hgm_pkg" "$_hgm_original" "$_hgm_boot" "$_hgm_now"; } > "$_hgm_tmp" || ! chmod 600 "$_hgm_tmp" 2>/dev/null || ! mv -f "$_hgm_tmp" "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null; then
    rm -f "$_hgm_tmp"; log 'HanniGO Game Mode journal commit failed; no Android mode command sent'; return 1
  fi
  hanni_go_game_cmd game mode performance "$_hgm_pkg" >/dev/null 2>&1 || { log "HanniGO Game Mode command failed for $_hgm_pkg; recovery journal retained"; return 1; }
  _hgm_verify=$(hanni_go_game_modes "$_hgm_pkg") || { log 'HanniGO Game Mode read-back failed; recovery journal retained'; return 1; }
  _hgm_check=$(hanni_go_game_mode_parse "$_hgm_verify") || { log 'HanniGO Game Mode read-back format invalid; recovery journal retained'; return 1; }
  [ "${_hgm_check%%\|*}" = performance ] || { log "HanniGO Game Mode read-back mismatch for $_hgm_pkg; recovery journal retained"; return 1; }
  HANNI_GO_GAME_MODE_ACTIVE=1
  log "HanniGO Android Game Mode PERFORMANCE enabled for $_hgm_pkg (original=$_hgm_original; verified)"
  return 0
}

# Avoid issuing cmd game help/list-modes every five-second active-game sample
# on ROMs/packages without a Performance mode. Retry after five minutes or reboot.
hanni_go_game_mode_apply_cached() {
  _hgc_pkg=${1:-}
  _hgc_file="$DATA_DIR/hanni_go_game_mode_attempt"
  _hgc_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); [ -n "$_hgc_boot" ] || _hgc_boot=unknown
  _hgc_now=$(date +%s 2>/dev/null); case "$_hgc_now" in ''|*[!0-9]*) _hgc_now=0 ;; esac
  HANNI_GO_GAME_MODE_ACTIVE=0
  if [ -f "$HANNI_GO_GAME_MODE_STATE" ] && [ "$(sed -n 's/^PACKAGE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)" = "$_hgc_pkg" ]; then
    HANNI_GO_GAME_MODE_ACTIVE=1
    return 0
  fi
  _hgc_saved_pkg=$(sed -n '1p' "$_hgc_file" 2>/dev/null)
  _hgc_saved_now=$(sed -n '2p' "$_hgc_file" 2>/dev/null)
  _hgc_saved_boot=$(sed -n '3p' "$_hgc_file" 2>/dev/null)
  case "$_hgc_saved_now" in ''|*[!0-9]*) _hgc_saved_now=0 ;; esac
  if [ "$_hgc_saved_pkg" = "$_hgc_pkg" ] && [ "$_hgc_saved_boot" = "$_hgc_boot" ] &&
     [ "$_hgc_now" -ge "$_hgc_saved_now" ] 2>/dev/null && [ $((_hgc_now - _hgc_saved_now)) -lt 300 ] 2>/dev/null; then
    return 2
  fi
  hanni_go_game_mode_apply "$_hgc_pkg"
  _hgc_rc=$?
  if [ "${HANNI_GO_GAME_MODE_ACTIVE:-0}" = 1 ]; then
    rm -f "$_hgc_file"
    return "$_hgc_rc"
  fi
  _hgc_tmp="$_hgc_file.tmp.$$"
  if printf '%s\n%s\n%s\n' "$_hgc_pkg" "$_hgc_now" "$_hgc_boot" > "$_hgc_tmp" 2>/dev/null &&
     chmod 600 "$_hgc_tmp" 2>/dev/null && mv -f "$_hgc_tmp" "$_hgc_file" 2>/dev/null; then :
  else rm -f "$_hgc_tmp"; fi
  return "$_hgc_rc"
}

hanni_go_game_mode_restore() {
  _hgm_reason=${1:-restore}
  [ -f "$HANNI_GO_GAME_MODE_STATE" ] || return 0
  _hgm_pkg=$(sed -n 's/^PACKAGE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)
  _hgm_original=$(sed -n 's/^ORIGINAL_MODE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)
  _hgm_applied=$(sed -n 's/^APPLIED_MODE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)
  case "$_hgm_pkg" in ''|*[!A-Za-z0-9._]*|*..*|.*|*.) log 'HanniGO restore refused: malformed package journal retained'; return 1 ;; esac
  case "$_hgm_original" in standard|battery|custom) ;; *) log 'HanniGO restore refused: malformed or unsupported original mode journal retained'; return 1 ;; esac
  [ "$_hgm_applied" = performance ] || { log 'HanniGO restore refused: applied mode journal invalid'; return 1; }
  _hgm_info=$(hanni_go_game_modes "$_hgm_pkg") || { log 'HanniGO restore pending: Android Game Mode status unavailable; journal retained'; return 1; }
  _hgm_parsed=$(hanni_go_game_mode_parse "$_hgm_info") || { log 'HanniGO restore pending: unrecognized Game Mode status; journal retained'; return 1; }
  _hgm_live=${_hgm_parsed%%\|*}
  if [ "$_hgm_live" = "$_hgm_original" ]; then rm -f "$HANNI_GO_GAME_MODE_STATE"; log "HanniGO Game Mode already restored ($_hgm_reason)"; return 0; fi
  if [ "$_hgm_live" != "$_hgm_applied" ]; then log "HanniGO restore preserved external mode=$_hgm_live for $_hgm_pkg; journal retained"; return 1; fi
  if kamigo_external_active; then
    log "HanniGO restore deferred for $_hgm_pkg: a third-party FPS/game-optimizer module is now present; no shared Game Mode write was attempted and journal retained"
    return 1
  fi
  hanni_go_game_cmd game mode "$_hgm_original" "$_hgm_pkg" >/dev/null 2>&1 || { log 'HanniGO restore command failed; journal retained'; return 1; }
  _hgm_after=$(hanni_go_game_modes "$_hgm_pkg") || { log 'HanniGO restore read-back failed; journal retained'; return 1; }
  _hgm_after_parsed=$(hanni_go_game_mode_parse "$_hgm_after") || { log 'HanniGO restore read-back format invalid; journal retained'; return 1; }
  [ "${_hgm_after_parsed%%\|*}" = "$_hgm_original" ] || { log 'HanniGO restore mismatch; journal retained'; return 1; }
  rm -f "$HANNI_GO_GAME_MODE_STATE"
  log "HanniGO Android Game Mode restored $_hgm_pkg -> $_hgm_original ($_hgm_reason)"
  return 0
}

# HanniGO is the public, adaptive gaming identity. This inventory is read-only:
# it never invokes vendor Binder transactions or the native FPSGO binary.
hanni_go_status() {
  load_config
  _hgo_cache="$DATA_DIR/hanni_go_inventory.cache"
  _hgo_now=$(date +%s 2>/dev/null); case "$_hgo_now" in ''|*[!0-9]*) _hgo_now=0 ;; esac
  _hgo_stamp=0
  if [ -r "$_hgo_cache" ]; then
    _hgo_stamp=$(sed -n '1s/^STAMP=//p' "$_hgo_cache" 2>/dev/null || :)
  fi
  case "$_hgo_stamp" in ''|*[!0-9]*) _hgo_stamp=0 ;; esac
  _hgo_fresh=0
  if [ "$_hgo_now" -ge "$_hgo_stamp" ] 2>/dev/null && [ $((_hgo_now - _hgo_stamp)) -lt 300 ] 2>/dev/null; then _hgo_fresh=1; fi
  if [ "$_hgo_fresh" = 1 ]; then
    _hgo_game_help=$(sed -n '2s/^ANDROID=//p' "$_hgo_cache" 2>/dev/null)
    _hgo_oplus_game=$(sed -n '3s/^OPLUS_GAME=//p' "$_hgo_cache" 2>/dev/null)
    _hgo_oplus_perf=$(sed -n '4s/^OPLUS_PERF=//p' "$_hgo_cache" 2>/dev/null)
    _hgo_mtk_power=$(sed -n '5s/^MTK_POWER=//p' "$_hgo_cache" 2>/dev/null)
    _hgo_hint=$(sed -n '6s/^HINT=//p' "$_hgo_cache" 2>/dev/null)
    _hgo_nodes=$(sed -n '7s/^FPSGO_NODES=//p' "$_hgo_cache" 2>/dev/null)
  else
    _hgo_nodes=$(kamigo_supported_node_count 2>/dev/null); case "$_hgo_nodes" in ''|*[!0-9]*) _hgo_nodes=0 ;; esac
    _hgo_game_help=0; _hgo_game_help_text=$(hanni_go_game_cmd game help 2>&1 || :)
    if printf '%s\n' "$_hgo_game_help_text" | grep -qi 'mode' && printf '%s\n' "$_hgo_game_help_text" | grep -qi 'list-modes'; then _hgo_game_help=1; fi
    _hgo_services=$(service list 2>/dev/null || :)
    _hgo_oplus_game=0; _hgo_oplus_perf=0; _hgo_mtk_power=0; _hgo_hint=0
    if printf '%s\n' "$_hgo_services" | grep -qi 'IGameOptHalService'; then _hgo_oplus_game=1; fi
    if printf '%s\n' "$_hgo_services" | grep -qi 'vendor.oplus.hardware.perfor[[:alnum:]_.]*IPerformance'; then _hgo_oplus_perf=1; fi
    if printf '%s\n' "$_hgo_services" | grep -qi 'power_hal_mgr_service\|IPowerHalMgr'; then _hgo_mtk_power=1; fi
    if printf '%s\n' "$_hgo_services" | grep -qi 'IHintManager\|performance_hint'; then _hgo_hint=1; fi
    _hgo_tmp="$_hgo_cache.tmp.$$"
    { printf 'STAMP=%s\nANDROID=%s\nOPLUS_GAME=%s\nOPLUS_PERF=%s\nMTK_POWER=%s\nHINT=%s\nFPSGO_NODES=%s\n' "$_hgo_now" "$_hgo_game_help" "$_hgo_oplus_game" "$_hgo_oplus_perf" "$_hgo_mtk_power" "$_hgo_hint" "$_hgo_nodes"; } > "$_hgo_tmp" 2>/dev/null && chmod 600 "$_hgo_tmp" 2>/dev/null && mv -f "$_hgo_tmp" "$_hgo_cache" 2>/dev/null || rm -f "$_hgo_tmp"
  fi
  case "$_hgo_nodes" in ''|*[!0-9]*) _hgo_nodes=0 ;; esac
  _hgo_android_state=disabled; [ "$ENABLE_HANNI_GO_ANDROID_MODE" = 1 ] && _hgo_android_state=enabled_guarded
  _hgo_game_state=idle; [ -f "$HANNI_GO_GAME_MODE_STATE" ] && _hgo_game_state=override_journaled
  _hgo_current_pkg=none; [ -f "$HANNI_GO_GAME_MODE_STATE" ] && _hgo_current_pkg=$(sed -n 's/^PACKAGE=//p' "$HANNI_GO_GAME_MODE_STATE" 2>/dev/null | head -n 1)
  echo 'HANNI_GO_NAME=Hanni_Go'
  echo "ENABLE_HANNI_GO_ANDROID_MODE=$ENABLE_HANNI_GO_ANDROID_MODE"
  echo "HANNI_GO_ANDROID_MODE_POLICY=$_hgo_android_state"
  echo "HANNI_GO_GAME_MODE_STATE=$_hgo_game_state"
  echo "HANNI_GO_ACTIVE_GAME_PACKAGE=$_hgo_current_pkg"
  echo "HANNI_GO_ANDROID_GAME_MANAGER=$_hgo_game_help"
  echo "HANNI_GO_OPLUS_GAMEOPT=$_hgo_oplus_game"
  echo "HANNI_GO_OPLUS_PERFORMANCE=$_hgo_oplus_perf"
  echo "HANNI_GO_MEDIATEK_POWERHAL=$_hgo_mtk_power"
  echo "HANNI_GO_ADPF_HINT_SERVICE=$_hgo_hint"
  echo "HANNI_GO_LEGACY_FPSGO_REQUEST=$ENABLE_KAMIGO_FPSGO"
  echo 'HANNI_GO_LEGACY_FLAG_POLICY=not_a_live_engine_conflict_without_active_worker_seal_or_external_module'
  echo "HANNI_GO_FPSGO_KNOWN_NODES=$_hgo_nodes/35"
  echo 'HANNI_GO_NATIVE_FPSGO_EXECUTION=removed'
  echo 'HANNI_GO_ACTIVE_BACKEND=android_game_mode_when_supported_plus_observe_only'
  echo 'HANNI_GO_NOTE=HanniGO uses Android Game Mode only when the ROM and game advertise PERFORMANCE. Unsupported games are skipped; no mode is injected. Third-party optimizer detection is heuristic. Oplus/MediaTek/ADPF are inventory-only. Native FPSGO executable was removed in Build180; legacy exact-value recovery remains.'
}

kamigo_status() {
  state=$(kamigo_state_dir)
  result=$(cat "$state/boot.status" 2>/dev/null); [ -n "$result" ] || result=native_backend_removed
  manifest="$state/seals.manifest"
  seals=0; [ -f "$manifest" ] && seals=$(wc -l < "$manifest" 2>/dev/null | tr -d ' ')
  case "$seals" in ''|*[!0-9]*) seals=0 ;; esac
  node_count=$(kamigo_supported_node_count)
  case "$node_count" in ''|*[!0-9]*) node_count=0 ;; esac
  [ "$seals" -gt 0 ] && result=legacy_recovery_pending
  echo 'KAMIGO_BIN_OK=0'
  echo "KAMIGO_DEVICE_ABI=$(kamigo_device_abi)"
  echo 'KAMIGO_ABI_STATUS=not_required_native_removed'
  echo 'KAMIGO_MOUNT_NAMESPACE_STATUS=not_required_native_removed'
  echo "KAMIGO_REQUESTED=$ENABLE_KAMIGO_FPSGO"
  echo 'KAMIGO_ENABLED=0'
  echo 'KAMIGO_ENGINE_EXECUTION=removed'
  echo "KAMIGO_SUPPORTED_NODE_COUNT=$node_count"
  echo 'KAMIGO_EXTERNAL_ACTIVE=not_applicable'
  echo "KAMIGO_BOOT_STATUS=$result"
  echo "KAMIGO_SEAL_MANIFEST_COUNT=$seals"
  echo "KAMIGO_LOG_PATH=$state/kamigo.log"
  echo 'KAMIGO_NOTE=Native FPSGO apply binary and launcher were removed in Build180. Node inventory is diagnostic only. Legacy journals are retained for exact recovery; Android Game Mode is the supported game performance alternative when both device and game advertise it.'
}
# Read-only inventory of the 35 known FPSGO candidate paths.
# Native HanniGO FPSGO execution is fail-closed regardless of the count until its mutation/rollback contract is audited.
kamigo_supported_node_count() {
  count=0
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_KAMIGO_TEST_ROOTS:-}" ]; then
    roots=$HB_KAMIGO_TEST_ROOTS
  else
    roots="/sys/kernel/fpsgo /proc/perfmgr /sys/module/fpsgo/parameters /sys/module/mtk_fpsgo/parameters /sys/module/mtk_perfmgr/parameters"
  fi
  nodes="common/force_onoff common/fpsgo_enable fbt/switch_idleprefer fbt/ultra_rescue minitop/enable fstb/margin_mode fbt/limit_cfreq"
  for root in $roots; do
    for node in $nodes; do
      candidate="$root/$node"
      # Sysfs/procfs attribute nodes are regular pseudo-files. Reject directories,
      # broken symlinks and arbitrary filesystem objects from counting as support.
      [ -f "$candidate" ] && count=$((count + 1))
    done
  done
  printf '%s\n' "$count"
}
kamigo_boot_apply() {
  # Retired backend. Do not attempt sysfs/procfs/debugfs writes or native execution.
  load_config
  kamigo_write_boot_status native_backend_removed || return 1
  echo "Native FPSGO was removed in Build180. Use supported Android Game Mode instead; legacy restore remains available."
  return 0
}
kamigo_unseal() {
  state=$(kamigo_state_dir); manifest="$state/seals.manifest"
  [ -s "$manifest" ] || { echo "No HanniGO legacy FPSGO seal manifest; nothing to unseal."; return 0; }
  # Recovery is implemented here in shell only. Do not invoke the bundled native
  # engine's --unseal path; its full mutation surface is not part of the audited
  # rollback contract. Only unmount targets proven to originate in our shadow dir.
  rc=0
  # Defensive recovery: only unmount a
  # recorded target when /proc confirms its source is inside HanniBomb's shadow dir.
  failed=0
  if [ -f "$manifest" ]; then
    while IFS= read -r node || [ -n "$node" ]; do
      [ -n "$node" ] || continue
      case "$node" in
        /sys/module/fpsgo/*|/sys/module/mtk_fpsgo/*|/sys/module/mtk_perfmgr/*|/sys/kernel/fpsgo/*|/sys/kernel/debug/*|/proc/perfmgr/*) ;;
        *) failed=1; continue ;;
      esac
      mounted_from_ours() {
        awk -v target="$node" -v shadow="$state/shadow/" '$2==target && index($1,shadow)==1 {found=1} END {exit !found}' /proc/1/mounts 2>/dev/null
      }
      tries=0
      while [ "$tries" -lt 8 ] && mounted_from_ours; do
        umount "$node" 2>/dev/null || break
        tries=$((tries + 1))
      done
      if mounted_from_ours; then
        umount -l "$node" 2>/dev/null || failed=1
      fi
      mounted_from_ours && failed=1
    done < "$manifest"
    if [ "$failed" = 0 ]; then
      rm -f "$manifest"
      rm -rf "$state/shadow" 2>/dev/null
    fi
  fi
  if [ "$rc" = 0 ] && [ ! -s "$manifest" ] && [ "$failed" = 0 ]; then
    echo "Hanni shell-only recovery completed; all HanniBomb-owned seals were removed or already absent."
    return 0
  fi
  echo "HanniGO legacy FPSGO recovery incomplete (shell-only unseal); manifest retained for recovery."
  return 1
}

network_node_path() {
  sysctl_root=/proc/sys
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SYSCTL_ROOT:-}" ]; then sysctl_root=$HB_SYSCTL_ROOT; fi
  case "$1" in
    net.ipv4.tcp_congestion_control) echo "$sysctl_root/net/ipv4/tcp_congestion_control" ;;
    net.ipv4.tcp_sack) echo "$sysctl_root/net/ipv4/tcp_sack" ;;
    net.ipv4.tcp_timestamps) echo "$sysctl_root/net/ipv4/tcp_timestamps" ;;
    net.ipv4.tcp_window_scaling) echo "$sysctl_root/net/ipv4/tcp_window_scaling" ;;
    net.ipv4.tcp_mtu_probing) echo "$sysctl_root/net/ipv4/tcp_mtu_probing" ;;
    net.ipv4.tcp_fastopen) echo "$sysctl_root/net/ipv4/tcp_fastopen" ;;
    net.ipv4.tcp_rmem) echo "$sysctl_root/net/ipv4/tcp_rmem" ;;
    net.ipv4.tcp_wmem) echo "$sysctl_root/net/ipv4/tcp_wmem" ;;
    net.core.rmem_max) echo "$sysctl_root/net/core/rmem_max" ;;
    net.core.wmem_max) echo "$sysctl_root/net/core/wmem_max" ;;
    net.core.netdev_max_backlog) echo "$sysctl_root/net/core/netdev_max_backlog" ;;
    net.ipv4.tcp_ecn) echo "$sysctl_root/net/ipv4/tcp_ecn" ;;
    net.ipv4.tcp_keepalive_time) echo "$sysctl_root/net/ipv4/tcp_keepalive_time" ;;
    net.ipv4.tcp_keepalive_intvl) echo "$sysctl_root/net/ipv4/tcp_keepalive_intvl" ;;
    net.ipv4.tcp_keepalive_probes) echo "$sysctl_root/net/ipv4/tcp_keepalive_probes" ;;
    net.ipv4.tcp_max_syn_backlog) echo "$sysctl_root/net/ipv4/tcp_max_syn_backlog" ;;
    net.ipv4.tcp_fin_timeout) echo "$sysctl_root/net/ipv4/tcp_fin_timeout" ;;
    net.ipv4.tcp_tw_reuse) echo "$sysctl_root/net/ipv4/tcp_tw_reuse" ;;
    net.ipv4.tcp_notsent_lowat) echo "$sysctl_root/net/ipv4/tcp_notsent_lowat" ;;
    net.ipv4.tcp_fack) echo "$sysctl_root/net/ipv4/tcp_fack" ;;
    net.core.rmem_default) echo "$sysctl_root/net/core/rmem_default" ;;
    net.core.wmem_default) echo "$sysctl_root/net/core/wmem_default" ;;
    net.core.somaxconn) echo "$sysctl_root/net/core/somaxconn" ;;
    net.core.optmem_max) echo "$sysctl_root/net/core/optmem_max" ;;
    net.ipv6.conf.all.use_tempaddr) echo "$sysctl_root/net/ipv6/conf/all/use_tempaddr" ;;
    net.ipv6.conf.default.use_tempaddr) echo "$sysctl_root/net/ipv6/conf/default/use_tempaddr" ;;
    *) return 1 ;;
  esac
}

# Recovery files are state, not authority: reject paths not generated by the TCP allowlist.
network_path_is_allowed() {
  candidate=$1
  for key in \
    net.ipv4.tcp_congestion_control net.ipv4.tcp_sack net.ipv4.tcp_timestamps \
    net.ipv4.tcp_window_scaling net.ipv4.tcp_mtu_probing net.ipv4.tcp_fastopen \
    net.ipv4.tcp_rmem net.ipv4.tcp_wmem net.core.rmem_max net.core.wmem_max \
    net.core.netdev_max_backlog net.ipv4.tcp_ecn net.ipv4.tcp_keepalive_time \
    net.ipv4.tcp_keepalive_intvl net.ipv4.tcp_keepalive_probes net.ipv4.tcp_max_syn_backlog \
    net.ipv4.tcp_fin_timeout net.ipv4.tcp_tw_reuse net.ipv4.tcp_notsent_lowat net.ipv4.tcp_fack \
    net.core.rmem_default net.core.wmem_default net.core.somaxconn net.core.optmem_max \
    net.ipv6.conf.all.use_tempaddr net.ipv6.conf.default.use_tempaddr; do
    expected_path=$(network_node_path "$key") || continue
    [ "$candidate" = "$expected_path" ] && return 0
  done
  return 1
}



network_normalize_value() {
  printf '%s\n' "$1" | awk '{
    gsub(/[[:space:]]+/, " ")
    sub(/^ /, "")
    sub(/ $/, "")
    print
  }'
}

network_journal_value() {
  journal=$1
  node=$2
  awk -F '\t' -v p="$node" '
    function normalize(v) {
      gsub(/[[:space:]]+/, " ", v)
      sub(/^ /, "", v)
      sub(/ $/, "", v)
      return v
    }
    $1 == p {
      value=$2
      for (i=3; i<=NF; i++) value=value "\t" $i
      found=1
    }
    END {
      if (found) print normalize(value)
    }
  ' "$journal" 2>/dev/null
}

network_record_original() {
  node=$1 current=$2
  if [ ! -e "$NETWORK_BACKUP" ]; then : > "$NETWORK_BACKUP" 2>/dev/null || return 1; fi
  [ -f "$NETWORK_BACKUP" ] && [ -w "$NETWORK_BACKUP" ] || return 1
  if awk -F '\t' -v p="$node" '$1 == p {found=1} END {exit found ? 0 : 1}' "$NETWORK_BACKUP" 2>/dev/null; then
    # Existing original values are immutable across profile changes.
    return 0
  fi
  printf '%s\t%s\n' "$node" "$current" >> "$NETWORK_BACKUP" 2>/dev/null || return 1
  [ "$(network_journal_value "$NETWORK_BACKUP" "$node")" = "$(network_normalize_value "$current")" ]
}

network_record_applied() {
  node=$1 value=$2
  tmp="$NETWORK_APPLIED.tmp"
  if [ -f "$NETWORK_APPLIED" ]; then
    awk -F '\t' -v p="$node" '$1 != p {print}' "$NETWORK_APPLIED" > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  else
    : > "$tmp" 2>/dev/null || return 1
  fi
  printf '%s\t%s\n' "$node" "$value" >> "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$NETWORK_APPLIED" 2>/dev/null || { rm -f "$tmp"; return 1; }
  [ "$(network_journal_value "$NETWORK_APPLIED" "$node")" = "$(network_normalize_value "$value")" ]
}

# Write-ahead intent is separate from the last confirmed applied value. This lets
# restore recognize a sysctl write interrupted after the kernel accepted it but
# before the post-write read-back/applied journal was committed.
network_record_pending() {
  node=$1 value=$2
  tmp="$NETWORK_PENDING.tmp.$$"
  if [ -e "$NETWORK_PENDING" ]; then
    [ -f "$NETWORK_PENDING" ] && [ -w "$NETWORK_PENDING" ] || return 1
    awk -F '\t' -v p="$node" '$1 != p {print}' "$NETWORK_PENDING" > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  else
    : > "$tmp" 2>/dev/null || return 1
  fi
  printf '%s\t%s\n' "$node" "$value" >> "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$NETWORK_PENDING" 2>/dev/null || { rm -f "$tmp"; return 1; }
  [ "$(network_journal_value "$NETWORK_PENDING" "$node")" = "$(network_normalize_value "$value")" ]
}

network_remove_pending_node() {
  node=$1
  [ ! -e "$NETWORK_PENDING" ] && return 0
  [ -f "$NETWORK_PENDING" ] && [ -w "$NETWORK_PENDING" ] || return 1
  tmp="$NETWORK_PENDING.tmp.$$"
  awk -F '\t' -v p="$node" '$1 != p {print}' "$NETWORK_PENDING" > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  if [ -s "$tmp" ]; then
    mv "$tmp" "$NETWORK_PENDING" 2>/dev/null || { rm -f "$tmp"; return 1; }
  else
    rm -f "$tmp" "$NETWORK_PENDING" 2>/dev/null || return 1
  fi
  return 0
}

network_set_node() {
  hanni_module_shutdown_requested && { echo "TCP apply cancelled: module disable/remove marker detected"; return 2; }
  key=$1 value=$2
  node=$(network_node_path "$key") || { echo "SKIP $key: unsupported key."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 1; }
  [ -r "$node" ] || { echo "SKIP $key: node is not readable."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 0; }
  current=$(cat "$node" 2>/dev/null)
  [ -n "$current" ] || { echo "SKIP $key: current value unreadable."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 0; }
  current_normalized=$(network_normalize_value "$current")
  value_normalized=$(network_normalize_value "$value")

  if [ -f "$NETWORK_BACKUP" ]; then
    original=$(network_journal_value "$NETWORK_BACKUP" "$node")
    previously_applied=$(network_journal_value "$NETWORK_APPLIED" "$node")
    pending_value=$(network_journal_value "$NETWORK_PENDING" "$node")
    if [ -n "$original" ] && [ "$current_normalized" != "$original" ] &&
       { [ -z "$previously_applied" ] || [ "$current_normalized" != "$previously_applied" ]; } &&
       { [ -z "$pending_value" ] || [ "$current_normalized" != "$pending_value" ]; }; then
      echo "PRESERVE $key: current value differs from original and all recorded HanniBomb transaction values; external change detected."
      NETWORK_NODES_EXTERNAL_PRESERVED=$(( ${NETWORK_NODES_EXTERNAL_PRESERVED:-0} + 1 ))
      NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
      return 0
    fi
  elif [ -e "$NETWORK_BACKUP" ]; then
    echo "SKIP $key: recovery path exists but is not a regular backup file; no write performed."
    NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
    return 0
  fi
  if [ "$current_normalized" = "$value_normalized" ]; then
    network_record_original "$node" "$current" || { echo "SKIP $key: could not persist original state; no write performed."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 0; }
    network_record_applied "$node" "$value" || { echo "SKIP $key: could not persist applied-state record; no write performed."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 0; }
    network_remove_pending_node "$node" || { echo "PRESERVE $key: stale transaction marker could not be cleared; recovery journal retained."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 1; }
    NETWORK_NODES_CONFIRMED=$(( ${NETWORK_NODES_CONFIRMED:-0} + 1 ))
    echo "OK $key already=$value"
    return 0
  fi
  # Persist original state and a separate write-ahead target before touching procfs.
  # The old applied value remains intact until the new value is read back.
  network_record_original "$node" "$current" || { echo "SKIP $key: unable to persist original state; no write performed."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 0; }
  network_record_pending "$node" "$value" || { echo "SKIP $key: unable to persist write-ahead transaction marker; no write performed."; NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 )); return 0; }
  hanni_module_shutdown_requested && { echo "TCP apply cancelled before sysctl write: $key"; return 2; }
  if printf '%s\n' "$value" > "$node" 2>/dev/null; then
    after=$(cat "$node" 2>/dev/null)
    after_normalized=$(network_normalize_value "$after")
    if [ "$after_normalized" = "$value_normalized" ]; then
      if network_record_applied "$node" "$value" && network_remove_pending_node "$node"; then
        NETWORK_NODES_CONFIRMED=$(( ${NETWORK_NODES_CONFIRMED:-0} + 1 ))
      else
        NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
        echo "PRESERVE $key: write succeeded but final ownership journal could not be committed; write-ahead marker retained."
        return 1
      fi
      log "network changed $key=$value"
      echo "OK $key=$value"
    elif [ -n "$after_normalized" ] && [ "$after_normalized" != "$current_normalized" ]; then
      # Some kernels normalize/clamp accepted values; persist the observed result
      # before replacing the last-confirmed marker so a crash remains recoverable.
      if network_record_pending "$node" "$after" && network_record_applied "$node" "$after" && network_remove_pending_node "$node"; then
        NETWORK_NODES_CONFIRMED=$(( ${NETWORK_NODES_CONFIRMED:-0} + 1 ))
        log "network value normalized by kernel $key requested=$value actual=$after"
        echo "NORMALIZED $key requested=$value actual=$after (actual value recorded for restore)."
      else
        NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
        echo "PRESERVE $key: value changed to '$after' but final ownership journal could not be committed; recovery marker retained."
      fi
    else
      if [ -z "$after_normalized" ]; then
        NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
        echo "PRESERVE $key: read-back is unavailable; write-ahead marker retained."
        return 1
      fi
      if network_remove_pending_node "$node"; then
        NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
        echo "SKIP $key: kernel rejected the value; read-back confirms it is unchanged."
      else
        NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
        echo "PRESERVE $key: pending marker could not be cleared; recovery journal retained."
        return 1
      fi
    fi
  else
    # A failed write can still leave a partially accepted value on some pseudo-files;
    # leave the write-ahead marker for restore to compare against exact read-back.
    NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
    echo "SKIP $key: write rejected; write-ahead marker retained for guarded recovery."
    return 1
  fi
}

tcp_sysctl_root() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SYSCTL_ROOT:-}" ]; then
    printf '%s\n' "$HB_SYSCTL_ROOT"
  else
    printf '/proc/sys\n'
  fi
}

# Conservative socket-buffer size selected from total RAM; actual kernel writes
# remain bounded and individually read-back verified by apply_network_profile.
network_auto_socket_buffer() {
  mem_kb=${HB_TEST_MEMTOTAL_KB:-}
  [ -n "$mem_kb" ] || mem_kb=$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null)
  case "$mem_kb" in ''|*[!0-9]*) mem_kb=0 ;; esac
  if [ "$mem_kb" -le 0 ] 2>/dev/null || [ "$mem_kb" -le 4194304 ] 2>/dev/null; then
    printf '1048576\n'
  elif [ "$mem_kb" -le 8388608 ] 2>/dev/null; then
    printf '2097152\n'
  else
    printf '4194304\n'
  fi
}

tcp_available_algorithms() {
  sysctl_root=$(tcp_sysctl_root)
  raw=$(cat "$sysctl_root/net/ipv4/tcp_available_congestion_control" 2>/dev/null)
  printf '%s\n' "$raw" | tr '\r\n\t' '   ' | awk '{for (i=1; i<=NF; i++) if ($i ~ /^[A-Za-z0-9_.-]+$/) print $i}' | sort -u | tr '\n' ' ' | sed 's/[[:space:]]*$//'
}

tcp_algorithm_supported() {
  wanted=$1
  case "$wanted" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; esac
  available=$(tcp_available_algorithms)
  case " $available " in *" $wanted "*) return 0 ;; esac
  # Some vendor kernels expose the current algorithm but omit the available-list
  # proc node. In that case, allow retaining the active algorithm only; never guess.
  sysctl_root=$(tcp_sysctl_root)
  current=$(cat "$sysctl_root/net/ipv4/tcp_congestion_control" 2>/dev/null)
  [ -n "$current" ] && [ "$wanted" = "$current" ]
}

# Apply only the explicitly selected TCP congestion-control algorithm. Unlike a full
# preset switch, this does not restore/rewrite unrelated TCP buffer nodes. The write
# is backed up, read back, and reported as successful only when the kernel confirms it.
_apply_tcp_algorithm() {
  requested=${1:-auto}
  case "$requested" in auto) wanted=$(choose_tcp_congestion auto) ;; ''|*[!A-Za-z0-9_.-]*) echo "ERROR=Invalid TCP algorithm name."; return 2 ;; *) wanted=$requested ;; esac
  [ -n "$wanted" ] || { echo "ERROR=Kernel exposes no TCP congestion algorithm."; return 1; }
  if ! tcp_algorithm_supported "$wanted"; then
    echo "ERROR=TCP algorithm '$wanted' is not available in the running kernel. Available: $(tcp_available_algorithms); active: $(cat "$(tcp_sysctl_root)/net/ipv4/tcp_congestion_control" 2>/dev/null)."
    return 2
  fi
  load_config
  old_custom_cc=${NETWORK_CUSTOM_CC:-auto}
  old_preset=${NETWORK_PRESET:-balanced}
  old_enabled=${ENABLE_NETWORK_TWEAKS:-0}
  domain_conflict_guard network "TCP congestion algorithm" || return 1
  cc_node=$(network_node_path net.ipv4.tcp_congestion_control)
  [ -r "$cc_node" ] || { echo "ERROR=TCP congestion-control node is not readable."; return 1; }
  current=$(cat "$cc_node" 2>/dev/null)
  [ -n "$current" ] || { echo "ERROR=Active TCP algorithm cannot be read."; return 1; }
  NETWORK_NODES_CONFIRMED=0 NETWORK_NODES_SKIPPED=0
  network_set_node net.ipv4.tcp_congestion_control "$wanted" || { echo "TCP_CC_APPLIED=0"; return 1; }
  after=$(cat "$cc_node" 2>/dev/null)
  if [ "$after" != "$wanted" ]; then
    echo "TCP_CC_APPLIED=0"
    echo "TCP_CC_ERROR=Kernel did not switch algorithms (requested=$wanted active=${after:-unreadable}). The current value was preserved; inspect the recovery journal before retrying."
    return 1
  fi
  # Preserve the user's intent: "auto" selects the kernel-preferred algorithm
  # for the current write but remains auto in config, so later profiles may
  # perform automatic selection rather than silently converting it to manual BBR.
  if ! set_config NETWORK_CUSTOM_CC "$requested" || ! set_config NETWORK_PRESET custom || ! set_config ENABLE_NETWORK_TWEAKS 1; then
    echo "ERROR=TCP algorithm changed but its profile could not be saved; attempting guarded restore."
    _restore_network_profile || echo "TCP recovery journal retained for manual review."
    set_config NETWORK_CUSTOM_CC "$old_custom_cc" >/dev/null 2>&1 || :
    set_config NETWORK_PRESET "$old_preset" >/dev/null 2>&1 || :
    set_config ENABLE_NETWORK_TWEAKS "$old_enabled" >/dev/null 2>&1 || :
    return 1
  fi
  after=$(cat "$cc_node" 2>/dev/null)
  if [ "$after" != "$wanted" ]; then
    echo "TCP_CC_REQUESTED=$wanted"
    echo "TCP_CC_ACTIVE=${after:-unreadable}"
    echo "TCP_CC_APPLIED=0"
    echo "TCP_CC_ERROR=The kernel or another active service reverted the selected algorithm after it was saved. HanniBomb will not keep forcing the sysctl."
    return 1
  fi
  echo "TCP_CC_SELECTION=$requested"
  echo "TCP_CC_REQUESTED=$wanted"
  echo "TCP_CC_ACTIVE=$after"
  echo "TCP_CC_APPLIED=1"
  echo "TCP buffer values and DNS settings were not changed by the algorithm selector."
  load_config
  [ "$ENABLE_NOTIFICATIONS" = 1 ] && notify_event_async "Algoritma TCP berhasil berubah menjadi $after." hannibomb-network "HanniBomb · TCP" >/dev/null 2>&1 || :
  return 0
}

apply_tcp_algorithm() {
  (
    network_tx_lock_acquire || exit 3
    trap 'network_tx_lock_release' 0
    _apply_tcp_algorithm "$@"
  )
}

choose_tcp_congestion() {
  # Preserve an explicit algorithm selected by the user across Balance/Game/
  # Streaming/Download preset changes. Previously this function always picked
  # BBR first, which silently overrode a saved Cubic/Reno choice on every preset.
  selection_mode=${1:-preserve}
  sysctl_root=$(tcp_sysctl_root)
  available=$(tcp_available_algorithms)
  if [ "$selection_mode" != auto ]; then
    configured_cc=${NETWORK_CUSTOM_CC:-auto}
    case "$configured_cc" in
      ''|auto) ;;
      *)
        if tcp_algorithm_supported "$configured_cc"; then
          printf '%s\n' "$configured_cc"
          return 0
        fi
        log "saved TCP algorithm '$configured_cc' is no longer available; falling back to kernel auto-selection"
        ;;
    esac
  fi
  # BBR is an automatic default only, never a forced override of a manual choice.
  for alg in bbr bbr2 cubic reno; do
    case " $available " in *" $alg "*) echo "$alg"; return 0 ;; esac
  done
  current=$(cat "$sysctl_root/net/ipv4/tcp_congestion_control" 2>/dev/null)
  [ -n "$current" ] && echo "$current"
}

tcp_watch_check() {
  load_config
  [ "$ENABLE_NETWORK_TWEAKS" = 1 ] || return 0
  [ "$NETWORK_CUSTOM_CC" != auto ] || return 0
  node=$(network_node_path net.ipv4.tcp_congestion_control) || return 0
  [ -r "$node" ] || return 0
  requested=$NETWORK_CUSTOM_CC
  active=$(cat "$node" 2>/dev/null)
  [ -n "$active" ] || return 0
  previous_active=$(sed -n '1p' "$TCP_MONITOR_STATE" 2>/dev/null)
  previous_requested=$(sed -n '2p' "$TCP_MONITOR_STATE" 2>/dev/null)
  timestamp=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo unknown)
  if [ "$active" != "$requested" ]; then
    if [ "$active" != "$previous_active" ] || [ "$requested" != "$previous_requested" ]; then
      printf '[%s] TCP drift observed: requested=%s active=%s. /proc/sys does not expose the writer PID; owner remains unattributed.\n' "$timestamp" "$requested" "$active" >> "$TCP_MONITOR_LOG"
      log "TCP drift observed requested=$requested active=$active; writer PID unavailable from procfs"
    fi
  elif [ -n "$previous_active" ] && [ "$previous_active" != "$requested" ]; then
    printf '[%s] TCP selection returned to requested=%s.\n' "$timestamp" "$requested" >> "$TCP_MONITOR_LOG"
    log "TCP selection returned to requested=$requested"
  fi
  tmp="$TCP_MONITOR_STATE.tmp"
  printf '%s\n%s\n%s\n' "$active" "$requested" "$timestamp" > "$tmp" 2>/dev/null && mv "$tmp" "$TCP_MONITOR_STATE" 2>/dev/null || rm -f "$tmp"
}

tcp_status_report() {
  # Read-only dashboard status; the periodic watcher owns drift journaling.
  node=$(network_node_path net.ipv4.tcp_congestion_control)
  available=$(tcp_available_algorithms)
  current=$(cat "$node" 2>/dev/null)
  [ -n "$current" ] || current=unknown
  exists=0; [ -e "$node" ] && exists=1
  readable=0; [ -r "$node" ] && readable=1
  writable_hint=0; [ -w "$node" ] && writable_hint=1
  echo "TCP_NODE_PATH=$node"
  echo "TCP_NODE_EXISTS=$exists"
  echo "TCP_NODE_READABLE=$readable"
  echo "TCP_NODE_WRITABLE_HINT=$writable_hint"
  configured=$NETWORK_CUSTOM_CC
  [ -n "$configured" ] || configured=auto
  matches=1
  if [ "$configured" != auto ] && [ "$current" != "$configured" ]; then matches=0; fi
  echo "TCP_AVAILABLE=${available:-not_exported_by_kernel}"
  echo "TCP_CURRENT=$current"
  echo "TCP_CONFIGURED=$configured"
  echo "TCP_MATCHES_CONFIG=$matches"
  if [ "$matches" = 0 ]; then
    echo "TCP_DRIFT=1"
    echo "TCP_OWNER_STATUS=external_or_kernel_writer_unattributed"
    echo "TCP_DRIFT_NOTE=Pilihan tersimpan ($configured) berbeda dari algoritma aktif ($current). Hanni mendeteksi perubahan, tetapi procfs tidak mengungkap PID penulis; tidak ada pemaksaan tulis berulang."
  else
    echo "TCP_DRIFT=0"
    echo "TCP_OWNER_STATUS=requested_value_active"
    echo "TCP_DRIFT_NOTE=Algoritma aktif sesuai pilihan tersimpan."
  fi
  echo "TCP_LAST_MONITOR_ACTIVE=$(sed -n '1p' "$TCP_MONITOR_STATE" 2>/dev/null)"
  echo "TCP_LAST_CHANGE_CHECK=$(sed -n '3p' "$TCP_MONITOR_STATE" 2>/dev/null)"
  echo "TCP_OWNER_ATTRIBUTION=unavailable_from_proc_sysctl"
  echo "TCP_SELECTION_MODE=manual-preserving-kernel-allowlist-and-write-readback"
}

_restore_network_profile() {
  [ -f "$NETWORK_BACKUP" ] || { echo "No HanniBomb TCP backup exists."; return 0; }
  domain_conflict_guard network "TCP sysctl" || return 1
  restored=0 skipped=0

  while IFS="$(printf '\t')" read -r node old; do
    [ -n "$node" ] || continue

    if ! network_path_is_allowed "$node"; then
      echo "PRESERVED $node: recovery path is outside the TCP allowlist."
      skipped=$((skipped + 1))
      continue
    fi

    expected=$(network_journal_value "$NETWORK_APPLIED" "$node")
    pending_expected=$(network_journal_value "$NETWORK_PENDING" "$node")
    old_normalized=$(network_normalize_value "$old")
    current=$(cat "$node" 2>/dev/null)
    current_normalized=$(network_normalize_value "$current")

    if [ -n "$current" ] && [ "$current_normalized" = "$old_normalized" ]; then
      echo "ALREADY_RESTORED $node=$old_normalized"
      restored=$((restored + 1))
      network_remove_pending_node "$node" || skipped=$((skipped + 1))
    elif [ -n "$current" ] && {
         { [ -n "$expected" ] && [ "$current_normalized" = "$expected" ]; } ||
         { [ -n "$pending_expected" ] && [ "$current_normalized" = "$pending_expected" ]; };
       }; then
      if printf '%s\n' "$old_normalized" > "$node" 2>/dev/null; then
        after=$(cat "$node" 2>/dev/null)
        after_normalized=$(network_normalize_value "$after")
        if [ -n "$after" ] && [ "$after_normalized" = "$old_normalized" ]; then
          echo "RESTORED $node=$old_normalized"
          restored=$((restored + 1))
          network_remove_pending_node "$node" || skipped=$((skipped + 1))
        else
          echo "PRESERVED $node: restore read-back mismatch (wanted=$old_normalized actual=$after_normalized)."
          skipped=$((skipped + 1))
        fi
      else
        echo "PRESERVED $node: kernel rejected restore."
        skipped=$((skipped + 1))
      fi
    else
      echo "PRESERVED $node: unavailable or changed outside HanniBomb."
      skipped=$((skipped + 1))
    fi
  done < "$NETWORK_BACKUP"

  if [ "$skipped" -eq 0 ]; then
    rm -f "$NETWORK_BACKUP" "$NETWORK_APPLIED" "$NETWORK_PENDING"
  else
    echo "Recovery backup retained at $NETWORK_BACKUP because one or more nodes were preserved."
  fi

  echo "Network restore finished; restored=$restored preserved=$skipped. DNS was not touched."
  [ "$skipped" -eq 0 ]
}


network_tx_pid_start() {
  [ -r "/proc/$1/stat" ] || return 1
  awk '{ sub(/^.*\) /, ""); print $20 }' "/proc/$1/stat" 2>/dev/null
}

network_tx_lock_write_owner() {
  lock_write_dir=$1
  lock_write_tmp="$lock_write_dir/.pid.tmp.$$"
  lock_write_start=$(network_tx_pid_start "$$")

  if ! printf '%s\n%s\n' "$$" "$lock_write_start" > "$lock_write_tmp" 2>/dev/null; then
    rm -f "$lock_write_tmp" 2>/dev/null || :
    return 1
  fi

  if ! mv "$lock_write_tmp" "$lock_write_dir/pid" 2>/dev/null; then
    rm -f "$lock_write_tmp" 2>/dev/null || :
    return 1
  fi

  [ "$(sed -n '1p' "$lock_write_dir/pid" 2>/dev/null)" = "$$" ]
}

network_tx_lock_acquire() {
  lock="$DATA_DIR/network.tx.lock"

  if [ -L "$lock" ]; then
    echo "TCP transaction lock is a symlink; refusing unsafe acquisition."
    return 1
  fi

  # mkdir is the atomic initial acquisition.
  if mkdir "$lock" 2>/dev/null; then
    if network_tx_lock_write_owner "$lock"; then
      return 0
    fi
    rm -f "$lock/.pid.tmp.$$" 2>/dev/null || :
    rmdir "$lock" 2>/dev/null || :
    echo "TCP transaction lock metadata could not be written."
    return 1
  fi

  # Never steal a lock while its owner metadata is incomplete.
  if [ ! -d "$lock" ] || [ -L "$lock" ]; then
    echo "TCP transaction lock changed concurrently or is not a safe directory."
    return 1
  fi

  if [ ! -f "$lock/pid" ] || [ -L "$lock/pid" ]; then
    echo "TCP transaction lock has missing/unsafe owner metadata; refusing to steal it."
    return 1
  fi

  owner=$(sed -n '1p' "$lock/pid" 2>/dev/null)
  owner_start=$(sed -n '2p' "$lock/pid" 2>/dev/null)
  lock_stale=0

  case "$owner" in
    ""|*[!0-9]*) lock_stale=1 ;;
  esac

  if [ "$lock_stale" -eq 0 ]; then
    if kill -0 "$owner" 2>/dev/null; then
      current_start=$(network_tx_pid_start "$owner")

      # A different starttime means this PID was reused.
      # If starttime cannot be verified, conservatively treat
      # the owner as alive rather than stealing the lock.
      if [ -n "$owner_start" ] &&
         [ -n "$current_start" ] &&
         [ "$owner_start" != "$current_start" ]; then
        lock_stale=1
      else
        echo "TCP transaction busy (pid=$owner); no competing write was started."
        return 1
      fi
    else
      lock_stale=1
    fi
  fi

  [ "$lock_stale" -eq 1 ] || return 1

  # Rename stale lock atomically. Only the process that
  # successfully renames this exact directory may reclaim it.
  stale_lock="$lock.stale.$$"
  stale_index=0

  while [ -e "$stale_lock" ]; do
    stale_index=$((stale_index + 1))
    stale_lock="$lock.stale.$$.${stale_index}"
  done

  if ! mv "$lock" "$stale_lock" 2>/dev/null; then
    echo "Stale lock changed concurrently; acquisition cancelled safely."
    return 1
  fi

  if mkdir "$lock" 2>/dev/null; then
    if network_tx_lock_write_owner "$lock"; then
      rm -rf "$stale_lock" 2>/dev/null || :
      return 0
    fi
    rm -f "$lock/.pid.tmp.$$" 2>/dev/null || :
    rmdir "$lock" 2>/dev/null || :
  fi

  rm -rf "$stale_lock" 2>/dev/null || :
  echo "Another transaction acquired the lock; this request was not started."
  return 1
}

network_tx_lock_release() {
  lock="$DATA_DIR/network.tx.lock"

  [ -d "$lock" ] || return 0
  [ ! -L "$lock" ] || return 1
  [ -f "$lock/pid" ] && [ ! -L "$lock/pid" ] || {
    echo "TCP lock release refused: owner metadata missing or unsafe."
    return 1
  }

  owner=$(sed -n '1p' "$lock/pid" 2>/dev/null)
  owner_start=$(sed -n '2p' "$lock/pid" 2>/dev/null)

  if [ "$owner" != "$$" ]; then
    echo "TCP lock release refused: current process is not the recorded owner."
    return 1
  fi

  self_start=$(network_tx_pid_start "$$")
  if [ -n "$owner_start" ] &&
     [ -n "$self_start" ] &&
     [ "$owner_start" != "$self_start" ]; then
    echo "TCP lock release refused: process identity does not match."
    return 1
  fi

  # Re-read ownership immediately before removal.
  owner_check=$(sed -n '1p' "$lock/pid" 2>/dev/null)
  start_check=$(sed -n '2p' "$lock/pid" 2>/dev/null)

  if [ "$owner_check" != "$owner" ] ||
     [ "$start_check" != "$owner_start" ]; then
    echo "TCP lock ownership changed; refusing to remove it."
    return 1
  fi

  rm -rf "$lock" 2>/dev/null
}

# When changing presets in-place, return nodes used only by the previous preset
# to their Hanni-recorded original value. This avoids sticky values without ever
# resetting the TCP congestion algorithm (the source of the BBR transition bug).

network_prune_inactive_profile_nodes() {
  prune_preset=$1

  for prune_key in net.ipv4.tcp_timestamps net.ipv4.tcp_mtu_probing net.core.netdev_max_backlog; do
    keep=0
    case "$prune_preset:$prune_key" in
      balanced:*) keep=1 ;;
      game:net.ipv4.tcp_timestamps|game:net.ipv4.tcp_mtu_probing) keep=1 ;;
      streaming:net.ipv4.tcp_mtu_probing) keep=1 ;;
      custom:net.ipv4.tcp_timestamps|custom:net.ipv4.tcp_mtu_probing) keep=1 ;;
    esac
    [ "$keep" = 1 ] && continue

    prune_node=$(network_node_path "$prune_key") || continue
    [ -f "$NETWORK_BACKUP" ] || continue

    prune_original=$(network_journal_value "$NETWORK_BACKUP" "$prune_node")
    prune_expected=$(network_journal_value "$NETWORK_APPLIED" "$prune_node")
    [ -n "$prune_original" ] || continue

    prune_current=$(cat "$prune_node" 2>/dev/null)
    prune_current_normalized=$(network_normalize_value "$prune_current")

    if [ -z "$prune_current_normalized" ]; then
      echo "PRESERVE $prune_key: current value unreadable during preset cleanup."
      NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
      continue
    fi

    # Reconcile an interrupted prune that already reached
    # the original value but did not finish its journals.
    if [ "$prune_current_normalized" = "$prune_original" ]; then
      if network_record_applied "$prune_node" "$prune_original" &&
         network_remove_pending_node "$prune_node"; then
        echo "ALREADY_RESTORED $prune_key=$prune_original"
      else
        echo "PRESERVE $prune_key: original value is active but journal reconciliation failed."
        NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
      fi
      continue
    fi

    if [ -z "$prune_expected" ]; then
      echo "PRESERVE $prune_key: no confirmed HanniBomb applied value exists."
      NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
      continue
    fi

    if [ "$prune_current_normalized" != "$prune_expected" ]; then
      echo "PRESERVE $prune_key: value changed outside HanniBomb; current=$prune_current_normalized original=$prune_original last_hanni=$prune_expected."
      NETWORK_NODES_EXTERNAL_PRESERVED=$(( ${NETWORK_NODES_EXTERNAL_PRESERVED:-0} + 1 ))
      NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
      continue
    fi

    # Write-ahead intent before touching the sysctl.
    if ! network_record_pending "$prune_node" "$prune_original"; then
      echo "PRESERVE $prune_key: unable to persist prune intent; no write performed."
      NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
      continue
    fi

    if printf '%s\n' "$prune_original" > "$prune_node" 2>/dev/null; then
      prune_after=$(cat "$prune_node" 2>/dev/null)
      prune_after_normalized=$(network_normalize_value "$prune_after")

      if [ -n "$prune_after_normalized" ] &&
         [ "$prune_after_normalized" = "$prune_original" ]; then
        if network_record_applied "$prune_node" "$prune_after_normalized" &&
           network_remove_pending_node "$prune_node"; then
          echo "RESET $prune_key=$prune_original (not part of $prune_preset preset)"
          NETWORK_NODES_CONFIRMED=$(( ${NETWORK_NODES_CONFIRMED:-0} + 1 ))
        else
          echo "PRESERVE $prune_key: sysctl restored but journal commit failed; pending marker retained."
          NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
        fi
      else
        echo "PRESERVE $prune_key: restore read-back mismatch; pending marker retained."
        NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
      fi
    else
      echo "PRESERVE $prune_key: write rejected; pending marker retained for guarded recovery."
      NETWORK_NODES_SKIPPED=$(( ${NETWORK_NODES_SKIPPED:-0} + 1 ))
    fi
  done
}

_apply_network_profile() {
  hanni_module_shutdown_requested && { echo "TCP profile apply cancelled: module disable/remove marker detected"; return 2; }
  load_config
  [ "$NETWORK_PRESET" = multitasking ] && NETWORK_PRESET=balanced
  [ "$ENABLE_NETWORK_TWEAKS" = 1 ] || { echo "TCP network tuning is OFF by explicit user choice; no network write performed."; return 0; }
  if ! domain_conflict_guard network "TCP tuning"; then
    echo "TCP_APPLY_STATUS=blocked_conflict"
    echo "TCP tuning is deferred because another active module may control the network domain; Hanni preference remains enabled."
    return 3
  fi
  case "$NETWORK_PRESET" in
    balanced|game|streaming|download|custom) ;;
    *) echo "Unknown network preset; skipped."; return 1 ;;
  esac
  echo "Applying HanniBomb network preset: $NETWORK_PRESET (supported kernel nodes only)."
  NETWORK_NODES_CONFIRMED=0
  NETWORK_NODES_SKIPPED=0
  NETWORK_NODES_EXTERNAL_PRESERVED=0
  cc=$(choose_tcp_congestion)
  if [ "$NETWORK_PRESET" = custom ] && [ "$NETWORK_CUSTOM_CC" != auto ]; then
    if ! tcp_algorithm_supported "$NETWORK_CUSTOM_CC"; then
      available=$(tcp_available_algorithms)
      echo "ERROR=TCP algorithm '$NETWORK_CUSTOM_CC' is not available on this kernel. Available: ${available:-not exposed}; active: $(cat "$(tcp_sysctl_root)/net/ipv4/tcp_congestion_control" 2>/dev/null). No TCP nodes were changed."
      return 2
    fi
    cc=$NETWORK_CUSTOM_CC
  fi
  if [ -n "$cc" ]; then
    cc_node=$(network_node_path net.ipv4.tcp_congestion_control)
    network_set_node net.ipv4.tcp_congestion_control "$cc" || { echo "TCP_CC_APPLIED=0"; return 1; }
    cc_after=$(cat "$cc_node" 2>/dev/null)
    if [ "$cc_after" != "$cc" ]; then
      echo "TCP_CC_APPLIED=0"
      echo "TCP_CC_ERROR=Kernel did not activate the requested algorithm (requested=$cc active=${cc_after:-unreadable}). No success is reported; restore the saved TCP state before retrying."
      return 1
    fi
    echo "TCP_CC_APPLIED=$cc_after"
  else
    echo "TCP_CC_APPLIED=0"
    echo "TCP_CC_ERROR=Kernel exposes no congestion-control algorithm to select."
    return 1
  fi
  case "$NETWORK_PRESET" in
    balanced)
      # Balanced network preset: moderate socket buffers and standard TCP features.
      # This is intentionally not a latency-max preset and never kills background apps.
      network_set_node net.ipv4.tcp_sack 1
      network_set_node net.ipv4.tcp_timestamps 1
      network_set_node net.ipv4.tcp_window_scaling 1
      network_set_node net.ipv4.tcp_mtu_probing 1
      network_set_node net.core.rmem_max 2097152
      network_set_node net.core.wmem_max 2097152
      network_set_node net.ipv4.tcp_rmem '4096 131072 2097152'
      network_set_node net.ipv4.tcp_wmem '4096 131072 2097152'
      network_set_node net.core.netdev_max_backlog 1024
      ;;
    game)
      # Conservative game preset: only stable TCP controls shared across Android kernels.
      # No fast-open/ECN/keepalive/port-reuse/backlog/IRQ or qdisc manipulation.
      network_set_node net.ipv4.tcp_sack 1
      network_set_node net.ipv4.tcp_timestamps 1
      network_set_node net.ipv4.tcp_window_scaling 1
      network_set_node net.ipv4.tcp_mtu_probing 1
      network_set_node net.core.rmem_max 2097152
      network_set_node net.core.wmem_max 2097152
      network_set_node net.ipv4.tcp_rmem '4096 131072 2097152'
      network_set_node net.ipv4.tcp_wmem '4096 131072 2097152'
      ;;
    streaming)
      network_set_node net.ipv4.tcp_sack 1
      network_set_node net.ipv4.tcp_window_scaling 1
      network_set_node net.ipv4.tcp_mtu_probing 1
      network_set_node net.core.rmem_max 4194304
      network_set_node net.core.wmem_max 4194304
      network_set_node net.ipv4.tcp_rmem '4096 131072 4194304'
      network_set_node net.ipv4.tcp_wmem '4096 131072 4194304'
      ;;
    download)
      network_set_node net.ipv4.tcp_sack 1
      network_set_node net.ipv4.tcp_window_scaling 1
      network_set_node net.core.rmem_max 4194304
      network_set_node net.core.wmem_max 4194304
      network_set_node net.ipv4.tcp_rmem '4096 262144 4194304'
      network_set_node net.ipv4.tcp_wmem '4096 262144 4194304'
      ;;
    custom)
      # Custom means the selected congestion algorithm plus a validated socket
      # buffer ceiling. The value is applied only to allowlisted kernel sysctls.
      buffer=$(network_auto_socket_buffer)
      case "$buffer" in *[!0-9]*|'') echo "ERROR=Automatic custom socket-buffer selection failed."; return 2 ;; esac
      set_config NETWORK_CUSTOM_BUFFER "$buffer" || { echo "ERROR=Could not save the automatic socket-buffer selection."; return 1; }
      echo "TCP_CUSTOM_BUFFER_POLICY=auto_mem_tier"
      echo "TCP_CUSTOM_BUFFER_SELECTED=$buffer"
      [ "$buffer" -ge 262144 ] 2>/dev/null && [ "$buffer" -le 16777216 ] 2>/dev/null || { echo "ERROR=Custom socket buffer must be 262144–16777216 bytes."; return 2; }
      network_set_node net.ipv4.tcp_sack 1
      network_set_node net.ipv4.tcp_timestamps 1
      network_set_node net.ipv4.tcp_window_scaling 1
      network_set_node net.ipv4.tcp_mtu_probing 1
      network_set_node net.core.rmem_max "$buffer"
      network_set_node net.core.wmem_max "$buffer"
      network_set_node net.ipv4.tcp_rmem "4096 131072 $buffer"
      network_set_node net.ipv4.tcp_wmem "4096 131072 $buffer"
      custom_buffer_failed=0
      for custom_key in net.core.rmem_max net.core.wmem_max net.ipv4.tcp_rmem net.ipv4.tcp_wmem; do
        case "$custom_key" in
          net.core.rmem_max|net.core.wmem_max) custom_expected=$buffer ;;
          net.ipv4.tcp_rmem|net.ipv4.tcp_wmem) custom_expected="4096 131072 $buffer" ;;
        esac
        custom_node=$(network_node_path "$custom_key")
        custom_actual=$(cat "$custom_node" 2>/dev/null)
        custom_actual_norm=$(network_normalize_value "$custom_actual")
        custom_expected_norm=$(network_normalize_value "$custom_expected")
        if [ -n "$custom_actual" ] && [ "$custom_actual_norm" = "$custom_expected_norm" ]; then
          echo "TCP_CUSTOM_BUFFER_NODE=$custom_key:verified"
        else
          custom_original=$(network_journal_value "$NETWORK_BACKUP" "$custom_node")
          custom_applied=$(network_journal_value "$NETWORK_APPLIED" "$custom_node")
          if [ -n "$custom_actual" ] &&
             [ -n "$custom_original" ] &&
             [ -n "$custom_applied" ] &&
             [ "$custom_actual_norm" != "$custom_original" ] &&
             [ "$custom_actual_norm" != "$custom_applied" ]; then
            echo "TCP_CUSTOM_BUFFER_NODE=$custom_key:preserved_external (actual=$custom_actual_norm)"
          else
            echo "TCP_CUSTOM_BUFFER_NODE=$custom_key:unverified (wanted=$custom_expected_norm actual=${custom_actual:-unreadable})"
            custom_buffer_failed=1
          fi
        fi
      done
      echo "TCP_CUSTOM_BUFFER_REQUESTED=$buffer"
      if [ "$custom_buffer_failed" -eq 0 ]; then
        echo "TCP_CUSTOM_BUFFER_APPLIED=1"
      else
        echo "TCP_CUSTOM_BUFFER_APPLIED=0"
        echo "TCP_CUSTOM_BUFFER_ERROR=One or more required socket-buffer nodes could not be read back at the requested value. Partial settings are recorded for guarded recovery."
        return 1
      fi
      ;;
  esac
  # Reconcile only inactive Hanni-owned buffer/boolean nodes; never touches TCP CC.
  network_prune_inactive_profile_nodes "$NETWORK_PRESET"
  echo "Network preset result: confirmed=$NETWORK_NODES_CONFIRMED skipped=$NETWORK_NODES_SKIPPED."
  echo "DNS, firewall, APN and radio state were not changed. IPv6 controls are diagnostics/opt-in only."
  if [ "$NETWORK_NODES_CONFIRMED" -eq 0 ]; then
    echo "TCP_APPLY_STATUS=not_applied"
    echo "No TCP sysctl write/value could be confirmed on this kernel; check the capability report."
    return 1
  fi
  if [ "$NETWORK_NODES_EXTERNAL_PRESERVED" -gt 0 ] &&
     [ "$NETWORK_NODES_SKIPPED" -eq "$NETWORK_NODES_EXTERNAL_PRESERVED" ]; then
    echo "TCP_APPLY_STATUS=partial_external_preserved"
    echo "All skipped nodes were confirmed external changes and were deliberately preserved; Hanni-owned verified settings remain journaled."
    return 0
  fi
  if [ "$NETWORK_NODES_SKIPPED" -gt 0 ]; then
    echo "TCP_APPLY_STATUS=partial"
    echo "Partial result: one or more nodes had genuine capability, read/write, verification, or journal errors; recovery remains pending."
    return 2
  fi
  echo "TCP_APPLY_STATUS=applied"
  return 0
}

restore_network_profile() {
  (
    network_tx_lock_acquire || exit 3
    trap 'network_tx_lock_release' 0
    _restore_network_profile "$@"
  )
}

apply_network_profile() {
  hanni_module_shutdown_requested && { echo "TCP profile apply cancelled before lock acquisition"; return 2; }
  if (
    network_tx_lock_acquire || exit 3
    trap 'network_tx_lock_release' 0
    _apply_network_profile "$@"
  ); then
    notify_feature_transition "Proses preset jaringan $NETWORK_PRESET selesai. Rincian verifikasi tersedia di log HanniBomb." hannibomb-network "HanniBomb · Network" || :
    return 0
  else
    return $?
  fi
}

dns_effective_mode() {
  mode=$(settings get global private_dns_mode 2>/dev/null)
  case "$mode" in ''|null) mode=$(settings get global private_dns_default_mode 2>/dev/null) ;; esac
  case "$mode" in ''|null) mode=opportunistic ;; esac
  case "$mode" in off|opportunistic|hostname) printf '%s\n' "$mode" ;; *) printf 'opportunistic\n' ;; esac
}

dns_runtime_status() {
  dump=$(dumpsys connectivity 2>/dev/null)
  lines=$(printf '%s\n' "$dump" | grep -iE 'private.?dns|dns.*(valid|active|strict)' | head -n 8 | tr '\r\n' '  ' | cut -c1-360)
  [ -n "$lines" ] && printf '%s\n' "$lines" || printf 'validation_not_exposed_by_ROM\n'
}

private_dns_status() {
  mode=$(settings get global private_dns_mode 2>/dev/null)
  host=$(settings get global private_dns_specifier 2>/dev/null)
  [ -n "$mode" ] || mode=unreadable
  [ -n "$host" ] || host=null
  effective=$(dns_effective_mode)
  runtime=$(dns_runtime_status | tr '\r\n' ' ' | sed 's/[[:space:]][[:space:]]*/ /g' | cut -c1-180)
  [ -n "$runtime" ] || runtime=validation_not_exposed_by_ROM
  # DNS audit also checks the active default-route tables, without changing routing
  # or claiming that a route alone proves end-to-end internet reachability.
  route4_info=$(network_default_route_info 4 2>/dev/null)
  route6_info=$(network_default_route_info 6 2>/dev/null)
  route4_state=$(printf '%s\n' "$route4_info" | cut -d '|' -f1)
  route6_state=$(printf '%s\n' "$route6_info" | cut -d '|' -f1)
  route4_iface=$(printf '%s\n' "$route4_info" | cut -d '|' -f2)
  route6_iface=$(printf '%s\n' "$route6_info" | cut -d '|' -f2)
  case "$route4_state" in available) route4_summary="IPv4 route aktif (${route4_iface:-interface tidak diketahui})" ;; no_default_route) route4_summary="IPv4 tanpa default route" ;; ip_unavailable|query_unsupported) route4_summary="IPv4 route tidak dapat dipastikan" ;; *) route4_summary="IPv4 status tidak diketahui" ;; esac
  case "$route6_state" in available) route6_summary="IPv6 route aktif (${route6_iface:-interface tidak diketahui})" ;; no_default_route) route6_summary="IPv6 tanpa default route" ;; ip_unavailable|query_unsupported) route6_summary="IPv6 route tidak dapat dipastikan" ;; *) route6_summary="IPv6 status tidak diketahui" ;; esac
  connection_status="$route4_summary; $route6_summary"
  audit_runtime="$runtime; koneksi: $connection_status"
  audit_runtime=$(printf '%s' "$audit_runtime" | cut -c1-360)
  audit_at=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo unknown)
  audit_tmp="$DNS_AUDIT_STATE.tmp"
  if printf '%s\n%s\n%s\n%s\n' "$effective" "$host" "$audit_runtime" "$audit_at" > "$audit_tmp" 2>/dev/null && mv "$audit_tmp" "$DNS_AUDIT_STATE" 2>/dev/null; then
    chmod 600 "$DNS_AUDIT_STATE" 2>/dev/null || :
  else
    rm -f "$audit_tmp"
    echo "ERROR=DNS audit result could not be saved; run Audit DNS again after checking /data/adb permissions."
    return 1
  fi
  echo "DNS_MODE=$effective"
  echo "DNS_HOST=$host"
  case "$runtime" in
    validation_not_exposed_by_ROM*) echo "DNS_RUNTIME=Audit selesai · ROM tidak mengekspos status validasi TLS; mode dan hostname Android berhasil dibaca. Koneksi: $connection_status." ;;
    *) echo "DNS_RUNTIME=Audit selesai · $runtime; koneksi: $connection_status" ;;
  esac
  echo "DNS_AUDIT_AT=$audit_at"
}

dns_save_pair() {
  dns_pair_out=$1 dns_pair_mode=$2 dns_pair_host=$3
  # State files are transactional records: reject directories/special files and verify
  # the final file before any associated Android setting is changed.
  if [ -e "$dns_pair_out" ] && [ ! -f "$dns_pair_out" ]; then return 1; fi
  dns_pair_tmp="$dns_pair_out.tmp"
  printf '%s\n%s\n' "$dns_pair_mode" "$dns_pair_host" > "$dns_pair_tmp" 2>/dev/null || { rm -f "$dns_pair_tmp"; return 1; }
  mv "$dns_pair_tmp" "$dns_pair_out" 2>/dev/null || { rm -f "$dns_pair_tmp"; return 1; }
  [ "$(sed -n '1p' "$dns_pair_out" 2>/dev/null)" = "$dns_pair_mode" ] && [ "$(sed -n '2p' "$dns_pair_out" 2>/dev/null)" = "$dns_pair_host" ]
}

dns_get_global() {
  dns_key=$1
  command -v settings >/dev/null 2>&1 || return 1
  dns_value=$(settings get global "$dns_key" 2>/dev/null) || return 1
  [ -n "$dns_value" ] || dns_value=null
  printf '%s\n' "$dns_value"
}

dns_set_host_value() {
  value=$1
  if [ "$value" = null ] || [ -z "$value" ]; then
    settings delete global private_dns_specifier >/dev/null 2>&1 || :
    after=$(dns_get_global private_dns_specifier) || return 1
    [ "$after" = null ]
  else
    settings put global private_dns_specifier "$value" >/dev/null 2>&1 || return 1
    after=$(dns_get_global private_dns_specifier) || return 1
    [ "$after" = "$value" ]
  fi
}

# Restore a complete Android Private DNS pair and verify both values.
# This is used as a rollback when SettingsProvider accepts only part of a transition.
dns_restore_pair_values() {
  restore_mode_arg=$1 restore_host_arg=$2
  dns_set_host_value "$restore_host_arg" || return 1
  restore_mode_check=$(dns_get_global private_dns_mode) || return 1
  if [ "$restore_mode_check" != "$restore_mode_arg" ]; then
    if [ "$restore_mode_arg" = null ] || [ -z "$restore_mode_arg" ]; then
      settings delete global private_dns_mode >/dev/null 2>&1 || :
    else
      settings put global private_dns_mode "$restore_mode_arg" >/dev/null 2>&1 || return 1
    fi
  fi
  restore_mode_check=$(dns_get_global private_dns_mode) || return 1
  restore_host_check=$(dns_get_global private_dns_specifier) || return 1
  [ "$restore_mode_check" = "$restore_mode_arg" ] && [ "$restore_host_check" = "$restore_host_arg" ]
}

dns_rollback_transition() {
  rollback_mode=$1 rollback_host=$2
  if dns_restore_pair_values "$rollback_mode" "$rollback_host"; then
    rm -f "$DNS_PENDING"
    echo "DNS_ROLLBACK=verified"
    return 0
  fi
  observed_mode=$(dns_get_global private_dns_mode 2>/dev/null || echo unknown)
  observed_host=$(dns_get_global private_dns_specifier 2>/dev/null || echo unknown)
  dns_save_pair "$DNS_LAST" "$observed_mode" "$observed_host" >/dev/null 2>&1 || :
  echo "DNS_ROLLBACK=unverified mode=$observed_mode hostname=$observed_host; recovery journal retained"
  return 1
}

apply_private_dns() {
  mode=$1 host=${2:-}
  load_config
  domain_conflict_guard dns "Android Private DNS" || return 1
  case "$mode" in off|opportunistic) ;;
    hostname)
      [ -n "$host" ] || { echo "Custom Private DNS hostname cannot be empty."; return 1; }
      [ "${#host}" -le 253 ] || { echo "Private DNS hostname exceeds 253 characters."; return 1; }
      printf '%s' "$host" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$' || {
        echo "Invalid Private DNS hostname; use DNS labels without empty labels or leading/trailing hyphens."; return 1;
      }
      printf '%s\n' "$host" | awk -F. '{for (i=1; i<=NF; i++) if (length($i)<1 || length($i)>63) exit 1}' || {
        echo "Invalid Private DNS hostname; each DNS label must be 1–63 characters."; return 1;
      }
      ;;
    *) echo "DNS mode not supported by this menu."; return 1 ;;
  esac

  command -v settings >/dev/null 2>&1 || { echo "Android settings command is unavailable; DNS was not changed."; return 1; }
  current_mode=$(dns_get_global private_dns_mode) || { echo "Cannot read Android private_dns_mode; DNS was not changed."; return 1; }
  current_host=$(dns_get_global private_dns_specifier) || { echo "Cannot read Android private_dns_specifier; DNS was not changed."; return 1; }
  [ ! -e "$DNS_PENDING" ] || { echo "A pending Private DNS transition exists; restore it before applying another request."; return 1; }

  if [ -e "$DNS_BACKUP" ]; then
    [ -f "$DNS_BACKUP" ] && [ -r "$DNS_BACKUP" ] || { echo "Private DNS backup path is invalid; no write performed."; return 1; }
    existing_original_mode=$(sed -n '1p' "$DNS_BACKUP" 2>/dev/null)
    existing_original_host=$(sed -n '2p' "$DNS_BACKUP" 2>/dev/null)
    [ -n "$existing_original_mode" ] && [ -n "$existing_original_host" ] || { echo "Private DNS backup is incomplete; no write performed."; return 1; }
    if [ "$current_mode" != "$existing_original_mode" ] || [ "$current_host" != "$existing_original_host" ]; then
      last_mode= last_host=
      if [ -f "$DNS_LAST" ] && [ -r "$DNS_LAST" ]; then
        last_mode=$(sed -n '1p' "$DNS_LAST" 2>/dev/null)
        last_host=$(sed -n '2p' "$DNS_LAST" 2>/dev/null)
      fi
      [ -n "$last_mode" ] && [ -n "$last_host" ] && [ "$current_mode" = "$last_mode" ] && [ "$current_host" = "$last_host" ] || {
        echo "Current Private DNS differs from the original and last HanniBomb state; preserving external settings."; return 1;
      }
    fi
  else
    dns_save_pair "$DNS_BACKUP" "$current_mode" "$current_host" || { echo "Unable to save Private DNS backup; no Android setting changed."; return 1; }
  fi

  backup_mode=$(sed -n '1p' "$DNS_BACKUP" 2>/dev/null)
  backup_host=$(sed -n '2p' "$DNS_BACKUP" 2>/dev/null)
  [ -n "$backup_mode" ] && [ -n "$backup_host" ] || { echo "Private DNS backup is incomplete; no write performed."; return 1; }
  target_host=null
  [ "$mode" != hostname ] || target_host=$host
  dns_save_pair "$DNS_PENDING" "$mode" "$target_host" || { echo "Unable to persist pending Private DNS state; no Android setting changed."; return 1; }

  # Keep the pair coherent: hostname first for strict mode; clear stale hostname for Auto/Off.
  if ! dns_set_host_value "$target_host"; then
    echo "Android did not confirm the Private DNS hostname write; attempting to restore the previous pair."
    dns_rollback_transition "$current_mode" "$current_host" || :
    return 1
  fi

  if [ "$current_mode" != "$mode" ] && ! settings put global private_dns_mode "$mode" >/dev/null 2>&1; then
    echo "Android rejected the Private DNS mode write; attempting to roll back the hostname too."
    dns_rollback_transition "$current_mode" "$current_host" || :
    return 1
  fi

  result_mode=$(dns_get_global private_dns_mode) || result_mode=unknown
  result_host=$(dns_get_global private_dns_specifier) || result_host=unknown
  if [ "$result_mode" != "$mode" ] || [ "$result_host" != "$target_host" ]; then
    echo "Private DNS read-back mismatch (requested mode=$mode hostname=$target_host; observed mode=$result_mode hostname=$result_host). Rolling back the partial transition."
    dns_rollback_transition "$current_mode" "$current_host" || :
    return 1
  fi
  if ! dns_save_pair "$DNS_LAST" "$result_mode" "$result_host"; then
    echo "Private DNS changed but the applied-state journal could not be verified; attempting rollback."
    dns_rollback_transition "$current_mode" "$current_host" || :
    return 1
  fi
  rm -f "$DNS_PENDING"
  log "Private DNS explicitly changed: mode=$result_mode hostname=$result_host"
  notify_feature_transition "Private DNS berhasil diubah: mode=$result_mode, hostname=$result_host." hannibomb-dns "HanniBomb · Private DNS"
  echo "DNS_APPLIED=1"
  echo "DNS_MODE=$result_mode"
  echo "DNS_HOST=$result_host"
  echo "Android Settings Provider accepted and read back the DNS pair. Live TLS/provider validation is not implied; use Audit DNS to inspect ConnectivityService."
}

restore_private_dns() {
  if [ ! -e "$DNS_BACKUP" ]; then
    [ ! -e "$DNS_PENDING" ] || { echo "Private DNS has a pending record but no original backup; preserving for manual review."; return 1; }
    echo "No HanniBomb Private DNS backup exists."; return 0
  fi
  domain_conflict_guard dns "Android Private DNS" || return 1
  [ -f "$DNS_BACKUP" ] && [ -r "$DNS_BACKUP" ] || { echo "Private DNS backup path is invalid; preserving current DNS."; return 1; }
  old_mode=$(sed -n '1p' "$DNS_BACKUP")
  old_host=$(sed -n '2p' "$DNS_BACKUP")
  [ -n "$old_mode" ] && [ -n "$old_host" ] || { echo "Private DNS backup is incomplete; preserving current DNS."; return 1; }
  current_mode=$(dns_get_global private_dns_mode) || { echo "Cannot read current Android Private DNS mode; recovery backup retained."; return 1; }
  current_host=$(dns_get_global private_dns_specifier) || { echo "Cannot read current Android Private DNS hostname; recovery backup retained."; return 1; }
  expected_mode= expected_host= pending_mode= pending_host=
  if [ -f "$DNS_LAST" ]; then
    expected_mode=$(sed -n '1p' "$DNS_LAST" 2>/dev/null)
    expected_host=$(sed -n '2p' "$DNS_LAST" 2>/dev/null)
  fi
  if [ -f "$DNS_PENDING" ]; then
    pending_mode=$(sed -n '1p' "$DNS_PENDING" 2>/dev/null)
    pending_host=$(sed -n '2p' "$DNS_PENDING" 2>/dev/null)
  fi

  if [ "$current_mode" = "$old_mode" ] && [ "$current_host" = "$old_host" ]; then
    echo "Private DNS already equals its original state; clearing stale recovery records."
    rm -f "$DNS_BACKUP" "$DNS_LAST" "$DNS_PENDING"
    return 0
  fi

  owned=0
  if [ -f "$DNS_LAST" ] && [ "$current_mode" = "$expected_mode" ] && [ "$current_host" = "$expected_host" ]; then
    owned=1
  elif [ -f "$DNS_PENDING" ] && [ -n "$pending_mode" ] && [ -n "$pending_host" ]; then
    # Hostname is written before mode. If interrupted mid-transition, each current
    # field must equal an original, target, or previously recorded HanniBomb value.
    mode_known=0 host_known=0
    if [ "$current_mode" = "$old_mode" ] || [ "$current_mode" = "$pending_mode" ] || { [ -n "$expected_mode" ] && [ "$current_mode" = "$expected_mode" ]; }; then mode_known=1; fi
    if [ "$current_host" = "$old_host" ] || [ "$current_host" = "$pending_host" ] || { [ -n "$expected_host" ] && [ "$current_host" = "$expected_host" ]; }; then host_known=1; fi
    [ "$mode_known" = 1 ] && [ "$host_known" = 1 ] && owned=1
  fi
  [ "$owned" = 1 ] || { echo "Private DNS changed outside HanniBomb or current state is unknown; original backup retained and current DNS preserved."; return 1; }

  # Record the restore target before changing either field. This lets a later retry
  # recognize a partial restore (e.g. hostname reverted, mode write interrupted).
  dns_save_pair "$DNS_PENDING" "$old_mode" "$old_host" || { echo "Unable to persist Private DNS restore intent; no setting changed."; return 1; }
  if ! dns_set_host_value "$old_host"; then echo "Android rejected the Private DNS hostname restore; backup retained."; return 1; fi
  if [ -n "$old_mode" ] && [ "$old_mode" != null ]; then
    settings put global private_dns_mode "$old_mode" >/dev/null 2>&1 || { echo "Android rejected the DNS mode restore; backup retained."; return 1; }
  else
    settings delete global private_dns_mode >/dev/null 2>&1 || { echo "Android rejected the DNS mode reset; backup retained."; return 1; }
  fi
  check_mode=$(dns_get_global private_dns_mode) || check_mode=unknown
  check_host=$(dns_get_global private_dns_specifier) || check_host=unknown
  if [ "$check_mode" = "$old_mode" ] && [ "$check_host" = "$old_host" ]; then
    echo "Private DNS restored to previous Android settings."
    notify_feature_transition "Private DNS berhasil dipulihkan ke pengaturan sebelumnya." hannibomb-dns "HanniBomb · DNS dipulihkan"
    rm -f "$DNS_BACKUP" "$DNS_LAST" "$DNS_PENDING"
  else
    echo "Private DNS restore could not be verified; backup retained."
    return 1
  fi
}

network_report() {
  echo "=== HanniBomb network diagnostics ==="
  echo "TCP tuning enabled=$ENABLE_NETWORK_TWEAKS preset=$NETWORK_PRESET"
  echo "Wi-Fi scan throttle: $(wifi_throttle_status)"
  echo "Private DNS: $(settings get global private_dns_mode 2>/dev/null) / $(settings get global private_dns_specifier 2>/dev/null) (network presets do not modify DNS)"
  echo "Available TCP congestion controls: $(cat /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null || echo unavailable)"
  echo "Current TCP congestion control: $(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || echo unavailable)"
  echo "Active routes:"
  if command -v ip >/dev/null 2>&1; then ip route 2>/dev/null | head -n 12; else echo "ip utility unavailable."; fi
  echo "Interfaces (short counters):"
  if command -v ip >/dev/null 2>&1; then ip -s link 2>/dev/null | head -n 32; else echo "ip utility unavailable."; fi
  echo "No DNS, IPv6, firewall, APN or radio-state change is automatic."
}

network_advanced_report() {
  echo "=== HanniBomb advanced network capability report ==="
  echo "IPv4 routes:"; ip -4 route show 2>/dev/null || echo unavailable
  echo "IPv6 routes:"; ip -6 route show 2>/dev/null || echo unavailable
  echo "IPv6 addresses:"; ip -6 addr show 2>/dev/null | head -n 40 || echo unavailable
  echo "TCP algorithms: $(cat /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null || echo unavailable)"
  echo "Default qdisc: $(cat /proc/sys/net/core/default_qdisc 2>/dev/null || echo unavailable)"
  echo "Conntrack usage: $(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo unavailable) / $(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || echo unavailable)"
  echo "tc binary: $(command -v tc 2>/dev/null || echo unavailable)"
  if command -v tc >/dev/null 2>&1; then echo "Current qdisc (read-only):"; tc qdisc show 2>/dev/null | head -n 40; fi
  echo "Socket summary:"
  if command -v ss >/dev/null 2>&1; then ss -s 2>/dev/null; elif command -v netstat >/dev/null 2>&1; then netstat -an 2>/dev/null | head -n 25; else echo "ss/netstat unavailable"; fi
  echo "DNS mode/hostname: $(settings get global private_dns_mode 2>/dev/null) / $(settings get global private_dns_specifier 2>/dev/null)"
  echo "Diagnostics above are read-only. Optional tc shaping and DSCP marking are separate manual opt-ins; neither is enabled by default."
}

network_proc_route_info() {
  family=$1
  proc_root=/proc/net
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_PROC_NET_ROOT:-}" ]; then proc_root=$HB_PROC_NET_ROOT; fi
  case "$family" in
    4)
      proc_file="$proc_root/route"
      [ -r "$proc_file" ] || return 1
      proc_line=$(awk 'function baddev(d){return d=="lo" || d ~ /^(dummy|ifb)[0-9]*$/} NR>1 && $2=="00000000" && $4 ~ /[13579bBdDfF]$/ && !baddev($1) {print $1 "|" $7; found=1; exit} END {if (!found) exit 2}' "$proc_file" 2>/dev/null)
      [ -n "$proc_line" ] || return 2
      proc_dev=${proc_line%%\|*}; proc_metric=${proc_line#*\|}
      printf 'available|%s|%s (proc route%s)' "$proc_dev" "$proc_dev" "${proc_metric:+ · metric $proc_metric}"
      ;;
    6)
      proc_file="$proc_root/ipv6_route"
      [ -r "$proc_file" ] || return 1
      proc_line=$(awk 'function baddev(d){return d=="lo" || d ~ /^(dummy|ifb)[0-9]*$/} tolower($1)=="00000000000000000000000000000000" && ($2=="00" || $2=="0") && $9 ~ /[13579bBdDfF]$/ && $10!="" && !baddev($10) {print $10 "|" $6; found=1; exit} END {if (!found) exit 2}' "$proc_file" 2>/dev/null)
      [ -n "$proc_line" ] || return 2
      proc_dev=${proc_line%%\|*}; proc_metric=${proc_line#*\|}
      printf 'available|%s|%s (proc route%s)' "$proc_dev" "$proc_dev" "${proc_metric:+ · metric $proc_metric}"
      ;;
  esac
}

network_default_route_info() {
  family=$1
  case "$family" in 4|6) ;; *) printf 'invalid|—|Invalid address family'; return 2 ;; esac
  route_output=
  route_rc=127
  if command -v ip >/dev/null 2>&1; then
    route_output=$(ip "-$family" route show default 2>/dev/null); route_rc=$?
    if [ "$route_rc" -ne 0 ] && [ "$family" = 4 ]; then
      route_output=$(ip route show default 2>/dev/null); route_rc=$?
    fi
  fi
  if [ "$route_rc" -ne 0 ] && command -v toybox >/dev/null 2>&1; then
    route_output=$(toybox ip "-$family" route show default 2>/dev/null); route_rc=$?
  fi
  route_output=$(printf '%s' "$route_output" | tr '\r\t' '  ' | sed 's/[[:space:]]*$//')
  if [ "$route_rc" -eq 0 ] && [ -n "$route_output" ]; then
    route_output=$(printf '%s\n' "$route_output" | awk '
      function baddev(d){return d=="lo" || d ~ /^(dummy|ifb)[0-9]*$/}
      /(^|[[:space:]])(unreachable|blackhole|prohibit|throw)([[:space:]]|$)/ {next}
      {dev=""; for(i=1;i<NF;i++) if($i=="dev") dev=$(i+1); if(dev=="" || !baddev(dev)){print; exit}}
    ')
  fi
  # Some vendor ip builds return an empty/unsupported result despite a populated
  # kernel route table. Check procfs read-only before reporting a family absent.
  if [ -z "$route_output" ]; then
    proc_info=$(network_proc_route_info "$family" 2>/dev/null); proc_rc=$?
    if [ "$proc_rc" -eq 0 ] && [ -n "$proc_info" ]; then
      printf '%s' "$proc_info"
      return 0
    fi
    if [ "$proc_rc" -eq 2 ]; then
      printf 'no_default_route|—|Tidak ada default route IPv%s pada koneksi aktif' "$family"
      return 0
    fi
    if [ "$route_rc" -eq 127 ] && [ "$proc_rc" -eq 1 ]; then
      printf 'ip_unavailable|—|Utilitas ip/toybox dan tabel route IPv%s tidak tersedia' "$family"
      return 0
    fi
    if [ "$route_rc" -ne 0 ] && [ "$proc_rc" -eq 1 ]; then
      printf 'query_unsupported|—|Perintah route IPv%s tidak didukung ROM dan proc route tidak dapat dibaca' "$family"
      return 0
    fi
    if [ "$route_rc" -eq 0 ]; then
      printf 'no_default_route|—|Tidak ada default route IPv%s pada koneksi aktif' "$family"
      return 0
    fi
    printf 'query_unsupported|—|Status default route IPv%s tidak dapat dipastikan' "$family"
    return 0
  fi
  if [ "$route_rc" -ne 0 ]; then
    printf 'query_unsupported|—|Perintah route IPv%s tidak didukung' "$family"
    return 0
  fi
  route_dev=$(printf '%s\n' "$route_output" | awk '{for(i=1;i<=NF;i++) if($i=="dev" && (i+1)<=NF){print $(i+1); exit}}')
  route_via=$(printf '%s\n' "$route_output" | awk '{for(i=1;i<=NF;i++) if($i=="via" && (i+1)<=NF){print $(i+1); exit}}')
  route_metric=$(printf '%s\n' "$route_output" | awk '{for(i=1;i<=NF;i++) if($i=="metric" && (i+1)<=NF){print $(i+1); exit}}')
  route_summary="${route_dev:-interface unknown}"
  [ -z "$route_via" ] || route_summary="$route_summary · via $route_via"
  [ -z "$route_metric" ] || route_summary="$route_summary · metric $route_metric"
  printf 'available|%s|%s' "${route_dev:-—}" "$route_summary"
}
network_ping_test() {
  target=${1:-one.one.one.one}
  family=${2:-}
  load_config
  [ -n "$family" ] || family=$NETWORK_IP_FAMILY
  case "$family" in ipv4|ipv6|dual) ;; *) echo "Invalid IP family selection."; return 2 ;; esac
  # Reject option-like input as well as shell metacharacters; target is passed to a privileged ping.
  case "$target" in ''|-*|*[!A-Za-z0-9._:-]*) echo "Invalid host/IP or option-like target."; return 1 ;; esac
  command -v ping >/dev/null 2>&1 || { echo "ping utility unavailable."; return 1; }
  is_ipv4_literal=0
  is_ipv6_literal=0
  printf '%s' "$target" | grep -Eq '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' && is_ipv4_literal=1
  printf '%s' "$target" | grep -q ':' && is_ipv6_literal=1
  case "$family" in
    ipv4) [ "$is_ipv6_literal" = 0 ] || { echo "IPv4 mode cannot test an IPv6 literal. Use an IPv4 address or a hostname with an A record."; return 2; } ;;
    ipv6) [ "$is_ipv4_literal" = 0 ] || { echo "IPv6 mode cannot test an IPv4 literal. Use an IPv6 address or a hostname with an AAAA record."; return 2; } ;;
  esac
  ping_one() {
    pf=$1
    case "$pf" in ipv4) flag=-4 ;; ipv6) flag=-6 ;; *) return 2 ;; esac
    echo "--- Ping $pf -> $target (4 packets; diagnostic only) ---"
    ping "$flag" -c 4 -W 2 "$target" 2>&1
    return $?
  }
  case "$family" in
    ipv4) ping_one ipv4; return $? ;;
    ipv6) ping_one ipv6; return $? ;;
    dual)
      if [ "$is_ipv4_literal" = 1 ]; then
        echo "Dual Stack requested with an IPv4 literal; testing IPv4 only. Use a hostname with A and AAAA records to compare both families."
        ping_one ipv4
        return $?
      elif [ "$is_ipv6_literal" = 1 ]; then
        echo "Dual Stack requested with an IPv6 literal; testing IPv6 only. Use a hostname with A and AAAA records to compare both families."
        ping_one ipv6
        return $?
      fi
      ping_one ipv4; rc4=$?
      ping_one ipv6; rc6=$?
      echo "DUAL_RESULT=ipv4:$rc4 ipv6:$rc6 (0=ping responded)"
      [ "$rc4" -eq 0 ] || [ "$rc6" -eq 0 ]
      ;;
  esac
}

# Optional qdisc shaping: only replaces a noqueue root qdisc, because restoring a vendor qdisc
# with unknown parameters would be unsafe. Rate is deliberately bounded to 2–100 Mbit/s.
tc_status() {
  command -v tc >/dev/null 2>&1 || { echo "tc unavailable"; return 1; }
  iface=${1:-}
  if [ -z "$iface" ]; then iface=$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}'); fi
  case "$iface" in ''|*[!A-Za-z0-9_.:-]*) echo "No valid default interface detected"; return 1 ;; esac
  echo "interface=$iface"
  tc qdisc show dev "$iface" 2>/dev/null | head -n 8
}

apply_tc_shaping() {
  hanni_module_shutdown_requested && { echo "Traffic shaping apply cancelled: module disable/remove marker detected"; return 2; }
  domain_conflict_guard network "traffic shaping" || return 1
  iface=$1 rate=$2
  case "$iface" in ''|*[!A-Za-z0-9_.:-]*) echo "Invalid network interface."; return 1 ;; esac
  case "$rate" in *[!0-9]*|'') echo "Rate must be integer Mbit/s from 2 to 100."; return 1 ;; esac
  [ "$rate" -ge 2 ] 2>/dev/null && [ "$rate" -le 100 ] 2>/dev/null || { echo "Rate must be 2–100 Mbit/s."; return 1; }
  command -v tc >/dev/null 2>&1 || { echo "tc is unavailable; no qdisc change made."; return 1; }
  line=$(tc qdisc show dev "$iface" 2>/dev/null | awk '/ root/ {print; exit}')
  [ -n "$line" ] || { echo "Root qdisc could not be read; no change made."; return 1; }
  if [ -f "$TC_STATE" ]; then
    saved_iface=$(sed -n '1p' "$TC_STATE" 2>/dev/null)
    saved_rate=$(sed -n '2p' "$TC_STATE" 2>/dev/null)
    lowered=$(printf '%s' "$line" | tr 'A-Z' 'a-z')
    if [ "$saved_iface" = "$iface" ] && [ "$saved_rate" = "$rate" ] && printf '%s\n' "$lowered" | grep -q "qdisc tbf 8001: root" && printf '%s\n' "$lowered" | grep -q "rate ${rate}mbit"; then
      echo "Traffic shaping already active and tracked at ${rate} Mbit/s on $iface."; return 0
    fi
    echo "A traffic-shaping recovery record already exists ($saved_iface / ${saved_rate} Mbit/s). Restore or inspect it before applying another qdisc."; return 1
  fi
  case "$line" in
    *"qdisc tbf 8001: root"*)
      echo "A TBF qdisc with HanniBomb's handle exists but no recovery record is present; refusing to assume ownership."; return 1 ;;
  esac
  kind=$(printf '%s\n' "$line" | awk '{print $2}')
  [ "$kind" = noqueue ] || { echo "Safety stop: root qdisc is '$kind', not noqueue. Existing/vendor qdisc will not be replaced."; return 1; }
  # Persist intent before the qdisc mutation. If persistence fails, do not touch networking.
  if [ -e "$TC_STATE" ] && [ ! -f "$TC_STATE" ]; then
    echo "tc recovery path is not a regular file; qdisc was not changed."; return 1
  fi
  tc_tmp="$TC_STATE.tmp"
  if ! printf '%s\n%s\n' "$iface" "$rate" > "$tc_tmp" 2>/dev/null || ! mv "$tc_tmp" "$TC_STATE" 2>/dev/null; then
    rm -f "$tc_tmp"
    echo "Unable to persist tc recovery record; qdisc was not changed."; return 1
  fi
  [ "$(sed -n '1p' "$TC_STATE" 2>/dev/null)" = "$iface" ] && [ "$(sed -n '2p' "$TC_STATE" 2>/dev/null)" = "$rate" ] || {
    echo "tc recovery record failed verification; qdisc was not changed."; return 1;
  }
  hanni_module_shutdown_requested && { echo "Traffic shaping apply cancelled before qdisc mutation; recovery record retained"; return 2; }
  if tc qdisc replace dev "$iface" root handle 8001: tbf rate "${rate}mbit" burst 32kbit latency 50ms 2>/dev/null; then
    after=$(tc qdisc show dev "$iface" 2>/dev/null | awk '/ root/ {print; exit}')
    lowered_after=$(printf '%s' "$after" | tr 'A-Z' 'a-z')
    if printf '%s\n' "$lowered_after" | grep -q 'qdisc tbf 8001: root' && printf '%s\n' "$lowered_after" | grep -q "rate ${rate}mbit"; then
      echo "TC_SHAPING=applied interface=$iface rate=${rate}Mbit"
      log "tc TBF shaping applied on $iface at $rate Mbit/s; original root qdisc was noqueue"
      notify_feature_transition "Traffic shaping berhasil diterapkan pada $iface dengan laju ${rate} Mbit/s." hannibomb-network "HanniBomb · Traffic"
      return 0
    fi
    echo "tc command returned success but read-back did not verify the requested TBF; recovery record retained for inspection."
    return 1
  fi
  # Some tc wrappers may mutate state and still return an error. Keep the record unless
  # read-back confirms the original noqueue root remained untouched.
  after=$(tc qdisc show dev "$iface" 2>/dev/null | awk '/ root/ {print; exit}' | tr 'A-Z' 'a-z')
  case "$after" in *"qdisc noqueue "*) rm -f "$TC_STATE"; echo "tc rejected the qdisc and no mutation is visible; stale recovery record removed." ;;
    *) echo "tc returned failure and current qdisc differs from noqueue; recovery record retained for inspection." ;; esac
  return 1
}

restore_tc_shaping() {
  domain_conflict_guard network "traffic shaping restore" || return 1
  [ -f "$TC_STATE" ] || { set_config ENABLE_TC_SHAPING 0; echo "No HanniBomb tc shaping state recorded."; return 0; }
  command -v tc >/dev/null 2>&1 || { echo "tc is unavailable; recovery record retained."; return 1; }
  iface=$(sed -n '1p' "$TC_STATE" 2>/dev/null)
  rate=$(sed -n '2p' "$TC_STATE" 2>/dev/null)
  case "$iface" in ''|*[!A-Za-z0-9_.:-]*) echo "Saved interface invalid; preserving state."; return 1 ;; esac
  case "$rate" in *[!0-9]*|'') echo "Saved tc rate invalid; preserving state."; return 1 ;; esac
  [ "$rate" -ge 2 ] 2>/dev/null && [ "$rate" -le 100 ] 2>/dev/null || { echo "Saved tc rate is outside the HanniBomb range; preserving qdisc and recovery state."; return 1; }
  line=$(tc qdisc show dev "$iface" 2>/dev/null | awk '/ root/ {print; exit}')
  lowered_line=$(printf '%s' "$line" | tr 'A-Z' 'a-z')
  case "$lowered_line" in
    *"qdisc tbf 8001: root"*)
      printf '%s\n' "$lowered_line" | grep -q "rate ${rate}mbit" || { echo "Current TBF rate differs from HanniBomb's record; preserving qdisc and recovery state."; set_config ENABLE_TC_SHAPING 0; return 1; }
      if tc qdisc del dev "$iface" root >/dev/null 2>&1; then
        after=$(tc qdisc show dev "$iface" 2>/dev/null | awk '/ root/ {print; exit}')
        after_lower=$(printf '%s' "$after" | tr 'A-Z' 'a-z')
        case "$after_lower" in *"qdisc noqueue "*)
          rm -f "$TC_STATE"; set_config ENABLE_TC_SHAPING 0
          echo "TC_SHAPING=restored interface=$iface original_qdisc=noqueue"
          log "tc shaping removed from $iface; default noqueue root verified"
          notify_feature_transition "Traffic shaping dipulihkan pada $iface; antrean default kembali aktif." hannibomb-network "HanniBomb · Traffic dipulihkan"
          return 0 ;;
        esac
        echo "Qdisc deleted but the default root did not read back as noqueue; recovery record retained."
        set_config ENABLE_TC_SHAPING 0
        return 1
      fi
      echo "tc rejected qdisc restore; backup preserved."; set_config ENABLE_TC_SHAPING 0; return 1 ;;
    *"qdisc noqueue "*)
      # After reboot the kernel may already have returned to its original qdisc.
      rm -f "$TC_STATE"; set_config ENABLE_TC_SHAPING 0
      echo "TC_SHAPING=already_restored interface=$iface original_qdisc=noqueue"
      return 0 ;;
    *)
      echo "Current qdisc differs from HanniBomb's TBF; preserving it and keeping recovery record."; set_config ENABLE_TC_SHAPING 0; return 1 ;;
  esac
}

# DSCP rules live in a uniquely named mangle chain and only mark the user-selected port.
# They are opt-in, capability checked, and removed without flushing other firewall chains.
clear_dscp_rules() {
  [ -f "$DSCP_STATE" ] || return 0
  load_config
  failed=0
  tab=$(printf '\t')
  while IFS="$tab" read -r family saved_port saved_value saved_protocol; do
    case "$family" in
      iptables|ip6tables) ;;
      '') failed=1; continue ;;
      *) failed=1; continue ;;
    esac
    if ! command -v "$family" >/dev/null 2>&1; then failed=1; continue; fi

    # v1.4.0 state files only stored the family. Fall back to config for legacy rows.
    case "$saved_port" in ''|*[!0-9]*) saved_port=$DSCP_PORT ;; esac
    case "$saved_value" in ''|*[!0-9]*) saved_value=$DSCP_VALUE ;; esac
    case "$saved_protocol" in tcp|udp|both) ;; *) saved_protocol=$DSCP_PROTOCOL ;; esac
    case "$saved_port" in ''|*[!0-9]*) failed=1; continue ;; esac
    case "$saved_value" in ''|*[!0-9]*) failed=1; continue ;; esac
    [ "$saved_port" -ge 1 ] 2>/dev/null && [ "$saved_port" -le 65535 ] 2>/dev/null || { failed=1; continue; }
    [ "$saved_value" -ge 0 ] 2>/dev/null && [ "$saved_value" -le 63 ] 2>/dev/null || { failed=1; continue; }

    chain_rc=0
    chain_dump=$("$family" -t mangle -S HANNIBOMB_QOS 2>/dev/null) || chain_rc=$?
    output_rc=0
    output_dump=$("$family" -t mangle -S OUTPUT 2>/dev/null) || output_rc=$?
    if [ "$output_rc" -ne 0 ]; then failed=1; continue; fi
    jump_count=$(printf '%s\n' "$output_dump" | grep -Fxc -- '-A OUTPUT -j HANNIBOMB_QOS' 2>/dev/null || :)
    case "$jump_count" in ''|*[!0-9]*) failed=1; continue ;; esac
    if [ "$jump_count" -gt 1 ]; then
      # Duplicate references may have been added by another actor; do not guess ownership.
      failed=1; continue
    fi

    if [ "$chain_rc" -ne 0 ]; then
      # An OUTPUT reference without a verifiable chain is not safe to modify.
      [ "$jump_count" -eq 0 ] || failed=1
      continue
    fi

    expected_tcp="-A HANNIBOMB_QOS -p tcp --dport $saved_port -j DSCP --set-dscp $saved_value"
    expected_tcp_canon="-A HANNIBOMB_QOS -p tcp -m tcp --dport $saved_port -j DSCP --set-dscp $saved_value"
    expected_udp="-A HANNIBOMB_QOS -p udp --dport $saved_port -j DSCP --set-dscp $saved_value"
    expected_udp_canon="-A HANNIBOMB_QOS -p udp -m udp --dport $saved_port -j DSCP --set-dscp $saved_value"
    case "$saved_protocol" in
      tcp) expected_count=1; expected_one=$expected_tcp; expected_two= ;;
      udp) expected_count=1; expected_one=$expected_udp; expected_two= ;;
      both) expected_count=2; expected_one=$expected_tcp; expected_two=$expected_udp ;;
      *) failed=1; continue ;;
    esac
    seen_tcp=0 seen_udp=0 conflict=0 actual_count=0
    while IFS= read -r rule_line; do
      case "$rule_line" in
        '-N HANNIBOMB_QOS') : ;;
        "$expected_tcp"|"$expected_tcp_canon")
          if [ "$saved_protocol" = udp ] || [ "$seen_tcp" -eq 1 ]; then conflict=1
          else seen_tcp=1; actual_count=$((actual_count + 1)); fi ;;
        "$expected_udp"|"$expected_udp_canon")
          if [ "$saved_protocol" = tcp ] || [ "$seen_udp" -eq 1 ]; then conflict=1
          else seen_udp=1; actual_count=$((actual_count + 1)); fi ;;
        '-A HANNIBOMB_QOS '*) conflict=1 ;;
        '') : ;;
        *) conflict=1 ;;
      esac
    done <<EOF
$chain_dump
EOF
    case "$saved_protocol" in
      tcp) seen_one=$seen_tcp; seen_two=0 ;;
      udp) seen_one=$seen_udp; seen_two=0 ;;
      both) seen_one=$seen_tcp; seen_two=$seen_udp ;;
    esac
    # A partial install is recoverable, but unknown/duplicate rules are never deleted.
    if [ "$conflict" -ne 0 ] || [ "$actual_count" -gt "$expected_count" ]; then
      failed=1; continue
    fi

    # Remove only the exact jump after the complete chain has been validated.
    if [ "$jump_count" -eq 1 ]; then
      "$family" -t mangle -D OUTPUT -j HANNIBOMB_QOS >/dev/null 2>&1 || { failed=1; continue; }
    fi
    if [ "$seen_one" -eq 1 ]; then
      case "$expected_one" in
        "$expected_tcp") "$family" -t mangle -D HANNIBOMB_QOS -p tcp --dport "$saved_port" -j DSCP --set-dscp "$saved_value" >/dev/null 2>&1 || { failed=1; continue; } ;;
        "$expected_udp") "$family" -t mangle -D HANNIBOMB_QOS -p udp --dport "$saved_port" -j DSCP --set-dscp "$saved_value" >/dev/null 2>&1 || { failed=1; continue; } ;;
      esac
    fi
    if [ "$seen_two" -eq 1 ]; then
      "$family" -t mangle -D HANNIBOMB_QOS -p udp --dport "$saved_port" -j DSCP --set-dscp "$saved_value" >/dev/null 2>&1 || { failed=1; continue; }
    fi
    "$family" -t mangle -X HANNIBOMB_QOS >/dev/null 2>&1 || { failed=1; continue; }
  done < "$DSCP_STATE"
  if [ "$failed" -eq 0 ]; then rm -f "$DSCP_STATE"; else log "DSCP cleanup incomplete or ownership conflict detected; preserving DSCP state record."; fi
  [ "$failed" -eq 0 ]
}

apply_dscp_profile() {
  hanni_module_shutdown_requested && { echo "DSCP apply cancelled: module disable/remove marker detected"; return 2; }
  domain_conflict_guard network "DSCP firewall rules" || return 1
  load_config
  [ "$ENABLE_DSCP" = 1 ] || { echo "DSCP marking is OFF; no firewall rule change."; return 0; }
  case "$DSCP_PORT" in *[!0-9]*|'') echo "Invalid DSCP port."; return 1 ;; esac
  [ "$DSCP_PORT" -ge 1 ] 2>/dev/null && [ "$DSCP_PORT" -le 65535 ] 2>/dev/null || { echo "DSCP port must be 1–65535."; return 1; }
  case "$DSCP_VALUE" in *[!0-9]*|'') echo "Invalid DSCP value."; return 1 ;; esac
  [ "$DSCP_VALUE" -ge 0 ] 2>/dev/null && [ "$DSCP_VALUE" -le 63 ] 2>/dev/null || { echo "DSCP value must be 0–63."; return 1; }
  case "$DSCP_PROTOCOL" in tcp|udp|both) ;; *) echo "Invalid DSCP protocol."; return 1 ;; esac
  if ! clear_dscp_rules; then
    echo "Existing DSCP cleanup is incomplete; no new rules were installed. Recovery state was preserved."
    return 1
  fi
  families=""
  for family in iptables ip6tables; do
    hanni_module_shutdown_requested && { echo "DSCP apply cancelled before firewall mutation; recovery state retained"; return 2; }
    command -v "$family" >/dev/null 2>&1 || continue
    if "$family" -t mangle -S HANNIBOMB_QOS >/dev/null 2>&1; then
      echo "$family has an existing HANNIBOMB_QOS chain not owned by this run; refusing to alter it."; continue
    fi
    hanni_module_shutdown_requested && { echo "DSCP apply cancelled before chain creation"; return 2; }
    "$family" -t mangle -N HANNIBOMB_QOS >/dev/null 2>&1 || continue
    # Persist ownership before adding rules so interrupted/partial installs are recoverable.
    if ! printf '%s\t%s\t%s\t%s\n' "$family" "$DSCP_PORT" "$DSCP_VALUE" "$DSCP_PROTOCOL" >> "$DSCP_STATE"; then
      "$family" -t mangle -X HANNIBOMB_QOS >/dev/null 2>&1 || :
      echo "$family could not save a recovery record; DSCP setup aborted."
      restore_dscp_profile >/dev/null 2>&1 || :
      return 1
    fi
    ok=1
    for proto in $([ "$DSCP_PROTOCOL" = both ] && echo "tcp udp" || echo "$DSCP_PROTOCOL"); do
      hanni_module_shutdown_requested && { echo "DSCP apply interrupted before rule append; recovery state retained"; return 2; }
      if ! "$family" -t mangle -A HANNIBOMB_QOS -p "$proto" --dport "$DSCP_PORT" -j DSCP --set-dscp "$DSCP_VALUE" >/dev/null 2>&1; then ok=0; break; fi
    done
    if [ "$ok" = 1 ]; then
      hanni_module_shutdown_requested && { echo "DSCP apply interrupted before OUTPUT jump; recovery state retained"; return 2; }
      if ! "$family" -t mangle -I OUTPUT 1 -j HANNIBOMB_QOS >/dev/null 2>&1; then ok=0; fi
    fi
    # Read back the chain and output jump: never tell the UI success on command exit alone.
    if [ "$ok" = 1 ]; then
      chain_dump=$("$family" -t mangle -S HANNIBOMB_QOS 2>/dev/null) || ok=0
      output_dump=$("$family" -t mangle -S OUTPUT 2>/dev/null) || ok=0
      for proto in $([ "$DSCP_PROTOCOL" = both ] && echo "tcp udp" || echo "$DSCP_PROTOCOL"); do
        expected="-A HANNIBOMB_QOS -p $proto --dport $DSCP_PORT -j DSCP --set-dscp $DSCP_VALUE"
        expected_canon="-A HANNIBOMB_QOS -p $proto -m $proto --dport $DSCP_PORT -j DSCP --set-dscp $DSCP_VALUE"
        if ! printf '%s\n' "$chain_dump" | grep -Fqx -- "$expected" && ! printf '%s\n' "$chain_dump" | grep -Fqx -- "$expected_canon"; then ok=0; fi
      done
      jump_count=$(printf '%s\n' "$output_dump" | grep -Fxc -- '-A OUTPUT -j HANNIBOMB_QOS' 2>/dev/null || :)
      [ "$jump_count" = 1 ] || ok=0
    fi
    if [ "$ok" = 1 ]; then
      families="${families}${family} "
      echo "DSCP rule installed and verified: $family $DSCP_PROTOCOL port $DSCP_PORT -> DSCP $DSCP_VALUE"
    else
      echo "$family DSCP rule install/read-back failed; attempting safe rollback."
      if ! clear_dscp_rules; then
        echo "Partial DSCP setup remains due to an ownership conflict; recovery record retained."
        set_config ENABLE_DSCP 0
        return 1
      fi
      families=""
      break
    fi
  done
  if [ -n "$families" ] && [ -f "$DSCP_STATE" ]; then
    log "DSCP marking enabled: port=$DSCP_PORT protocol=$DSCP_PROTOCOL value=$DSCP_VALUE families=$(tr '\n' ' ' < "$DSCP_STATE")"
    notify_feature_transition "DSCP berhasil diterapkan pada port $DSCP_PORT ($DSCP_PROTOCOL)." hannibomb-network "HanniBomb · DSCP"
    echo "DSCP marking installed and verified only for port $DSCP_PORT. Network QoS may ignore DSCP; no latency improvement is guaranteed."
    return 0
  fi
  [ ! -f "$DSCP_STATE" ] || { echo "DSCP setup did not fully verify; recovery state retained."; set_config ENABLE_DSCP 0; return 1; }
  set_config ENABLE_DSCP 0
  echo "No compatible iptables/ip6tables DSCP target succeeded; DSCP remains disabled."; return 1
}

restore_dscp_profile() {
  domain_conflict_guard network "DSCP firewall restore" || return 1
  # An explicit restore disables future automatic reapply even if a third-party rule
  # forces us to retain the recovery record for manual cleanup.
  set_config ENABLE_DSCP 0
  if [ -f "$DSCP_STATE" ]; then
    clear_dscp_rules
    [ ! -f "$DSCP_STATE" ] || { echo "DSCP state cleanup could not be verified; backup retained and automatic reapply disabled."; return 1; }
  fi
  set_config ENABLE_DSCP 0
  echo "DSCP rules owned by HanniBomb were removed where available. Other firewall chains were not flushed."
  notify_feature_transition "Aturan DSCP milik HanniBomb telah dipulihkan/dihapus." hannibomb-network "HanniBomb · DSCP dipulihkan"
}

# Android PackageManager cache pruning. This only asks Android to trim app caches
# toward a free-space target; it never removes app data, user files, ART cache, or system files.
# Per-app network recovery helpers: owner UID targeting, reversible rules,
# no app data changes. These affect network packets only and require iptables owner/DSCP support.
package_uid_for_network() {
  pkg=$1
  case "$pkg" in ''|*[!A-Za-z0-9._]*|.*|*..*|*.) echo "ERROR=invalid package name"; return 2 ;; esac
  uid_text=$(pm list packages -U "$pkg" 2>/dev/null | sed -n "s/^package:${pkg} .*uid:[[:space:]]*\([0-9][0-9]*\).*$/\1/p" | head -n 1)
  [ -n "$uid_text" ] || uid_text=$(cmd package list packages -U "$pkg" 2>/dev/null | sed -n "s/^package:${pkg} .*uid:[[:space:]]*\([0-9][0-9]*\).*$/\1/p" | head -n 1)
  case "$uid_text" in ''|*[!0-9]*) echo "ERROR=PackageManager could not resolve a numeric UID for $pkg"; return 1 ;; esac
  printf '%s\n' "$uid_text"
}

app_qos_restore() {
  domain_conflict_guard network "per-app QoS restore" || return 1
  restore_pkg=${1:-}
  [ -f "$APP_QOS_STATE" ] || { echo "No HanniBomb per-app QoS rules are recorded."; return 0; }
  case "$restore_pkg" in ''|*[!A-Za-z0-9._]*|.*|*..*|*.) [ "$restore_pkg" = ALL ] || { echo "ERROR=enter a valid package name or ALL to restore"; return 2; } ;; esac
  tmp="$APP_QOS_STATE.tmp"; : > "$tmp" || return 1
  removed=0 kept=0 failed=0
  while IFS="$(printf '\t')" read -r family uid dscp pkg; do
    [ -n "$family" ] || continue
    if [ "$restore_pkg" = ALL ] || [ "$pkg" = "$restore_pkg" ]; then
      case "$family" in iptables|ip6tables) ;; *) printf '%s\t%s\t%s\t%s\n' "$family" "$uid" "$dscp" "$pkg" >> "$tmp"; kept=$((kept+1)); continue ;; esac
      case "$uid:$dscp" in *[!0-9:]*) printf '%s\t%s\t%s\t%s\n' "$family" "$uid" "$dscp" "$pkg" >> "$tmp"; kept=$((kept+1)); continue ;; esac
      if command -v "$family" >/dev/null 2>&1 && "$family" -t mangle -D OUTPUT -m owner --uid-owner "$uid" -j DSCP --set-dscp "$dscp" >/dev/null 2>&1; then
        removed=$((removed+1)); log "per-app QoS restored package=$pkg uid=$uid family=$family"
      else
        printf '%s\t%s\t%s\t%s\n' "$family" "$uid" "$dscp" "$pkg" >> "$tmp"; kept=$((kept+1)); failed=$((failed+1))
      fi
    else
      printf '%s\t%s\t%s\t%s\n' "$family" "$uid" "$dscp" "$pkg" >> "$tmp"; kept=$((kept+1))
    fi
  done < "$APP_QOS_STATE"
  if [ "$kept" -eq 0 ]; then rm -f "$APP_QOS_STATE" "$tmp"; else mv "$tmp" "$APP_QOS_STATE" || return 1; fi
  echo "APP_QOS_RESTORED=$removed APP_QOS_RETAINED=$kept"
  [ "$removed" -gt 0 ] && notify_feature_transition "Aturan QoS per aplikasi dipulihkan: $removed; tersisa=$kept." hannibomb-network "HanniBomb · App QoS"
  [ "$failed" -eq 0 ]
}

app_qos_apply() {
  domain_conflict_guard network "per-app QoS" || return 1
  pkg=$1 dscp=${2:-46}
  case "$dscp" in ''|*[!0-9]*) echo "ERROR=DSCP value must be 0–63"; return 2 ;; esac
  [ "$dscp" -ge 0 ] 2>/dev/null && [ "$dscp" -le 63 ] 2>/dev/null || { echo "ERROR=DSCP value must be 0–63"; return 2; }
  uid=$(package_uid_for_network "$pkg") || { echo "$uid"; return 1; }
  # Replace only this package's own recorded rule; other packages and external rules remain untouched.
  app_qos_restore "$pkg" >/dev/null 2>&1 || { echo "ERROR=previous rule for this package could not be restored; no new rule applied"; return 1; }
  applied=0 external=0
  for family in iptables ip6tables; do
    command -v "$family" >/dev/null 2>&1 || continue
    if "$family" -t mangle -C OUTPUT -m owner --uid-owner "$uid" -j DSCP --set-dscp "$dscp" >/dev/null 2>&1; then
      echo "ALREADY_PRESENT $family UID=$uid DSCP=$dscp (existing rule not claimed by HanniBomb)"
      external=$((external+1)); continue
    fi
    # Journal the intended rule first so an interrupted apply can still be cleaned up later.
    [ -f "$APP_QOS_STATE" ] || : > "$APP_QOS_STATE"
    printf '%s\t%s\t%s\t%s\n' "$family" "$uid" "$dscp" "$pkg" >> "$APP_QOS_STATE" || { echo "ERROR=unable to save QoS recovery state"; return 1; }
    if "$family" -t mangle -I OUTPUT 1 -m owner --uid-owner "$uid" -j DSCP --set-dscp "$dscp" >/dev/null 2>&1; then
      applied=$((applied+1)); log "per-app QoS applied package=$pkg uid=$uid dscp=$dscp family=$family"
      echo "APPLIED $family package=$pkg uid=$uid dscp=$dscp"
    else
      # Remove only this failed journal row; any rule inserted by the other family remains recoverable.
      awk -F '\t' -v f="$family" -v u="$uid" -v d="$dscp" -v p="$pkg" '!( $1==f && $2==u && $3==d && $4==p )' "$APP_QOS_STATE" > "$APP_QOS_STATE.tmp" && mv "$APP_QOS_STATE.tmp" "$APP_QOS_STATE"
      echo "SKIP $family: kernel/iptables does not support owner+DSCP rule for this device."
    fi
  done
  if [ "$applied" -gt 0 ] || [ "$external" -gt 0 ]; then
    echo "APP_QOS_RESULT=applied=$applied already_present=$external package=$pkg"
    notify_feature_transition "Aturan QoS aplikasi berhasil diproses untuk $pkg (baru=$applied, sudah_ada=$external)." hannibomb-network "HanniBomb · App QoS"
    return 0
  fi
  echo "ERROR=no compatible iptables/DSCP rule could be applied; see kernel support and root log"
  return 1
}

app_isolate_restore() {
  domain_conflict_guard network "per-app isolation restore" || return 1
  restore_pkg=${1:-}
  [ -f "$APP_ISOLATE_STATE" ] || { echo "No HanniBomb app-isolation rules are recorded."; return 0; }
  case "$restore_pkg" in ''|*[!A-Za-z0-9._]*|.*|*..*|*.) [ "$restore_pkg" = ALL ] || { echo "ERROR=enter a valid package name or ALL to restore"; return 2; } ;; esac
  tmp="$APP_ISOLATE_STATE.tmp"; : > "$tmp" || return 1
  removed=0 kept=0 failed=0
  while IFS="$(printf '\t')" read -r family uid pkg; do
    [ -n "$family" ] || continue
    if [ "$restore_pkg" = ALL ] || [ "$pkg" = "$restore_pkg" ]; then
      case "$family" in iptables|ip6tables) ;; *) printf '%s\t%s\t%s\n' "$family" "$uid" "$pkg" >> "$tmp"; kept=$((kept+1)); continue ;; esac
      case "$uid" in ''|*[!0-9]*) printf '%s\t%s\t%s\n' "$family" "$uid" "$pkg" >> "$tmp"; kept=$((kept+1)); continue ;; esac
      if command -v "$family" >/dev/null 2>&1 && "$family" -D OUTPUT -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1; then
        removed=$((removed+1)); log "app isolation restored package=$pkg uid=$uid family=$family"
      else
        printf '%s\t%s\t%s\n' "$family" "$uid" "$pkg" >> "$tmp"; kept=$((kept+1)); failed=$((failed+1))
      fi
    else
      printf '%s\t%s\t%s\n' "$family" "$uid" "$pkg" >> "$tmp"; kept=$((kept+1))
    fi
  done < "$APP_ISOLATE_STATE"
  if [ "$kept" -eq 0 ]; then rm -f "$APP_ISOLATE_STATE" "$tmp"; else mv "$tmp" "$APP_ISOLATE_STATE" || return 1; fi
  echo "APP_ISOLATE_RESTORED=$removed APP_ISOLATE_RETAINED=$kept"
  [ "$removed" -gt 0 ] && notify_feature_transition "Aturan isolasi aplikasi dipulihkan: $removed; tersisa=$kept." hannibomb-network "HanniBomb · App Isolation"
  [ "$failed" -eq 0 ]
}

app_isolate_block() {
  domain_conflict_guard network "per-app isolation" || return 1
  pkg=$1
  uid=$(package_uid_for_network "$pkg") || { echo "$uid"; return 1; }
  [ "$uid" -ge 10000 ] 2>/dev/null || { echo "ERROR=network isolation is limited to app UIDs >=10000 to avoid accidentally blocking Android core services (UID=$uid)"; return 2; }
  app_isolate_restore "$pkg" >/dev/null 2>&1 || { echo "ERROR=previous isolation rule for this package could not be restored"; return 1; }
  applied=0
  for family in iptables ip6tables; do
    command -v "$family" >/dev/null 2>&1 || continue
    if "$family" -C OUTPUT -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1; then
      echo "ALREADY_PRESENT $family UID=$uid (existing rule not claimed by HanniBomb)"; continue
    fi
    [ -f "$APP_ISOLATE_STATE" ] || : > "$APP_ISOLATE_STATE"
    printf '%s\t%s\t%s\n' "$family" "$uid" "$pkg" >> "$APP_ISOLATE_STATE" || { echo "ERROR=unable to save isolation recovery state"; return 1; }
    if "$family" -I OUTPUT 1 -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1; then
      applied=$((applied+1)); log "app network isolation applied package=$pkg uid=$uid family=$family"
      echo "APPLIED $family OUTPUT REJECT for package=$pkg uid=$uid"
    else
      awk -F '\t' -v f="$family" -v u="$uid" -v p="$pkg" '!( $1==f && $2==u && $3==p )' "$APP_ISOLATE_STATE" > "$APP_ISOLATE_STATE.tmp" && mv "$APP_ISOLATE_STATE.tmp" "$APP_ISOLATE_STATE"
      echo "SKIP $family: unable to apply per-UID OUTPUT rule."
    fi
  done
  if [ "$applied" -gt 0 ]; then
    echo "APP_ISOLATE_RESULT=blocked_outbound_family_rules=$applied package=$pkg"
    notify_feature_transition "Aturan isolasi jaringan berhasil diterapkan untuk $pkg (keluarga aturan=$applied)." hannibomb-network "HanniBomb · App Isolation"
    return 0
  fi
  echo "ERROR=no compatible per-UID firewall rule could be applied; no package files or permissions were changed"
  return 1
}

app_network_reapply() {
  domain_conflict_guard network "per-app network rule reapply" || { echo "APP_NETWORK_REAPPLY=0 SKIPPED=conflict"; return 1; }
  # Rebuild only HanniBomb-recorded app rules after boot, and only if PackageManager
  # still maps that exact package to the same UID (protects against UID reuse).
  reapplied=0 skipped=0
  if [ -f "$APP_QOS_STATE" ]; then
    while IFS="$(printf '\t')" read -r family uid dscp pkg; do
      [ -n "$family" ] || continue
      case "$family" in iptables|ip6tables) ;; *) skipped=$((skipped+1)); continue ;; esac
      case "$uid:$dscp:$pkg" in *[!A-Za-z0-9._:-]*) skipped=$((skipped+1)); continue ;; esac
      current_uid=$(package_uid_for_network "$pkg" 2>/dev/null)
      [ "$current_uid" = "$uid" ] || { log "app QoS reapply skipped: package UID changed/missing for $pkg (saved=$uid current=${current_uid:-unknown})"; skipped=$((skipped+1)); continue; }
      command -v "$family" >/dev/null 2>&1 || { skipped=$((skipped+1)); continue; }
      if "$family" -t mangle -C OUTPUT -m owner --uid-owner "$uid" -j DSCP --set-dscp "$dscp" >/dev/null 2>&1 || "$family" -t mangle -I OUTPUT 1 -m owner --uid-owner "$uid" -j DSCP --set-dscp "$dscp" >/dev/null 2>&1; then
        reapplied=$((reapplied+1))
      else skipped=$((skipped+1)); fi
    done < "$APP_QOS_STATE"
  fi
  if [ -f "$APP_ISOLATE_STATE" ]; then
    while IFS="$(printf '\t')" read -r family uid pkg; do
      [ -n "$family" ] || continue
      case "$family" in iptables|ip6tables) ;; *) skipped=$((skipped+1)); continue ;; esac
      case "$uid:$pkg" in *[!A-Za-z0-9._:-]*) skipped=$((skipped+1)); continue ;; esac
      [ "$uid" -ge 10000 ] 2>/dev/null || { skipped=$((skipped+1)); continue; }
      current_uid=$(package_uid_for_network "$pkg" 2>/dev/null)
      [ "$current_uid" = "$uid" ] || { log "app isolation reapply skipped: package UID changed/missing for $pkg (saved=$uid current=${current_uid:-unknown})"; skipped=$((skipped+1)); continue; }
      command -v "$family" >/dev/null 2>&1 || { skipped=$((skipped+1)); continue; }
      if "$family" -C OUTPUT -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1 || "$family" -I OUTPUT 1 -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1; then
        reapplied=$((reapplied+1))
      else skipped=$((skipped+1)); fi
    done < "$APP_ISOLATE_STATE"
  fi
  echo "APP_NETWORK_REAPPLY=$reapplied SKIPPED=$skipped"
  log "per-app network rules after boot: reapplied=$reapplied skipped=$skipped"
}

cache_free_kb() {
  df -Pk /data 2>/dev/null | awk 'END { if (NF >= 4 && $4 ~ /^[0-9]+$/) print $4 }'
}

cache_clean() {
  cache_target=${1:-2G}
  cache_origin=${2:-manual}
  case "$cache_target" in 1G|2G|3G|4G|5G|6G|7G|8G) ;; *) echo "ERROR=cache target must be between 1G and 8G"; return 2 ;; esac
  pm_bin=$(command -v pm 2>/dev/null)
  [ -n "$pm_bin" ] || { [ -x /system/bin/pm ] && pm_bin=/system/bin/pm; }
  [ -n "$pm_bin" ] || { echo "ERROR=Android Package Manager command pm is unavailable"; log "cache cleaner skipped: pm command unavailable"; return 1; }
  before_kb=$(cache_free_kb)
  echo "CACHE_TARGET_FREE=$cache_target"
  echo "CACHE_METHOD=PackageManager trim-caches (app data is preserved)"
  [ -n "$before_kb" ] && echo "CACHE_FREE_BEFORE_MB=$((before_kb / 1024))" || echo "CACHE_FREE_BEFORE_MB=unknown"
  cache_out=$("$pm_bin" trim-caches "$cache_target" 2>&1); cache_rc=$?
  [ -n "$cache_out" ] && printf 'CACHE_PACKAGE_MANAGER_OUTPUT=%s\n' "$cache_out"
  after_kb=$(cache_free_kb)
  [ -n "$after_kb" ] && echo "CACHE_FREE_AFTER_MB=$((after_kb / 1024))" || echo "CACHE_FREE_AFTER_MB=unknown"
  if [ -n "$before_kb" ] && [ -n "$after_kb" ]; then
    gained_kb=$((after_kb - before_kb))
    [ "$gained_kb" -ge 0 ] || gained_kb=0
    echo "CACHE_FREE_GAIN_MB=$((gained_kb / 1024))"
  else
    echo "CACHE_FREE_GAIN_MB=unknown"
  fi
  now=$(date +%s 2>/dev/null); case "$now" in *[!0-9]*|'') now=0 ;; esac
  human_now=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)
  if [ "$cache_origin" = auto ]; then last_file=$CACHE_AUTO_LAST_RUN; else last_file=$CACHE_LAST_RUN; fi
  printf '%s\n%s\n' "$now" "${human_now:-unknown}" > "$last_file" 2>/dev/null
  if [ "$cache_rc" -eq 0 ]; then
    echo "CACHE_RESULT=PackageManager accepted the trim request; actual reclaimed space is shown above and may be 0 MB."
    log "cache trim accepted origin=$cache_origin target=$cache_target free_before_kb=${before_kb:-unknown} free_after_kb=${after_kb:-unknown}"
    notify_feature_transition "Pembersihan cache diterima Package Manager: target $cache_target; ruang kosong ${after_kb:-unknown} KB." hannibomb-cache "HanniBomb · Cache"
  else
    echo "CACHE_RESULT=PackageManager rejected the trim request (exit=$cache_rc); no manual file deletion was attempted."
    log "cache trim failed origin=$cache_origin target=$cache_target exit=$cache_rc output=${cache_out:-empty}"
  fi
  return "$cache_rc"
}

cache_auto_maintenance() {
  load_config
  [ "$ENABLE_AUTO_CACHE_CLEAN" = 1 ] || return 0
  case "$CACHE_AUTO_MIN_FREE_GB:$CACHE_AUTO_TARGET_FREE_GB" in
    *[!0-9:]*|'' ) log "auto cache cleaner skipped: invalid configured thresholds"; return 1 ;;
  esac
  [ "$CACHE_AUTO_TARGET_FREE_GB" -gt "$CACHE_AUTO_MIN_FREE_GB" ] 2>/dev/null || { log "auto cache cleaner skipped: target must be greater than min-free threshold"; return 1; }
  now=$(date +%s 2>/dev/null); case "$now" in *[!0-9]*|'') return 0 ;; esac
  last=$(sed -n '1p' "$CACHE_AUTO_LAST_RUN" 2>/dev/null)
  case "$last" in *[!0-9]*|'') last=0 ;; esac
  [ "$last" -gt 0 ] 2>/dev/null && [ $((now - last)) -lt 86400 ] 2>/dev/null && return 0
  free_kb=$(cache_free_kb)
  case "$free_kb" in *[!0-9]*|'') log "auto cache cleaner skipped: could not read free space on /data"; return 0 ;; esac
  min_kb=$((CACHE_AUTO_MIN_FREE_GB * 1024 * 1024))
  if [ "$free_kb" -ge "$min_kb" ]; then return 0; fi
  log "auto cache cleaner threshold reached: free_mb=$((free_kb / 1024)) min_gb=$CACHE_AUTO_MIN_FREE_GB target_gb=$CACHE_AUTO_TARGET_FREE_GB"
  cache_clean "${CACHE_AUTO_TARGET_FREE_GB}G" auto >> "$LOG" 2>&1
}

thermal_report() {
  load_config
  read_signals
  echo "===== HanniBomb read-only thermal report ====="
  echo "Android thermal status=${THERMAL_STATUS}; AI conservative threshold=${AI_THERMAL_STATUS_LIMIT}"
  echo "Battery temperature raw=${BATTERY_TEMP} (dumpsys battery uses tenths of a degree Celsius)"
  if [ "$SOC_TEMP_TENTHS" != unknown ]; then
    echo "CPU/SoC max=${SOC_TEMP_TENTHS} tenths °C ($(awk -v t="$SOC_TEMP_TENTHS" 'BEGIN {printf "%.1f", t/10}')°C) type=${SOC_TEMP_TYPE}"
  else
    echo "CPU/SoC max=unknown (no recognized readable CPU/SoC/GPU/MediaTek AP thermal zone)"
  fi
  echo "Temperature protection: read-only. Hanni does not write thermal services, HAL, thermal-zone nodes, or frequency caps. Android thermal protection remains active."
  thermal_root=/sys/class/thermal
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_THERMAL_SYSFS_ROOT:-}" ]; then thermal_root=$HB_THERMAL_SYSFS_ROOT; fi
  zone_count=0
  for zone in "$thermal_root"/thermal_zone*; do
    [ -d "$zone" ] || continue
    [ -r "$zone/temp" ] || continue
    raw=$(cat "$zone/temp" 2>/dev/null)
    case "$raw" in ''|*[!0-9-]*) continue ;; esac
    kind=$(cat "$zone/type" 2>/dev/null | tr '\r\n\t' '   ' | cut -c1-80)
    [ -n "$kind" ] || kind=unknown
    temp_c=$(awk -v t="$raw" 'BEGIN { if (t >= 1000) printf "%.1f", t/1000; else if (t >= 100) printf "%.1f", t/10; else printf "%.1f", t }')
    printf 'ZONE=%s TYPE=%s RAW=%s TEMP_C=%s\n' "${zone##*/}" "$kind" "$raw" "$temp_c"
    zone_count=$((zone_count + 1))
    [ "$zone_count" -lt 32 ] || break
  done
  echo "THERMAL_ZONE_COUNT=$zone_count"
  [ "$zone_count" -gt 0 ] || echo "No readable thermal_zone*/temp sysfs nodes; Android thermal status remains the fallback."
  if { [ "$THERMAL_STATUS" != unknown ] && [ "$THERMAL_STATUS" -ge "$AI_THERMAL_STATUS_LIMIT" ]; } || { [ "$BATTERY_TEMP" != unknown ] && [ "$BATTERY_TEMP" -ge 450 ]; } || { [ "$SOC_TEMP_TENTHS" != unknown ] && [ "$SOC_TEMP_TENTHS" -ge 750 ]; }; then
    echo "THERMAL_ADVICE=High heat signal: reduce sustained load, pause charging/gaming if needed; Android protection remains enabled."
  else
    echo "THERMAL_ADVICE=No high-heat threshold currently detected; this does not guarantee every component is cool."
  fi
}

record_thermal_transition() {
  load_config
  read_signals
  update_ai_safety_guard_state
  hot=0
  hot_reason=''
  if [ "${AI_THERMAL_GUARD_ACTIVE:-0}" = 1 ]; then
    hot=1
    hot_reason="thermal guard latched for source(s): ${_hbg_thermal_sources:-unknown}"
  fi
  previous=$(cat "$THERMAL_ALERT_STATE" 2>/dev/null)
  if [ "$hot" = 1 ] && [ "$previous" != hot ]; then
    log "thermal threshold entered: $hot_reason"
    printf 'hot\n' > "$THERMAL_ALERT_STATE"
    log "thermal hot-state entered: $hot_reason"
    notify_feature_transition "Sinyal thermal tinggi terdeteksi: $hot_reason. Status perlindungan Android tetap aktif." hannibomb-thermal "HanniBomb · Thermal"
  elif [ "$hot" = 0 ] && [ "$previous" = hot ]; then
    log "thermal threshold cleared"
    printf 'normal\n' > "$THERMAL_ALERT_STATE"
    log "thermal hot-state cleared"
    notify_feature_transition "Status thermal kembali normal menurut sensor yang tersedia." hannibomb-thermal "HanniBomb · Thermal pulih"
  elif [ -z "$previous" ]; then
    printf 'normal\n' > "$THERMAL_ALERT_STATE"
  fi

  # Forward only a known Android ThermalService state to the Rust Core. Keep
  # the last known state through unknown readings; unknown must never clear a
  # previously asserted thermal guard. Battery/CPU/SoC sensors are evaluated
  # independently by the Core using the same read-only inputs.
  if [ "$THERMAL_STATUS" != unknown ]; then
    core_thermal_previous=$(cat "$DATA_DIR/core_android_thermal_state" 2>/dev/null)
    if [ "$THERMAL_STATUS" -ge "$AI_THERMAL_STATUS_LIMIT" ] 2>/dev/null; then
      if [ "$core_thermal_previous" != hot ]; then
        if hanni_core_notify_event THERMAL_GUARD hot; then
          printf 'hot\n' > "$DATA_DIR/core_android_thermal_state"
        fi
      fi
    elif [ "$THERMAL_STATUS" -le "$AI_THERMAL_RELEASE_LIMIT" ] 2>/dev/null; then
      if [ "$core_thermal_previous" != normal ]; then
        if hanni_core_notify_event THERMAL_GUARD normal; then
          printf 'normal\n' > "$DATA_DIR/core_android_thermal_state"
        fi
      fi
    fi
  fi
}

health_report() {
  echo "===== HanniBomb system snapshot ====="
  detect
  echo
  echo "Memory (read-only):"
  if [ -r /proc/meminfo ]; then head -n 8 /proc/meminfo; else echo "meminfo unavailable."; fi
  echo
  echo "Storage (read-only):"
  if command -v df >/dev/null 2>&1; then df -h /data 2>/dev/null; else echo "df unavailable."; fi
  echo
  network_report
  network_advanced_report
  echo
  select_profile
  echo "AI recommendation=$SELECTED_PROFILE"
  echo "AI reasoning=$AI_REASON"
}

# Cooperative memory assistance: ask eligible background app processes to trim caches.
# This does not change LMKD policy, kill processes, alter oom_score_adj, or touch VM/ZRAM.
memory_trim_background() {
  mt_proc=/proc
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_PROC_ROOT:-}" ]; then mt_proc=$HB_PROC_ROOT; fi
  command -v am >/dev/null 2>&1 || { echo "ERROR=ActivityManager shell command is unavailable."; return 1; }
  fg_raw=$(dumpsys activity activities 2>/dev/null | grep -E 'mResumedActivity|topResumedActivity' | tail -n 1)
  fg_pkg=$(printf '%s\n' "$fg_raw" | sed -n -E 's/.*u[0-9]+[[:space:]]+([A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*)\/.*/\1/p')
  seen_file="$DATA_DIR/memory_trim_seen.$$"
  : > "$seen_file" 2>/dev/null || { echo "ERROR=Unable to create temporary trim journal."; return 1; }
  requested=0 trimmed=0 skipped=0
  for proc_dir in "$mt_proc"/[0-9]*; do
    [ -d "$proc_dir" ] || continue
    pid=${proc_dir##*/}
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    [ "$pid" -gt 1 ] 2>/dev/null || continue
    oom=$(cat "$proc_dir/oom_score_adj" 2>/dev/null)
    case "$oom" in ''|*[!0-9]*) continue ;; esac
    [ "$oom" -ge 200 ] 2>/dev/null || continue
    uid=$(awk '/^Uid:/ {print $2; exit}' "$proc_dir/status" 2>/dev/null)
    case "$uid" in ''|*[!0-9]*) continue ;; esac
    [ "$uid" -ge 10000 ] 2>/dev/null || continue
    raw_name=$(tr '\000' '\n' < "$proc_dir/cmdline" 2>/dev/null | sed -n '1p')
    case "$raw_name" in *.*) ;; *) continue ;; esac
    case "$raw_name" in *[!A-Za-z0-9._:-]*|*..*) continue ;; esac
    base_name=${raw_name%%:*}
    [ -n "$fg_pkg" ] && [ "$base_name" = "$fg_pkg" ] && { skipped=$((skipped + 1)); continue; }
    case "$base_name" in
      com.android.systemui|com.android.phone|com.android.server.telecom|com.android.inputmethod.*|com.google.android.inputmethod.*|com.android.launcher*|com.google.android.apps.nexuslauncher) skipped=$((skipped + 1)); continue ;;
    esac
    # `am send-trim-memory` targets an exact PROCESS name, not a package.
    # Keep :remote (and other named app processes) so we never send a request
    # to a process name that is not actually running.
    grep -Fxq "$raw_name" "$seen_file" 2>/dev/null && continue
    printf '%s\n' "$raw_name" >> "$seen_file" 2>/dev/null || continue
    requested=$((requested + 1))
    if am send-trim-memory --user current "$raw_name" BACKGROUND >/dev/null 2>&1; then
      trimmed=$((trimmed + 1))
      log "cooperative memory trim requested for package=$base_name process=$raw_name oom_score_adj=$oom"
    else
      skipped=$((skipped + 1))
    fi
    [ "$requested" -lt 16 ] || break
  done
  rm -f "$seen_file"
  echo "MEMORY_TRIM_BACKEND=ActivityManager_send-trim-memory"
  echo "MEMORY_TRIM_LEVEL=BACKGROUND"
  echo "MEMORY_TRIM_REQUESTED=$requested"
  echo "MEMORY_TRIM_ACCEPTED=$trimmed"
  echo "MEMORY_TRIM_REQUESTED_PROCESSES=$requested"
  echo "MEMORY_TRIM_ACCEPTED_PROCESSES=$trimmed"
  echo "MEMORY_TRIM_SKIPPED=$skipped"
  if [ "$trimmed" -gt 0 ]; then
    notify_feature_transition "Memory Engine meminta Android melepas cache nonkritis: diterima=$trimmed, dilewati=$skipped. Tidak ada aplikasi yang dimatikan." hannibomb-cache "HanniBomb · Memory"
  fi
  echo "MEMORY_TRIM_FOREGROUND_PRESERVED=${fg_pkg:-unknown}"
  echo "NOTE=Android apps were asked to release noncritical background caches; Android LMKD remains responsible for process-kill decisions. No app was force-stopped or killed by HanniBomb."
  return 0
}

# Read-only memory, kernel-render and touchscreen capability report.
# No LMKD, VM, ZRAM, SurfaceFlinger/HWUI or touchscreen node is written here.
memory_touch_report() {
  mt_proc=/proc mt_sys=/sys
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    [ -n "${HB_PROC_ROOT:-}" ] && mt_proc=$HB_PROC_ROOT
    [ -n "${HB_SYS_ROOT:-}" ] && mt_sys=$HB_SYS_ROOT
  fi
  echo "===== HanniBomb · Hanni Memory Engine / LMKD Monitor / render diagnostics ====="
  mt_lmkd_service=$(getprop init.svc.lmkd 2>/dev/null)
  mt_lmkd_pid=$(pidof lmkd 2>/dev/null)
  [ -n "$mt_lmkd_pid" ] || mt_lmkd_pid=$(ps -A 2>/dev/null | awk '$NF == "lmkd" {print $2; exit}')
  echo "LMKD_SERVICE=${mt_lmkd_service:-unknown}"
  echo "LMKD_PID=${mt_lmkd_pid:-not_found}"
  mt_minfree="$mt_sys/module/lowmemorykiller/parameters/minfree"
  mt_pressure="$mt_proc/pressure/memory"
  if [ -r "$mt_minfree" ]; then
    mt_backend=classic_lmk
    mt_minfree_value=$(cat "$mt_minfree" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')
  elif [ -r "$mt_pressure" ]; then
    mt_backend=psi_lmkd
    mt_minfree_value=unavailable
  else
    mt_backend=legacy_lmkd
    mt_minfree_value=unavailable
  fi
  echo "MEMORY_BACKEND=$mt_backend"
  echo "LMK_MINFREE=$mt_minfree_value"
  if [ -r "$mt_pressure" ]; then
    mt_psi_some=$(awk '/^some / {print; exit}' "$mt_pressure" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')
    mt_psi_full=$(awk '/^full / {print; exit}' "$mt_pressure" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')
  else
    mt_psi_some=unavailable mt_psi_full=unavailable
  fi
  echo "MEMORY_PSI_SOME=${mt_psi_some:-unavailable}"
  echo "MEMORY_PSI_FULL=${mt_psi_full:-unavailable}"
  for mt_prop in ro.lmk.use_psi ro.lmk.low ro.lmk.medium ro.lmk.critical ro.lmk.psi_partial_stall_ms ro.lmk.psi_complete_stall_ms ro.lmk.kill_heaviest_task ro.lmk.thrashing_limit ro.lmk.swap_util_max; do
    mt_value=$(getprop "$mt_prop" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')
    [ -n "$mt_value" ] || mt_value=unset
    echo "PROP_${mt_prop}=$mt_value"
  done
  for mt_vm in swappiness dirty_ratio dirty_background_ratio vfs_cache_pressure; do
    if [ -r "$mt_proc/sys/vm/$mt_vm" ]; then mt_vm_value=$(cat "$mt_proc/sys/vm/$mt_vm" 2>/dev/null); else mt_vm_value=unavailable; fi
    echo "VM_${mt_vm}=$mt_vm_value"
  done
  mt_total=$(awk '/^MemTotal:/ {print $2; exit}' "$mt_proc/meminfo" 2>/dev/null)
  mt_available=$(awk '/^MemAvailable:/ {print $2; exit}' "$mt_proc/meminfo" 2>/dev/null)
  echo "MEM_TOTAL_KB=${mt_total:-unknown}"
  echo "MEM_AVAILABLE_KB=${mt_available:-unknown}"
  mt_zram_count=0
  for mt_zram in "$mt_sys"/block/zram*; do
    [ -d "$mt_zram" ] || continue
    mt_zram_count=$((mt_zram_count + 1))
    mt_algo=unavailable mt_size=unavailable
    [ -r "$mt_zram/comp_algorithm" ] && mt_algo=$(cat "$mt_zram/comp_algorithm" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')
    [ -r "$mt_zram/disksize" ] && mt_size=$(cat "$mt_zram/disksize" 2>/dev/null)
    echo "ZRAM_${mt_zram##*/}_ALGORITHM=${mt_algo:-unavailable}"
    echo "ZRAM_${mt_zram##*/}_DISKSIZE_BYTES=${mt_size:-unavailable}"
  done
  echo "ZRAM_COUNT=$mt_zram_count"
  if [ -r "$mt_proc/swaps" ]; then
    mt_swaps=$(awk 'NR>1 {printf "%s%s:%sKB", sep, $1, $3; sep=";"}' "$mt_proc/swaps" 2>/dev/null)
    echo "SWAP_DEVICES=${mt_swaps:-none}"
  else
    echo "SWAP_DEVICES=unavailable"
  fi
  mt_touch_node=$(touch_runtime_node 2>/dev/null)
  echo "TOUCH_CONTROLLER_PATH=${mt_touch_node:-unavailable}"
  if [ -n "$mt_touch_node" ]; then
    echo "TOUCH_RUNTIME_PM=$(cat "$mt_touch_node" 2>/dev/null)"
    mt_input_dir=${mt_touch_node%/device/power/control}
    echo "TOUCH_CONTROLLER_NAME=$(cat "$mt_input_dir/name" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')"
  else
    echo "TOUCH_RUNTIME_PM=unavailable"
    echo "TOUCH_CONTROLLER_NAME=not_detected"
  fi
  for mt_prop in ro.board.platform ro.hardware.egl; do
    mt_value=$(getprop "$mt_prop" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')
    [ -n "$mt_value" ] || mt_value=unset
    echo "RENDER_DIAG_${mt_prop}=$mt_value"
  done
  hanni_frame_pacing_audit
  echo "HANNI_FRAME_PACING_INTEGRATION=Android_native_GameManagerService_SurfaceFlinger"
  echo "MEMORY_ENGINE=Hanni_Memory_Engine"
  echo "LMKD_ROLE=Native_Android_Daemon_Monitor_Only"
  echo "MEMORY_ASSIST=ActivityManager_cooperative_BACKGROUND_trim"
  echo "NOTE=Android 15 uses userspace LMKD on supported builds. Hanni keeps native LMKD policy and provides cooperative app memory-trim requests instead of rewriting boot-only ro.lmk properties or killing apps."
}

status() {
  load_config
  select_profile
  hb_status_version=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1)
  [ -n "$hb_status_version" ] || hb_status_version=1.2.3
  echo "HanniBomb v$hb_status_version — Control Center — author Hannhanniii"
  echo "Mode=$MODE configured_profile=$PROFILE adaptive_AI=$AI_ADAPTIVE"
  echo "Recommended_profile=$SELECTED_PROFILE"
  echo "Reason=$AI_REASON"
  echo "Battery guard=$(cat "$AI_GUARD_STATE" 2>/dev/null) (enter <=${AI_LOW_BATTERY}%, release >${AI_BATTERY_RELEASE}%, temp enter ${AI_BATTERY_TEMP_ENTER}/release ${AI_BATTERY_TEMP_RELEASE} tenths °C)"
  echo "Boot Stability Monitor=$ENABLE_BOOT_GUARD failures=$(cat "$BOOT_GUARD_FAILURES" 2>/dev/null) status=$(cat "$BOOT_GUARD_STATUS" 2>/dev/null)"
  echo "CPU governor control=$ENABLE_GOVERNOR_CONTROL"
  hanni_cpu_frequency_status
  hanni_game_detection_status
  hanni_memory_quick_status
  hanni_memory_controller_status
  hanni_touch_status
  hanni_workload_adaptive_status
  echo "Wi-Fi scan throttling opt-in=$ENABLE_WIFI_SCAN_THROTTLE current=$(wifi_throttle_status)"
  echo "Network tuning enabled=$ENABLE_NETWORK_TWEAKS preset=$NETWORK_PRESET"
  echo "Private DNS mode=$(dns_effective_mode) hostname=$(settings get global private_dns_specifier 2>/dev/null) (independent of TCP presets)"
  echo "AI TCP auto-profile=$ENABLE_NETWORK_AUTO_PROFILE (temporary Game preset only while hybrid + TCP opt-in)"
  echo "Display saturation control=$(color_support_text)"
  echo "Game auto profile=$ENABLE_GAME_AUTO_PROFILE packages=${GAME_PACKAGES:-not_configured}"
  echo "DSCP=$ENABLE_DSCP port=$DSCP_PORT value=$DSCP_VALUE protocol=$DSCP_PROTOCOL"
  echo "TC shaping=$ENABLE_TC_SHAPING interface=${TC_INTERFACE:-not_configured} rate=${TC_RATE}Mbit"
  echo "Log=$LOG"
}

cpu_governor_node_is_current() {
  candidate=$1
  case "$candidate" in */scaling_governor) ;; *) return 1 ;; esac
  for policy_dir in $(cpu_policy_dirs); do
    [ "$candidate" = "$policy_dir/scaling_governor" ] && return 0
  done
  return 1
}

cpu_record_original() {
  cpu_node=$1 cpu_value=$2
  if [ ! -e "$CPU_BACKUP" ]; then : > "$CPU_BACKUP" 2>/dev/null || return 1; fi
  [ -f "$CPU_BACKUP" ] && [ -w "$CPU_BACKUP" ] || return 1
  if awk -F '\t' -v p="$cpu_node" '$1 == p {found=1} END {exit found ? 0 : 1}' "$CPU_BACKUP" 2>/dev/null; then
    return 0
  fi
  printf '%s\t%s\n' "$cpu_node" "$cpu_value" >> "$CPU_BACKUP" 2>/dev/null || return 1
  awk -F '\t' -v p="$cpu_node" -v v="$cpu_value" '$1 == p && $2 == v {found=1} END {exit found ? 0 : 1}' "$CPU_BACKUP" 2>/dev/null
}

cpu_record_applied() {
  cpu_node=$1 cpu_value=$2
  cpu_tmp="$CPU_APPLIED.tmp"
  if [ -f "$CPU_APPLIED" ]; then
    awk -F '\t' -v p="$cpu_node" '$1 != p {print}' "$CPU_APPLIED" > "$cpu_tmp" 2>/dev/null || { rm -f "$cpu_tmp"; return 1; }
  else
    : > "$cpu_tmp" 2>/dev/null || return 1
  fi
  printf '%s\t%s\n' "$cpu_node" "$cpu_value" >> "$cpu_tmp" 2>/dev/null || { rm -f "$cpu_tmp"; return 1; }
  mv "$cpu_tmp" "$CPU_APPLIED" 2>/dev/null || { rm -f "$cpu_tmp"; return 1; }
  awk -F '\t' -v p="$cpu_node" -v v="$cpu_value" '$1 == p {found=1; actual=$2} END {exit found && actual == v ? 0 : 1}' "$CPU_APPLIED" 2>/dev/null
}

apply_governor_profile() {
  hanni_module_shutdown_requested && { echo "CPU apply cancelled: module disable/remove marker detected"; return 2; }
  chosen=$1
  load_config
  if [ "${HANNIBOMB_AUTO_GAME_SESSION:-0}" = 1 ] || [ -f "$GAME_OVERRIDE" ]; then
    # Android Game Mode and Hanni's cpufreq governor control are independent
    # policy layers. Do not suppress Hanni's validated governor merely because
    # Android Game Mode has a journal: the CPU conflict guard, all-policy
    # capability preflight, journal and read-back below are the actual gates.
    # The OS/OEM may still retune frequencies or governors at runtime; report
    # the effective read-back instead of pretending the boost was applied.
    echo "Game session active: Android/OEM Game Mode remains enabled; Hanni governor policy will be checked and applied independently when supported."
  fi
  [ "$ENABLE_GOVERNOR_CONTROL" = 1 ] || { echo "Observe-only: CPU governor writes disabled (user preference)."; echo "CPU_APPLY_STATUS=disabled"; return 0; }
  # An explicitly selected Performance profile is not silently replaced by
  # Hanni's battery/thermal policy. Android/OEM thermal services still own
  # hardware throttling; Hanni changes only the validated, journaled governor.
  case "$chosen" in
    balanced) requested=$GOVERNOR_BALANCED ;;
    multitasking) requested=$GOVERNOR_BALANCED ;; # legacy alias
    performance)
      _hwa_workload_state=$(sed -n 's/^MODE=//p' "$WORKLOAD_ADAPTIVE_STATE" 2>/dev/null | head -n 1)
      if [ "$MODE" = hybrid ] && [ "$PROFILE" = balanced ] && [ "${HANNIBOMB_AUTO_GAME_SESSION:-0}" != 1 ] && [ "$_hwa_workload_state" = boost ]; then
        requested=$GOVERNOR_WORKLOAD_BOOST
      else
        requested=$GOVERNOR_PERFORMANCE
        # Performance-first selection: when the configured Performance value
        # is merely the Balance baseline, use the kernel's performance governor
        # only if it is verified on every CPU policy. No min/max frequency node
        # is written; Android/OEM thermal control remains authoritative.
        if [ "$requested" = "$GOVERNOR_BALANCED" ] && hanni_profile_governor_option_supported performance; then
          requested=performance
          echo 'CPU_APPLY_DETAIL=using performance governor verified across all CPU policies; Android/OEM thermal limits remain active.'
        fi
      fi ;;
    battery) requested=$GOVERNOR_BATTERY ;;
    *) echo "Unknown profile; skipped."; echo "CPU_APPLY_STATUS=invalid_profile"; return 1 ;;
  esac
  case "$requested" in ''|*[!A-Za-z0-9_.-]*) echo "Invalid governor token; skipped."; echo "CPU_APPLY_STATUS=invalid_governor"; return 1 ;; esac

  # Battery falls back to the known Balance+ governor only when the configured
  # powersave governor is not common to all policies. Never leave big/LITTLE
  # clusters on a mixed set after a partial capability check.
  if [ "$chosen" = battery ] && ! hanni_profile_governor_option_supported "$requested"; then
    if hanni_profile_governor_option_supported "$GOVERNOR_BALANCED"; then
      echo "CPU_APPLY_DETAIL=Battery governor $requested is not common to all policies; using supported Balance+ governor $GOVERNOR_BALANCED without mixed policy writes."
      log "Battery governor $requested unavailable on every policy; using common Balance+ governor $GOVERNOR_BALANCED"
      requested=$GOVERNOR_BALANCED
      battery_fallback=1
    else
      echo "CPU_APPLY_STATUS=not_applied"
      echo "CPU_APPLY_DETAIL=No single configured Battery or Balance+ governor is supported by every CPU policy."
      return 0
    fi
  else
    battery_fallback=0
  fi

  if ! hanni_profile_governor_option_supported "$requested"; then
    echo "CPU_APPLY_STATUS=unsupported_governor"
    echo "CPU_APPLY_DETAIL=$requested is not readable, writable, and available on every CPU policy; no CPU policy was changed."
    log "governor preflight rejected $requested: not supported by every current CPU policy"
    return 0
  fi
  if [ "$chosen" = performance ] && [ "$requested" = "$GOVERNOR_BALANCED" ]; then
    echo "CPU_APPLY_STATUS=no_distinct_performance_governor"
    echo "CPU_APPLY_DETAIL=Performance and Balance share $requested; no fake boost or extra sysfs write was attempted. Select a different governor only if every policy supports it."
    log "Performance profile has no distinct configured governor ($requested); no CPU write performed"
    return 0
  fi

  # Hot-path fast path: while a game is active the watcher periodically
  # reconciles the selected governor. If every current policy already reads
  # back as the requested governor, avoid a full module-conflict inventory,
  # journal rewrite, and write/read-back cycle. This is strictly read-only;
  # any mismatch falls through to the normal conflict/preflight/journal path.
  _fast_policy_list=$(cpu_policy_dirs)
  _fast_policy_count=0
  _fast_all_active=1
  for _fast_policy in $_fast_policy_list; do
    [ -d "$_fast_policy" ] || continue
    _fast_policy_count=$((_fast_policy_count + 1))
    _fast_node="$_fast_policy/scaling_governor"
    if [ ! -r "$_fast_node" ] || [ "$(cat "$_fast_node" 2>/dev/null)" != "$requested" ]; then
      _fast_all_active=0
      break
    fi
  done
  if [ "$_fast_policy_count" -gt 0 ] && [ "$_fast_all_active" = 1 ]; then
    echo "CPU_APPLY_STATUS=already_active"
    echo "CPU_APPLY_DETAIL=$requested already reads back on all $_fast_policy_count CPU policies; no conflict scan or sysfs write was needed."
    return 0
  fi

  # Only a real state change needs the guarded write path. This keeps periodic
  # Performance reconciliation from doing conflict scans during an active game.
  if ! domain_conflict_guard cpu "CPU governor"; then
    echo "CPU_APPLY_STATUS=blocked_conflict"
    return 3
  fi

  # Complete preflight before the first write. This avoids the earlier behavior
  # where one cluster could be changed while another cluster rejected the governor.
  policy_list=$(cpu_policy_dirs)
  policy_count=0
  for d in $policy_list; do
    [ -d "$d" ] || continue
    policy_count=$((policy_count + 1))
    node="$d/scaling_governor"
    [ -r "$d/scaling_available_governors" ] && [ -r "$node" ] && [ -w "$node" ] || {
      echo "CPU_APPLY_STATUS=preflight_failed"
      echo "CPU_APPLY_DETAIL=Policy $d is not fully readable/writable; no policy was changed."
      return 0
    }
    avail=$(cat "$d/scaling_available_governors" 2>/dev/null)
    case " $avail " in *" $requested "*) ;; *)
      echo "CPU_APPLY_STATUS=preflight_failed"
      echo "CPU_APPLY_DETAIL=$requested is unavailable on $d; no policy was changed."
      return 0 ;;
    esac
    old=$(cat "$node" 2>/dev/null)
    [ -n "$old" ] || { echo "CPU_APPLY_STATUS=preflight_failed"; echo "CPU_APPLY_DETAIL=Current governor unreadable at $node; no policy was changed."; return 0; }
    if [ -e "$CPU_BACKUP" ] && [ ! -f "$CPU_BACKUP" ]; then
      echo "CPU_APPLY_STATUS=recovery_path_invalid"; return 1
    fi
    if [ -f "$CPU_BACKUP" ]; then
      saved_original=$(awk -F '\t' -v p="$node" '$1 == p {v=$2; found=1} END {if (found) print v}' "$CPU_BACKUP" 2>/dev/null)
      saved_applied=$(awk -F '\t' -v p="$node" '$1 == p {v=$2} END {print v}' "$CPU_APPLIED" 2>/dev/null)
      if [ -n "$saved_original" ] && [ "$old" != "$saved_original" ] && [ -z "$saved_applied" -o "$old" != "$saved_applied" ]; then
        echo "CPU_APPLY_STATUS=external_owner_change"
        echo "CPU_APPLY_DETAIL=$node differs from both Hanni's original and last applied value; all CPU writes were skipped."
        log "governor preflight preserved external change at $node"
        return 0
      fi
    fi
  done
  [ "$policy_count" -gt 0 ] || { echo "CPU_APPLY_STATUS=not_applied"; echo "No CPU policy directories were found."; return 0; }

  found=0
  for d in $policy_list; do
    [ -d "$d" ] || continue
    node="$d/scaling_governor"
    old=$(cat "$node" 2>/dev/null)
    if [ "$old" = "$requested" ]; then found=1; continue; fi
    cpu_record_original "$node" "$old" || {
      echo "CPU_APPLY_STATUS=journal_failed"
      log "governor apply stopped: unable to save original value for $node"
      restore_governor_profile >/dev/null 2>&1 || log "governor journal cleanup deferred after journal failure"
      return 1
    }
    hanni_module_shutdown_requested && { log "governor apply cancelled before policy write; recovery journal retained for uninstall"; return 2; }
    cpu_record_applied "$node" "$requested" || {
      echo "CPU_APPLY_STATUS=journal_failed"
      log "governor apply stopped: unable to save applied value for $node"
      restore_governor_profile >/dev/null 2>&1 || log "governor journal cleanup deferred after journal failure"
      return 1
    }
    hanni_module_shutdown_requested && { log "governor apply cancelled immediately before sysfs write; recovery journal retained"; return 2; }
    if printf '%s\n' "$requested" > "$node" 2>/dev/null && [ "$(cat "$node" 2>/dev/null)" = "$requested" ]; then
      found=1
      log "governor changed $node -> $requested (preflight passed for all policies)"
    else
      echo "CPU_APPLY_STATUS=write_failed_rollback_attempted"
      log "governor write/read-back failed at $node; restoring every Hanni-owned policy journaled in this transaction"
      restore_governor_profile || log "governor rollback remains pending; recovery journal retained"
      return 1
    fi
  done
  if [ "$found" = 1 ]; then
    echo "Requested governor applied consistently across $policy_count CPU policies: $requested"
    if [ "$battery_fallback" = 1 ]; then
      echo "CPU_APPLY_STATUS=battery_fallback_to_balance"
    else
      echo "CPU_APPLY_STATUS=applied"
    fi
    return 0
  fi
  echo "CPU_APPLY_STATUS=not_applied"
  return 1
}

restore_governor_profile() {
  [ -f "$CPU_BACKUP" ] || { echo "No HanniBomb CPU governor backup exists."; return 0; }
  domain_conflict_guard cpu "CPU governor" || return 1
  restored=0 preserved=0
  while IFS="$(printf '\t')" read -r node original; do
    [ -n "$node" ] && [ -n "$original" ] || continue
    if ! cpu_governor_node_is_current "$node"; then
      echo "PRESERVED governor $node: recovery path is not a current CPU policy governor node."
      preserved=$((preserved + 1))
      continue
    fi
    expected=$(awk -F '\t' -v p="$node" '$1 == p {v=$2} END {print v}' "$CPU_APPLIED" 2>/dev/null)
    current=$(cat "$node" 2>/dev/null)
    if [ "$current" = "$original" ]; then
      echo "ALREADY_RESTORED governor $node=$original"; restored=$((restored + 1))
    elif [ -n "$expected" ] && [ "$current" = "$expected" ] && [ -w "$node" ]; then
      if printf '%s\n' "$original" > "$node" 2>/dev/null; then
        after=$(cat "$node" 2>/dev/null)
        if [ "$after" = "$original" ]; then
          echo "RESTORED governor $node=$original"; restored=$((restored + 1))
        else echo "PRESERVED governor $node: restore read-back mismatch"; preserved=$((preserved + 1)); fi
      else echo "PRESERVED governor $node: write rejected"; preserved=$((preserved + 1)); fi
    else
      echo "PRESERVED governor $node: current value changed or node unavailable"; preserved=$((preserved + 1))
    fi
  done < "$CPU_BACKUP"
  if [ "$preserved" -eq 0 ]; then rm -f "$CPU_BACKUP" "$CPU_APPLIED"; else echo "CPU backup retained for safe recovery."; fi
  echo "CPU governor restore finished; restored=$restored preserved=$preserved."
  [ "$preserved" -eq 0 ]
}

# Android notification bridge: posts as Android shell so Android owns the channel.
# ColorOS can still suppress banners/status icons according to the Shell command channel.
notification_shell_quote() {
  printf '%s' "$1" | sed "s/'/'\\''/g; s/.*/'&'/"
}

notification_upgrade_migrate() {
  marker="$DATA_DIR/notification_cute_enable_migrated_v123"
  [ -f "$marker" ] && return 0
  # Normalize the supported style, but never turn notifications ON during an
  # upgrade: ENABLE_NOTIFICATIONS is an explicit user preference and stays put.
  set_config NOTIFICATION_STYLE short_cute || return 1
  printf 'preference-preserved\n' > "$marker" 2>/dev/null || return 1
  chmod 0600 "$marker" 2>/dev/null || :
  log "one-time notification style migration complete; ENABLE_NOTIFICATIONS preference preserved"
}

# HB_BUILD196_MANAGER_NOTIFICATION_OPTIN: the user explicitly requested app status
# notifications. Enable once on upgrade, then preserve any later manual OFF choice.
notification_manager_optin_v196_migrate() {
  marker="$DATA_DIR/manager_notification_optin_v196"
  [ -f "$marker" ] && return 0
  load_config
  previous_notifications=${ENABLE_NOTIFICATIONS:-1}
  if [ "$previous_notifications" != 1 ]; then
    set_config ENABLE_NOTIFICATIONS 1 || return 1
  fi
  printf 'user-requested-opt-in\n' > "$marker" 2>/dev/null || return 1
  chmod 0600 "$marker" 2>/dev/null || :
  log "Build196 one-time Manager notification opt-in completed; future manual OFF preference will be preserved"
  if [ "$previous_notifications" = 1 ]; then
    notify_feature_transition "Notifikasi HanniBomb aktif. Semua event dikirim melalui antrean aplikasi dan layanan relay native; tidak memakai notifikasi shell." hannibomb-state "HanniBomb · Notifikasi aktif"
  fi
  return 0
}


# HanniBomb Short-Cute notification personality.
# Every notification is a single concise line; detailed diagnostics stay in service.log.
notification_compose() {
  _hnc_raw=${1:-}; _hnc_tag=${2:-hannibomb-state}; _hnc_event_title=${3:-}
  _hnc_lang=${LANGUAGE:-id}
  NOTIFICATION_TITLE='HanniBomb · Hanni'
  NOTIFICATION_MESSAGE='Sip~ beres. Jangan asal pencet, senpai ♡'
  case "$_hnc_tag" in
    hannibomb-test)
      NOTIFICATION_TITLE='HanniBomb · Test'
      NOTIFICATION_MESSAGE='Tes masuk~ Hanni bukan pajangan, lho ♡' ;;
    hannibomb-game)
      NOTIFICATION_TITLE='HanniBomb · Gaming'
      case "$_hnc_raw" in
        *ditutup*|*selesai*) NOTIFICATION_MESSAGE='Selesai~ HP boleh napas, kamu jangan baper ♡' ;;
        *Safety\ Guard*|*Guard*aktif*|*ditahan*) NOTIFICATION_MESSAGE='Panas~ boost ditahan. Jangan ngeyel, senpai!' ;;
        *) NOTIFICATION_MESSAGE='Game siap~ jago mainnya, jangan bikin HP jadi kompor ♡' ;;
      esac ;;
    hannibomb-network)
      NOTIFICATION_TITLE='HanniBomb · Network'
      NOTIFICATION_MESSAGE='Sinyal disetel~ kalau lemot, salahkan tembok ♡' ;;
    hannibomb-dns)
      NOTIFICATION_TITLE='HanniBomb · DNS'
      NOTIFICATION_MESSAGE='DNS beres~ semoga sinyal nggak ghosting ♡' ;;
    hannibomb-cache)
      NOTIFICATION_TITLE='HanniBomb · Memory'
      case "$_hnc_raw" in
        *Memory\ Engine*|*memori*|*cache\ nonkritis*) NOTIFICATION_MESSAGE='RAM dirapikan~ jangan numpuk aplikasi, ya ♡' ;;
        *) NOTIFICATION_MESSAGE='Cache bersih~ kenanganmu tetap aman kok ♡' ;;
      esac ;;
    hannibomb-thermal)
      NOTIFICATION_TITLE='HanniBomb · Safety'
      case "$_hnc_raw" in
        *normal*) NOTIFICATION_MESSAGE='Suhu aman lagi~ jangan ngajak panas-panasan ♡' ;;
        *) NOTIFICATION_MESSAGE='Panas~ istirahat dulu. Jangan ngeyel!' ;;
      esac ;;
    hannibomb-warning)
      NOTIFICATION_TITLE='HanniBomb · Safety'
      NOTIFICATION_MESSAGE='Eits~ Hanni rem dulu demi aman ♡' ;;
    hannibomb-error)
      NOTIFICATION_TITLE='HanniBomb · Alert'
      NOTIFICATION_MESSAGE='Yah, gagal~ cek log dulu. Jangan nuduh Hanni ♡' ;;
    hannibomb-state)
      case "$_hnc_raw" in
        *"Notifikasi HanniBomb dinonaktifkan"*)
          NOTIFICATION_TITLE='HanniBomb · Notifikasi'
          NOTIFICATION_MESSAGE='Notifikasi OFF~ Hanni menuntaskan antrean terakhir, ya ♡' ;;
        *Preferensi*|*Pengaturan*) NOTIFICATION_TITLE='HanniBomb · Fitur'; NOTIFICATION_MESSAGE=$_hnc_raw ;;
        *Performance*) NOTIFICATION_MESSAGE='Performance dipilih~ tetap awasi suhu, ya ♡' ;;
        *Multitasking*|*multitasking*) NOTIFICATION_MESSAGE='Balance+ siap~ harian dan multitasking tetap gesit, senpai ♡' ;;
        *Battery\ Saver*|*battery*) NOTIFICATION_MESSAGE='Battery Saver dipilih~ hemat daya tanpa mematikan fitur lain ♡' ;;
        *Balance*|*balanced*) NOTIFICATION_MESSAGE='Balance+ dipilih~ harian dan multitasking tetap gesit ♡' ;;
        *Boot\ Guard*|*boot\ Android\ stabil*) NOTIFICATION_MESSAGE='Boot aman~ Hanni cek. Tumben nurut ♡' ;;
        *Touch*) NOTIFICATION_MESSAGE='HanniTouch diperbarui~ cek status Runtime-PM dan jurnal pemulihan ♡' ;;
        *Color*|*warna*|*saturation*) NOTIFICATION_MESSAGE='Warna Hanni diperbarui~ periksa hasil visual dan status Verify ♡' ;;
        *"HanniBomb ON"*|*"module ON"*) NOTIFICATION_MESSAGE='HanniBomb ON~ layanan dimulai; buka Manager untuk status aktual ♡' ;;
        *"HanniBomb OFF"*|*"module OFF"*) NOTIFICATION_MESSAGE='HanniBomb OFF~ pengawas berhenti; cek jurnal jika pemulihan tertunda ♡' ;;
        *Preferensi*|*Pengaturan*) NOTIFICATION_TITLE='HanniBomb · Fitur'; NOTIFICATION_MESSAGE=$_hnc_raw ;;
        *) NOTIFICATION_MESSAGE='Sip~ beres. Jangan asal pencet, senpai ♡' ;;
      esac ;;
    *)
      NOTIFICATION_TITLE='HanniBomb · Hanni'
      NOTIFICATION_MESSAGE='Ada kabar baru~ cek HanniBomb, senpai ♡' ;;
  esac
  if [ "$_hnc_lang" = en ]; then
    case "$_hnc_tag" in
      hannibomb-game) NOTIFICATION_TITLE='HanniBomb · Gaming'; NOTIFICATION_MESSAGE='Game detected~ have fun, no phone sauna please ♡' ;;
      hannibomb-network) NOTIFICATION_TITLE='HanniBomb · Network'; NOTIFICATION_MESSAGE='Network tuned~ don’t blame Hanni for bad Wi-Fi ♡' ;;
      hannibomb-dns) NOTIFICATION_TITLE='HanniBomb · DNS'; NOTIFICATION_MESSAGE='DNS ready~ hope your connection stops ghosting ♡' ;;
      hannibomb-cache) NOTIFICATION_TITLE='HanniBomb · Memory'; NOTIFICATION_MESSAGE='Memory tidied~ your precious memories are safe ♡' ;;
      hannibomb-thermal|hannibomb-warning) NOTIFICATION_TITLE='HanniBomb · Safety'; NOTIFICATION_MESSAGE='Eep~ Hanni is holding back to keep things safe!' ;;
      hannibomb-error) NOTIFICATION_TITLE='HanniBomb · Alert'; NOTIFICATION_MESSAGE='Oops, failed~ check the log before blaming Hanni ♡' ;;
      hannibomb-test) NOTIFICATION_TITLE='HanniBomb · Test'; NOTIFICATION_MESSAGE='Test delivered~ Hanni is not just decoration ♡' ;;
      *) NOTIFICATION_TITLE='HanniBomb · Hanni'; NOTIFICATION_MESSAGE='All set~ don’t tap everything at once, senpai ♡' ;;
    esac
  fi
  # Keep the two lifecycle confirmations stable for the OFF-state queue filter.
  case "$_hnc_raw" in
    *"Notifikasi HanniBomb dinonaktifkan"*)
      NOTIFICATION_TITLE='HanniBomb · Notifikasi'
      NOTIFICATION_MESSAGE='Notifikasi OFF~ Hanni menuntaskan antrean terakhir, ya ♡' ;;
    *"HanniBomb OFF:"*)
      NOTIFICATION_TITLE='HanniBomb · Status'
      NOTIFICATION_MESSAGE='HanniBomb OFF~ pengawas berhenti; cek jurnal jika pemulihan tertunda ♡' ;;
  esac
  # Keep feature-toggle events explicit instead of replacing them with generic tag copy.
  case "$_hnc_raw" in
    *"Preferensi "*|*"Pengaturan "*)
      [ -n "${_hnc_event_title:-}" ] && NOTIFICATION_TITLE=$_hnc_event_title
      NOTIFICATION_MESSAGE=$_hnc_raw ;;
  esac
  # Keep the Android notification surface genuinely compact and single-line.
  NOTIFICATION_MESSAGE=$(printf '%s' "$NOTIFICATION_MESSAGE" | tr '\r\n\t' '   ' | sed 's/[[:space:]][[:space:]]*/ /g' | cut -c1-88)
}

# True only while Manager's foreground lease has been refreshed recently.
# The WebView refreshes this lease during its 5-second queue polling cycle.
# A stale/missing lease means Manager is backgrounded or was terminated.
manager_ui_is_foreground() {
  _mfg_file="$DATA_DIR/manager_foreground"
  [ -r "$_mfg_file" ] || return 1
  _mfg_state=$(sed -n '1p' "$_mfg_file" 2>/dev/null)
  _mfg_stamp=$(sed -n '2p' "$_mfg_file" 2>/dev/null)
  _mfg_now=$(date +%s 2>/dev/null)
  case "$_mfg_state" in 1) ;; *) return 1 ;; esac
  case "$_mfg_stamp" in ''|*[!0-9]*) return 1 ;; esac
  case "$_mfg_now" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_mfg_now" -ge "$_mfg_stamp" ] 2>/dev/null || return 1
  [ $((_mfg_now - _mfg_stamp)) -le 8 ] 2>/dev/null
}

# Authenticated background Toast bridge. notify_event applies intent/severity
# policy before invoking it; this helper only validates delivery and rate limits upstream.
# Direct/legacy Toast broadcasts are retired. Every Toast must pass through
# notify_event()'s four-reason transition allow-list and the durable Manager queue.
manager_background_toast() {
  _mbt_message=$(printf '%s' "${1:-}" | tr -d '\r\n\t' | cut -c1-120)
  [ -n "$_mbt_message" ] || return 0
  log "suppressed legacy direct Toast request; only game/performance transitions may create Toast intent"
  return 0
}

notify_event() {
  event_message=$1 event_tag=${2:-hannibomb-state} event_title=${3:-HanniBomb}
  force_notify=${HANNIBOMB_FORCE_NOTIFY:-0}
  load_config
  if [ "$ENABLE_NOTIFICATIONS" != 1 ]; then
    case "$event_message" in
      *"Notifikasi HanniBomb dinonaktifkan"*|*"HanniBomb OFF:"*)
        # These two lifecycle confirmations are the only allowed events while OFF.
        ;;
      *)
        log "notification event suppressed because notifications are disabled: $event_tag"
        return 0
        ;;
    esac
    case "$event_message" in
      *"Notifikasi HanniBomb dinonaktifkan"*|*"HanniBomb OFF:"*) ;;
      *) log "rejected non-lifecycle forced notification while disabled: $event_tag"; return 0 ;;
    esac
  fi
  case "$event_tag" in hannibomb-state|hannibomb-test|hannibomb-thermal|hannibomb-network|hannibomb-dns|hannibomb-cache|hannibomb-game|hannibomb-battery|hannibomb-error|hannibomb-warning) ;; *) return 2 ;; esac
  notification_compose "$event_message" "$event_tag" "$event_title"
  # Toast is intentionally restricted to the four requested transitions.
  # Ignore legacy HANNIBOMB_USER_ACTION / TOAST_ELIGIBLE flags so warnings,
  # settings, errors and battery messages remain status-bar only.
  toast_eligible=0
  case "${HANNIBOMB_TOAST_REASON:-none}" in
    game_enter)
      case "$event_tag:$event_message" in hannibomb-game:Game\ *terdeteksi*)
        _htr_pkg=${event_message#Game }; _htr_pkg=${_htr_pkg%% *}
        case "$_htr_pkg" in *[!A-Za-z0-9.]*|*..*|.*|*.) ;; *.*)
          NOTIFICATION_TITLE='HanniBomb · Game Mode'
          NOTIFICATION_MESSAGE="Game $_htr_pkg terdeteksi · Hanni mengaktifkan Performance."
          toast_eligible=1 ;; esac
      esac ;;
    game_exit)
      case "$event_tag:$event_message" in hannibomb-game:Game\ *selesai*)
        _htr_pkg=${event_message#Game }; _htr_pkg=${_htr_pkg%% *}
        case "$_htr_pkg" in *[!A-Za-z0-9.]*|*..*|.*|*.) ;; *.*)
          NOTIFICATION_TITLE='HanniBomb · Game selesai'
          NOTIFICATION_MESSAGE="Game $_htr_pkg selesai · Hanni memulihkan profil."
          toast_eligible=1 ;; esac
      esac ;;
    performance_enter)
      if [ "$event_tag" = hannibomb-state ]; then
        NOTIFICATION_TITLE='HanniBomb · Performance'
        NOTIFICATION_MESSAGE='Mode Performance diaktifkan.'
        toast_eligible=1
      fi ;;
    performance_exit)
      if [ "$event_tag" = hannibomb-state ]; then
        NOTIFICATION_TITLE='HanniBomb · Performance'
        NOTIFICATION_MESSAGE='Mode Performance dinonaktifkan.'
        toast_eligible=1
      fi ;;
  esac
  manager_queue_dir="$DATA_DIR/manager_notifications"
  mkdir -p "$manager_queue_dir" 2>/dev/null || { log "Manager notification queue unavailable; event remains visible in module history"; return 1; }
  queue_title=$(printf '%s' "$NOTIFICATION_TITLE" | tr -d '\r\n\t|' | cut -c1-64)
  queue_message=$(printf '%s' "$NOTIFICATION_MESSAGE" | tr -d '\r\n\t|' | cut -c1-180)
  # Persist only a validated transition Toast intent; every other event is
  # status-bar-only, including warning/error/battery and legacy queued events.
  now_time=$(date +%s 2>/dev/null)
  case "$now_time" in ''|*[!0-9]*) return 1 ;; esac
  manager_notification_queue_prune "$manager_queue_dir" "$now_time" || { log "Manager notification queue prune/capacity check failed; event retained in module history"; return 1; }
  queue_base="$manager_queue_dir/event.$now_time.$$"
  queue_file=$queue_base; queue_suffix=0
  while [ -e "$queue_file" ] || [ -e "$queue_file.tmp" ]; do queue_suffix=$((queue_suffix+1)); queue_file="$queue_base.$queue_suffix"; done
  if ! printf '%s|%s|%s|%s\n' "$now_time" "$queue_title" "$queue_message" "$toast_eligible" > "$queue_file.tmp" 2>/dev/null || ! chmod 0600 "$queue_file.tmp" 2>/dev/null || ! mv -f "$queue_file.tmp" "$queue_file" 2>/dev/null; then
    rm -f "$queue_file.tmp" 2>/dev/null || :
    log "Manager notification queue commit failed: $event_tag"
    return 1
  fi
  if ! manager_history_append NOTIFICATION "$event_tag" "$queue_title: $queue_message"; then
    log "Manager notification queued but history append failed: $event_tag"
  fi
  if manager_ui_is_foreground; then
    log "Manager foreground lease is fresh; event queued for WebView native NotificationManager delivery: $event_tag"
  else
    log "Manager backgrounded; status-bar and optional Toast intent queued together: $event_tag (toast=$toast_eligible)"
  fi
  echo 'NOTIFICATION=queued_app_native'
  return 0
}

notify_event_async() {
  async_message=$1 async_tag=${2:-hannibomb-state} async_title=${3:-HanniBomb} async_force=${4:-0} async_reason=${5:-none}
  case "$async_force" in 0|1) ;; *) async_force=0 ;; esac
  case "$async_reason" in game_enter|game_exit|performance_enter|performance_exit) ;; *) async_reason=none ;; esac
  if command -v nohup >/dev/null 2>&1; then
    HANNIBOMB_MODDIR="$MODDIR" HANNIBOMB_DATA_DIR="$DATA_DIR" HANNIBOMB_FORCE_NOTIFY="$async_force" HANNIBOMB_TOAST_REASON="$async_reason" nohup sh -c '. "$1/common.sh"; notify_event "$2" "$3" "$4"' _ "$MODDIR" "$async_message" "$async_tag" "$async_title" </dev/null >/dev/null 2>&1 &
  else
    (HANNIBOMB_FORCE_NOTIFY="$async_force"; HANNIBOMB_TOAST_REASON="$async_reason"; export HANNIBOMB_TOAST_REASON; notify_event "$async_message" "$async_tag" "$async_title") </dev/null >/dev/null 2>&1 &
  fi
  echo "NOTIFICATION=queued"
  return 0
}


record_mode_transition() {
  load_config
  state="$MODE|$PROFILE|$SELECTED_PROFILE"
  previous=$(cat "$ACTIVE_STATE" 2>/dev/null || :)
  profile_changed=0
  previous_selected=$(printf '%s\n' "$previous" | awk -F'|' 'NF>=3{print $3}')
  if [ -z "$previous" ]; then
    manager_history_append ACTIVE_PROFILE initial "$state" || :
    profile_changed=1
  elif [ "$previous" != "$state" ]; then
    manager_history_append ACTIVE_PROFILE "$previous" "$state" || :
    profile_changed=1
  fi
  if [ "$profile_changed" = 1 ]; then
    case "$SELECTED_PROFILE" in balanced) profile_label=Balance+ ;; performance) profile_label=Performance ;; battery) profile_label="Battery Saver" ;; *) profile_label=$SELECTED_PROFILE ;; esac
    if [ "$MODE" = hybrid ]; then mode_label="Hybrid Otomatis"; else mode_label=Manual; fi
    if [ "$ENABLE_NOTIFICATIONS" = 1 ]; then
      if [ "${HANNIBOMB_GAME_RETURN:-0}" = 1 ] || [ "${HANNIBOMB_AUTO_GAME_SESSION:-0}" = 1 ]; then
        : # Game entry/exit owns its own one-per-session transition Toast.
      elif [ "$SELECTED_PROFILE" = performance ] && [ "$previous_selected" != performance ] && [ -n "$previous" ] && [ "${AI_REASON#Adaptive Balance+ boost:}" = "$AI_REASON" ]; then
        notify_event_async "$mode_label: profil Performance aktif." hannibomb-state "HanniBomb · Performance" 0 performance_enter >/dev/null 2>&1 || :
      elif [ "$previous_selected" = performance ] && [ "$SELECTED_PROFILE" != performance ]; then
        notify_event_async "$mode_label: profil $profile_label aktif." hannibomb-state "HanniBomb · Performance" 0 performance_exit >/dev/null 2>&1 || :
      elif [ "$SELECTED_PROFILE" = performance ] && [ "${AI_REASON#Adaptive Balance+ boost:}" != "$AI_REASON" ]; then
        notify_event_async "Boost Performance Adaptif aktif karena beban CPU berkelanjutan. Ini bukan Game Auto dan tidak berarti game sedang berjalan; mode Hybrid serta profil dasar Balance+ tetap tersimpan." hannibomb-state "HanniBomb · Adaptive Boost" >/dev/null 2>&1 || :
      else
        notify_event_async "$mode_label: profil $profile_label aktif. Android Battery Saver dan proteksi thermal perangkat tetap diatur oleh sistem." hannibomb-state "HanniBomb · Profil" >/dev/null 2>&1 || :
      fi
      log "Android mode notification queued: $mode_label / $profile_label"
    fi
    log "profile state transition: ${previous:-initial} -> $state; reason=$AI_REASON"
  fi
  printf '%s\n' "$state" > "$ACTIVE_STATE"
}


# Temporary TCP Game profile. The journal stores the user's previous network choice,
# while the existing per-node backup records the real kernel values and ownership.
begin_game_network_override() {
  load_config
  [ "$MODE" = hybrid ] || return 0
  [ "$ENABLE_NETWORK_AUTO_PROFILE" = 1 ] || { log "AI TCP auto-profile is OFF; game network profile left unchanged"; return 0; }
  [ "$ENABLE_NETWORK_TWEAKS" = 1 ] || { log "TCP tuning is enabled but remains capability-, conflict-, and ownership-gated; AI did not bypass validation"; return 0; }
  [ -e "$GAME_NETWORK_OVERRIDE" ] && return 0
  old_enabled=$ENABLE_NETWORK_TWEAKS
  old_preset=$NETWORK_PRESET
  [ "$old_preset" = multitasking ] && old_preset=balanced
  tmp="$GAME_NETWORK_OVERRIDE.tmp"
  printf '%s\n%s\n' "$old_enabled" "$old_preset" > "$tmp" 2>/dev/null || { rm -f "$tmp"; log "AI TCP override journal could not be written"; return 1; }
  mv "$tmp" "$GAME_NETWORK_OVERRIDE" 2>/dev/null || { rm -f "$tmp"; return 1; }

  # Preserve NETWORK_BACKUP/NETWORK_APPLIED and transition directly to Game.
  # Restoring first would briefly write the kernel defaults and can bounce a
  # manually selected TCP algorithm (for example Westwood -> BBR -> Westwood).
  if ! set_config_pair NETWORK_PRESET game ENABLE_NETWORK_TWEAKS 1; then
    rm -f "$GAME_NETWORK_OVERRIDE"
    log "AI TCP game override config commit failed; current kernel TCP values left unchanged"
    return 1
  fi
  if ! apply_network_profile; then
    restore_rc=0
    if [ "$old_enabled" = 1 ]; then
      set_config_pair NETWORK_PRESET "$old_preset" ENABLE_NETWORK_TWEAKS 1 || restore_rc=1
      [ "$restore_rc" -ne 0 ] || apply_network_profile || restore_rc=1
    else
      restore_network_profile || restore_rc=1
      set_config_pair NETWORK_PRESET "$old_preset" ENABLE_NETWORK_TWEAKS 0 || restore_rc=1
    fi
    if [ "$restore_rc" -eq 0 ]; then rm -f "$GAME_NETWORK_OVERRIDE"; else log "AI TCP game override rollback incomplete; journal retained"; fi
    log "AI TCP game override could not be fully applied; previous setting recovery attempted without an automatic module disable"
    return 1
  fi
  log "AI TCP auto-profile: temporarily selected Game in-place; previous network preset=$old_preset enabled=$old_enabled"
  return 0
}

restore_game_network_override() {
  [ -f "$GAME_NETWORK_OVERRIDE" ] || return 0
  # Fresh domain guard once; any nested TCP action in this command reuses it.
  if ! domain_conflict_guard network "TCP game override restore"; then
    echo "TCP_APPLY_STATUS=blocked_conflict"
    echo "TCP game override recovery is paused because another active module controls the network domain: $(conflict_domain_summary network). The journal is retained; preference remains enabled."
    return 3
  fi
  old_enabled=$(sed -n '1p' "$GAME_NETWORK_OVERRIDE" 2>/dev/null)
  old_preset=$(sed -n '2p' "$GAME_NETWORK_OVERRIDE" 2>/dev/null)
  case "$old_enabled" in 0|1) ;; *) echo "TCP auto-restore journal invalid; preserved for manual review."; return 1 ;; esac
  case "$old_preset" in balanced|game|streaming|download|custom) ;; multitasking) old_preset=balanced ;; *) echo "TCP auto-restore preset invalid; preserved for manual review."; return 1 ;; esac

  if [ "$old_enabled" = 1 ]; then
    # Do not restore kernel defaults between Game and the user's saved profile.
    # Existing per-node ownership journals are kept and updated in-place.
    set_config_pair NETWORK_PRESET "$old_preset" ENABLE_NETWORK_TWEAKS 1 || {
      log "AI TCP auto-restore config commit failed; temporary game journal retained"
      return 1
    }
    if [ -n "${LOG:-}" ]; then
      apply_network_profile >> "$LOG" 2>&1
      _hanni_tcp_apply_rc=$?
    else
      apply_network_profile
      _hanni_tcp_apply_rc=$?
    fi
    if [ "$_hanni_tcp_apply_rc" -ne 0 ]; then
      log "AI TCP auto-restore could not reapply $old_preset (rc=$_hanni_tcp_apply_rc); game recovery journal retained; detailed apply output recorded in service.log"
      return 1
    fi
  else
    # The user had TCP tuning OFF before entering Game. Restore only Hanni-owned
    # sysctls to their original values, then retain the saved OFF preference.
    restore_network_profile || {
      log "AI TCP auto-restore blocked by conflict/external sysctl change; recovery backup retained"
      echo "TCP restore found an external change. HanniBomb preserved it instead of overwriting it."
      return 1
    }
    set_config_pair NETWORK_PRESET "$old_preset" ENABLE_NETWORK_TWEAKS 0 || {
      log "TCP sysctls restored but the saved OFF preference could not be committed; game journal retained"
      return 1
    }
  fi
  rm -f "$GAME_NETWORK_OVERRIDE"
  log "AI TCP auto-profile restored previous preset=$old_preset enabled=$old_enabled after game exit without a kernel-default transition"
  return 0
}


boot_guard_mark_success() {
  load_config
  [ "$ENABLE_BOOT_GUARD" = 1 ] || return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ] || { log "boot guard success not recorded: Android boot_completed is not 1"; return 1; }
  printf '0\n' > "$BOOT_GUARD_FAILURES.tmp" 2>/dev/null && mv "$BOOT_GUARD_FAILURES.tmp" "$BOOT_GUARD_FAILURES" 2>/dev/null || return 1
  rm -f "$BOOT_GUARD_PENDING" "$BOOT_GUARD_REACHED"
  printf 'stable\n' > "$BOOT_GUARD_STATUS.tmp" 2>/dev/null && mv "$BOOT_GUARD_STATUS.tmp" "$BOOT_GUARD_STATUS" 2>/dev/null
  log "boot guard marked stable after ${BOOT_GUARD_STABILITY_SECONDS}s; consecutive failures reset"
  notify_feature_transition "Boot Guard menandai boot Android stabil; penghitung kegagalan direset." hannibomb-warning "HanniBomb · Boot Guard"
  return 0
}


apply_selected_profile() {
  hanni_module_shutdown_requested && { log "profile apply cancelled: module disable/remove marker detected"; return 2; }
  # User-triggered mode changes only re-evaluate profile-dependent domains.
  # Wi-Fi scan throttle and touch runtime are independent toggles, so re-running
  # them here adds unnecessary scans/writes and makes each mode switch slower.
  [ -f "$MODULE_CONFLICTS" ] || : > "$MODULE_CONFLICTS" 2>/dev/null
  HANNIBOMB_FAST_SENSORS=1 select_profile
  log "HanniBomb selected profile=$SELECTED_PROFILE; mode=$MODE; reason=$AI_REASON"
  echo "HanniBomb selected profile: $SELECTED_PROFILE"
  echo "Reason: $AI_REASON"
  # The TCP preset is independent from CPU/battery profile selection. Reapplying
  # it here used to trigger another network conflict scan and a batch of sysctl
  # writes on every Balance/Performance/Battery/Hybrid tap.
  HANNIBOMB_FAST_SENSORS=1 apply_governor_profile "$SELECTED_PROFILE" || {
    _profile_cpu_rc=$?
    echo 'PROFILE_CPU_APPLY_STATUS=failed'
    echo "PROFILE_CPU_APPLY_RC=$_profile_cpu_rc"
    log "selected profile application failed (rc=$_profile_cpu_rc)"
    return "$_profile_cpu_rc"
  }
  echo 'PROFILE_CPU_APPLY_STATUS=command_completed; inspect CPU_APPLY_STATUS for actual runtime state'
  hanni_module_shutdown_requested && { log "profile apply stopped after CPU domain: module disable/remove marker detected"; return 2; }
  memory_apply_rc=0
  _profile_memory_status=
  _profile_memory_journal=0
  [ -s "$DATA_DIR/memory_controller.state" ] && _profile_memory_journal=1
  [ -s "$DATA_DIR/memory_whitelist_applied.tsv" ] && _profile_memory_journal=1
  if [ "$ENABLE_MEMORY_CONTROLLER" = 1 ] || [ "$_profile_memory_journal" = 1 ]; then
    hanni_memory_controller_apply || memory_apply_rc=$?
  else
    # The default-OFF Memory Controller has no owned nodes or whitelist PIDs
    # to restore. Skip its profile scan entirely on Performance/Game Auto
    # transitions; pending journals always force the normal compare-restore path.
    _profile_memory_status=disabled_no_pending_journal
    echo 'MEMORY_CONTROLLER_APPLY_STATUS=disabled_no_pending_journal'
  fi
  hanni_module_shutdown_requested && { log "profile apply stopped after memory domain: module disable/remove marker detected"; return 2; }
  if [ "$memory_apply_rc" -eq 2 ]; then echo 'PROFILE_APPLY_STATUS=cancelled'; echo 'PROFILE_MEMORY_APPLY_STATUS=cancelled'; return 2; fi
  [ -n "$_profile_memory_status" ] || _profile_memory_status=$(sed -n 's/^STATUS=//p' "$HMC_APPLY_REPORT" 2>/dev/null | tail -n 1)
  [ -n "$_profile_memory_status" ] || _profile_memory_status=not_reported
  if [ "$memory_apply_rc" -ne 0 ]; then
    echo "PROFILE_MEMORY_APPLY_STATUS=$_profile_memory_status; rc=$memory_apply_rc"
    log "selected profile: memory domain reported rc=$memory_apply_rc; CPU profile selection remains applied and memory diagnostics follow"
    case "$_profile_memory_status" in
      unsupported)
        # No compatible HanniMemory controls are exposed by this kernel. Do not
        # re-run a successfully selected CPU/game profile every 15 seconds.
        echo 'PROFILE_APPLY_STATUS=completed_with_unsupported_memory_capability'
        ;;
      *) echo 'PROFILE_APPLY_STATUS=partial';;
    esac
  else
    echo "PROFILE_MEMORY_APPLY_STATUS=$_profile_memory_status"
    echo 'PROFILE_APPLY_STATUS=command_completed; inspect CPU_APPLY_STATUS and MEMORY_CONTROLLER_LAST_APPLY_STATUS'
  fi
  record_mode_transition || return 1
  [ "$memory_apply_rc" -eq 0 ] || [ "$_profile_memory_status" = unsupported ]
}

apply() {
  # Full reconciliation is reserved for boot/service and explicit whole-module apply.
  # Reject before even creating state or probing a profile once shutdown is requested.
  hanni_module_shutdown_requested && { log "full apply cancelled before state/probes: module disable/remove marker detected"; return 2; }
  # Continue independent domains, but never mask a failed domain with the status
  # of the final journal write. Callers can now report a genuinely partial apply.
  [ -f "$MODULE_CONFLICTS" ] || : > "$MODULE_CONFLICTS" 2>/dev/null
  select_profile
  log "HanniBomb selected profile=$SELECTED_PROFILE; mode=$MODE; reason=$AI_REASON"
  echo "HanniBomb selected profile: $SELECTED_PROFILE"
  echo "Reason: $AI_REASON"
  apply_status=0

  if apply_governor_profile "$SELECTED_PROFILE"; then :; else
    apply_rc=$?
    log "full apply: CPU governor domain returned rc=$apply_rc"
    apply_status=1
  fi
  hanni_module_shutdown_requested && { log "full apply stopped after CPU domain: module disable/remove marker detected"; return 2; }
  if hanni_memory_controller_apply; then :; else
    apply_rc=$?
    log "full apply: memory controller domain returned rc=$apply_rc"
    [ "$apply_rc" -ne 2 ] || return 2
    apply_status=1
  fi
  hanni_module_shutdown_requested && { log "full apply stopped after memory domain: module disable/remove marker detected"; return 2; }
  hanni_legacy_touch_refresh_restore >/dev/null 2>&1 || log "full apply: legacy TouchEnhancer refresh cleanup pending; unrelated Hanni domains continue"
  hanni_module_shutdown_requested && { log "full apply stopped before Wi-Fi domain: module disable/remove marker detected"; return 2; }
  if apply_wifi_scan_throttle; then :; else
    apply_rc=$?
    log "full apply: Wi-Fi scan throttle domain returned rc=$apply_rc"
    apply_status=1
  fi
  hanni_module_shutdown_requested && { log "full apply stopped after Wi-Fi domain: module disable/remove marker detected"; return 2; }
  if touch_power_maintenance; then :; else
    apply_rc=$?
    log "full apply: touch Runtime-PM domain returned rc=$apply_rc"
    apply_status=1
  fi
  hanni_module_shutdown_requested && { log "full apply stopped after Touch Runtime-PM domain: module disable/remove marker detected"; return 2; }
  if apply_network_profile; then :; else
    apply_rc=$?
    log "full apply: TCP/network domain returned rc=$apply_rc"
    apply_status=1
  fi
  hanni_module_shutdown_requested && { log "full apply stopped after network domain: module disable/remove marker detected"; return 2; }
  if record_mode_transition; then :; else
    apply_rc=$?
    log "full apply: mode transition journal returned rc=$apply_rc"
    apply_status=1
  fi

  [ "$apply_status" -eq 0 ] || log "full apply completed with one or more domain errors; inspect the per-domain diagnostics above"
  return "$apply_status"
}

restore_game_override() {
    [ -f "$GAME_OVERRIDE" ] || return 0

    game_tcp_restore_pending=0
    if ! restore_game_network_override; then
        game_tcp_restore_pending=1
        log "TCP game recovery incomplete; TCP journal retained for independent retry; continuing profile recovery"
    fi

    old_mode=$(sed -n '1p' "$GAME_OVERRIDE" 2>/dev/null)
    old_profile=$(sed -n '2p' "$GAME_OVERRIDE" 2>/dev/null)
    game_target_profile=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
    case "$game_target_profile" in performance|balanced|battery) ;; *) game_target_profile=performance ;; esac

    case "${old_mode:-hybrid}" in
        hybrid|manual) old_mode=${old_mode:-hybrid} ;;
        *) log "game profile journal has invalid mode; preserved"; return 1 ;;
    esac

    case "${old_profile:-balanced}" in
        balanced|multitasking|performance|battery) ;;
        *) log "game profile journal has invalid profile; preserved"; return 1 ;;
    esac

    # Game sessions are a temporary override. On exit, return to Hybrid and
    # preserve the user's distinct base profile. A saved Performance choice
    # maps back to Hybrid Balance after leaving the game.
    target_mode=hybrid
    target_profile=$old_profile
    [ "$target_profile" != performance ] || target_profile=balanced

    load_config
    if [ "$MODE" = manual ] && [ "$PROFILE" = "$game_target_profile" ]; then
        set_config_pair MODE "$target_mode" PROFILE "$target_profile" || {
            log "game profile restore commit failed; journal retained"
            return 1
        }
        load_config
    elif [ "$MODE" = "$target_mode" ] && [ "$PROFILE" = "$target_profile" ]; then
        log "game profile config already restored to Hybrid/$target_profile; retrying profile application"
    else
        log "game auto-profile marker cleared without overwriting manually changed profile"
        rm -f "$GAME_OVERRIDE"
        return 0
    fi

    # Recovery only: restore saved configuration and linked TCP state.
    # Profile/governor application belongs to the caller, never recovery.
    rm -f "$GAME_OVERRIDE" || {
        log "game profile journal cleanup failed; recovery remains pending"
        return 1
    }
    log "game auto-profile state restored $old_mode/$old_profile; caller handles profile apply"
    if [ "$game_tcp_restore_pending" = 1 ]; then
        log "game CPU/profile recovery completed; TCP journal remains pending for independent retry"
    fi
    return 0
}



# HANNIBOMB_AUTOCUT_V2 — kernel-native charge thresholds with compare-and-restore.
# Uses only the documented start/end threshold pair. No direct charger-disable
# toggles, vendor-node guessing, permission changes, or probe writes are used.
# Build193 removes all user-facing charging controls. These functions exist only
# to compare-and-restore journals left by older HanniBomb builds.
AUTOCUT_STATE="$DATA_DIR/autocut.state"
AUTOCUT_MTK_STATE="$DATA_DIR/autocut_mtk.state"
AUTOCUT_MTK_NODE=/proc/mtk_battery_cmd/current_cmd

hanni_autocut_root() {
  printf '%s\n' "${HB_AUTOCUT_SYSFS_ROOT:-/sys/class/power_supply}"
}

hanni_autocut_paths() {
  _hac_root=$(hanni_autocut_root)
  AUTOCUT_SUPPLY_NAME=battery
  AUTOCUT_START_NODE="$_hac_root/battery/charge_control_start_threshold"
  AUTOCUT_END_NODE="$_hac_root/battery/charge_control_end_threshold"
  if [ ! -e "$AUTOCUT_START_NODE" ] || [ ! -e "$AUTOCUT_END_NODE" ]; then
    _hac_count=0 _hac_pair=
    for _hac_supply in "$_hac_root"/*; do
      [ -d "$_hac_supply" ] || continue
      [ -e "$_hac_supply/charge_control_start_threshold" ] && [ -e "$_hac_supply/charge_control_end_threshold" ] || continue
      _hac_type=$(cat "$_hac_supply/type" 2>/dev/null | tr -d '\r\n')
      case "$_hac_type" in Battery|battery|BATTERY) _hac_count=$((_hac_count + 1)); _hac_pair=$_hac_supply ;; esac
    done
    if [ "$_hac_count" -eq 1 ]; then
      AUTOCUT_SUPPLY_NAME=${_hac_pair##*/}
      AUTOCUT_START_NODE="$_hac_pair/charge_control_start_threshold"
      AUTOCUT_END_NODE="$_hac_pair/charge_control_end_threshold"
    elif [ "$_hac_count" -gt 1 ]; then
      AUTOCUT_SUPPLY_NAME=ambiguous_multiple_battery_supplies
    fi
  fi
}

hanni_autocut_read_node() {
  _hac_node=$1
  [ -f "$_hac_node" ] && [ -r "$_hac_node" ] && [ -w "$_hac_node" ] || return 1
  _hac_real=$(readlink -f "$_hac_node" 2>/dev/null)
  [ -n "$_hac_real" ] || return 1
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    _hac_root=$(hanni_autocut_root)
    case "$_hac_real" in "$_hac_root"/*) ;; *) return 1 ;; esac
  else
    case "$_hac_real" in /sys/devices/*) ;; *) return 1 ;; esac
  fi
  _hac_value=$(cat "$_hac_node" 2>/dev/null)
  case "$_hac_value" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_hac_value" -ge 0 ] 2>/dev/null && [ "$_hac_value" -le 100 ] 2>/dev/null || return 1
  printf '%s\n' "$_hac_value"
}

hanni_autocut_write_pair_raw() {
  _hac_start_node=$1 _hac_end_node=$2
  _hac_current_start=$3 _hac_current_end=$4
  _hac_target_start=$5 _hac_target_end=$6
  if [ "$_hac_target_start" -lt "$_hac_current_end" ] 2>/dev/null; then
    printf '%s\n' "$_hac_target_start" > "$_hac_start_node" 2>/dev/null || return 1
    [ "$(cat "$_hac_start_node" 2>/dev/null)" = "$_hac_target_start" ] || return 1
    printf '%s\n' "$_hac_target_end" > "$_hac_end_node" 2>/dev/null || return 1
    [ "$(cat "$_hac_end_node" 2>/dev/null)" = "$_hac_target_end" ] || return 1
  elif [ "$_hac_target_end" -gt "$_hac_current_start" ] 2>/dev/null; then
    printf '%s\n' "$_hac_target_end" > "$_hac_end_node" 2>/dev/null || return 1
    [ "$(cat "$_hac_end_node" 2>/dev/null)" = "$_hac_target_end" ] || return 1
    printf '%s\n' "$_hac_target_start" > "$_hac_start_node" 2>/dev/null || return 1
    [ "$(cat "$_hac_start_node" 2>/dev/null)" = "$_hac_target_start" ] || return 1
  else
    return 1
  fi
}

hanni_autocut_mtk_restore() {
  if [ -f "$AUTOCUT_MTK_STATE" ]; then
    log 'Legacy MediaTek charging journal retained: driver ABI remains unverified; no vendor command node was opened or written'
    return 1
  fi
  return 0
}

hanni_autocut_restore() {
  _hac_reason=${1:-restore}
  if [ -f "$AUTOCUT_MTK_STATE" ]; then hanni_autocut_mtk_restore "$_hac_reason" || return 1; fi
  [ -f "$AUTOCUT_STATE" ] || return 0
  hanni_autocut_paths
  _hac_saved_start_node=$(sed -n 's/^START_NODE=//p' "$AUTOCUT_STATE" 2>/dev/null | head -n 1)
  _hac_saved_end_node=$(sed -n 's/^END_NODE=//p' "$AUTOCUT_STATE" 2>/dev/null | head -n 1)
  _hac_original_start=$(sed -n 's/^ORIGINAL_START=//p' "$AUTOCUT_STATE" 2>/dev/null | head -n 1)
  _hac_original_end=$(sed -n 's/^ORIGINAL_END=//p' "$AUTOCUT_STATE" 2>/dev/null | head -n 1)
  _hac_applied_start=$(sed -n 's/^APPLIED_START=//p' "$AUTOCUT_STATE" 2>/dev/null | head -n 1)
  _hac_applied_end=$(sed -n 's/^APPLIED_END=//p' "$AUTOCUT_STATE" 2>/dev/null | head -n 1)
  [ "$_hac_saved_start_node" = "$AUTOCUT_START_NODE" ] && [ "$_hac_saved_end_node" = "$AUTOCUT_END_NODE" ] || {
    log "Auto Cut recovery refused: journal node paths do not match the exact allowlist; retained"
    return 1
  }
  for _hac_n in "$_hac_original_start" "$_hac_original_end" "$_hac_applied_start" "$_hac_applied_end"; do
    case "$_hac_n" in ''|*[!0-9]*) log "Auto Cut recovery refused: malformed threshold journal; retained"; return 1 ;; esac
    [ "$_hac_n" -ge 0 ] 2>/dev/null && [ "$_hac_n" -le 100 ] 2>/dev/null || { log "Auto Cut recovery refused: out-of-range threshold journal; retained"; return 1; }
  done
  [ "$_hac_original_start" -lt "$_hac_original_end" ] && [ "$_hac_applied_start" -lt "$_hac_applied_end" ] || {
    log "Auto Cut recovery refused: invalid threshold ordering in journal; retained"
    return 1
  }
  _hac_current_start=$(hanni_autocut_read_node "$AUTOCUT_START_NODE") || { log "Auto Cut recovery pending: start threshold unavailable; journal retained"; return 1; }
  _hac_current_end=$(hanni_autocut_read_node "$AUTOCUT_END_NODE") || { log "Auto Cut recovery pending: end threshold unavailable; journal retained"; return 1; }
  case "$_hac_current_start" in "$_hac_original_start"|"$_hac_applied_start") ;; *) log "Auto Cut recovery refused: start threshold changed externally; journal retained"; return 1 ;; esac
  case "$_hac_current_end" in "$_hac_original_end"|"$_hac_applied_end") ;; *) log "Auto Cut recovery refused: end threshold changed externally; journal retained"; return 1 ;; esac
  if [ "$_hac_current_start" = "$_hac_original_start" ] && [ "$_hac_current_end" = "$_hac_original_end" ]; then
    rm -f "$AUTOCUT_STATE"
    log "Auto Cut thresholds already match the saved originals ($_hac_reason)"
    return 0
  fi
  domain_conflict_guard charging "Auto Cut threshold restore" || return 1
  hanni_autocut_write_pair_raw "$AUTOCUT_START_NODE" "$AUTOCUT_END_NODE" \
    "$_hac_current_start" "$_hac_current_end" "$_hac_original_start" "$_hac_original_end" || {
      log "Auto Cut threshold restore read-back failed; journal retained"
      return 1
    }
  rm -f "$AUTOCUT_STATE"
  log "Auto Cut native thresholds restored ($_hac_reason): start=$_hac_original_start end=$_hac_original_end"
  notify_feature_transition "Auto Cut Charge dinonaktifkan; batas pengisian kernel dikembalikan ke nilai awal." hannibomb-battery "HanniBomb · Charging" || :
  return 0
}



# Optional source-integrated feature domains; functions remain capability gated.
. "$MODDIR/integrations.sh"
