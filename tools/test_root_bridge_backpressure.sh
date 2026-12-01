#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
EXEC="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniRootExecutor.java"
BRIDGE="$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNativeBridge.java"
UI="$ROOT/AndroidProject/app/src/main/assets/appui/index.html"
python3 - "$EXEC" "$BRIDGE" "$UI" <<'PY'
from pathlib import Path
import sys
executor, bridge, ui = (Path(p).read_text() for p in sys.argv[1:])
assert 'new ThreadPoolExecutor(' in executor and 'new ArrayBlockingQueue<>(QUEUE_CAPACITY)' in executor
assert 'WORKERS = 2' in executor and 'QUEUE_CAPACITY = 24' in executor
assert 'MAX_QUEUE_AGE_MS = 5_000L' in executor
assert 'SystemClock.elapsedRealtime() - queuedAt' in executor
assert 'request expired in queue' in executor
assert 'new ThreadPoolExecutor.AbortPolicy()' in executor
assert 'catch (RejectedExecutionException error)' in executor
assert 'RootBridge sedang sibuk' in executor
assert 'Executors.newCachedThreadPool' not in executor
assert 'HanniProcessCompat.waitFor(process, 32000L)' in executor and 'get(2, TimeUnit.SECONDS)' in executor
assert 'shellQuote(arg)' in executor
assert 'HanniRootExecutor.execute(args, result -> deliver(callbackId, result));' in bridge
assert 'RootResult' not in bridge
assert 'Structured root arguments are missing or too large.' in bridge
assert "Manager root request timeout'),45000)" in ui
print('PASS: UI-independent RootBridge is bounded, stale queued requests expire, and WebUI rollback timeout remains compatible')
PY
