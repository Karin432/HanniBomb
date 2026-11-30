#!/system/bin/sh
# HanniBomb Manager 1.2.3 permanent release line · Module API 211 — app-only structured asynchronous adapter.
# This adapter accepts only structured argv from the installed Manager app; it never accepts shell text.
set -u

MODDIR=
for candidate in /data/adb/modules/hannibomb /data/adb/modules_update/hannibomb; do
  if [ -r "$candidate/module.prop" ]; then MODDIR=$candidate; break; fi
done
[ -n "$MODDIR" ] || { echo 'ERROR=HanniBomb module not found'; exit 2; }
PROP="$MODDIR/module.prop"
MANAGER_API="$MODDIR/manager-api.sh"
fail() { printf 'ERROR=%s\n' "$*"; exit 2; }
valid_pkg() { printf '%s' "$1" | grep -Eq '^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+$'; }
valid_token() { case "$1" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; *) [ "${#1}" -le 64 ] ;; esac; }
valid_host() { case "$1" in ''|-*) return 1 ;; *[!A-Za-z0-9.:-]*) return 1 ;; *) [ "${#1}" -le 253 ] ;; esac; }
valid_packages_csv() {
  csv=$1
  [ -z "$csv" ] && return 0
  case "$csv" in *[!A-Za-z0-9_.,]*) return 1 ;; esac
  oldifs=$IFS; IFS=,
  for p in $csv; do valid_pkg "$p" || { IFS=$oldifs; return 1; }; done
  IFS=$oldifs
  return 0
}

[ -r "$PROP" ] && [ -r "$MANAGER_API" ] || fail 'HanniBomb Manager API is unavailable'
mod_id=$(sed -n 's/^id=//p' "$PROP" | head -n 1)
mod_ver=$(sed -n 's/^versionCode=//p' "$PROP" | head -n 1)
[ "$mod_id" = hannibomb ] || fail 'Unexpected module identity'
case "$mod_ver" in 180|181|182|183|184|185|186|187|188|189|190|191|192|193|194|195|196|197|198|199|200|201|202|203|204|205|206|207|208|209|210|211) ;; *) fail 'This Manager supports HanniBomb module API Build180 through Build211; unsupported module API version' ;; esac

cmd=${1:-}
[ -n "$cmd" ] || fail 'Missing action'
shift
argc=$#

