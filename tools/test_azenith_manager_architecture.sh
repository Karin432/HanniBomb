#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NATIVE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager"
CENTER="$NATIVE/HanniNotificationCenter.java"
BRIDGE="$NATIVE/HanniNativeBridge.java"
RELAY="$NATIVE/HanniNotificationRelayService.java"
UI="$ROOT/AndroidProject/app/src/main/assets/appui/index.html"
MIRROR="$ROOT/KernelSUModuleSource/companion/appui/index.html"
fail(){ echo "FAIL: $*" >&2; exit 1; }
for f in "$CENTER" "$BRIDGE" "$RELAY" "$UI" "$MIRROR"; do [ -s "$f" ] || fail "missing architecture file $f"; done
# One notification authority: foreground and background paths must use identical builder + ledger.
grep -Fq 'HanniNotificationCenter.postEvent(' "$BRIDGE" || fail 'foreground path bypasses notification center'
grep -Fq 'postModuleNotificationWithIntent' "$BRIDGE" || fail 'foreground bridge drops durable Toast intent'
grep -Fq 'HanniNotificationCenter.postEvent(this, event.title, event.message, event.id, event.toastEligible)' "$RELAY" || fail 'background path does not pass the event Toast intent'
grep -Fq 'HanniNotificationDeliveryStore.claimPosting(context, eventId)' "$CENTER" || fail 'shared idempotency claim missing'
grep -Fq 'HanniNotificationDeliveryStore.markPosted(context, eventId)' "$CENTER" || fail 'shared durable delivery commit missing'
grep -Fq 'manager.notify(EVENT_NOTIFICATION_ID, builder.build())' "$CENTER" || fail 'rolling notification slot missing'
grep -Fq 'setOnlyAlertOnce(true)' "$CENTER" || fail 'updates may repeatedly alert'
grep -Fq 'events.setSound(null, null)' "$CENTER" || fail 'event channel sound is not suppressed'
grep -Fq 'events.enableVibration(false)' "$CENTER" || fail 'event channel vibration is not suppressed'
grep -Fq 'postLifecycleEvent(context, enabled)' "$RELAY" || fail 'service lifecycle notification bypasses shared center'
grep -Fq 'boolean toastQueued = MAIN_HANDLER.post(() -> {' "$CENTER" || fail 'Toast is not delivered by the shared notification authority'
grep -Fq 'HanniNotificationDeliveryStore.releaseClaim(context, eventId);' "$CENTER" || fail 'Toast scheduling rejection is not retryable'
grep -Fq 'MANAGER_EVENT_TOAST=' "$ROOT/KernelSUModuleSource/companion/root_bridge.sh" || fail 'RootBridge omits per-event Toast intent metadata'
grep -Fq 'postModuleNotificationWithIntent' "$BRIDGE" || fail 'native bridge does not carry Toast intent'
# The relay adapts cadence instead of keeping a fixed high-frequency loop.
grep -Fq 'POLL_ACTIVE_SECONDS = 2L' "$RELAY" || fail 'active relay delivery is not accelerated'
grep -Fq 'POLL_IDLE_SECONDS = 8L' "$RELAY" || fail 'idle relay wakeup is not bounded'
grep -Fq 'POLL_BLOCKED_SECONDS = 20L' "$RELAY" || fail 'blocked relay is not backed off'
grep -Fq 'setInterval(pollManagerNotifications,2000)' "$UI" || fail 'foreground notification queue is not on 2s cadence'
cmp -s "$UI" "$MIRROR" || fail 'WebUI asset mirror differs'
# Preserve AZenith-inspired layering while keeping the existing WebView/Liquid Glass UI.
grep -Fq 'ThreadPoolExecutor' "$BRIDGE" || fail 'bounded root command executor missing'
grep -Fq 'ROOT_QUEUE_CAPACITY = 24' "$BRIDGE" || fail 'bounded RootBridge backpressure missing'
grep -Fq 'runtime-supervisor.sh' "$ROOT/KernelSUModuleSource/service.sh" || grep -Fq 'runtime-supervisor.sh' "$ROOT/KernelSUModuleSource/core-supervisor.sh" || fail 'watcher runtime supervisor linkage missing'
echo 'PASS: shared notification center, single rolling status slot, durable delivery claims and fast adaptive relay'
echo 'PASS: Liquid Glass WebUI mirror, bounded RootBridge and independent root runtime supervisor preserved'
