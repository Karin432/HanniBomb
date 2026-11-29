#!/system/bin/sh
# HanniBomb Manager status action entry.
# The Manager Action runner is one-shot and may provide no stdin; never use an
# interactive read/menu loop here. The default action is a bounded dashboard.
umask 077

MODDIR=${MODDIR:-${HANNIBOMB_MODDIR:-${0%/*}}}
case "$MODDIR" in
  ''|.) MODDIR=$(pwd 2>/dev/null) ;;
esac
if [ ! -f "$MODDIR/common.sh" ] && [ -n "${KSU_MODULE:-}" ] && [ -f "/data/adb/modules/$KSU_MODULE/common.sh" ]; then
  MODDIR="/data/adb/modules/$KSU_MODULE"
fi
if [ ! -f "$MODDIR/common.sh" ] && [ -f /data/adb/modules/hannibomb/common.sh ]; then
  MODDIR=/data/adb/modules/hannibomb
fi
export MODDIR HANNIBOMB_MODDIR="$MODDIR"

if [ ! -f "$MODDIR/common.sh" ]; then
  echo "HanniBomb Action: module files were not found at $MODDIR"
  echo "ACTION_STATUS=module_path_error"
  exit 1
fi

DATA_DIR=${HANNIBOMB_DATA_DIR:-/data/adb/hannibomb}
CONFIG="$DATA_DIR/config.conf"
mkdir -p "$DATA_DIR" 2>/dev/null
chmod 700 "$DATA_DIR" 2>/dev/null || :
[ -f "$CONFIG" ] || cp "$MODDIR/config.conf" "$CONFIG" 2>/dev/null
. "$MODDIR/common.sh"

hb_action_watcher_state() {
  hb_pid=$(cat "$DATA_DIR/watcher.pid" 2>/dev/null)
  case "$hb_pid" in ''|*[!0-9]*) echo stopped; return ;; esac
  if kill -0 "$hb_pid" 2>/dev/null; then
    hb_cmd=$(tr '\000' ' ' < "/proc/$hb_pid/cmdline" 2>/dev/null)
    case "$hb_cmd" in *"$MODDIR/watcher.sh"*) echo running ;; *) echo stale ;; esac
  else
    echo stopped
  fi
}

hb_action_dashboard() {
  load_config
  hb_core_live=0
  hb_core_status_file="$DATA_DIR/core/core.status"
  hb_core_snapshot=$(awk -F= '
    $1 == "CORE_STATUS" { status=$2 }
    $1 == "CORE_MODE" { mode=$2 }
    $1 == "CORE_UPDATED_UNIX" { updated=$2 }
    END { printf "%s\t%s\t%s\n", status, mode, updated }
  ' "$hb_core_status_file" 2>/dev/null)
  IFS="$(printf '\t')" read -r hb_core_status hb_core_mode hb_core_updated <<EOF
$hb_core_snapshot
EOF
  [ -n "$hb_core_status" ] || hb_core_status=not_started
  [ -n "$hb_core_mode" ] || hb_core_mode=shadow
  hb_now=$(date +%s 2>/dev/null)
  case "$hb_now:$hb_core_updated" in *[!0-9:]*) hb_now=0; hb_core_updated=0 ;; esac
  hb_core_age=$((hb_now - hb_core_updated))
  if [ "$hb_core_status" = running ] && [ "$hb_core_updated" -gt 0 ] 2>/dev/null &&
      [ "$hb_core_age" -ge 0 ] && [ "$hb_core_age" -le 90 ]; then
    hb_core_live=1
  elif [ "$hb_core_status" = running ]; then
    hb_core_status=not_responding
  fi
  HANNIBOMB_FAST_SENSORS=1 select_profile
  hb_uid=$(id -u 2>/dev/null); case "$hb_uid" in ''|*[!0-9]*) hb_uid=unknown ;; esac
  hb_api=$(getprop ro.build.version.sdk 2>/dev/null); [ -n "$hb_api" ] || hb_api=unknown
  hb_android=$(getprop ro.build.version.release 2>/dev/null); [ -n "$hb_android" ] || hb_android=unknown
  hb_kernel=$(uname -r 2>/dev/null); [ -n "$hb_kernel" ] || hb_kernel=unknown
  hb_cc=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null); [ -n "$hb_cc" ] || hb_cc=unknown
  hb_mem_total=$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null)
  hb_mem_avail=$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null)
  hb_failures=$(cat "$BOOT_GUARD_FAILURES" 2>/dev/null); [ -n "$hb_failures" ] || hb_failures=0
  hb_guard=$(cat "$BOOT_GUARD_STATUS" 2>/dev/null); [ -n "$hb_guard" ] || hb_guard=not_checked
  hb_version=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1); [ -n "$hb_version" ] || hb_version=1.2.3

  echo "Open HanniBomb Manager for all interactive controls and notifications."
  echo "╭──────────────────────────────────────╮"
  echo "│       HanniBomb · Manager    │"
  echo "╰──────────────────────────────────────╯"
  echo "ACTION_STATUS=ok"
  echo "VERSION=$hb_version"
  echo "ROOT_UID=$hb_uid"
  echo "KSU_CONTEXT=${KSU:-unknown}"
  echo "ANDROID=$hb_android (API $hb_api)"
  echo "KERNEL=$hb_kernel"
  echo "MODE=$MODE"
  echo "PROFILE=$PROFILE"
  echo "RECOMMENDED_PROFILE=$SELECTED_PROFILE"
  echo "AI_REASON=$AI_REASON"
  echo "WATCHER=$(hb_action_watcher_state)"
  echo "HANNI_AI_CORE_ENABLED=$ENABLE_HANNI_AI_CORE"
  echo "UNIFIED_CORE_ENABLED=$ENABLE_UNIFIED_CORE"
  echo "UNIFIED_CORE_MODE=$hb_core_mode"
  echo "UNIFIED_CORE_STATUS=$hb_core_status"
  if [ "$hb_core_live" = 1 ] && [ -r "$DATA_DIR/core/telemetry.kv" ]; then
    hb_core_values=$(awk -F= '
      $1=="CORE_RUNTIME" {runtime=substr($0,index($0,"=")+1)}
      $1=="CORE_LAST_EVENT" {event=substr($0,index($0,"=")+1)}
      $1=="CORE_RECOMMENDED_PROFILE" {recommendation=substr($0,index($0,"=")+1)}
      $1=="CORE_GUARD_ACTIVE" {guard=substr($0,index($0,"=")+1)}
      $1=="CORE_AI_STATE" {ai_state=substr($0,index($0,"=")+1)}
      $1=="CORE_AI_READINESS" {readiness=substr($0,index($0,"=")+1)}
      $1=="CORE_AI_RECOVERY_SAFE_SAMPLES" {recovery=substr($0,index($0,"=")+1)}
      $1=="CORE_AI_DATA_COVERAGE_PERCENT" {coverage=substr($0,index($0,"=")+1)}
      $1=="CORE_AI_RISK_SCORE" {risk=substr($0,index($0,"=")+1)}
      $1=="CORE_AI_SAFETY_VETO" {veto=substr($0,index($0,"=")+1)}
      $1=="CORE_DECISION_REASON" {decision=substr($0,index($0,"=")+1)}
      END {print "RUNTIME=" runtime; print "EVENT=" event; print "RECOMMENDATION=" recommendation; print "GUARD=" guard; print "AI_STATE=" ai_state; print "READINESS=" readiness; print "RECOVERY=" recovery; print "COVERAGE=" coverage; print "RISK=" risk; print "VETO=" veto; print "DECISION=" decision}
    ' "$DATA_DIR/core/telemetry.kv" 2>/dev/null)
    while IFS= read -r hb_core_line; do
      case "$hb_core_line" in
        RUNTIME=*) hb_core_runtime=${hb_core_line#*=} ;;
        EVENT=*) hb_core_event=${hb_core_line#*=} ;;
        RECOMMENDATION=*) hb_core_recommendation=${hb_core_line#*=} ;;
        GUARD=*) hb_core_guard=${hb_core_line#*=} ;;
        AI_STATE=*) hb_core_ai_state=${hb_core_line#*=} ;;
        READINESS=*) hb_core_ai_readiness=${hb_core_line#*=} ;;
        RECOVERY=*) hb_core_ai_recovery=${hb_core_line#*=} ;;
        COVERAGE=*) hb_core_coverage=${hb_core_line#*=} ;;
        RISK=*) hb_core_risk=${hb_core_line#*=} ;;
        VETO=*) hb_core_veto=${hb_core_line#*=} ;;
        DECISION=*) hb_core_decision=${hb_core_line#*=} ;;
      esac
    done <<EOF
$hb_core_values
EOF
    echo "UNIFIED_CORE_RUNTIME=${hb_core_runtime:-unknown}"
    echo "UNIFIED_CORE_LAST_EVENT=${hb_core_event:-unknown}"
    echo "UNIFIED_CORE_RECOMMENDATION=${hb_core_recommendation:-unknown}"
    echo "UNIFIED_CORE_GUARD=${hb_core_guard:-unknown}"
    echo "UNIFIED_CORE_AI_STATE=${hb_core_ai_state:-unknown}"
    echo "UNIFIED_CORE_AI_READINESS=${hb_core_ai_readiness:-unknown}"
    echo "UNIFIED_CORE_AI_RECOVERY_SAMPLES=${hb_core_ai_recovery:-unknown}"
    echo "UNIFIED_CORE_AI_DATA_COVERAGE=${hb_core_coverage:-unknown}"
    echo "UNIFIED_CORE_AI_RISK=${hb_core_risk:-unknown}"
    echo "UNIFIED_CORE_AI_SAFETY_VETO=${hb_core_veto:-unknown}"
    echo "UNIFIED_CORE_DECISION=${hb_core_decision:-unknown}"
  else
    echo "UNIFIED_CORE_RUNTIME=unavailable"
    echo "UNIFIED_CORE_LAST_EVENT=unknown"
    echo "UNIFIED_CORE_RECOMMENDATION=unknown"
    echo "UNIFIED_CORE_GUARD=unknown"
    echo "UNIFIED_CORE_DECISION=Core not responding; Shell Engine remains active"
  fi
  echo "BOOT_GUARD=$ENABLE_BOOT_GUARD failures=$hb_failures state=$hb_guard"
  echo "CPU_GOVERNOR_CONTROL=$ENABLE_GOVERNOR_CONTROL"
  echo "NETWORK_TCP=$ENABLE_NETWORK_TWEAKS preset=$NETWORK_PRESET current_cc=$hb_cc"
  echo "GAME_AUTO_PROFILE=$ENABLE_GAME_AUTO_PROFILE packages=${GAME_PACKAGES:-none}"
  echo "FPS_ENGINE=native_removed"
  echo "FPS_ENGINE_LEGACY_RECOVERY=available"
  echo "MEMORY_TOTAL_KB=${hb_mem_total:-unknown} available_kB=${hb_mem_avail:-unknown}"
  echo "LOG=$LOG"
  if [ -f "$MODDIR/disable" ]; then
    echo "MODULE_STATE=disabled_marker_present"
  else
    echo "MODULE_STATE=enabled"
  fi
  echo
  echo "Action completed without changing CPU/GPU clocks, LMKD, app processes, TCP, or thermal policy."
  echo "Use the installed HanniBomb Manager app for all interactive controls, profile selection, feature state, and notifications. The KernelSU Action entry is read-only."
  echo "ACTION_EXIT=0"
}

case "${1:-status}" in
  status|dashboard|'')
    hb_action_dashboard
    exit 0
    ;;
  report)
    health_report
    memory_touch_report
    exit $?
    ;;
  log)
    if [ -r "$LOG" ]; then tail -n 100 "$LOG"; else echo "No HanniBomb log is available yet."; fi
    exit 0
    ;;
  profile|hybrid)
    echo "All profile and tuning controls are available only in the HanniBomb Manager app."
    echo "ACTION_STATUS=manager_required"
    exit 2
    ;;
  frame-audit)
    hanni_frame_pacing_audit "${2:-}"
    ;;
  *)
    echo "HanniBomb Manager status action is non-interactive."
    echo "Read-only commands: status | report | log | frame-audit"
    exit 2
    ;;
esac
