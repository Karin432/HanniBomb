#!/system/bin/sh
# Persistent post-disable/post-removal notification queue bridge.
# This helper is copied into /data/adb/hannibomb before module removal and
# accepts only queue discard/poll/ACK operations; it has no tuning or shell passthrough.
set -u
if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HANNIBOMB_TEST_DATA_DIR:-}" ]; then
  DATA_DIR=$HANNIBOMB_TEST_DATA_DIR
else
  DATA_DIR=/data/adb/hannibomb
fi
QUEUE_DIR="$DATA_DIR/manager_notifications"
CONFIG_FILE="$DATA_DIR/config.conf"

[ -d "$DATA_DIR" ] && [ ! -L "$DATA_DIR" ] || { echo 'MANAGER_MODULE_PRESENT=0'; echo 'MANAGER_QUEUE_PENDING=0'; exit 0; }

fail() { printf 'ERROR=%s\n' "$*"; exit 2; }
valid_event_id() {
  case "$1" in event.*) ;; *) return 1 ;; esac
  case "$1" in *[!A-Za-z0-9_.-]*) return 1 ;; esac
  [ "${#1}" -le 96 ] && [ "${#1}" -ge 7 ]
}

is_notification_lifecycle_event() {
  [ -f "$1" ] && [ ! -L "$1" ] || return 1
  _inle_record=$(cat "$1" 2>/dev/null)
  case "$_inle_record" in
    *'|HanniBomb · Notifikasi|Notifikasi OFF~'*|*'|HanniBomb · Status|HanniBomb OFF~'*) return 0 ;;
  esac
  return 1
}

prune_disabled_queue() {
  [ -d "$QUEUE_DIR" ] && [ ! -L "$QUEUE_DIR" ] || return 0
  _pdq_removed=0
  for _pdq_file in "$QUEUE_DIR"/event.*; do
    case "$_pdq_file" in *.tmp) continue ;; esac
    [ -f "$_pdq_file" ] && [ ! -L "$_pdq_file" ] || continue
    if ! is_notification_lifecycle_event "$_pdq_file"; then
      rm -f "$_pdq_file" || fail 'Unable to suppress queued notification while disabled'
      _pdq_removed=$((_pdq_removed+1))
    fi
  done
  printf 'MANAGER_QUEUE_SUPPRESSED=%s\n' "$_pdq_removed"
}

discard_pending_queue() {
  [ -d "$QUEUE_DIR" ] && [ ! -L "$QUEUE_DIR" ] || { echo 'MANAGER_QUEUE_DISCARDED=0'; return 0; }
  discarded=0
  for event_file in "$QUEUE_DIR"/event.*; do
    case "$event_file" in *.tmp) continue ;; esac
    [ -f "$event_file" ] && [ ! -L "$event_file" ] || continue
    event_id=${event_file##*/}
    valid_event_id "$event_id" || continue
    # Retain the final OFF event from a module disable/removal. It is a single
    # important lifecycle result, not part of the stale feature-event backlog.
    if is_notification_lifecycle_event "$event_file"; then continue; fi
    rm -f "$event_file" || fail 'Unable to discard stale notification event'
    discarded=$((discarded+1))
  done
  printf 'MANAGER_QUEUE_DISCARDED=%s\n' "$discarded"
}

