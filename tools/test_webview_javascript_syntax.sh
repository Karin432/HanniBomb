#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
command -v node >/dev/null 2>&1 || { echo 'FAIL: Node.js is required for the WebView source syntax gate'; exit 1; }
TMP=$(mktemp "${TMPDIR:-/tmp}/hb-webview-js.XXXXXX.js")
trap 'rm -f "$TMP"' EXIT HUP INT TERM
python3 - "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" "$TMP" <<'PY'
from pathlib import Path
import re, sys
source=Path(sys.argv[1]).read_text()
matches=re.findall(r'<script(?:\s[^>]*)?>(.*?)</script\s*>',source,re.I|re.S)
if len(matches)!=1:
    raise SystemExit(f'FAIL: expected one inline WebView script, found {len(matches)}')
Path(sys.argv[2]).write_text(matches[0])
PY
node --check "$TMP"
cmp -s "$ROOT/AndroidProject/app/src/main/assets/appui/index.html" "$ROOT/KernelSUModuleSource/companion/appui/index.html"
echo 'PASS: inline WebView JavaScript parses and AndroidProject/module UI mirrors are identical'