case "$cmd" in
  manager-foreground)
    [ "$argc" -eq 1 ] || fail "manager-foreground expects 0 or 1"
    case "$1" in 0|1) ;; *) fail "Invalid foreground state" ;; esac ;;
  manager-toast-token)
    [ "$argc" -eq 0 ] || fail "$cmd takes no arguments" ;;
  manager-notification-discard)
    [ "$argc" -eq 0 ] || fail "$cmd takes no arguments" ;;
  manager-notification-ack)
    [ "$argc" -eq 1 ] || fail "$cmd expects one event ID"
    case "$1" in event.*) ;; *) fail 'Invalid notification event ID' ;; esac
    case "$1" in *.tmp) fail 'Temporary notification event cannot be acknowledged' ;; esac
    case "$1" in *[!A-Za-z0-9_.-]*) fail 'Invalid notification event ID' ;; esac
    [ "${#1}" -le 96 ] || fail 'Notification event ID too long' ;;
  status|history|report|log|thermal-report|memory-trim|responsiveness-report|surfaceflinger-fps-snapshot|gaming-capability-audit|test-notification|tcp-status|dns-status|dns-state|core-status|conflicts-scan|memory-touch-report|manager-notification-poll)
    [ "$argc" -eq 0 ] || fail "$cmd takes no arguments" ;;
  memory-controller)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'memory-controller expects action [profile]'
    case "$1" in status|apply|restore|on|off) [ "$argc" -eq 1 ] || fail 'Unexpected memory-controller argument' ;;
      profile) [ "$argc" -eq 2 ] || fail 'memory profile missing'; case "$2" in auto|performance|multitasking|stability|default) ;; *) fail 'Invalid memory profile' ;; esac ;;
      *) fail 'Invalid memory-controller action' ;; esac ;;
  memory-whitelist)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'memory-whitelist expects action [CSV]'
    case "$1" in status|on|off|restore) [ "$argc" -eq 1 ] || fail 'Unexpected whitelist argument' ;;
      save) [ "$argc" -eq 2 ] || fail 'Whitelist CSV missing'; valid_packages_csv "$2" || fail 'Invalid whitelist package list' ;;
      *) fail 'Invalid memory-whitelist action' ;; esac ;;
  profile)
    [ "$argc" -eq 1 ] || fail 'profile expects one value'
    case "$1" in balanced|multitasking|performance|battery) ;; *) fail 'Invalid profile' ;; esac ;;
  gaming-max|hybrid|network-restore|dns-restore|tc-restore)
    [ "$argc" -eq 0 ] || fail "$cmd takes no arguments" ;;
  adaptive|governor|gpu-adaptive|game-auto|game-auto-detect-all|hanni-go-android-mode|network-auto|conflict-protection|boot-guard|notifications)
    [ "$argc" -eq 1 ] || fail "$cmd expects one value"
    case "$1" in 0|1) ;; *) fail "Invalid value for $cmd" ;; esac ;;
  workload-governors)
    [ "$argc" -eq 2 ] || fail 'workload-governors expects two governor tokens'
    valid_token "$1" && valid_token "$2" || fail 'Invalid governor token' ;;
  profile-performance-governor|profile-multitasking-governor|network-custom)
    [ "$argc" -eq 1 ] || fail "$cmd expects one token"
    valid_token "$1" || fail 'Invalid token' ;;
  language)
    [ "$argc" -eq 1 ] || fail 'language expects id or en'
    case "$1" in id|en) ;; *) fail 'Invalid language' ;; esac ;;
  wifi-throttle)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'wifi-throttle expects operation [Android-state]'
    case "$1" in 0|1|on|off|restore|status) ;; *) fail 'Invalid Wi-Fi throttle operation' ;; esac
    if [ "$argc" -eq 2 ]; then case "$2" in enabled|disabled|unknown) ;; *) fail 'Invalid Android Wi-Fi state' ;; esac; fi ;;
  dscp)
    [ "$argc" -eq 1 ] || fail 'dscp expects one operation'
    case "$1" in on|apply|off|restore|status) ;; *) fail 'Invalid DSCP operation' ;; esac ;;
  dscp-config)
    [ "$argc" -eq 3 ] || fail 'dscp-config expects port value protocol'
    case "$1" in ''|*[!0-9]*) fail 'Invalid DSCP port' ;; esac
    [ "$1" -ge 1 ] 2>/dev/null && [ "$1" -le 65535 ] 2>/dev/null || fail 'DSCP port must be 1–65535'
    case "$2" in ''|*[!0-9]*) fail 'Invalid DSCP value' ;; esac
    [ "$2" -le 63 ] 2>/dev/null || fail 'DSCP value must be 0–63'
    case "$3" in tcp|udp|both) ;; *) fail 'Invalid DSCP protocol' ;; esac ;;
  network-family)
    [ "$argc" -eq 1 ] || fail 'network-family expects one value'
    case "$1" in ipv4|ipv6|dual) ;; *) fail 'Invalid IP family' ;; esac ;;
  network-preset)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'network-preset expects preset [algorithm]'
    case "$1" in balanced|game|streaming|download|custom|multitasking) ;; *) fail 'Invalid network preset' ;; esac
    if [ "$argc" -eq 2 ]; then valid_token "$2" || fail 'Invalid TCP algorithm'; fi ;;
  network-custom-apply)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'network-custom-apply expects algorithm [legacy-buffer]'
    valid_token "$1" || fail 'Invalid TCP algorithm'
    if [ "$argc" -eq 2 ]; then case "$2" in ''|*[!0-9]*) fail 'Invalid legacy buffer argument' ;; esac; fi ;;
  dns)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'dns expects auto, off, or hostname HOST'
    case "$1" in auto|off) [ "$argc" -eq 1 ] || fail 'Unexpected DNS argument' ;;
      hostname) [ "$argc" -eq 2 ] || fail 'DNS hostname missing'; valid_host "$2" || fail 'Invalid DNS hostname' ;;
      *) fail 'Invalid DNS mode' ;; esac ;;
  color)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'Invalid color arguments'
    case "$1" in status|restore|verify) [ "$argc" -eq 1 ] || fail 'Unexpected color argument' ;;
      hanni) [ "$argc" -eq 2 ] || fail 'Color scale missing'; case "$2" in 1.0|1.1|1.2|1.3|1.4|1.5|1.6|1.7|1.8|1.9|2.0) ;; *) fail 'Invalid color scale' ;; esac ;;
      *) fail 'Invalid color action' ;; esac ;;
  apps-list)
    [ "$argc" -eq 1 ] || fail 'apps-list expects user or all'
    case "$1" in user|all) ;; *) fail 'Invalid app list scope' ;; esac ;;
  game-packages)
    [ "$argc" -eq 1 ] || fail 'game-packages expects comma-separated package IDs'
    valid_packages_csv "$1" || fail 'Invalid game package list' ;;
  frame-pacing|uc-touch)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'frame-pacing supports status or legacy restore only'
    op=$1
    case "$op" in
      status) [ "$argc" -eq 1 ] || fail 'Unexpected frame-pacing status argument' ;;
      restore) [ "$argc" -eq 2 ] || fail 'frame-pacing restore expects a package slot'; [ -z "$2" ] || valid_pkg "$2" || fail 'Invalid restore package' ;;
      *) fail 'Per-game FPS apply is retired; universal Game Auto Performance is used' ;;
    esac ;;
  notifications)
    [ "$argc" -eq 1 ] && { [ "$1" = 0 ] || [ "$1" = 1 ]; } || fail 'notifications expects 0 or 1' ;;
  notification-style)
    [ "$argc" -eq 1 ] && [ "$1" = cute ] || fail 'Only cute notification style is supported' ;;
  hanni-go|hannigo|kamigo)
    [ "$argc" -eq 1 ] || fail 'Hanni FPSGO action expects status/off/unseal/log'
    case "$1" in status|off|unseal|log) ;; *) fail 'Native FPSGO is retired in Build180; only recovery/status is available' ;; esac ;;
  cache-clean)
    [ "$argc" -eq 1 ] || fail 'cache-clean expects target'
    case "$1" in 1G|2G|3G|4G|5G|6G|7G|8G) ;; *) fail 'Invalid cache target' ;; esac ;;
  cache-auto)
    [ "$argc" -eq 3 ] || fail 'cache-auto expects enabled minGB targetGB'
    case "$1" in 0|1) ;; *) fail 'Invalid cache flag' ;; esac
    case "$2" in 1|2|3|4|5|6|7) ;; *) fail 'Invalid cache minimum' ;; esac
    case "$3" in 2|3|4|5|6|7|8) ;; *) fail 'Invalid cache target' ;; esac
    [ "$3" -gt "$2" ] 2>/dev/null || fail 'Cache target must exceed minimum' ;;
  boot-guard)
    [ "$argc" -eq 1 ] && { [ "$1" = 0 ] || [ "$1" = 1 ]; } || fail 'boot-guard expects 0 or 1' ;;
  refresh-unlock)
    [ "$argc" -eq 1 ] || fail 'refresh-unlock expects one action'
    case "$1" in status|on|off|restore) ;; *) fail 'Invalid refresh-unlock action' ;; esac ;;
  touch-power)
    [ "$argc" -eq 1 ] || fail 'touch-power expects status, 0, or 1'
    case "$1" in status|0|1) ;; *) fail 'Invalid touch-power action' ;; esac ;;
  ping)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'ping expects host [family]'
    valid_host "$1" || fail 'Invalid ping target'
    if [ "$argc" -eq 2 ]; then case "$2" in ipv4|ipv6|dual) ;; *) fail 'Invalid ping IP family' ;; esac; fi ;;
  tc-status)
    [ "$argc" -le 1 ] || fail 'tc-status expects optional interface'
    if [ "$argc" -eq 1 ]; then case "$1" in ''|*[!A-Za-z0-9_.:-]*) fail 'Invalid interface' ;; esac; fi ;;
  tc-apply)
    [ "$argc" -eq 2 ] || fail 'tc-apply expects interface rateMbit'
    case "$1" in ''|*[!A-Za-z0-9_.:-]*) fail 'Invalid interface' ;; esac
    case "$2" in ''|*[!0-9]*) fail 'Invalid traffic rate' ;; esac
    [ "$2" -ge 2 ] 2>/dev/null && [ "$2" -le 100 ] 2>/dev/null || fail 'Traffic rate must be 2–100 Mbit/s' ;;
  app-qos)
    [ "$argc" -ge 2 ] && [ "$argc" -le 3 ] || fail 'app-qos expects apply|restore and package'
    case "$1" in apply|on) [ "$argc" -eq 3 ] && valid_pkg "$2" || fail 'Invalid app-qos package'; case "$3" in ''|*[!0-9]*) fail 'Invalid DSCP value' ;; esac; [ "$3" -le 63 ] 2>/dev/null || fail 'DSCP must be 0–63' ;;
      restore|off) [ "$argc" -le 2 ] || fail 'Unexpected app-qos argument'; [ "$argc" -eq 1 ] || [ "$2" = ALL ] || valid_pkg "$2" || fail 'Invalid restore package' ;;
      *) fail 'Invalid app-qos operation' ;; esac ;;
  app-isolate)
    [ "$argc" -ge 1 ] && [ "$argc" -le 2 ] || fail 'app-isolate expects apply|restore and package'
    case "$1" in apply|on) [ "$argc" -eq 2 ] && valid_pkg "$2" || fail 'Invalid isolate package' ;;
      restore|off) [ "$argc" -le 2 ] || fail 'Unexpected isolate argument'; [ "$argc" -eq 1 ] || [ "$2" = ALL ] || valid_pkg "$2" || fail 'Invalid restore package' ;;
      *) fail 'Invalid app-isolate operation' ;; esac ;;
  *) fail 'Action is not available through HanniBomb Manager' ;;
