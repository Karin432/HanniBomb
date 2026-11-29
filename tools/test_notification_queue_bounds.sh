#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-notif-queue.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
log(){ printf '%s\n' "$*" >> "$TMP/log"; }
func=$(sed -n '/^manager_notification_queue_prune() {/,/^}/p' "$ROOT/KernelSUModuleSource/common.sh")
[ -n "$func" ] || { echo 'FAIL: queue prune function missing' >&2; exit 1; }
eval "$func"
fail(){ echo "FAIL: $*" >&2; exit 1; }
now=$(date +%s)
mkdir -p "$TMP/queue"
printf '%s|old|expired\n' "$((now-2592001))" > "$TMP/queue/event.expired"
printf '%s|new|keep\n' "$now" > "$TMP/queue/event.keep"
printf '%s|tmp|ignore\n' "$now" > "$TMP/queue/event.tmp.tmp"
manager_notification_queue_prune "$TMP/queue" "$now" || fail 'normal queue prune failed'
[ ! -e "$TMP/queue/event.expired" ] || fail 'expired event was not pruned'
[ -f "$TMP/queue/event.keep" ] || fail 'recent unacknowledged event was discarded'
[ -f "$TMP/queue/event.tmp.tmp" ] || fail 'temporary file should not be counted/pruned as an event'
echo 'PASS: queue prunes expired events and preserves recent unacknowledged records'

mkdir -p "$TMP/full"
i=1
while [ "$i" -le 1024 ]; do printf '%s|title|body\n' "$now" > "$TMP/full/event.$i"; i=$((i+1)); done
if manager_notification_queue_prune "$TMP/full" "$now"; then fail 'full queue should return explicit capacity error'; fi
count=0
for f in "$TMP/full"/event.*; do [ -f "$f" ] && count=$((count+1)); done
[ "$count" -eq 1024 ] || fail "full queue records changed unexpectedly: $count"
grep -q 'notification queue full' "$TMP/log" || fail 'queue capacity diagnostic missing'
echo 'PASS: full queue reports capacity without silently dropping pending events'
