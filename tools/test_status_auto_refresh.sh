#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
MAIN="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java"
HOST="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniComposeHost.kt"
APP="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniManagerApp.kt"
VM="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/ui/HanniManagerViewModel.kt"
python3 - "$MAIN" "$HOST" "$APP" "$VM" <<'PY'
from pathlib import Path
import sys
main, host, app, vm = (Path(p).read_text() for p in sys.argv[1:])
checks = {
    'launcher Activity hosts native Compose rather than WebView': 'ComposeView composeView = new ComposeView(this);' in main and 'WebView' not in main and 'HanniNativeBridge' not in main,
    'Activity resume still refreshes the foreground lease': 'updateForegroundLease(true);' in main,
    'Activity pause still releases the foreground lease': 'updateForegroundLease(false);' in main,
    'Compose host attaches the native Hanni manager': 'view.setContent { HanniManagerApp(activity) }' in host,
    'Compose lifecycle refreshes status when returning to foreground': 'Lifecycle.Event.ON_RESUME) vm.refresh()' in app,
    'initial composition requests a status snapshot': 'LaunchedEffect(Unit) { vm.refresh() }' in app,
    'ViewModel reads status through the repository': 'repository.execute(listOf("status"))' in vm,
    'successful mutating actions trigger status reconciliation': 'if (result.succeeded) refresh()' in vm,
}
for label, ok in checks.items(): print(('PASS' if ok else 'FAIL') + ': ' + label)
if not all(checks.values()): raise SystemExit(1)
PY
