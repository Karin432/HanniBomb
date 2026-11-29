#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SERVICE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationRelayService.java"
BRIDGE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNativeBridge.java"
STORE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationDeliveryStore.java"
UI="$ROOT/AndroidProject/app/src/main/assets/appui/index.html"
RB="$ROOT/KernelSUModuleSource/companion/root_bridge.sh"
fail(){ echo "FAIL: $*" >&2; exit 1; }
for f in "$SERVICE" "$BRIDGE" "$STORE"; do [ -s "$f" ] || fail "missing notification source $f"; done
grep -Fq 'HanniNotificationCenter.postEvent(this, event.title, event.message, event.id, event.toastEligible)' "$SERVICE" || fail 'service does not use shared notification center and event intent'
grep -Fq 'return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()' "$STORE" || fail 'delivery ledger write is missing'
grep -Fq '.commit();' "$STORE" || fail 'delivery claim is not durably committed'
grep -Fq 'HanniNotificationCenter.postEvent(' "$BRIDGE" || fail 'foreground bridge does not use shared notification center'
grep -Fq 'postModuleNotificationWithIntent' "$BRIDGE" || fail 'foreground bridge does not preserve event Toast intent'
grep -Fq 'MANAGER_EVENT_ACK_ALREADY_REMOVED=' "$RB" || fail 'ACK idempotent response missing'
grep -Fq 'MANAGER_EVENT_ACK=' "$RB" || fail 'ACK confirmation missing'
grep -Fq 'Temporary notification event cannot be acknowledged' "$RB" || fail 'ACK accepts in-progress .tmp event files'
[ "$(grep -Fc 'case "$event_file" in *.tmp) continue ;; esac' "$RB")" -ge 3 ] || fail 'poll/expiry/pending count does not exclude temporary event files'
grep -Fq "ackRes.code===0&&(ackText.includes('MANAGER_EVENT_ACK='+eventId)||ackText.includes('MANAGER_EVENT_ACK_ALREADY_REMOVED='+eventId))" "$UI" || fail 'WebUI does not require an explicit ACK confirmation'
grep -Fq 'POLL_IDLE_SECONDS = 8L' "$SERVICE" || fail 'idle adaptive polling missing'
grep -Fq 'POLL_ACTIVE_SECONDS = 2L' "$SERVICE" || fail 'active adaptive polling missing'
grep -Fq 'POLL_BLOCKED_SECONDS = 20L' "$SERVICE" || fail 'blocked adaptive polling missing'
! grep -Fq 'scheduleWithFixedDelay(this::pollQueueSafely' "$SERVICE" || fail 'fixed-rate poller still active'
grep -Fq 'HanniNotificationDeliveryStore.claimPosting(context, eventId)' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationCenter.java" || fail 'shared notification center has no atomic delivery claim'
grep -Fq 'HanniNotificationDeliveryStore.markPosted(context, eventId)' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationCenter.java" || fail 'shared notification center has no durable posted marker'
echo 'PASS: foreground/background notification posting shares atomic claim, durable ledger and ACK confirmation'
echo 'PASS: relay uses adaptive rather than fixed 5-second root polling'
