#!/system/bin/sh
umask 077
# Private structured command API for the HanniBomb Manager application. No arbitrary shell/code execution is exposed.
# Resolve the module directory from an absolute/relative script path when present;
# when invoked by the native Manager root bridge, preserve the manager-provided module directory.
case "$0" in
  */*) MODDIR=${0%/*} ;;
  *) MODDIR=${HANNIBOMB_MODDIR:-${MODDIR:-.}} ;;
esac
export MODDIR
HANNIBOMB_MODDIR=$MODDIR
export HANNIBOMB_MODDIR
. "$MODDIR/common.sh"
load_config

err() { echo "ERROR=$*"; return 1; }

dscp_status_report() {
  load_config
  present=0; checked=0; failed=0; unavailable=0
  [ -s "$DSCP_STATE" ] && present=1
  if [ "$present" = 1 ]; then
    tab=$(printf '\t')
    while IFS="$tab" read -r family port dscp protocol; do
      [ -n "$family" ] || continue
      case "$family" in iptables|ip6tables) ;; *) failed=1; continue ;; esac
      [ -n "$port" ] || port=$DSCP_PORT
      [ -n "$dscp" ] || dscp=$DSCP_VALUE
      [ -n "$protocol" ] || protocol=$DSCP_PROTOCOL
      case "$port" in ''|*[!0-9]*) failed=1; continue ;; esac
      case "$dscp" in ''|*[!0-9]*) failed=1; continue ;; esac
      case "$protocol" in tcp|udp|both) ;; *) failed=1; continue ;; esac
      command -v "$family" >/dev/null 2>&1 || { unavailable=1; continue; }
      chain_dump=$("$family" -t mangle -S HANNIBOMB_QOS 2>/dev/null) || { failed=1; continue; }
      output_dump=$("$family" -t mangle -S OUTPUT 2>/dev/null) || { failed=1; continue; }
      jump_count=$(printf '%s\n' "$output_dump" | grep -Fxc -- '-A OUTPUT -j HANNIBOMB_QOS' 2>/dev/null || :)
      [ "$jump_count" = 1 ] || { failed=1; continue; }
      expected_tcp="-A HANNIBOMB_QOS -p tcp --dport $port -j DSCP --set-dscp $dscp"
      expected_tcp_canon="-A HANNIBOMB_QOS -p tcp -m tcp --dport $port -j DSCP --set-dscp $dscp"
      expected_udp="-A HANNIBOMB_QOS -p udp --dport $port -j DSCP --set-dscp $dscp"
      expected_udp_canon="-A HANNIBOMB_QOS -p udp -m udp --dport $port -j DSCP --set-dscp $dscp"
      seen_tcp=0; seen_udp=0; conflict=0
      while IFS= read -r rule_line; do
        case "$rule_line" in
          '-N HANNIBOMB_QOS') : ;;
          "$expected_tcp"|"$expected_tcp_canon")
            if [ "$protocol" = udp ] || [ "$seen_tcp" -eq 1 ]; then conflict=1; else seen_tcp=1; fi ;;
          "$expected_udp"|"$expected_udp_canon")
            if [ "$protocol" = tcp ] || [ "$seen_udp" -eq 1 ]; then conflict=1; else seen_udp=1; fi ;;
          '-A HANNIBOMB_QOS '*) conflict=1 ;;
          '') : ;;
          *) conflict=1 ;;
        esac
      done <<EOF
$chain_dump
EOF
      case "$protocol" in
        tcp) [ "$seen_tcp" -eq 1 ] && [ "$seen_udp" -eq 0 ] || conflict=1 ;;
        udp) [ "$seen_udp" -eq 1 ] && [ "$seen_tcp" -eq 0 ] || conflict=1 ;;
        both) [ "$seen_tcp" -eq 1 ] && [ "$seen_udp" -eq 1 ] || conflict=1 ;;
      esac
      [ "$conflict" -eq 0 ] || { failed=1; continue; }
      checked=$((checked+1))
    done < "$DSCP_STATE"
  fi
  runtime=inactive
  if [ "$present" = 1 ]; then
    if [ "$unavailable" = 1 ] && [ "$checked" -eq 0 ] && [ "$failed" -eq 0 ]; then runtime=unavailable
    elif [ "$unavailable" = 1 ] && [ "$checked" -gt 0 ]; then runtime=partial_unavailable
    elif [ "$failed" -eq 0 ] && [ "$checked" -gt 0 ]; then runtime=verified
    else runtime=mismatch
    fi
  fi
  echo "ENABLE_DSCP=$ENABLE_DSCP"
  echo "DSCP_PORT=$DSCP_PORT"
  echo "DSCP_VALUE=$DSCP_VALUE"
  echo "DSCP_PROTOCOL=$DSCP_PROTOCOL"
  echo "DSCP_STATE_PRESENT=$present"
  echo "DSCP_RUNTIME=$runtime"
}
print_status() {
  load_config
  # Dashboard reads the supervisor's atomic heartbeat snapshot. It must never
  # wake an otherwise idle Core with STATUS IPC on every UI refresh.
  core_live=0
  # Render the last conflict snapshot; deep scans stay on explicit rescan/guarded writes.
  [ -f "$MODULE_CONFLICTS" ] || : > "$MODULE_CONFLICTS" 2>/dev/null
  # Status refresh remains lightweight: reuse the watcher's recent snapshot,
  # but include its active Game Auto override when computing SELECTED_PROFILE.
  # Older status code selected Balance before parsing GAME_ACTIVE_STATE, making
  # the dashboard contradict a valid temporary Performance override.
  _gsp_target=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
  case "$_gsp_target" in performance|balanced|battery) ;; *) _gsp_target=performance ;; esac
  if hanni_game_active_state_is_fresh && [ -f "$GAME_OVERRIDE" ] && [ "$_gsp_target" = performance ]; then
    HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
  else
    unset HANNIBOMB_AUTO_GAME_SESSION
  fi
  HANNIBOMB_FAST_SENSORS=1 select_profile
  unset HANNIBOMB_AUTO_GAME_SESSION
  hanni_profile_governor_options >/dev/null 2>&1 || :
  model=$(getprop ro.product.model 2>/dev/null)
  android=$(getprop ro.build.version.release 2>/dev/null)
  api=$(getprop ro.build.version.sdk 2>/dev/null)
  kernel=$(uname -r 2>/dev/null)
  board=$(getprop ro.board.platform 2>/dev/null)
  mem_total=$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null)
  mem_avail=$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null)
  storage=$(df -k /data 2>/dev/null | awk 'NR==2 {print $4; exit}')
  dns_mode=$(dns_effective_mode)
  dns_host=$(settings get global private_dns_specifier 2>/dev/null)
  if [ -f "$DNS_AUDIT_STATE" ] && [ -r "$DNS_AUDIT_STATE" ]; then
    dns_runtime=$(sed -n '3p' "$DNS_AUDIT_STATE" 2>/dev/null)
    dns_audit_at=$(sed -n '4p' "$DNS_AUDIT_STATE" 2>/dev/null)
    [ -n "$dns_runtime" ] || dns_runtime="Audit selesai · hasil runtime tidak tersedia"
    case "$dns_runtime" in
      validation_not_exposed_by_ROM*) dns_runtime="Audit selesai · ROM tidak mengekspos status validasi TLS; mode dan hostname Android terbaca; $dns_runtime" ;;
      *) dns_runtime="Audit selesai · $dns_runtime" ;;
    esac
  else
    dns_runtime="Belum diperiksa · tekan Audit DNS & koneksi"
    dns_audit_at=not_checked
  fi
  route4_info=$(network_default_route_info 4)
  route6_info=$(network_default_route_info 6)
  route4_state=$(printf '%s\n' "$route4_info" | cut -d '|' -f1)
  route6_state=$(printf '%s\n' "$route6_info" | cut -d '|' -f1)
  iface4=$(printf '%s\n' "$route4_info" | cut -d '|' -f2)
  iface6=$(printf '%s\n' "$route6_info" | cut -d '|' -f2)
  route4_summary=$(printf '%s\n' "$route4_info" | cut -d '|' -f3)
  route6_summary=$(printf '%s\n' "$route6_info" | cut -d '|' -f3)
  iface=
  [ "$iface4" = '—' ] || iface=$iface4
  [ -n "$iface" ] || { [ "$iface6" = '—' ] || iface=$iface6; }
  # Dashboard status is descriptive, not a live packet-filter/qdisc audit.
  # Avoid spawning iptables/tc on every Manager open; explicit subsystem audits
  # still inspect runtime state before any related write or restore.
  qdisc="not audited · traffic shaping inactive unless explicitly enabled"
  game_running=0
  game_active_package=none
  if [ -r "$GAME_ACTIVE_STATE" ]; then
    _gsta_pkg=$(sed -n '1p' "$GAME_ACTIVE_STATE" 2>/dev/null)
    _gsta_stamp=$(sed -n '2p' "$GAME_ACTIVE_STATE" 2>/dev/null)
    _gsta_boot=$(sed -n '3p' "$GAME_ACTIVE_STATE" 2>/dev/null)
    _gsta_now=$(date +%s 2>/dev/null)
    _gsta_current_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
    case "$_gsta_stamp:$_gsta_now" in *[!0-9:]*|:*) _gsta_stamp=0; _gsta_now=0 ;; esac
    case "$_gsta_pkg" in
      ''|none|*[!A-Za-z0-9.]*|*..*|.*|*.) ;;
      *)
        if [ "$_gsta_boot" = "$_gsta_current_boot" ] && [ "$_gsta_now" -ge "$_gsta_stamp" ] 2>/dev/null &&
           [ $((_gsta_now - _gsta_stamp)) -le 30 ] 2>/dev/null; then
          game_running=1
          game_active_package=$_gsta_pkg
        fi
        ;;
    esac
  fi
  wifi_state=$(wifi_throttle_status)
  dscp_active=0
  tc_active=0
  watcher=stopped
  if [ -f "$DATA_DIR/watcher.pid" ]; then
    wpid=$(cat "$DATA_DIR/watcher.pid" 2>/dev/null)
    case "$wpid" in
      *[!0-9]*|'') ;;
      *)
        if kill -0 "$wpid" 2>/dev/null; then
          wcmd=$(tr '\000' ' ' < "/proc/$wpid/cmdline" 2>/dev/null)
          case "$wcmd" in *"$MODDIR/watcher.sh"*) watcher=running ;; esac
        fi
        ;;
    esac
  fi
  active_state=$(cat "$ACTIVE_STATE" 2>/dev/null)
  root_uid=$(id -u 2>/dev/null); case "$root_uid" in ''|*[!0-9]*) root_uid=unknown ;; esac
  echo "VERSION=1.2.3"
  echo "ROOT_UID=$root_uid"
  echo "ROOT_STATUS=$([ "$root_uid" = 0 ] && echo granted || echo limited)"
  lmkd_service=$(getprop init.svc.lmkd 2>/dev/null)
  lmkd_pid=$(pidof lmkd 2>/dev/null)
  echo "LMKD_SERVICE=${lmkd_service:-unknown}"
  echo "LMKD_PID=${lmkd_pid:-not_found}"
  hanni_memory_quick_status
  hanni_memory_controller_status
  hanni_touch_status
  hanni_workload_adaptive_status
  hanni_cpu_frequency_status
  echo "ENABLE_GPU_ADAPTIVE=$ENABLE_GPU_ADAPTIVE"
  echo "HANNI_GPU_JOURNAL_PRESENT=$([ -s "$GPU_DEVFREQ_STATE" ] && echo 1 || echo 0)"
  echo "HANNI_GPU_STATE=$(sed -n 's/^APPLIED=//p' "$GPU_DEVFREQ_STATE" 2>/dev/null | head -n 1)"
  hanni_go_status
  echo "AI_NAME=Hanni"
  echo "LANGUAGE=$LANGUAGE"
  echo "ENABLE_CONFLICT_PROTECTION=$ENABLE_CONFLICT_PROTECTION"
  echo "NETWORK_IP_FAMILY=$NETWORK_IP_FAMILY"
  conflict_count=$(wc -l < "$MODULE_CONFLICTS" 2>/dev/null); case "$conflict_count" in ''|*[!0-9]*) conflict_count=0 ;; esac
  echo "CONFLICT_COUNT=$conflict_count"
  echo "CONFLICTS=$(awk -F '\t' '{printf "%s%s:%s(%s)", sep, $1, $3, $2; sep=";"}' "$MODULE_CONFLICTS" 2>/dev/null | cut -c1-700)"
  echo "IPV4_INTERFACE=${iface4:-—}"
  echo "IPV6_INTERFACE=${iface6:-—}"
  echo "IPV4_ROUTE_STATUS=$route4_state"
  echo "IPV6_ROUTE_STATUS=$route6_state"
  echo "IPV4_ROUTE_SUMMARY=$route4_summary"
  echo "IPV6_ROUTE_SUMMARY=$route6_summary"
  echo "MODE=$MODE"
  echo "PROFILE=$PROFILE"
  echo "SELECTED_PROFILE=$SELECTED_PROFILE"
  echo "AI_ADAPTIVE=$AI_ADAPTIVE"
  echo "AI_BATTERY_GUARD_STATE=$(cat "$AI_GUARD_STATE" 2>/dev/null)"
  echo "ENABLE_BOOT_GUARD=$ENABLE_BOOT_GUARD"
  echo "BOOT_GUARD_FAILURES=$(cat "$BOOT_GUARD_FAILURES" 2>/dev/null)"
  echo "BOOT_GUARD_PENDING=$([ -f "$BOOT_GUARD_PENDING" ] && echo 1 || echo 0)"
  echo "BOOT_GUARD_STATUS=$(cat "$BOOT_GUARD_STATUS" 2>/dev/null)"
  echo "AI_REASON=$AI_REASON"
  echo "ENABLE_GOVERNOR_CONTROL=$ENABLE_GOVERNOR_CONTROL"
  echo "HANNI_PROFILE_GOVERNOR_OPTIONS=$(hanni_profile_governor_options | tr '\n' ' ')"
  echo "HANNI_PROFILE_GOVERNOR_PERFORMANCE=$GOVERNOR_PERFORMANCE"
  echo "HANNI_PROFILE_GOVERNOR_MULTITASKING=$GOVERNOR_BALANCED" # deprecated compatibility field; shared Balance+ governor
  echo "ENABLE_AUTO_CACHE_CLEAN=$ENABLE_AUTO_CACHE_CLEAN"
  echo "CACHE_AUTO_MIN_FREE_GB=$CACHE_AUTO_MIN_FREE_GB"
  echo "CACHE_AUTO_TARGET_FREE_GB=$CACHE_AUTO_TARGET_FREE_GB"
  echo "CACHE_LAST_RUN=$(sed -n '2p' "$CACHE_LAST_RUN" 2>/dev/null)"
  echo "CACHE_AUTO_LAST_RUN=$(sed -n '2p' "$CACHE_AUTO_LAST_RUN" 2>/dev/null)"
  echo "ENABLE_WIFI_SCAN_THROTTLE=$ENABLE_WIFI_SCAN_THROTTLE"
  echo "WIFI_THROTTLE_STATE=$wifi_state"
  echo "ENABLE_TOUCH_RUNTIME_ON=$ENABLE_TOUCH_RUNTIME_ON"
  echo "ENABLE_HANNI_REFRESH_UNLOCK=$ENABLE_HANNI_REFRESH_UNLOCK"
  hanni_display_refresh_status
  echo "ENABLE_KAMIGO_FPSGO=$ENABLE_KAMIGO_FPSGO"
  echo "ENABLE_HANNI_AI_CORE=$ENABLE_HANNI_AI_CORE"
  echo "ENABLE_UNIFIED_CORE=$ENABLE_UNIFIED_CORE"
  echo "UNIFIED_CORE_MODE=shadow"
  now=$(date +%s 2>/dev/null)
  case "$now" in ''|*[!0-9]*) now=0 ;; esac
  core_snapshot=$(awk -F= -v now="$now" '
    $1=="CORE_STATUS" {status=substr($0,index($0,"=")+1)}
    $1=="CORE_DETAIL" {detail=substr($0,index($0,"=")+1)}
    $1=="CORE_WATCHER_HEARTBEAT" {heartbeat=substr($0,index($0,"=")+1)}
    $1=="CORE_UPDATED_UNIX" {updated=substr($0,index($0,"=")+1)}
    END {
      if (status !~ /^[A-Za-z0-9_-]+$/) status="not_started"
      if (detail=="") detail="No status recorded"
      gsub(/[\t\r]/," ",detail)
      if (heartbeat !~ /^[A-Za-z0-9_:.-]+$/) heartbeat="not_reported"
      if (updated ~ /^[0-9]+$/ && now ~ /^[0-9]+$/ && updated<=now) age=now-updated
      else age=999999
      printf "%s\t%s\t%s\t%d\n", status, detail, heartbeat, age
    }
  ' "$DATA_DIR/core/core.status" 2>/dev/null)
  core_old_ifs=$IFS; IFS=$(printf '\t'); set -- $core_snapshot; IFS=$core_old_ifs
  core_status=${1:-not_started}; core_detail=${2:-No\ status\ recorded}
  core_watcher_heartbeat=${3:-not_reported}; core_age=${4:-999999}
  if [ "$core_status" = running ] && [ "$core_age" -le 90 ] 2>/dev/null; then
    core_live=1
  elif [ "$core_status" = running ]; then
    core_status=not_responding
    core_detail="Core supervisor heartbeat is stale; Shell Engine remains active"
  fi
  echo "CORE_STATUS=$core_status"
  echo "CORE_DETAIL=$core_detail"
  echo "CORE_WATCHER_HEARTBEAT=$core_watcher_heartbeat"
  echo "CORE_HEARTBEAT_AGE_SEC=$core_age"
  core_telem="$DATA_DIR/core/telemetry.kv"
  if [ "$core_live" = 1 ] && [ -r "$core_telem" ]; then
    awk -F= '
      BEGIN {
        count = split("CORE_VERSION CORE_RUNTIME CORE_REFRESH_POLICY CORE_PID CORE_UID CORE_HEARTBEAT_UNIX CORE_UPTIME_SEC CPU_USAGE_PERCENT MEM_TOTAL_KB MEM_AVAILABLE_KB BATTERY_LEVEL BATTERY_TEMP_TENTHS THERMAL_CPU_TENTHS THERMAL_SOC_TENTHS THERMAL_CPU_SENSOR THERMAL_SOC_SENSOR THERMAL_CPU_SENSOR_COUNT THERMAL_SOC_SENSOR_COUNT LOAD_AVG ANDROID_UPTIME CORE_EVENT_COUNT CORE_LAST_EVENT CORE_LAST_EVENT_VALUE CORE_LAST_EVENT_UNIX CORE_GAME_ACTIVE CORE_NETWORK_STATE CORE_BOOT_READY CORE_GUARD_ACTIVE CORE_POLICY_ENGINE CORE_AI_STATE CORE_AI_READINESS CORE_AI_RECOVERY_SAFE_SAMPLES CORE_AI_LEARNING CORE_AI_OBSERVATIONS CORE_AI_VALID_OBSERVATIONS CORE_AI_DATA_COVERAGE_PERCENT CORE_AI_CONFIDENCE CORE_AI_WORKLOAD CORE_AI_RISK_SCORE CORE_AI_SAFETY_VETO CORE_AI_MEMORY_PRESSURE_PERCENT CORE_AI_MEMORY_PRESSURE_EWMA CORE_AI_WORKLOAD_SCORE CORE_AI_CPU_PRESSURE_EWMA CORE_AI_IO_PRESSURE_EWMA CORE_AI_BATTERY_TEMP_EWMA_TENTHS CORE_AI_CPU_TEMP_EWMA_TENTHS CORE_AI_SOC_TEMP_EWMA_TENTHS CORE_AI_BATTERY_DRAIN_TENTHS_PER_HOUR CORE_AI_TREND CORE_RECOMMENDED_PROFILE CORE_DECISION_REASON CORE_POLICY_LIMITATION", keys, " ")
        for (i=1; i<=count; i++) wanted[keys[i]]=1
      }
      $1 in wanted { values[$1]=substr($0, index($0, "=")+1) }
      END {
        for (i=1; i<=count; i++) {
          key=keys[i]
          value=(key in values && values[key] != "") ? values[key] : "unknown"
          print "HANNI_" key "=" value
        }
      }
    ' "$core_telem"
  else
    echo "HANNI_CORE_TELEMETRY=unavailable"
  fi
  echo "ENABLE_NOTIFICATIONS=$ENABLE_NOTIFICATIONS"
  echo "NOTIFICATION_STYLE=$NOTIFICATION_STYLE"
  # First-load status must be fast: no all-module conflict scan, GameManager
  # shell probe, or dumpsys display. Audit buttons keep the deep diagnostics.
  kamigo_quick_status
  hanni_frame_pacing_quick_status
  touch_node=$(touch_runtime_node 2>/dev/null || :)
  touch_name=unknown; touch_state=unavailable
  if [ -n "$touch_node" ]; then
    input_dir=${touch_node%/device/power/control}
    touch_name=$(cat "$input_dir/name" 2>/dev/null | tr '\r\n\t' '   ' | sed 's/[[:space:]]*$//')
    [ -n "$touch_name" ] || touch_name='Touchscreen controller'
    touch_state=$(cat "$touch_node" 2>/dev/null || echo unreadable)
  fi
  echo "TOUCH_RUNTIME_SUPPORTED=$([ -n "$touch_node" ] && echo 1 || echo 0)"
  echo "TOUCH_RUNTIME_NODE=${touch_node:-unavailable}"
  echo "TOUCH_RUNTIME_NAME=${touch_name:-unknown}"
  echo "TOUCH_RUNTIME_STATE=$touch_state"
  touch_conflict=0; domain_conflicted touch && touch_conflict=1
  echo "TOUCH_RUNTIME_CONFLICT=$touch_conflict"
  echo "ENABLE_NETWORK_TWEAKS=$ENABLE_NETWORK_TWEAKS"
  echo "ENABLE_NETWORK_AUTO_PROFILE=$ENABLE_NETWORK_AUTO_PROFILE"
  echo "NETWORK_AUTO_ACTIVE=$([ -f "$GAME_NETWORK_OVERRIDE" ] && echo 1 || echo 0)"
  echo "NETWORK_PRESET=$NETWORK_PRESET"
  echo "NETWORK_CUSTOM_CC=$NETWORK_CUSTOM_CC"
  echo "NETWORK_CUSTOM_BUFFER=$NETWORK_CUSTOM_BUFFER"
  echo "ENABLE_GAME_AUTO_PROFILE=$ENABLE_GAME_AUTO_PROFILE"
  hanni_game_detection_status
  echo "GAME_PACKAGES=$GAME_PACKAGES"
  echo "GAME_RUNNING=$game_running"
  echo "GAME_ACTIVE_PACKAGE=$game_active_package"
  _gds_stamp=$(sed -n 's/^STAMP=//p' "$GAME_DETECTION_STATE" 2>/dev/null | head -n 1)
  _gds_boot=$(sed -n 's/^BOOT_ID=//p' "$GAME_DETECTION_STATE" 2>/dev/null | head -n 1)
  _gds_candidates=$(sed -n 's/^CANDIDATES=//p' "$GAME_DETECTION_STATE" 2>/dev/null | head -n 1)
  _gds_now=$(date +%s 2>/dev/null)
  _gds_current_boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  _gds_fresh=0
  case "$_gds_stamp:$_gds_now" in *[!0-9:]*|:*) ;; *)
    if [ "$_gds_boot" = "$_gds_current_boot" ] && [ "$_gds_now" -ge "$_gds_stamp" ] 2>/dev/null && [ $((_gds_now - _gds_stamp)) -le 30 ] 2>/dev/null; then _gds_fresh=1; fi
    ;; esac
  echo "GAME_DETECTION_SNAPSHOT_FRESH=$_gds_fresh"
  echo "GAME_DETECTION_CANDIDATES=$([ "$_gds_fresh" = 1 ] && printf '%s' "${_gds_candidates:-none}" || printf 'stale_or_unavailable')"
  echo "GAME_DETECTION_RESULT=$([ "$game_running" = 1 ] && echo recognized || { [ "$_gds_fresh" = 1 ] && echo no_positive_game_match || echo unavailable; })"
  echo "GAME_OVERRIDE_PRESENT=$([ -f "$GAME_OVERRIDE" ] && echo 1 || echo 0)"
  echo "GAME_OVERRIDE_ORIGIN=$(sed -n '1p' "$GAME_OVERRIDE" 2>/dev/null)/$(sed -n '2p' "$GAME_OVERRIDE" 2>/dev/null)"
  _gsp_active=$(sed -n '4p' "$GAME_OVERRIDE" 2>/dev/null)
  case "$_gsp_active" in performance|balanced|battery) ;; *) _gsp_active=performance ;; esac
  echo "GAME_OVERRIDE_PROFILE=$([ -f "$GAME_OVERRIDE" ] && printf '%s' "$_gsp_active" || printf 'none')"
  echo "ENABLE_DSCP=$ENABLE_DSCP"
  echo "DSCP_ACTIVE=$dscp_active"
  echo "DSCP_JOURNAL_PRESENT=$([ -s "$DSCP_STATE" ] && echo 1 || echo 0)"
  echo "DSCP_PORT=$DSCP_PORT"
  echo "DSCP_VALUE=$DSCP_VALUE"
  echo "DSCP_PROTOCOL=$DSCP_PROTOCOL"
  echo "ENABLE_TC_SHAPING=$ENABLE_TC_SHAPING"
  echo "TC_ACTIVE=$tc_active"
  echo "TC_JOURNAL_PRESENT=$([ -s "$TC_STATE" ] && echo 1 || echo 0)"
  echo "TC_INTERFACE=$TC_INTERFACE"
  echo "TC_RATE=$TC_RATE"
  echo "MODEL=$model"
  echo "ANDROID=$android"
  echo "API=$api"
  echo "KERNEL=$kernel"
  echo "BOARD=$board"
  echo "LOW_POWER=$LOW_POWER"
  echo "BATTERY_LEVEL=$BATTERY_LEVEL"
  echo "BATTERY_TEMP_RAW=$BATTERY_TEMP"
  echo "SOC_TEMP_TENTHS=${SOC_TEMP_TENTHS:-unknown}"
  echo "SOC_TEMP_TYPE=${SOC_TEMP_TYPE:-unknown}"
  echo "THERMAL_STATUS=$THERMAL_STATUS"
  echo "MEM_TOTAL_KB=${mem_total:-unknown}"
  echo "MEM_AVAILABLE_KB=${mem_avail:-unknown}"
  echo "DATA_FREE_KB=${storage:-unknown}"
  tcp_status_report
  echo "DNS_MODE=$dns_mode"
  echo "DNS_HOST=$dns_host"
  echo "DNS_RUNTIME=$dns_runtime"
  echo "DNS_AUDIT_AT=${dns_audit_at:-not_checked}"
  echo "COLOR_SCALE=$COLOR_SCALE"
  sf_color_last=$(cat "$SF_COLOR_LAST" 2>/dev/null)
  sf_color_state=inactive
  if [ -f "$SF_COLOR_BACKUP" ] && [ -f "$SF_COLOR_LAST" ]; then sf_color_state=command_accepted_unverified; fi
  if [ -f "$SF_COLOR_BACKUP" ] && [ ! -f "$SF_COLOR_LAST" ]; then sf_color_state=recovery_pending; fi
  echo "SURFACEFLINGER_COLOR_ACTIVE=0"
  echo "SURFACEFLINGER_COLOR_STATE=$sf_color_state"
  echo "SURFACEFLINGER_COLOR_LAST=${sf_color_last:-1.0}"
  echo "SURFACEFLINGER_COLOR_BACKEND=$(color_support_text)"
  echo "DEFAULT_INTERFACE=$iface"
  echo "DEFAULT_QDISC=$qdisc"
  echo "WATCHER=$watcher"
  runtime_supervisor=stopped
  if [ -f "$DATA_DIR/runtime-supervisor.pid" ] && [ ! -L "$DATA_DIR/runtime-supervisor.pid" ]; then
    supervisor_pid=$(cat "$DATA_DIR/runtime-supervisor.pid" 2>/dev/null)
    case "$supervisor_pid" in
      ''|*[!0-9]*) ;;
      *)
        if kill -0 "$supervisor_pid" 2>/dev/null && [ -r "/proc/$supervisor_pid/cmdline" ]; then
          supervisor_cmd=$(tr '\000' ' ' < "/proc/$supervisor_pid/cmdline" 2>/dev/null)
          case "$supervisor_cmd" in *"$MODDIR/runtime-supervisor.sh"*) runtime_supervisor=running ;; esac
        fi
        ;;
    esac
  fi
  echo "RUNTIME_SUPERVISOR=$runtime_supervisor"
  echo "ACTIVE_STATE=$active_state"
  echo "WATCHER_HEARTBEAT=$(sed -n 's/^TIMESTAMP=//p' "$DATA_DIR/watcher.heartbeat" 2>/dev/null | head -n 1)"
  echo "LOG_PATH=$LOG"
}

case "${1:-status}" in
  history)
    [ -r "$MANAGER_HISTORY" ] || exit 0
    tail -n 40 "$MANAGER_HISTORY" 2>/dev/null | awk -F'|' '{a[NR]=$0} END {for(i=NR;i>0;i--) print "HISTORY_EVENT=" a[i]}'
    ;;
  status) print_status ;;
  profile)
    case "${2:-}" in balanced|multitasking|performance|battery) profile_value=${2:-} ;; *) err "profile must be balanced (Balance+), performance, or battery"; exit 2 ;; esac
    [ "$profile_value" != multitasking ] || profile_value=balanced
    if [ -f "$GAME_OVERRIDE" ] || hanni_game_active_state_is_fresh; then
      [ "$profile_value" = performance ] || { err "Game Auto is active: every detected game is locked to Performance until exit."; exit 1; }
      set_config_pair MODE manual PROFILE performance || { err "Performance preference could not be committed; game journal retained"; exit 1; }
      HANNIBOMB_AUTO_GAME_SESSION=1
      export HANNIBOMB_AUTO_GAME_SESSION
      apply_selected_profile
    else
      restore_game_network_override >/dev/null 2>&1 || { err "TCP auto-restore conflict; profile change stopped and recovery journal retained."; exit 1; }
      if set_config_pair MODE manual PROFILE "$profile_value"; then
        hanni_go_game_mode_restore manual-profile >> "$LOG" 2>&1 || log "Android Game Mode restore pending after explicit profile selection"
        rm -f "$GAME_OVERRIDE" "$GAME_PROFILE_RETRY_STATE"
        apply_selected_profile
      else
        err "profile commit failed; game recovery journal retained"
        exit 1
      fi
    fi ;;
  gaming-max)
    echo "PERFORMANCE_ALIAS=1"
    if [ -f "$GAME_OVERRIDE" ] || hanni_game_active_state_is_fresh; then
      set_config_pair MODE manual PROFILE performance || { err "Performance preference could not be committed"; exit 1; }
      HANNIBOMB_AUTO_GAME_SESSION=1; export HANNIBOMB_AUTO_GAME_SESSION
      apply_selected_profile
      exit $?
    fi
    echo "Performance Maksimal digabung ke Performance: governor hanya bila sudah diaktifkan, TCP hanya bila opt-in; tidak ada lock frekuensi atau bypass thermal."
    restore_game_network_override >/dev/null 2>&1 || { err "TCP auto-restore conflict; Performance change stopped and recovery journal retained."; exit 1; }
    if set_config_pair MODE manual PROFILE performance; then
      hanni_go_game_mode_restore manual-profile >> "$LOG" 2>&1 || log "Android Game Mode restore pending after explicit Performance selection"
      rm -f "$GAME_OVERRIDE" "$GAME_PROFILE_RETRY_STATE"
      apply_selected_profile
    else
      err "Performance commit failed; game recovery journal retained"
      exit 1
    fi ;;
  hybrid)
    [ ! -f "$GAME_OVERRIDE" ] && ! hanni_game_active_state_is_fresh || { err "Game Auto is active; Hybrid will be restored automatically when the game exits."; exit 1; }
    restore_game_network_override >/dev/null 2>&1 || { err "TCP auto-restore conflict; Hybrid change stopped and recovery journal retained."; exit 1; }
    if set_config MODE hybrid; then
      hanni_go_game_mode_restore manual-profile >> "$LOG" 2>&1 || log "Android Game Mode restore pending after explicit Hybrid selection"
      rm -f "$GAME_OVERRIDE" "$GAME_PROFILE_RETRY_STATE"
      apply_selected_profile
    else
      err "Hybrid commit failed; game recovery journal retained"
      exit 1
    fi ;;
  adaptive)
    case "${2:-}" in 0|1) ;; *) err "adaptive expects 0 or 1"; exit 2 ;; esac
    set_config AI_ADAPTIVE "$2" && apply_selected_profile ;;
  workload-governors)
    balanced=${2:-}; performance=${3:-}
    hanni_governor_token_safe "$balanced" || { err "invalid Balance+ governor token"; exit 2; }
    hanni_governor_token_safe "$performance" || { err "invalid adaptive Performance governor token"; exit 2; }
    case "$balanced" in performance|powersave) err "Balance+ governor cannot be performance or powersave"; exit 2 ;; esac
    [ "$performance" != powersave ] || { err "Adaptive Performance governor cannot be powersave"; exit 2; }
    hanni_workload_governor_option_supported "$balanced" || { err "Balance+ governor is not available on every CPU policy"; exit 1; }
    hanni_workload_governor_option_supported "$performance" || { err "Adaptive Performance governor is not available on every CPU policy"; exit 1; }
    set_config_pair GOVERNOR_BALANCED "$balanced" GOVERNOR_WORKLOAD_BOOST "$performance" || { err "governor pair could not be saved"; exit 1; }
    load_config
    hanni_workload_adaptive_status
    echo "GOVERNOR_PAIR_SAVED=1"
    echo "GOVERNOR_WORKLOAD_BOOST=$performance"
    echo "NOTE=Configuration only; no CPU sysfs node was written by this command." ;;
  gpu-adaptive)
    case "${2:-}" in 0|1) ;; *) err "gpu-adaptive expects 0 or 1"; exit 2 ;; esac
    if [ "$2" = 0 ]; then
      hanni_gpu_game_restore || { err "GPU restore incomplete; ownership journal retained"; exit 1; }
      set_config ENABLE_GPU_ADAPTIVE 0 || exit 1
      echo "GPU adaptive governor disabled; supported control was restored or preserved."
    else
      set_config ENABLE_GPU_ADAPTIVE 1 || exit 1
      echo "GPU adaptive governor enabled; Hanni will use only a detected standard devfreq dynamic governor during a game."
    fi ;;
  profile-multitasking-governor)
    profile_gov=${2:-}
    hanni_governor_token_safe "$profile_gov" || { err "invalid legacy Multitasking governor token"; exit 2; }
    case "$profile_gov" in performance|powersave) err "legacy Multitasking governor alias must target a non-performance Balance+ baseline"; exit 2 ;; esac
    hanni_profile_governor_option_supported "$profile_gov" || { err "Governor $profile_gov is not available and writable on every CPU policy"; exit 1; }
    set_config GOVERNOR_BALANCED "$profile_gov" || exit 1
    echo "GOVERNOR_BALANCED=$profile_gov"
    echo "NOTE=Legacy Multitasking governor request saved to the shared Balance+ governor; no CPU node was changed by this command." ;;
  profile-performance-governor)
    profile_gov=${2:-}
    hanni_governor_token_safe "$profile_gov" || { err "invalid governor token; use a value shown by live capability discovery"; exit 2; }
    [ "$profile_gov" != powersave ] || { err "powersave is not exposed as a manual Performance profile"; exit 2; }
    hanni_profile_governor_option_supported "$profile_gov" || { err "Governor $profile_gov is not available and writable on every CPU policy; no CPU node was changed."; exit 1; }
    set_config GOVERNOR_PERFORMANCE "$profile_gov" || exit 1
    echo "GOVERNOR_PERFORMANCE=$profile_gov"
    echo "NOTE=Saved for the manual Performance profile. The governor is applied only when that profile is selected and all policy preflight checks pass."
    ;;
  governor)
    # apply_governor_profile/restore_governor_profile perform the fresh CPU-domain guard.
    case "${2:-}" in 0|1) ;; *) err "governor expects 0 or 1"; exit 2 ;; esac
    if [ "$2" = 0 ]; then
      restore_rc=0
      if ! restore_governor_profile; then restore_rc=1; fi
      set_config ENABLE_GOVERNOR_CONTROL 0 || exit 1
      [ "$restore_rc" = 0 ] || exit 1
      echo "CPU governor writes disabled; original values were restored or preserved safely."
    else
      set_config ENABLE_GOVERNOR_CONTROL 1 || exit 1
      HANNIBOMB_FAST_SENSORS=1 select_profile
      HANNIBOMB_FAST_SENSORS=1 apply_governor_profile "$SELECTED_PROFILE"
    fi ;;
  language)
    case "${2:-}" in id|en) set_config LANGUAGE "$2" ;; *) err "language expects id or en"; exit 2 ;; esac ;;
  conflict-protection)
    case "${2:-}" in 0|1) set_config ENABLE_CONFLICT_PROTECTION "$2" && scan_module_conflicts ;; *) err "conflict-protection expects 0 or 1"; exit 2 ;; esac ;;
  conflicts-scan)
    scan_module_conflicts || exit 1
    echo "CONFLICT_COUNT=$(wc -l < "$MODULE_CONFLICTS" 2>/dev/null)"
    cat "$MODULE_CONFLICTS" 2>/dev/null || : ;;
  network-family)
    case "${2:-}" in ipv4|ipv6|dual) set_config NETWORK_IP_FAMILY "$2" ;; *) err "network-family expects ipv4, ipv6 or dual"; exit 2 ;; esac ;;
  wifi-throttle)
    case "${2:-status}" in
      1|on)
        set_config ENABLE_WIFI_SCAN_THROTTLE 1 || { err "Wi-Fi preference could not be saved"; exit 1; }
        apply_wifi_scan_throttle "${3:-unknown}"
        ;;
      0|off|restore)
        set_config ENABLE_WIFI_SCAN_THROTTLE 0 || { err "Wi-Fi preference could not be saved OFF"; exit 1; }
        if restore_wifi_scan_throttle; then
          echo 'WIFI_RESTORE_STATUS=complete_or_not_owned'
        else
          echo 'WIFI_RESTORE_STATUS=restore_pending'
          echo 'WIFI_RESTORE_DETAIL=Hanni retained its ownership journal; external changes were not overwritten.'
        fi
        exit 0
        ;;
      status)
        echo "ENABLE_WIFI_SCAN_THROTTLE=$ENABLE_WIFI_SCAN_THROTTLE"
        echo "WIFI_SCAN_THROTTLE_STATUS=$(wifi_throttle_status)"
        ;;
      *) err "wifi-throttle expects 1, 0, or status"; exit 2 ;;
    esac ;;
  refresh-unlock)
    case "${2:-status}" in
      status) hanni_display_refresh_status ;;
      on) hanni_display_refresh_apply ;;
      off|restore) hanni_display_refresh_disable ;;
      *) err "refresh-unlock expects status, on, or off"; exit 2 ;;
    esac ;;
  touch-power)
    case "${2:-status}" in
      status)
        touch_node=$(touch_runtime_node 2>/dev/null || :)
        echo "TOUCH_RUNTIME_SUPPORTED=$([ -n "$touch_node" ] && echo 1 || echo 0)"
        echo "TOUCH_RUNTIME_NODE=${touch_node:-unavailable}"
        echo "TOUCH_RUNTIME_NAME=$(touch_runtime_name)"
        echo "TOUCH_RUNTIME_STATE=$(touch_runtime_status)"
        echo "ENABLE_TOUCH_RUNTIME_ON=$ENABLE_TOUCH_RUNTIME_ON" ;;
      1)
        touch_node=$(touch_runtime_node 2>/dev/null || :)
        [ -n "$touch_node" ] || { err "No verified multitouch touchscreen Runtime-PM node is available; Touch Assist remains OFF."; exit 1; }
        touch_apply_rc=0
        touch_runtime_enable_manual || touch_apply_rc=$?
        [ "$touch_apply_rc" -eq 0 ] || { err "Touch Runtime-PM could not be enabled safely; check the journal and service log."; exit 1; }
        echo "TOUCH_RUNTIME_ENABLED=1"
        echo "TOUCH_RUNTIME_SUPPORTED=1"
        echo "TOUCH_RUNTIME_APPLIED=1"
        echo "TOUCH_RUNTIME_NODE=${touch_node:-unavailable}"
        echo "TOUCH_RUNTIME_NAME=$(touch_runtime_name)"
        echo "TOUCH_RUNTIME_STATE=$(touch_runtime_status)" ;;
      0|restore)
        set_config ENABLE_TOUCH_RUNTIME_ON 0 && touch_power_maintenance || exit 1
        echo "TOUCH_RUNTIME_ENABLED=0"
        touch_node=$(touch_runtime_node 2>/dev/null || :)
        echo "TOUCH_RUNTIME_SUPPORTED=$([ -n "$touch_node" ] && echo 1 || echo 0)"
        echo "TOUCH_RUNTIME_NODE=${touch_node:-unavailable}"
        echo "TOUCH_RUNTIME_NAME=$(touch_runtime_name)"
        echo "TOUCH_RUNTIME_STATE=$(touch_runtime_status)" ;;
      *) err "touch-power expects status, 1, or 0"; exit 2 ;;
    esac ;;
  responsiveness-report)
    hanni_responsiveness_report "${2:-}"
    ;;
  surfaceflinger-fps-snapshot)
    hanni_surfaceflinger_fps_snapshot
    ;;
  gaming-capability-audit)
    hanni_gaming_capability_audit
      hanni_go_status
    ;;
  frame-pacing|uc-touch)
    case "${2:-status}" in
      status) hanni_frame_pacing_quick_status ;;
      restore) hanni_frame_pacing_restore "${3:-}" ;;
      *) err "Per-game FPS apply is retired. Universal Game Auto Performance is the active policy; only legacy restore is available."; exit 2 ;;
    esac ;;
  notifications)
    case "${2:-}" in 0|1) set_config ENABLE_NOTIFICATIONS "$2" && echo "ENABLE_NOTIFICATIONS=$2" ;; *) err "notifications expects 0 or 1"; exit 2 ;; esac ;;
  notification-style)
    case "${2:-}" in cute) set_config NOTIFICATION_STYLE cute && echo "NOTIFICATION_STYLE=cute" ;; *) err "notification-style currently supports cute only"; exit 2 ;; esac ;;
  test-notification)
    load_config
    [ "$ENABLE_NOTIFICATIONS" = 1 ] || { echo "NOTIFICATION_TEST=skipped"; err "Notifikasi sedang OFF. Aktifkan sakelar notifikasi terlebih dahulu."; exit 1; }
    # The companion app owns the user-visible test notification. Shell only confirms
    # the module preference so the old shell + app double-post cannot happen.
    echo "NOTIFICATION_TEST=ready"
    echo "NOTIFICATION_TEST_DELIVERY=native_manager" ;;
  tcp-status) tcp_status_report ;;
  hannigo|hanni-go|kamigo)
    case "${2:-status}" in
      status) hanni_go_status; kamigo_status; kamigo_log ;;
      1|on)
        err "Native FPSGO sudah dihapus pada Build180. Gunakan Android Game Mode yang didukung game/ROM; governor CPU tetap mengikuti capability discovery dan safety guard."
        kamigo_status
        exit 1 ;;
      0|off)
        set_config ENABLE_KAMIGO_FPSGO 0 || exit 1
        echo "Hanni FPS Engine dinonaktifkan untuk boot berikutnya. Seal pada sesi saat ini dapat tetap ada sampai reboot/unseal." 
        kamigo_status ;;
      log) kamigo_log ;;
      unseal)
        kamigo_unseal ;;
      *) err "hanni-go expects status, on, off, log, or unseal"; exit 2 ;;
    esac ;;
  app-qos)
    case "${2:-}" in
      apply|on) app_qos_apply "${3:-}" "${4:-46}" ;;
      restore|off) app_qos_restore "${3:-ALL}" ;;
      *) err "app-qos expects apply PACKAGE [DSCP 0-63] or restore [PACKAGE|ALL]"; exit 2 ;;
    esac ;;
  app-isolate)
    case "${2:-}" in
      apply|on) app_isolate_block "${3:-}" ;;
      restore|off) app_isolate_restore "${3:-ALL}" ;;
      *) err "app-isolate expects apply PACKAGE or restore [PACKAGE|ALL]"; exit 2 ;;
    esac ;;
  network-auto)
    # Disabling restores through the network helper's own fresh conflict guard.
    case "${2:-}" in 0|1) ;; *) err "network-auto expects 0 or 1"; exit 2 ;; esac
    set_config ENABLE_NETWORK_AUTO_PROFILE "$2" && { [ "$2" = 1 ] || restore_game_network_override; }
    echo "AI_TCP_AUTO=$2" ;;
  network-preset)
    # Validate inputs before any restore/scan so bad selections return immediately.
    case "${2:-}" in balanced|game|streaming|download|custom|multitasking) ;; *) err "invalid network preset"; exit 2 ;; esac
    [ "${2:-}" != multitasking ] || set -- "${1:-}" balanced
    if [ "$2" = custom ]; then
      case "${3:-auto}" in auto) ;; ''|*[!A-Za-z0-9_.-]*) err "invalid TCP algorithm"; exit 2 ;; *) ;; esac
      buffer=$(network_auto_socket_buffer)
      case "$buffer" in *[!0-9]*|'') err "automatic socket-buffer selection failed"; exit 2 ;; esac
      if [ "${3:-auto}" != auto ] && ! tcp_algorithm_supported "${3:-auto}"; then
        err "TCP algorithm '${3:-auto}' is not available in the running kernel; choose one shown in the Manager list."
        exit 2
      fi
    fi
    restore_game_network_override >/dev/null 2>&1 || { err "TCP auto-restore conflict; new preset not applied and recovery journal retained."; exit 1; }
    if [ "$2" = custom ]; then
      set_config NETWORK_CUSTOM_CC "${3:-auto}" || exit 2
      set_config NETWORK_CUSTOM_BUFFER "$buffer" || exit 2
    fi
    set_config NETWORK_PRESET "$2" && set_config ENABLE_NETWORK_TWEAKS 1 && apply_network_profile ;;
  network-custom-apply)
    cc=${2:-auto}
    # Ignore legacy third-argument buffer values: Custom socket sizing is now
    # always selected from RAM by Hanni, regardless of which client calls this.
    buffer=$(network_auto_socket_buffer); buffer_policy=auto_mem_tier
    case "$cc" in auto) ;; ''|*[!A-Za-z0-9_.-]*) err "invalid TCP algorithm"; exit 2 ;; *) ;; esac
    case "$buffer" in *[!0-9]*|'') err "automatic socket-buffer selection failed"; exit 2 ;; esac
    [ "$buffer" -ge 262144 ] 2>/dev/null && [ "$buffer" -le 16777216 ] 2>/dev/null || { err "automatic socket buffer is outside the safe 262144–16777216 byte range"; exit 2; }
    if [ "$cc" != auto ] && ! tcp_algorithm_supported "$cc"; then err "TCP algorithm '$cc' is not supported by this kernel"; exit 2; fi
    restore_game_network_override >/dev/null 2>&1 || { err "TCP auto-restore conflict; custom profile not applied."; exit 1; }
    set_config NETWORK_CUSTOM_CC "$cc" && set_config NETWORK_CUSTOM_BUFFER "$buffer" && set_config NETWORK_PRESET custom && set_config ENABLE_NETWORK_TWEAKS 1 && { echo "TCP_CUSTOM_BUFFER_POLICY=$buffer_policy"; echo "TCP_CUSTOM_BUFFER_SELECTED=$buffer"; apply_network_profile; } ;;
  network-restore)
    # Restore helpers perform fresh network-domain checks; avoid a redundant pre-scan.
    restore_game_network_override >/dev/null 2>&1 || { err "TCP game override could not be restored; recovery journal retained."; exit 1; }
    if restore_network_profile; then
      set_config ENABLE_NETWORK_TWEAKS 0 || { err "TCP restore completed but the OFF preference could not be saved."; exit 1; }
    else
      exit 1
    fi ;;
  network-custom)
    case "${2:-auto}" in auto) ;; ''|*[!A-Za-z0-9_.-]*) err "invalid TCP algorithm"; exit 2 ;; *) ;; esac
    apply_tcp_algorithm "${2:-auto}" ;;
  dns)
    case "${2:-}" in
      auto) apply_private_dns opportunistic || exit 1; rm -f "$DNS_AUDIT_STATE" ;;
      off) apply_private_dns off || exit 1; rm -f "$DNS_AUDIT_STATE" ;;
      hostname)
        host=${3:-}
        apply_private_dns hostname "$host" || exit 1; rm -f "$DNS_AUDIT_STATE" ;;
      *) err "dns mode must be auto, off, or hostname HOST"; exit 2 ;;
    esac ;;
  dns-restore) restore_private_dns && rm -f "$DNS_AUDIT_STATE" ;;
  dns-state) private_dns_status ;;
  dns-status) private_dns_status ;;
  color)
    # Color mutation/recovery helpers own the display-domain guard; status is read-only.
    case "${2:-}" in
      hanni)
        color_scale=${3:-}
        apply_surfaceflinger_color "$color_scale" || exit $?
        set_config COLOR_SCALE "$color_scale" || { restore_display_color >/dev/null 2>&1 || :; echo "ERROR=Color apply could not be saved; rollback requested and any unverified recovery journal was retained."; exit 1; }
        echo "COLOR_SCALE_SAVED=$color_scale" ;;
      restore) restore_display_color ;;
      verify) verify_surfaceflinger_color ;;
      status)
        sf_color_status=inactive
        if [ -f "$SF_COLOR_BACKUP" ] && [ -f "$SF_COLOR_LAST" ]; then sf_color_status=command_accepted_unverified; fi
        if [ -f "$SF_COLOR_BACKUP" ] && [ ! -f "$SF_COLOR_LAST" ]; then sf_color_status=recovery_pending; fi
        echo "SURFACEFLINGER_COLOR_STATE=$sf_color_status"
        echo "SURFACEFLINGER_COLOR_BACKEND=$(color_support_text)"
        echo "SURFACEFLINGER_BACKUP=$(cat "$SF_COLOR_BACKUP" 2>/dev/null) LAST=$(cat "$SF_COLOR_LAST" 2>/dev/null)" ;;
      *) err "use color hanni 1.0..2.0, color verify, color status, or color restore"; exit 2 ;;
    esac ;;
  apps-list)
    list_mode=${2:-user}
    case "$list_mode" in user) pm list packages -3 2>/dev/null ;; all) pm list packages 2>/dev/null ;; *) err "apps-list expects user or all"; exit 2 ;; esac \
      | sed -n 's/^package://p' | grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$' | LC_ALL=C sort -u \
      | while IFS= read -r pkg; do
          [ -n "$pkg" ] || continue
          label=$pkg
          apk=$(pm path "$pkg" 2>/dev/null | sed -n '1s/^package://p')
          if command -v aapt >/dev/null 2>&1 && [ -n "$apk" ]; then
            found=$(aapt dump badging "$apk" 2>/dev/null | sed -n "s/^application-label:'\(.*\)'$/\1/p" | head -n 1)
            [ -n "$found" ] && label=$found
          fi
          label=$(printf '%s' "$label" | tr '\t\r\n' '   ' | cut -c1-100)
          printf 'APP|%s|%s\n' "$pkg" "$label"
        done ;;
  game-packages)
    set_config GAME_PACKAGES "${2:-}" || { err "enter package IDs separated by commas, no spaces"; exit 2; }
    echo "Saved game package list. Game Auto checks foreground apps every 2 seconds while enabled; ActivityManager is checked first and slower dumpsys sources are fallback-only." ;;
  game-auto-detect-all)
    case "${2:-}" in 0|1) ;; *) err "game-auto-detect-all expects 0 or 1"; exit 2 ;; esac
    set_config GAME_AUTO_DETECT_ALL "$2" && echo "GAME_AUTO_DETECT_ALL=$2" ;;
  hanni-go-android-mode)
    case "${2:-}" in 0|1) ;; *) err "hanni-go-android-mode expects 0 or 1"; exit 2 ;; esac
    if [ "$2" = 0 ]; then
      set_config ENABLE_HANNI_GO_ANDROID_MODE 0 || exit 1
      hanni_go_game_mode_restore android-mode-disabled || { err "Android Game Mode restore pending; journal retained."; exit 1; }
    else
      set_config ENABLE_HANNI_GO_ANDROID_MODE 1 || exit 1
    fi
    hanni_go_status ;;
  game-auto)
    case "${2:-}" in 0|1) ;; *) err "game-auto expects 0 or 1"; exit 2 ;; esac
    load_config
    if [ "$2" = 1 ] && [ -z "$GAME_PACKAGES" ] && [ "$GAME_AUTO_DETECT_ALL" != 1 ]; then err "enable universal game detection or add a manual game package"; exit 2; fi
    set_config ENABLE_GAME_AUTO_PROFILE "$2" || exit 2
    if [ "$2" = 0 ]; then
      hanni_go_game_mode_restore game-auto-disabled || { err "Android Game Mode restore pending; journal retained."; exit 1; }
      restore_game_override && apply_selected_profile || exit 1
    else
      echo "Game auto-profile enabled; foreground detection checks every 2 seconds. ActivityManager is checked first; WindowManager/ActivityTaskManager are fallback-only. Battery/thermal safety remains active."
    fi ;;
  dscp)
    case "${2:-}" in
      on|apply) set_config ENABLE_DSCP 1 && apply_dscp_profile ;;
      off|restore) restore_dscp_profile ;;
      status) dscp_status_report ;;
      *) err "dscp expects on, off, or status"; exit 2 ;;
    esac ;;
  dscp-config)
    port=${2:-}; dscp=${3:-}; protocol=${4:-}
    case "$port" in ''|*[!0-9]*) err "DSCP port must be numeric"; exit 2 ;; esac
    [ "$port" -ge 1 ] 2>/dev/null && [ "$port" -le 65535 ] 2>/dev/null || { err "DSCP port must be 1–65535"; exit 2; }
    case "$dscp" in ''|*[!0-9]*) err "DSCP value must be numeric"; exit 2 ;; esac
    [ "$dscp" -ge 0 ] 2>/dev/null && [ "$dscp" -le 63 ] 2>/dev/null || { err "DSCP value must be 0–63"; exit 2; }
    case "$protocol" in tcp|udp|both) ;; *) err "DSCP protocol must be tcp, udp, or both"; exit 2 ;; esac
    set_config DSCP_PORT "$port" && set_config DSCP_VALUE "$dscp" && set_config DSCP_PROTOCOL "$protocol" || { err "DSCP configuration could not be saved"; exit 1; }
    load_config
    if [ "$ENABLE_DSCP" = 1 ]; then apply_dscp_profile || exit $?; else echo "DSCP_CONFIG_SAVED=1"; fi
    echo "DSCP_PORT=$DSCP_PORT"; echo "DSCP_VALUE=$DSCP_VALUE"; echo "DSCP_PROTOCOL=$DSCP_PROTOCOL" ;;
  tc-status)
    tc_status "${2:-}"; tc_rc=$?
    echo "TC_JOURNAL_PRESENT=$([ -s "$TC_STATE" ] && echo 1 || echo 0)"
    echo "ENABLE_TC_SHAPING=$ENABLE_TC_SHAPING"
    [ "$tc_rc" -eq 0 ] || exit "$tc_rc" ;;
  tc-apply)
    tc_iface=${2:-}; tc_rate=${3:-$TC_RATE}
    case "$tc_iface" in ''|*[!A-Za-z0-9_.:-]*) err "Traffic interface is invalid; run audit first"; exit 2 ;; esac
    case "$tc_rate" in ''|*[!0-9]*) err "Traffic rate must be an integer"; exit 2 ;; esac
    [ "$tc_rate" -ge 2 ] 2>/dev/null && [ "$tc_rate" -le 100 ] 2>/dev/null || { err "Traffic rate must be 2–100 Mbit/s"; exit 2; }
    apply_tc_shaping "$tc_iface" "$tc_rate" || exit $?
    if ! set_config TC_INTERFACE "$tc_iface" || ! set_config TC_RATE "$tc_rate" || ! set_config ENABLE_TC_SHAPING 1; then
      echo "ERROR=TC applied but its boot preference could not be saved; attempting restore"
      restore_tc_shaping >/dev/null 2>&1 || :
      exit 1
    fi
    echo "ENABLE_TC_SHAPING=1" ;;
  tc-restore) restore_tc_shaping ;;
  ping) network_ping_test "${2:-1.1.1.1}" "${3:-}" ;;
  cache-clean)
    case "${2:-2G}" in 1G|2G|3G|4G|5G|6G|7G|8G) cache_target=${2:-2G} ;; *) err "cache-clean target must be between 1G and 8G"; exit 2 ;; esac
    cache_clean "$cache_target" manual || exit $?
    ;;
  cache-auto)
    case "${2:-}" in 0|1) cache_auto_enabled=$2 ;; *) err "cache-auto expects 0 or 1"; exit 2 ;; esac
    cache_min=${3:-$CACHE_AUTO_MIN_FREE_GB}
    cache_target=${4:-$CACHE_AUTO_TARGET_FREE_GB}
    case "$cache_min" in 1|2|3|4|5|6|7) ;; *) err "cache-auto min-free threshold must be 1–7 GB"; exit 2 ;; esac
    case "$cache_target" in 2|3|4|5|6|7|8) ;; *) err "cache-auto target must be 2–8 GB"; exit 2 ;; esac
    [ "$cache_target" -gt "$cache_min" ] 2>/dev/null || { err "cache-auto target must be greater than min-free threshold"; exit 2; }
    set_config_pair CACHE_AUTO_MIN_FREE_GB "$cache_min" CACHE_AUTO_TARGET_FREE_GB "$cache_target" || { err "cache-auto thresholds could not be saved"; exit 1; }
    set_config ENABLE_AUTO_CACHE_CLEAN "$cache_auto_enabled" || exit 1
    echo "ENABLE_AUTO_CACHE_CLEAN=$cache_auto_enabled"
    echo "CACHE_AUTO_MIN_FREE_GB=$cache_min"
    echo "CACHE_AUTO_TARGET_FREE_GB=$cache_target"
    load_config
    echo "CACHE_AUTO_POLICY=PackageManager_only_threshold=${cache_min}GB_target=${cache_target}GB_max_once_per_24h_no_app_data_deletion"
    ;;
  boot-guard)
    case "${2:-}" in
      1) set_config ENABLE_BOOT_GUARD 1 && echo "BOOT_GUARD=enabled; incomplete boots are logged as warnings; no automatic disable marker." ;;
      0) set_config ENABLE_BOOT_GUARD 0 && rm -f "$BOOT_GUARD_PENDING" && echo "BOOT_GUARD=disabled; pending marker cleared." ;;
      *) err "boot-guard expects 0 or 1"; exit 2 ;;
    esac ;;
  memory-touch-report) memory_touch_report ;;
  memory-controller)
    case "${2:-status}" in
      status) hanni_memory_controller_status ;;
      apply) hanni_memory_controller_apply; memory_rc=$?; hanni_memory_controller_status; exit "$memory_rc" ;;
      restore) hanni_memory_controller_restore; memory_rc=$?; hanni_memory_controller_status; exit "$memory_rc" ;;
      on) set_config ENABLE_MEMORY_CONTROLLER 1 || exit 1; hanni_memory_controller_apply; memory_rc=$?; hanni_memory_controller_status; exit "$memory_rc" ;;
      off) set_config ENABLE_MEMORY_CONTROLLER 0 || exit 1; hanni_memory_controller_restore; memory_rc=$?; hanni_memory_controller_status; exit "$memory_rc" ;;
      profile)
        case "${3:-}" in auto|performance|multitasking|stability|default) ;; *) err 'memory-controller profile expects auto, performance, multitasking, stability, or default'; exit 2 ;; esac
        set_config MEMORY_PROFILE "$3" || exit 1
        hanni_memory_controller_apply; memory_rc=$?; hanni_memory_controller_status; exit "$memory_rc" ;;
      *) err 'memory-controller expects status, apply, restore, on, off, or profile VALUE'; exit 2 ;;
    esac ;;
  memory-whitelist)
    case "${2:-status}" in
      status) hanni_memory_whitelist_status ;;
      save) [ "$#" -eq 3 ] || { err 'memory-whitelist save expects one comma-separated package list'; exit 2; }; hanni_memory_whitelist_save "$3" ;;
      on) set_config ENABLE_MEMORY_WHITELIST 1 || exit 1; hanni_memory_whitelist_tick || exit 1; hanni_memory_whitelist_status ;;
      off) set_config ENABLE_MEMORY_WHITELIST 0 || exit 1; hanni_memory_whitelist_restore || exit 1; hanni_memory_whitelist_status ;;
      restore) hanni_memory_whitelist_restore ;;
      *) err 'memory-whitelist expects status, save CSV, on, off, or restore'; exit 2 ;;
    esac ;;
  memory-trim)
    memory_trim_background ;;
  thermal-report) thermal_report ;;
  ai-explain|ai-local-llm)
    set_config ENABLE_HANNI_LOCAL_LLM 0 || { err "Local LLM retirement preference could not be saved"; exit 1; }
    echo "AI_LOCAL_LLM=retired"
    echo "NOTE=Hanni AI uses the offline HanniBomb diagnostic and allow-listed Manager controls."
    ;;
  core-status)
    core_live=0
    core_status_bin=$(hanni_core_binary 2>/dev/null || :)
    if [ -n "$core_status_bin" ] && [ -S "$DATA_DIR/core/core.sock" ]; then
      if "$core_status_bin" --request STATUS --state-dir "$DATA_DIR/core" >/dev/null 2>&1; then core_live=1; fi
    fi
    echo "ENABLE_UNIFIED_CORE=$ENABLE_UNIFIED_CORE"
    echo "UNIFIED_CORE_MODE=shadow"
    if [ -r "$DATA_DIR/core/core.status" ]; then
      if [ "$core_live" = 1 ]; then
        cat "$DATA_DIR/core/core.status"
      else
        sed 's/^CORE_STATUS=running$/CORE_STATUS=not_responding/' "$DATA_DIR/core/core.status"
        stored_core_status=$(sed -n 's/^CORE_STATUS=//p' "$DATA_DIR/core/core.status" 2>/dev/null | head -n 1)
        if [ "$stored_core_status" = running ]; then echo "CORE_DETAIL=Core socket did not answer; Shell Engine remains active"; fi
      fi
    else
      echo "CORE_STATUS=not_started"
    fi
    if [ "$core_live" = 1 ] && [ -r "$DATA_DIR/core/telemetry.kv" ]; then cat "$DATA_DIR/core/telemetry.kv"; else echo "HANNI_CORE_TELEMETRY=unavailable"; fi ;;
  report) health_report ;;
  log) tail -n 100 "$LOG" 2>/dev/null || echo "No HanniBomb log yet." ;;
  *) err "unknown action"; exit 2 ;;
esac
