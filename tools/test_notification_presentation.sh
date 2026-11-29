#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NATIVE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager"
python3 - "$NATIVE/HanniNativeBridge.java" "$NATIVE/HanniNotificationRelayService.java" "$NATIVE/MainActivity.java" "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" "$NATIVE/HanniNotificationCenter.java" <<'TESTPY'
from pathlib import Path
import sys
bridge, service, activity, html, center = map(lambda p: Path(p).read_text(), sys.argv[1:])
checks = {
    "new quiet channel id": 'hannibomb_hb_status_v4' in center,
    "previous event channels retired": 'hannibomb_hb_status_v3' in center and 'hannibomb_hb_status_v2' in center and 'deleteNotificationChannel(legacyId)' in center,
    "event channel visible at DEFAULT importance": 'HanniBomb · Status bar", NotificationManager.IMPORTANCE_DEFAULT' in center,
    "legacy active event notifications retired": 'manager.getActiveNotifications()' in center and 'manager.cancel(active.getTag(), active.getId())' in center,
    "global/Android notification permission remains authoritative": 'manager.areNotificationsEnabled()' in center and 'POST_NOTIFICATIONS' in center,
    "single rolling notification avoids stacking": 'EVENT_NOTIFICATION_ID = 42000' in center and 'EVENT_NOTIFICATION_ID' in center and 'setGroupSummary(true)' not in center and 'EVENT_GROUP' not in center,
    "event notification silent": (
        'events.enableVibration(false)' in center
        and 'events.setSound(null, null)' in center
        and 'NotificationManager.IMPORTANCE_DEFAULT' in center
    ),
    "relay yields while Manager visible": 'MainActivity.isManagerForeground()' in service,
    "foreground state maintained by Activity": 'managerForeground = true' in activity and 'managerForeground = false' in activity,
    "all bottom floating toasts removed; feedback stays inline":
        '.toastarea{display:none!important}' in html and "const status=$('actionStatus')" in html and 'pendingToast' not in html,
    "no per-event queue toast": 'managerNotificationSnackShown' not in html and 'managerNotificationBlockedNoticeShown' not in html and 'managerNotificationDeliveryNoticeShown' not in html,
    "cold-start backlog discarded before poll": 'prepareManagerNotificationSession()' in html and html.index('prepareManagerNotificationSession()') < html.index("manager-notification-poll"),
    "small notification icon set on event and service": 'setSmallIcon(R.drawable.ic_stat_hb)' in center and 'setSmallIcon(R.drawable.ic_stat_hb)' in service,
    "background service explains operation over other apps": 'Relay tetap bekerja saat aplikasi lain dibuka' in service,
}
for label, ok in checks.items():
    print(('PASS' if ok else 'FAIL') + ': ' + label)
if not all(checks.values()):
    raise SystemExit(1)
TESTPY