esac

# Disabled/removal-pending modules expose status and narrowly scoped app
# notification discard/poll/ACK operations. All tuning and state-changing actions
# remain blocked until the module is enabled again.
if [ -e "$MODDIR/disable" ] || [ -L "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ] || [ -L "$MODDIR/remove" ]; then
  case "$cmd" in
    status|manager-notification-poll|manager-notification-ack|manager-notification-discard|manager-toast-token) ;;
    *) fail 'HanniBomb module is disabled or pending removal; tuning action was not run' ;;
  esac
fi
if [ "$cmd" = manager-foreground ]; then
  DATA_DIR=/data/adb/hannibomb
  mkdir -p "$DATA_DIR" || fail 'Cannot access HanniBomb data directory'
  tmp="$DATA_DIR/manager_foreground.tmp.$$"
  printf '%s\n%s\n' "$1" "$(date +%s)" > "$tmp" || fail 'Cannot write foreground marker'
  chmod 0600 "$tmp" 2>/dev/null || :
  mv -f "$tmp" "$DATA_DIR/manager_foreground" || fail 'Cannot commit foreground marker'
  echo "MANAGER_FOREGROUND=$1"
  exit 0
fi
if [ "$cmd" = manager-toast-token ]; then
  DATA_DIR=/data/adb/hannibomb
  token_file="$DATA_DIR/manager_toast_bridge.token"
  [ -d "$DATA_DIR" ] && [ ! -L "$DATA_DIR" ] || fail 'HanniBomb data directory is unavailable'
  [ -f "$token_file" ] && [ ! -L "$token_file" ] || fail 'Background Toast token is not provisioned; restart the HanniBomb module service'
  token=$(cat "$token_file" 2>/dev/null)
  case "$token" in ''|*[!0-9a-f]*) fail 'Background Toast token is malformed' ;; esac
  [ "${#token}" -eq 64 ] || fail 'Background Toast token has an invalid length'
  printf 'HANNIBOMB_TOAST_TOKEN=%s\n' "$token"
  exit 0
