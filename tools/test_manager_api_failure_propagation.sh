#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
API="$ROOT/KernelSUModuleSource/manager-api.sh"
if ! grep -Eq 'apply\)[[:space:]]+hanni_memory_controller_apply;[[:space:]]+memory_rc=\$\?;[[:space:]]+hanni_memory_controller_status;[[:space:]]+exit[[:space:]]+\"\$memory_rc\"' "$API"; then
  echo "FAIL: memory-controller apply can mask an interrupted/failed apply result"
  exit 1
fi
echo "PASS: Manager API preserves Memory Controller apply/restore status and cancellation codes"
