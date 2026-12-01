#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NATIVE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager"
UI="$NATIVE/ui/HanniManagerApp.kt"
VM="$NATIVE/ui/HanniManagerViewModel.kt"
EXEC="$NATIVE/HanniRootExecutor.java"
FG="$NATIVE/HanniForegroundNotificationConsumer.java"
CENTER="$NATIVE/HanniNotificationCenter.java"
BRIDGE="$NATIVE/HanniNativeBridge.java"
RELAY="$NATIVE/HanniNotificationRelayService.java"
fail(){ echo "FAIL: $*" >&2; exit 1; }
for f in "$CENTER" "$BRIDGE" "$RELAY" "$UI" "$VM" "$EXEC" "$FG"; do [ -s "$f" ] || fail "missing architecture file $f"; done
grep -Fq 'HanniNotificationCenter.postEvent(' "$BRIDGE" || fail 'foreground notification path bypasses shared center'
grep -Fq 'postModuleNotificationWithIntent' "$BRIDGE" || fail 'event Toast intent method missing'
grep -Fq 'HanniNotificationCenter.postEvent(this, event.title, event.message, event.id, event.toastEligible)' "$RELAY" || fail 'background relay bypasses shared notification center'
grep -Fq 'HanniNotificationDeliveryStore.claimPosting(context, eventId)' "$CENTER" || fail 'durable idempotency claim missing'
grep -Fq 'HanniNotificationDeliveryStore.markPosted(context, eventId)' "$CENTER" || fail 'durable delivery commit missing'
grep -Fq 'manager.notify(EVENT_NOTIFICATION_ID, builder.build())' "$CENTER" || fail 'rolling status notification slot missing'
grep -Fq 'boolean toastQueued = MAIN_HANDLER.post(() -> {' "$CENTER" || fail 'transition Toast is not gated by shared notification center'
grep -Fq 'POLL_ACTIVE_SECONDS = 2L' "$RELAY" || fail 'active relay cadence missing'
grep -Fq 'POLL_IDLE_SECONDS = 8L' "$RELAY" || fail 'idle relay cadence missing'
grep -Fq 'POLL_BLOCKED_SECONDS = 20L' "$RELAY" || fail 'blocked relay backoff missing'
# AZenith-inspired layer split and single root executor.
grep -Fq 'class HanniManagerViewModel' "$VM" || fail 'presentation ViewModel missing'
grep -Fq 'class HanniManagerRepository' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/data/HanniManagerRepository.kt" || fail 'repository layer missing'
grep -Fq 'class HanniRootExecutor' "$EXEC" || fail 'UI-independent root executor missing'
grep -Fq 'WORKERS = 2' "$EXEC" || fail 'RootBridge concurrency limit changed'
grep -Fq 'QUEUE_CAPACITY = 24' "$EXEC" || fail 'RootBridge backpressure missing'
grep -Fq 'MAX_QUEUE_AGE_MS = 5_000L' "$EXEC" || fail 'expired root queue guard missing'
grep -Fq 'HanniProcessCompat.waitFor(process, 32000L)' "$EXEC" || fail 'RootBridge timeout missing'
grep -Fq 'shellQuote(arg)' "$EXEC" || fail 'RootBridge argv quoting missing'
grep -Fq 'view.setContent { HanniManagerApp(activity) }' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniComposeHost.kt" || fail 'Compose host attachment missing'
grep -Fq 'manager-notification-poll' "$FG" || fail 'native foreground queue consumer missing'
grep -Fq 'manager-notification-ack' "$FG" || fail 'native event ACK path missing'
grep -Fq 'HanniNotificationCenter.postEvent(' "$FG" || fail 'foreground event delivery bypasses shared center'
grep -Fq 'notificationConsumer.start();' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java" || fail 'foreground consumer not started on resume'
grep -Fq 'notificationConsumer.stop();' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java" || fail 'foreground consumer not yielded on pause/destroy'
grep -Fq 'updateForegroundLease(true);' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java" || fail 'foreground lease is not activated on resume'
grep -Fq 'setBackgroundRelayEnabled(boolean enabled)' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java" || fail 'background relay preference is no longer user-controllable'
grep -Fq 'title = "Background notification relay"' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniManagerApp.kt" || fail 'native UI omitted background relay setting'
! grep -Fq 'SnackbarHost' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniManagerApp.kt" || fail 'bottom snackbar feedback is not allowed'
grep -Fq 'FeedbackCard(state)' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniManagerApp.kt" || fail 'persistent inline action feedback is missing'
grep -Fq 'updateForegroundLease(false);' "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java" || fail 'foreground lease is not released on pause'
grep -Fq 'watcher remains the only profile/tuning writer' "$ROOT/NATIVE_MANAGER_ARCHITECTURE.md" || fail 'single-writer policy is undocumented'
# Preserve HanniBomb visual identity and the legacy asset mirror as rollback material.
[ -s "$ROOT/AndroidProject/app/src/main/res/mipmap-nodpi/ic_launcher.png" ] || fail 'HanniBomb launcher icon missing'
[ -s "$ROOT/AndroidProject/app/src/main/res/drawable-nodpi/ic_stat_hb.png" ] || fail 'HanniBomb notification icon missing'
[ -s "$ROOT/AndroidProject/app/src/main/assets/appui/mascot-banner.webp" ] || fail 'HanniBomb mascot banner missing'
cmp -s "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" "$ROOT/KernelSUModuleSource/companion/appui/index.html" || fail 'legacy companion UI mirror differs'
grep -Fq "versionName '1.2.3'" "$ROOT/AndroidProject/app/build.gradle" || fail 'display version changed'
grep -Fq 'MODULE_API_CURRENT = 211' "$NATIVE/HanniModuleContract.java" || fail 'module API changed'
echo 'PASS: native Compose presentation, repository layer, shared bounded RootBridge executor, and API 211 contract'
echo 'PASS: notification center/relay, transition Toast gate, HanniBomb identity assets, and legacy rollback mirror preserved'
