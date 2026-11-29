#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 - "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationRelayService.java" "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" <<'PY'
from pathlib import Path
import sys
service=Path(sys.argv[1]).read_text()
ui=Path(sys.argv[2]).read_text()
setter=service.split('public static synchronized boolean setBackgroundServiceEnabled',1)[1].split('private static void postBackgroundSettingEvent',1)[0]
assert 'postBackgroundSettingEvent(context, true)' not in setter, 'success confirmation still sent before runtime confirmation'
assert 'postBackgroundSettingEvent(context, false)' in setter, 'user OFF confirmation missing'
assert 'PREF_CONFIRM_START' in service and 'getBoolean(PREF_CONFIRM_START, false)' in service, 'explicit one-shot success confirmation missing'
assert 'automatic restarts stay quiet' in service.lower(), 'boot/restart path may spam success notifications'
on_create=service.split('@Override public void onCreate()',1)[1].split('@Override public int onStartCommand',1)[0]
assert on_create.index('startForeground(') < on_create.index('setRuntimeState(this, "running")') < on_create.index('postBackgroundSettingEvent(this, true)'), 'success must follow successful startForeground'
assert 'setRuntimeState(this, "failed")' in on_create, 'foreground rejection is not recorded'
assert 'PREF_RUNTIME_STATE' in service and 'return "failed"' in service or '"failed".equals(runtimeState)' in service
assert "backgroundService==='failed'" in ui and "nativeRelayState==='failed'" in ui
assert "Permintaan layanan latar dikirim; menunggu konfirmasi Android" in ui, 'UI must show pending state until startForeground succeeds'
assert "toast(on?'Layanan latar HanniBomb diaktifkan" not in ui, 'UI contains premature FGS success toast'
assert 'if (!isBackgroundServiceEnabled(this))' in on_create, 'in-flight start after user OFF is not blocked'
assert 'Persisted \"running/starting\" may be stale' in service, 'stale persisted FGS state guard missing'
assert 'return \"failed\".equals(lastState) ? \"failed\" : \"not_running\";' in service, 'stale persisted running state must not be reported as live service'
print('PASS: FGS success notification follows successful startForeground; failures are exposed truthfully')
PY
