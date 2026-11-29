#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 - "$ROOT" <<'PYTEST'
from pathlib import Path
import re, sys
root=Path(sys.argv[1])
sup=(root/'KernelSUModuleSource/core-supervisor.sh').read_text()
common=(root/'KernelSUModuleSource/common.sh').read_text()
# CoreNext is the default and selected runtime.
assert 'BIN="$NEXT_BIN"' in sup and 'CORE_SELECTED=next' in sup
assert 'EXPECTED_VERSION="hanni-core/0.4.0-next"' in sup
# No legacy executable command invocation; path identity checks are still permitted.
assert not re.search(r'"\$LEGACY_BIN"\s+--request|"\$LEGACY_BIN"\s+--version', sup)
assert '[ -f "$LEGACY_BIN" ] && chmod' not in sup
fn=sup[sup.index('stop_validated_orphan_core() {'):sup.index('\nprobe_core_socket() {')]
assert 'if [ "$orphan_bin" = "$LEGACY_BIN" ]' in fn
assert 'kill -TERM "$orphan_pid"' in fn and 'kill -KILL "$orphan_pid"' in fn
corefn=common[common.index('hanni_core_binary() {'):common.index('\n}\n',common.index('hanni_core_binary() {'))+3]
assert 'legacy|' in corefn and 'return 1' in corefn
assert '"$MODDIR/bin/hanni-core"' not in corefn
fallback=sup[sup.index('fallback_to_legacy_core() {'):sup.index('\nshutdown_requested && { write_status disabled_by_marker',sup.index('fallback_to_legacy_core() {'))]
assert 'fallback deliberately disabled' in fallback
assert not re.search(r'"\$LEGACY_BIN"\s+', fallback)
print('PASS: CoreNext-only runtime; legacy binary cannot be launched, queried, or selected as fallback')
PYTEST
