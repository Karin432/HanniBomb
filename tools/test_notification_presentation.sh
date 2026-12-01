#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NATIVE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager"
python3 - "$NATIVE/HanniNativeBridge.java" "$NATIVE/HanniNotificationRelayService.java" "$NATIVE/MainActivity.java" "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" "$NATIVE/HanniNotificationCenter.java" "$NATIVE/HanniForegroundNotificationConsumer.java" <<'PY'
from pathlib import Path
import sys
bridge, service, activity, html, center, foreground = map(lambda p: Path(p).read_text(), sys.argv[1:])
checks = {
    'quiet event channel and legacy channel cleanup': 'hannibomb_hb_status_v4' in center and 'deleteNotificationChannel(legacyId)' in center,
    'event channel default importance without sound/vibration': 'NotificationManager.IMPORTANCE_DEFAULT' in center and 'events.enableVibration(false)' in center and 'events.setSound(null, null)' in center,
    'single rolling event notification': 'EVENT_NOTIFICATION_ID = 42000' in center and 'setGroupSummary(true)' not in center,
    'background relay yields while Manager visible': 'MainActivity.isManagerForeground()' in service,
    'Activity foreground state and relay lifecycle remain': 'managerForeground = true' in activity and 'managerForeground = false' in activity and 'HanniNotificationRelayService.ensureBackgroundService(this)' in activity,
    'native foreground queue poll and ACK are present': 'manager-notification-poll' in foreground and 'manager-notification-ack' in foreground,
    'native queue shares notification presentation authority': 'HanniNotificationCenter.postEvent(' in foreground,
    'cold-start queue discard runs before foreground polling': 'manager-notification-discard' in foreground and 'sessionPrepared' in foreground,
    'foreground consumer starts and yields with Activity lifecycle': 'notificationConsumer.start();' in activity and 'notificationConsumer.stop();' in activity,
    'legacy UI remains as a rollback/reference mirror': 'prepareManagerNotificationSession()' in html and 'postModuleNotificationWithIntent' in bridge,
    'small HanniBomb notification icon retained': 'setSmallIcon(R.drawable.ic_stat_hb)' in center and 'setSmallIcon(R.drawable.ic_stat_hb)' in service,
}
for label, ok in checks.items(): print(('PASS' if ok else 'FAIL') + ': ' + label)
if not all(checks.values()): raise SystemExit(1)
PY