fi
if [ "$cmd" = "manager-notification-discard" ]; then
  helper="$MODDIR/companion/manager_notification_bridge.sh"
  [ -r "$helper" ] || helper=/data/adb/hannibomb/manager_notification_bridge.sh
  [ -r "$helper" ] || fail 'Persistent notification queue helper is unavailable'
  exec /system/bin/sh "$helper" manager-notification-discard
fi
if [ "$cmd" = "manager-notification-poll" ]; then
  queue_dir=/data/adb/hannibomb/manager_notifications
  config_file=/data/adb/hannibomb/config.conf
  module_notifications=$(sed -n 's/^ENABLE_NOTIFICATIONS=//p' "$config_file" 2>/dev/null | tail -n 1)
  case "$module_notifications" in 0|1) ;; *) module_notifications=unknown ;; esac
  printf 'MODULE_NOTIFICATIONS=%s\n' "$module_notifications"
  [ -d "$queue_dir" ] && [ ! -L "$queue_dir" ] || { echo 'MANAGER_QUEUE_PENDING=0'; exit 0; }
  notification_lifecycle_allowed() {
    [ -f "$1" ] && [ ! -L "$1" ] || return 1
    _nla_record=$(cat "$1" 2>/dev/null)
    case "$_nla_record" in
      *'|HanniBomb · Notifikasi|Notifikasi OFF~'*|*'|HanniBomb · Status|HanniBomb OFF~'*) return 0 ;;
    esac
    return 1
  }
  if [ "$module_notifications" = 0 ]; then
    suppressed=0
    for event_file in "$queue_dir"/event.*; do
      case "$event_file" in *.tmp) continue ;; esac
      [ -f "$event_file" ] && [ ! -L "$event_file" ] || continue
      if ! notification_lifecycle_allowed "$event_file"; then
        rm -f "$event_file" || { echo 'ERROR=Unable to suppress queued notification while disabled'; exit 1; }
        suppressed=$((suppressed+1))
      fi
    done
    printf 'MANAGER_QUEUE_SUPPRESSED=%s\n' "$suppressed"
  fi
  now=$(date +%s 2>/dev/null)
  case "$now" in ''|*[!0-9]*) echo 'ERROR=Unable to read current time'; exit 1 ;; esac
  # Expire only records older than 30 days. Recent unacknowledged events are never
  # evicted; notify_event refuses new queue writes on overflow instead of silent loss.
  for event_file in "$queue_dir"/event.*; do
    case "$event_file" in *.tmp) continue ;; esac
    [ -f "$event_file" ] || continue
    event_record=$(cat "$event_file" 2>/dev/null)
    event_stamp=${event_record%%\|*}
    case "$event_stamp:$now" in *[!0-9:]*|:*) continue ;; esac
    if [ "$event_stamp" -gt 0 ] 2>/dev/null && [ "$now" -ge "$event_stamp" ] 2>/dev/null && [ $((now-event_stamp)) -gt 2592000 ] 2>/dev/null; then
      rm -f "$event_file" 2>/dev/null || { echo 'ERROR=Unable to expire stale notification'; exit 1; }
    fi
  done
  pending=0; batch=0
  for event_file in "$queue_dir"/event.*; do
    case "$event_file" in *.tmp) continue ;; esac
    [ -f "$event_file" ] && [ ! -L "$event_file" ] || continue
    if [ "$module_notifications" = 0 ] && ! notification_lifecycle_allowed "$event_file"; then continue; fi
    pending=$((pending+1))
  done
  printf 'MANAGER_QUEUE_PENDING=%s\n' "$pending"
  for event_file in "$queue_dir"/event.*; do
    case "$event_file" in *.tmp) continue ;; esac
    [ -f "$event_file" ] && [ ! -L "$event_file" ] || continue
    if [ "$module_notifications" = 0 ] && ! notification_lifecycle_allowed "$event_file"; then continue; fi
    event_id=${event_file##*/}
    event_record=$(cat "$event_file" 2>/dev/null)
    event_stamp=${event_record%%\|*}
    case "$event_stamp:$now" in *[!0-9:]*|:*) continue ;; esac
    # Future timestamps are ignored as malformed clock state.
    if [ "$event_stamp" -le 0 ] 2>/dev/null || [ "$now" -lt "$event_stamp" ] 2>/dev/null; then continue; fi
    case "$event_record" in *'|'*'|'*)
      payload=${event_record#*\|}; event_title=${payload%%\|*}; payload=${payload#*\|}
      event_message=${payload%%\|*}; event_toast=0
      case "$payload" in *'|'*) event_toast=${payload##*\|} ;; esac
      case "$event_toast" in 0|1) ;; *) event_toast=0 ;; esac
      # Sanitize persisted events again at delivery time to suppress any legacy
      # Toast intent outside the four explicitly allowed transitions.
      if [ "$event_toast" = 1 ]; then
        case "$event_title" in
          'HanniBomb · Game Mode') case "$event_message" in 'Game '*terdeteksi*'Hanni mengaktifkan Performance.') : ;; *) event_toast=0 ;; esac ;;
          'HanniBomb · Game selesai') case "$event_message" in 'Game '*selesai*'Hanni memulihkan profil.') : ;; *) event_toast=0 ;; esac ;;
          'HanniBomb · Performance') case "$event_message" in 'Mode Performance diaktifkan.'|'Mode Performance dinonaktifkan.') : ;; *) event_toast=0 ;; esac ;;
          *) event_toast=0 ;;
        esac
      fi
      printf 'MANAGER_EVENT_ID=%s\n' "$event_id"
      printf 'MANAGER_EVENT_TOAST=%s\n' "$event_toast"
      printf 'MANAGER_EVENT=%s|%s\n' "$event_title" "$event_message"
      batch=$((batch+1))
      [ "$batch" -lt 40 ] || break
      ;;
    esac
  done
  exit 0
