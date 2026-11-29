#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD="$ROOT/tools/build-termux-debug.sh"
GRADLE_PROPS="$ROOT/AndroidProject/gradle.properties"
BEFORE=$(sha256sum "$GRADLE_PROPS" | awk '{print $1}')
if grep -Eq 'sed[[:space:]]+-i.*gradle\.properties|gradle\.properties.*sed[[:space:]]+-i' "$BUILD"; then
  echo "FAIL: build script edits tracked gradle.properties"
  exit 1
fi
grep -q 'GRADLE_HEAP=' "$BUILD" || { echo "FAIL: per-build Gradle heap override missing"; exit 1; }
grep -q 'mkdir -p "$DOWNLOAD_DIR"' "$BUILD" || { echo "FAIL: Download output directory is not prepared"; exit 1; }
AFTER=$(sha256sum "$GRADLE_PROPS" | awk '{print $1}')
[ "$BEFORE" = "$AFTER" ] || { echo "FAIL: tracked Gradle properties changed during validation"; exit 1; }
echo "PASS: build configuration is immutable and output directory is prepared"
