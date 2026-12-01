#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP="$ROOT/AndroidProject/app/build.gradle"
ROOT_GRADLE="$ROOT/AndroidProject/build.gradle"
MAIN="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java"
UI="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniManagerApp.kt"
VM="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniManagerViewModel.kt"
EXEC="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniRootExecutor.java"
fail(){ echo "FAIL: $*" >&2; exit 1; }
grep -Fq "id 'org.jetbrains.kotlin.android' version '2.0.21' apply false" "$ROOT_GRADLE" || fail 'Kotlin Android plugin version missing'
grep -Fq "id 'org.jetbrains.kotlin.plugin.compose' version '2.0.21' apply false" "$ROOT_GRADLE" || fail 'Compose compiler plugin version missing'
grep -Fq "compose true" "$APP" || fail 'Compose build feature disabled'
grep -Fq "versionCode 122" "$APP" || fail 'Manager version code changed'
grep -Fq "versionName '1.2.3'" "$APP" || fail 'Manager display version changed'
grep -Fq 'extends ComponentActivity' "$MAIN" || fail 'Activity does not provide LifecycleOwner to ComposeView'
grep -Fq 'HanniComposeHost.attach(composeView, this);' "$MAIN" || fail 'native Compose host not attached'
grep -Fq 'game-auto' "$VM" || fail 'Game Auto command missing'
grep -Fq 'network-auto' "$VM" || fail 'Network Auto command missing'
grep -Fq 'memory-controller' "$UI" || fail 'Memory controller integration missing'
grep -Fq 'setMemoryController' "$VM" || fail 'Memory controller state/action missing'
grep -Fq 'setMemoryWhitelist' "$VM" || fail 'Memory whitelist state/action missing'
grep -Fqi 'no manual TCP selector' "$UI" || fail 'automatic TCP policy missing'
grep -Fq 'QUEUE_CAPACITY' "$EXEC" || fail 'bounded root command queue missing'
if grep -Eq 'su[[:space:]]+-c.*(input|shellCommand|userInput)' "$UI" "$VM"; then fail 'UI contains direct or user-composed shell execution'; fi
[ -s "$ROOT/AndroidProject/app/src/main/res/mipmap-nodpi/ic_launcher.png" ] || fail 'original HanniBomb launcher art missing'
[ -s "$ROOT/AndroidProject/app/src/main/res/drawable-nodpi/hanni_notification_photo.png" ] || fail 'original notification art missing'
[ -s "$ROOT/AndroidProject/app/src/main/res/drawable-nodpi/ic_stat_hb.png" ] || fail 'original status icon missing'
[ -s "$ROOT/AndroidProject/app/src/main/assets/appui/mascot-banner.webp" ] || fail 'original mascot banner missing'
echo 'PASS: native Compose build contract, 1.2.3/API 211 identity, safe RootBridge access, and original HanniBomb artwork'
