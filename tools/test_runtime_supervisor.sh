#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SUPERVISOR="$ROOT/KernelSUModuleSource/runtime-supervisor.sh"
SERVICE="$ROOT/KernelSUModuleSource/service.sh"
PACKAGER="$ROOT/tools/package_kernelsu_module.py"
TMP=${TMPDIR:-/tmp}/hb-runtime-supervisor-test-$$
MOD="$TMP/module"
DATA="$TMP/data"
mkdir -p "$MOD" "$DATA"
cleanup() {
  : > "$MOD/disable" 2>/dev/null || :
  if [ -n "${SUP_PID:-}" ]; then kill "$SUP_PID" 2>/dev/null || :; fi
  _wpid=$(cat "$DATA/watcher.pid" 2>/dev/null || :)
  case "$_wpid" in ''|*[!0-9]*) ;; *) kill "$_wpid" 2>/dev/null || : ;; esac
  sleep 0.2
  rm -rf "$TMP"
}
trap cleanup EXIT HUP INT TERM
cp "$SUPERVISOR" "$MOD/runtime-supervisor.sh"
cat > "$MOD/watcher.sh" <<'WATCHER'
#!/bin/sh
umask 077
printf '%s\n' "$$" > "$HANNIBOMB_DATA_DIR/watcher.pid"
trap 'rm -f "$HANNIBOMB_DATA_DIR/watcher.pid"; exit 0' HUP INT TERM
while [ ! -e "$HANNIBOMB_MODDIR/disable" ] && [ ! -e "$HANNIBOMB_MODDIR/remove" ]; do sleep 1; done
rm -f "$HANNIBOMB_DATA_DIR/watcher.pid"
WATCHER
chmod 755 "$MOD/watcher.sh" "$MOD/runtime-supervisor.sh"
HANNIBOMB_RUNTIME_TEST_MODE=1 \
HANNIBOMB_RUNTIME_TEST_DATA_DIR="$DATA" \
HANNIBOMB_RUNTIME_TEST_SHELL=/bin/sh \
HANNIBOMB_RUNTIME_TEST_POLL_SECONDS=1 \
HANNIBOMB_MODDIR="$MOD" \
HANNIBOMB_DATA_DIR="$DATA" \
/bin/sh "$MOD/runtime-supervisor.sh" &
SUP_PID=$!
wait_for_watcher() {
  _i=0
  while [ "$_i" -lt 40 ]; do
    _pid=$(cat "$DATA/watcher.pid" 2>/dev/null || :)
    case "$_pid" in ''|*[!0-9]*) ;; *)
      if kill -0 "$_pid" 2>/dev/null && [ -r "/proc/$_pid/cmdline" ]; then return 0; fi
      ;;
    esac
    sleep 0.2
    _i=$((_i + 1))
  done
  return 1
}
wait_for_watcher || { echo 'FAIL: supervisor did not start missing watcher' >&2; exit 1; }
first=$(cat "$DATA/watcher.pid")
kill "$first" 2>/dev/null || :
_i=0
while [ "$(cat "$DATA/watcher.pid" 2>/dev/null || :)" = "$first" ] && kill -0 "$first" 2>/dev/null && [ "$_i" -lt 30 ]; do sleep 0.2; _i=$((_i + 1)); done
wait_restarted_watcher() {
  _i=0
  while [ "$_i" -lt 50 ]; do
    _pid=$(cat "$DATA/watcher.pid" 2>/dev/null || :)
    case "$_pid" in ''|*[!0-9]*) ;; *)
      if [ "$_pid" != "$first" ] && kill -0 "$_pid" 2>/dev/null && [ -r "/proc/$_pid/cmdline" ]; then return 0; fi
      ;;
    esac
    sleep 0.2
    _i=$((_i + 1))
  done
  return 1
}
wait_restarted_watcher || { echo 'FAIL: supervisor did not restart terminated watcher' >&2; exit 1; }
second=$(cat "$DATA/watcher.pid")
[ "$first" != "$second" ] || { echo 'FAIL: watcher PID did not change after restart' >&2; exit 1; }
: > "$MOD/disable"
_i=0
while [ -f "$DATA/runtime-supervisor.pid" ] && [ "$_i" -lt 30 ]; do sleep 0.2; _i=$((_i + 1)); done
[ ! -f "$DATA/runtime-supervisor.pid" ] || { echo 'FAIL: supervisor ignored module disable marker' >&2; exit 1; }

sh -n "$SUPERVISOR"
python3 - "$SERVICE" "$PACKAGER" "$ROOT/KernelSUModuleSource/manager-api.sh" "$ROOT/KernelSUModuleSource/common.sh" "$SUPERVISOR" <<'PY'
from pathlib import Path
import sys
service, packager, api, common, supervisor = (Path(x).read_text() for x in sys.argv[1:])
assert 'service_launch_root_worker "$MODDIR/runtime-supervisor.sh"' in service
assert "tr '\\000' '\\n' 2>/dev/null < \"/proc/$_rsm_pid/cmdline\"" in supervisor
assert '"runtime-supervisor.sh"' in packager
assert 'echo "RUNTIME_SUPERVISOR=$runtime_supervisor"' in api
start = common.index('apply_selected_profile() {')
end = common.index('\napply() {', start)
body = common[start:end]
assert 'disabled_no_pending_journal' in body
assert '[ -s "$DATA_DIR/memory_controller.state" ]' in body
assert '[ -s "$DATA_DIR/memory_whitelist_applied.tsv" ]' in body
assert 'hanni_memory_controller_apply || memory_apply_rc=$?' in body
print('PASS: profile transitions skip only disabled Memory Controller without pending journals')
PY
printf '%s\n' 'PASS: detached root supervisor starts, identity-checks, restarts watcher and honors module disable/remove'