cmd=${1:-}
[ -n "$cmd" ] || fail 'Missing notification bridge action'
shift
case "$cmd" in
  manager-notification-discard)
    [ "$#" -eq 0 ] || fail 'discard takes no arguments'
    discard_pending_queue
    exit 0
    ;;
  manager-notification-poll)
    [ "$#" -eq 0 ] || fail 'poll takes no arguments'
    module_notifications=$(sed -n 's/^ENABLE_NOTIFICATIONS=//p' "$CONFIG_FILE" 2>/dev/null | tail -n 1)
    case "$module_notifications" in 0|1) ;; *) module_notifications=unknown ;; esac
    printf 'MODULE_NOTIFICATIONS=%s\n' "$module_notifications"
    if [ "$module_notifications" = 0 ]; then
      prune_disabled_queue
    fi
    if { [ -f /data/adb/modules/hannibomb/module.prop ] && [ ! -L /data/adb/modules/hannibomb/module.prop ]; } || { [ -f /data/adb/modules_update/hannibomb/module.prop ] && [ ! -L /data/adb/modules_update/hannibomb/module.prop ]; }; then
      echo 'MANAGER_MODULE_PRESENT=1'
    else
      echo 'MANAGER_MODULE_PRESENT=0'
    fi
    [ -d "$QUEUE_DIR" ] && [ ! -L "$QUEUE_DIR" ] || { echo 'MANAGER_QUEUE_PENDING=0'; exit 0; }
    now=$(date +%s 2>/dev/null)
    case "$now" in ''|*[!0-9]*) fail 'Unable to read current time' ;; esac
    for event_file in "$QUEUE_DIR"/event.*; do
      case "$event_file" in *.tmp) continue ;; esac
      [ -f "$event_file" ] && [ ! -L "$event_file" ] || continue
      event_record=$(cat "$event_file" 2>/dev/null)
      event_stamp=${event_record%%\|*}
      case "$event_stamp:$now" in *[!0-9:]*|:*) continue ;; esac
      if [ "$event_stamp" -gt 0 ] 2>/dev/null && [ "$now" -ge "$event_stamp" ] 2>/dev/null && [ $((now-event_stamp)) -gt 2592000 ] 2>/dev/null; then
        rm -f "$event_file" 2>/dev/null || fail 'Unable to expire stale notification'
      fi
    done
    pending=0; batch=0
    for event_file in "$QUEUE_DIR"/event.*; do
      case "$event_file" in *.tmp) continue ;; esac
      [ -f "$event_file" ] && [ ! -L "$event_file" ] && pending=$((pending+1))
    done
    printf 'MANAGER_QUEUE_PENDING=%s\n' "$pending"
    for event_file in "$QUEUE_DIR"/event.*; do
      case "$event_file" in *.tmp) continue ;; esac
      [ -f "$event_file" ] && [ ! -L "$event_file" ] || continue
      event_id=${event_file##*/}
      valid_event_id "$event_id" || continue
      event_record=$(cat "$event_file" 2>/dev/null)
      event_stamp=${event_record%%\|*}
      case "$event_stamp:$now" in *[!0-9:]*|:*) continue ;; esac
      [ "$event_stamp" -gt 0 ] 2>/dev/null && [ "$now" -ge "$event_stamp" ] 2>/dev/null || continue
      case "$event_record" in *'|'*'|'*)
        payload=${event_record#*\|}; event_title=${payload%%\|*}; payload=${payload#*\|}
        event_message=${payload%%\|*}; event_toast=0
        case "$payload" in *'|'*) event_toast=${payload##*\|} ;; esac
        case "$event_toast" in 0|1) ;; *) event_toast=0 ;; esac
        # Reject stale or forged Toast flags unless the event is one of the
        # exact four Hanni transition messages. All routine events stay silent.
        if [ "$event_toast" = 1 ]; then
          case "$event_title" in
            'HanniBomb · Game Mode') case "$event_message" in 'Game '*terdeteksi*'Hanni mengaktifkan Performance.') : ;; *) event_toast=0 ;; esac ;;
            'HanniBomb · Game selesai') case "$event_message" in 'Game '*selesai*'Hanni memulihkan profil.') : ;; *) event_toast=0 ;; esac ;;
            'HanniBomb · Performance') case "$event_message" in 'Mode Performance diaktifkan.'|'Mode Performance dinonaktifkan.') : ;; *) event_toast=0 ;; esac ;;
            *) event_toast=0 ;;
          esac
        fi
        event_title=$(printf '%s' "$event_title" | tr -d '\r\n\t' | cut -c1-64)
        event_message=$(printf '%s' "$event_message" | tr -d '\r\n\t' | cut -c1-180)
        [ -n "$event_title" ] && [ -n "$event_message" ] || continue
        printf 'MANAGER_EVENT_ID=%s\n' "$event_id"
        printf 'MANAGER_EVENT_TOAST=%s\n' "$event_toast"
        printf 'MANAGER_EVENT=%s|%s\n' "$event_title" "$event_message"
        batch=$((batch+1))
        [ "$batch" -lt 40 ] || break
        ;;
      esac
    done
    exit 0
    ;;
  manager-notification-ack)
    [ "$#" -eq 1 ] || fail 'ack expects one event ID'
    event_id=$1
    valid_event_id "$event_id" || fail 'Invalid notification event ID'
    [ -d "$QUEUE_DIR" ] && [ ! -L "$QUEUE_DIR" ] || { printf 'MANAGER_EVENT_ACK_ALREADY_REMOVED=%s\n' "$event_id"; exit 0; }
    queue_file="$QUEUE_DIR/$event_id"
    if [ ! -f "$queue_file" ] || [ -L "$queue_file" ]; then
      printf 'MANAGER_EVENT_ACK_ALREADY_REMOVED=%s\n' "$event_id"
      exit 0
    fi
    rm -f "$queue_file" || fail 'Unable to acknowledge notification event'
    [ ! -e "$queue_file" ] || fail 'Notification event still exists after ACK'
    printf 'MANAGER_EVENT_ACK=%s\n' "$event_id"
    exit 0
    ;;
  *) fail 'Only notification discard, poll, and ACK are available through the persistent bridge' ;;
esac
