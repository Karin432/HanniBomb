#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-workload-governor.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/common.sh" "$TMP/module/common.sh"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
cp "$ROOT/KernelSUModuleSource/integrations.sh" "$TMP/module/integrations.sh"
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$TMP/module/common.sh"
load_config
[ "$GOVERNOR_BALANCED" = schedutil ] || { echo 'FAIL: Balance+ default must remain schedutil'; exit 1; }
[ "$GOVERNOR_PERFORMANCE" = schedutil ] || { echo 'FAIL: sustained game/manual Performance default must use schedutil'; exit 1; }
[ "$GOVERNOR_WORKLOAD_BOOST" = performance ] || { echo 'FAIL: Balance+ must have an independent temporary workload boost governor'; exit 1; }
export HANNIBOMB_GOVERNOR_OPTIONS_CACHED=1
export HANNIBOMB_GOVERNOR_OPTIONS='schedutil performance conservative'
ENABLE_GOVERNOR_CONTROL=1
hanni_workload_governor_capable || { echo 'FAIL: distinct supported workload boost should be eligible'; exit 1; }
GOVERNOR_WORKLOAD_BOOST=schedutil
! hanni_workload_governor_capable || { echo 'FAIL: identical base/boost governor must stay in standby'; exit 1; }

python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
common=(root/'KernelSUModuleSource/common.sh').read_text()
api=(root/'KernelSUModuleSource/manager-api.sh').read_text()
ui=(root/'AndroidProject/app/src/main/assets/appui/index.html').read_text()
assert 'requested=$GOVERNOR_WORKLOAD_BOOST' in common
assert 'requested=$GOVERNOR_PERFORMANCE' in common
assert 'GOVERNOR_BALANCED "$balanced" GOVERNOR_WORKLOAD_BOOST "$performance"' in api
assert "value('HANNI_WORKLOAD_GOVERNOR_PERFORMANCE','performance')" in ui
assert 'tekanan workload disampling tiap 2 detik' in ui
assert 'sampel tekanan workload tiap 2 detik' in ui
assert 'samples workload pressure every 2 seconds' in ui
print('PASS: workload boost uses a separate governor; Game/Manual Performance remains independently configured')
PY
echo 'PASS: Balance+ has an independent, capability-gated temporary workload governor boost'