fi

if [ "$cmd" = "manager-notification-ack" ]; then
  queue_file="/data/adb/hannibomb/manager_notifications/$1"
  if [ ! -f "$queue_file" ]; then echo "MANAGER_EVENT_ACK_ALREADY_REMOVED=$1"; exit 0; fi
  rm -f "$queue_file" || fail 'Unable to acknowledge notification event'
  [ ! -e "$queue_file" ] || fail 'Notification event still exists after ACK'
  echo "MANAGER_EVENT_ACK=$1"
  exit 0
fi

if [ "$cmd" = status ]; then
  /system/bin/sh "$MANAGER_API" status
  rc=$?
  root_uid=$(id -u 2>/dev/null)
  case "$root_uid" in ''|*[!0-9]*) root_uid=unknown ;; esac
  module_state=enabled
  [ ! -e "$MODDIR/disable" ] || module_state=disabled
  [ ! -e "$MODDIR/remove" ] || module_state=remove_pending
  printf 'ROOT_UID=%s\nROOT_STATUS=%s\nMODULE_PRESENT=1\nMODULE_STATE=%s\nMODULE_VERSION_CODE=%s\n' \
    "$root_uid" "$([ "$root_uid" = 0 ] && echo granted || echo denied)" "$module_state" "$mod_ver"
  exit "$rc"
fi
# A short Toast is appropriate for a user-initiated Manager change when the
# Activity becomes backgrounded before delivery. Reports/status queries and
# passive diagnostics do not carry this intent marker.
manager_read_only=0
case "$cmd" in
  history|report|log|thermal-report|responsiveness-report|gaming-capability-audit|tcp-status|dns-status|dns-state|core-status|memory-touch-report|apps-list|tc-status|ping)
    manager_read_only=1 ;;
  memory-controller|memory-whitelist|hanni-go|hannigo|kamigo|color|wifi-throttle|dscp|refresh-unlock|touch-power)
    case "$cmd:$1" in
      memory-controller:status|memory-whitelist:status|hanni-go:status|hannigo:status|kamigo:status|hanni-go:log|hannigo:log|kamigo:log|color:status|color:verify|wifi-throttle:status|dscp:status|refresh-unlock:status|touch-power:status)
        manager_read_only=1 ;;
    esac ;;
esac
if [ "$manager_read_only" = 0 ]; then
  HANNIBOMB_USER_ACTION=1
  export HANNIBOMB_USER_ACTION
else
  unset HANNIBOMB_USER_ACTION
fi
exec /system/bin/sh "$MANAGER_API" "$cmd" "$@"
