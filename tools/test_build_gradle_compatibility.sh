#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-gradle-gate-$$
mkdir -p "$TMP/bin" "$TMP/sdk"
cleanup(){ rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
cat > "$TMP/gradle" <<'MOCK'
#!/bin/sh
if [ "${1:-}" = --version ]; then
  printf 'Gradle %s\n' "$MOCK_GRADLE_VERSION"
  exit 0
fi
printf '%s\n' "$*" >> "$MOCK_GRADLE_CALLS"
exit 0
MOCK
chmod 0755 "$TMP/gradle"
export GRADLE_BIN="$TMP/gradle" ANDROID_HOME="$TMP/sdk" MOCK_GRADLE_CALLS="$TMP/calls.log"
export MOCK_GRADLE_VERSION=9.8.2
if sh "$ROOT/AndroidProject/build-debug.sh" >"$TMP/out.log" 2>&1; then
  echo "FAIL: unsupported Gradle 9.x was accepted"; exit 1
fi
[ ! -s "$MOCK_GRADLE_CALLS" ] || { echo "FAIL: rejected Gradle still ran assemble"; exit 1; }
export MOCK_GRADLE_VERSION=8.9.4
sh "$ROOT/AndroidProject/build-debug.sh" >"$TMP/out.log" 2>&1 || { cat "$TMP/out.log"; echo "FAIL: supported Gradle 8.9.x was rejected"; exit 1; }
grep -q ':app:assembleDebug' "$MOCK_GRADLE_CALLS" || { echo "FAIL: supported Gradle did not invoke assembleDebug"; exit 1; }
export MOCK_GRADLE_VERSION=8.10.2
: > "$MOCK_GRADLE_CALLS"
sh "$ROOT/AndroidProject/build-debug.sh" >"$TMP/out.log" 2>&1 || { cat "$TMP/out.log"; echo "FAIL: supported Gradle 8.10.x was rejected"; exit 1; }
grep -q ':app:assembleDebug' "$MOCK_GRADLE_CALLS" || { echo "FAIL: Gradle 8.10.x did not invoke assembleDebug"; exit 1; }
echo "PASS: standalone build rejects Gradle 9.x and accepts Gradle 8.9/8.10 without invoking a real Android build"
