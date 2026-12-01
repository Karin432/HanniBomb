#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NATIVE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager"
SERVICE="$NATIVE/HanniNotificationRelayService.java"
BRIDGE="$NATIVE/HanniNativeBridge.java"
FG="$NATIVE/HanniForegroundNotificationConsumer.java"
STORE="$NATIVE/HanniNotificationDeliveryStore.java"
CENTER="$NATIVE/HanniNotificationCenter.java"
UI="$ROOT/AndroidProject/app/src/main/assets/appui/index.html"
RB="$ROOT/KernelSUModuleSource/companion/root_bridge.sh"
fail(){ echo "FAIL: $*" >&2; exit 1; }
for f in "$SERVICE" "$BRIDGE" "$FG" "$STORE" "$CENTER"; do [ -s "$f" ] || fail "missing notification source $f"; done
grep -Fq 'HanniNotificationCenter.postEvent(this, event.title, event.message, event.id, event.toastEligible)' "$SERVICE" || fail 'background service bypasses shared notification center'
grep -Fq 'HanniNotificationDeliveryStore.claimPosting(context, eventId)' "$CENTER" || fail 'shared atomic delivery claim missing'
grep -Fq 'HanniNotificationDeliveryStore.markPosted(context, eventId)' "$CENTER" || fail 'shared durable delivery commit missing'
grep -Fq '.commit();' "$STORE" || fail 'delivery claim is not durably committed'
grep -Fq 'HanniNotificationCenter.postEvent(' "$BRIDGE" || fail 'legacy foreground bridge bypasses shared notification center'
grep -Fq 'postModuleNotificationWithIntent' "$BRIDGE" || fail 'legacy bridge does not preserve Toast intent'
grep -Fq 'manager-notification-poll' "$FG" || fail 'native foreground queue poll missing'
grep -Fq 'manager-notification-ack' "$FG" || fail 'native foreground ACK missing'
grep -Fq 'HanniNotificationCenter.postEvent(' "$FG" || fail 'native foreground events bypass shared notification center'
grep -Fq 'MANAGER_EVENT_ACK_ALREADY_REMOVED=' "$RB" || fail 'ACK idempotent response missing'
grep -Fq 'MANAGER_EVENT_ACK=' "$RB" || fail 'ACK confirmation missing'
grep -Fq 'Temporary notification event cannot be acknowledged' "$RB" || fail 'ACK accepts in-progress .tmp event files'
[ "$(grep -Fc 'case "$event_file" in *.tmp) continue ;; esac' "$RB")" -ge 3 ] || fail 'poll/expiry/pending count does not exclude temporary event files'
grep -Fq "ackRes.code===0&&(ackText.includes('MANAGER_EVENT_ACK='+eventId)||ackText.includes('MANAGER_EVENT_ACK_ALREADY_REMOVED='+eventId))" "$UI" || fail 'legacy UI does not require explicit ACK confirmation'
grep -Fq 'POLL_IDLE_SECONDS = 8L' "$SERVICE" || fail 'idle adaptive polling missing'
grep -Fq 'POLL_ACTIVE_SECONDS = 2L' "$SERVICE" || fail 'active adaptive polling missing'
grep -Fq 'POLL_BLOCKED_SECONDS = 20L' "$SERVICE" || fail 'blocked adaptive polling missing'
! grep -Fq 'scheduleWithFixedDelay(this::pollQueueSafely' "$SERVICE" || fail 'fixed-rate poller still active'
echo 'PASS: native foreground and durable background relay share one idempotent notification center and ACK contract'
