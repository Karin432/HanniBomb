#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UI="$ROOT/AndroidProject/app/src/main/assets/appui/index.html"
MIRROR="$ROOT/KernelSUModuleSource/companion/appui/index.html"
MAIN="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/MainActivity.java"
python3 - "$UI" "$MIRROR" "$MAIN" <<'PY'
from pathlib import Path
import sys
ui, mirror, main = (Path(p).read_text() for p in sys.argv[1:])
checks = {
    'status poll runs every fifteen seconds while visible': 'const STATUS_AUTO_REFRESH_MS=15000;' in ui and 'setInterval(()=>{\n    if(canAutoRefreshStatus())refreshStatus();' in ui,
    'status polling pauses during pending actions and input editing': "document.visibilityState!=='visible'||tcpApplyPending||pendingActionChannels.size>0" in ui and "active.tagName" in ui,
    'status refresh uses single-flight queue rather than overlapping root calls': 'if(statusRefreshInFlight){statusRefreshQueued=true;return;}' in ui,
    'automatic status refresh starts on Manager bootstrap': 'setDot(bridgeReady,null);startAutomaticStatusRefresh();' in ui,
    'Android Activity resume requests a direct latest-status refresh': 'requestLatestWebStatus(webView);' in main and 'window.hanniRefreshStatusNow();' in main,
    'WebView page completion also triggers a fresh status read': 'onPageFinished(WebView view, String url)' in main and 'requestLatestWebStatus(view);' in main,
    'immediate refresh cancels the scheduled timer and queues an urgent follow-up': 'window.hanniRefreshStatusNow=requestImmediateStatusRefresh;' in ui and 'statusRefreshQueuedImmediate=true;' in ui and 'statusRefreshQueuedImmediate?0:fallbackDelay' in ui,
    'successful actions request status refresh without the old 180 ms delay': 'if(opts.refreshDelay===undefined)requestImmediateStatusRefresh();' in ui,
    'dashboard uses lightweight read-only status path': 'HANNIBOMB_FAST_SENSORS=1 select_profile' in (Path(sys.argv[1]).parents[6] / 'KernelSUModuleSource/manager-api.sh').read_text(),
    'WebUI mirror is byte-identical': ui == mirror,
}
for label, ok in checks.items():
    print(('PASS' if ok else 'FAIL') + ': ' + label)
if not all(checks.values()): raise SystemExit(1)
PY
