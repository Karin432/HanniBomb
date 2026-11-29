#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 - "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNativeBridge.java" "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" <<'PY'
from pathlib import Path
import sys
app=Path(sys.argv[1]).read_text()
ui=Path(sys.argv[2]).read_text()
assert 'new ThreadPoolExecutor(' in app and 'new ArrayBlockingQueue<>(ROOT_QUEUE_CAPACITY)' in app
assert 'ROOT_WORKERS = 2' in app and 'ROOT_QUEUE_CAPACITY = 24' in app
assert 'ROOT_MAX_QUEUE_AGE_MS = 5_000L' in app
assert 'Structured root arguments are missing or too large.' in app
assert 'SystemClock.elapsedRealtime() - queuedAt' in app
assert 'request expired in queue' in app
assert 'new ThreadPoolExecutor.AbortPolicy()' in app
assert 'catch (RejectedExecutionException e)' in app
assert 'RootBridge sedang sibuk' in app
assert 'Executors.newCachedThreadPool' not in app
assert 'submitMaintenanceRootTask' in app
assert 'waitFor(32, TimeUnit.SECONDS)' in app and 'get(2, TimeUnit.SECONDS)' in app
assert "Manager root request timeout'),45000)" in ui
print('PASS: RootBridge is bounded, stale queued requests expire, and WebUI timeout exceeds Java execution budget')
PY
