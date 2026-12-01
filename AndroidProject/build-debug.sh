#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")"
GRADLE_BIN="${GRADLE_BIN:-$(command -v gradle 2>/dev/null || true)}"
if [ -z "$GRADLE_BIN" ] || [ ! -x "$GRADLE_BIN" ]; then
  echo "ERROR: Gradle tidak ditemukan. Pasang Gradle 8.9/8.10 atau atur GRADLE_BIN." >&2
  exit 127
fi
if [ -z "${ANDROID_HOME:-}${ANDROID_SDK_ROOT:-}" ]; then
  echo "ERROR: ANDROID_HOME/ANDROID_SDK_ROOT belum disetel." >&2
  exit 2
fi
GRADLE_VERSION=$("$GRADLE_BIN" --version 2>/dev/null | sed -n 's/^Gradle //p' | head -n 1)
case "$GRADLE_VERSION" in
  8.9|8.9.*|8.10|8.10.*) ;;
  *)
    echo "ERROR: Gradle ${GRADLE_VERSION:-unknown} tidak didukung source AGP 8.7.3; gunakan 8.9 atau 8.10.x." >&2
    exit 2
    ;;
esac
AAPT2_OVERRIDE="${AAPT2_BIN:-}"
if [ -z "$AAPT2_OVERRIDE" ] && [ -n "${PREFIX:-}" ] && [ -x "$PREFIX/bin/aapt2" ]; then
  AAPT2_OVERRIDE="$PREFIX/bin/aapt2"
fi
if [ -n "$AAPT2_OVERRIDE" ]; then
  "$GRADLE_BIN" -Pandroid.aapt2FromMavenOverride="$AAPT2_OVERRIDE" --no-daemon :app:assembleDebug
else
  "$GRADLE_BIN" --no-daemon :app:assembleDebug
fi
echo "APK: app/build/outputs/apk/debug/app-debug.apk"
