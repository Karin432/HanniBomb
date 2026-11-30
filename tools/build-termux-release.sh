#!/data/data/com.termux/files/usr/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP="$ROOT/AndroidProject"
OUT="$HOME/storage/shared/Download"

TERMUX_PREFIX=${PREFIX:-/data/data/com.termux/files/usr}
export JAVA_HOME="${JAVA_HOME:-$TERMUX_PREFIX/lib/jvm/java-17-openjdk}"
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/android-sdk}}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$JAVA_HOME/bin:$PATH"

[ -x "$JAVA_HOME/bin/java" ] || { echo "ERROR: JDK 17 tidak ditemukan di $JAVA_HOME" >&2; exit 2; }
JAVA_VERSION=$("$JAVA_HOME/bin/java" -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')
case "$JAVA_VERSION" in 17|17.*) ;; *) echo "ERROR: Build release memerlukan JDK 17; terdeteksi ${JAVA_VERSION:-unknown}." >&2; exit 2 ;; esac
[ -d "$ANDROID_HOME/platforms/android-35" ] || { echo "ERROR: Android SDK Platform 35 tidak ditemukan di $ANDROID_HOME." >&2; exit 2; }

GRADLE_BIN="${GRADLE_BIN:-}"
if [ -z "$GRADLE_BIN" ]; then
  for candidate in "$HOME/gradle-8.9/bin/gradle" "$HOME/.local/gradle-8.10.2/bin/gradle" "$(command -v gradle 2>/dev/null || true)"; do
    [ -n "$candidate" ] && [ -x "$candidate" ] || continue
    version=$("$candidate" --version 2>/dev/null | sed -n 's/^Gradle //p' | head -n 1)
    case "$version" in 8.9|8.9.*|8.10|8.10.*) GRADLE_BIN=$candidate; break ;; esac
  done
fi
[ -n "$GRADLE_BIN" ] && [ -x "$GRADLE_BIN" ] || { echo "ERROR: Gradle 8.9/8.10 tidak ditemukan. Atur GRADLE_BIN atau pasang ~/gradle-8.9/bin/gradle." >&2; exit 2; }
GRADLE_VERSION=$("$GRADLE_BIN" --version 2>/dev/null | sed -n 's/^Gradle //p' | head -n 1)
case "$GRADLE_VERSION" in 8.9|8.9.*|8.10|8.10.*) ;; *) echo "ERROR: Gradle ${GRADLE_VERSION:-unknown} tidak didukung AGP 8.7.3; gunakan 8.9 atau 8.10.x." >&2; exit 2 ;; esac

python3 "$ROOT/tools/validate_release_signing.py" "$APP" || exit 3

python3 "$ROOT/tools/validate_manager_module_sync.py"
# Build and stage the version-matched ARM64 CoreNext before checking the final
# manifest. This also replaces a stale v0.4 binary left by an overlaid upgrade.
bash "$ROOT/KernelSUModuleSource/build-core-next-termux.sh"
python3 "$ROOT/tools/update_source_manifest.py"
python3 "$ROOT/tools/update_source_manifest.py" --check
for test in "$ROOT"/tools/test_*.sh; do
  echo "== $(basename "$test") =="
  sh "$test"
done

cd "$APP"
printf 'sdk.dir=%s\n' "$ANDROID_HOME" > local.properties
GRADLE_HEAP="${GRADLE_HEAP:-1536m}"
case "$GRADLE_HEAP" in 1024m|1536m|2048m|3072m) ;; *) echo "ERROR: GRADLE_HEAP must be one of 1024m, 1536m, 2048m or 3072m" >&2; exit 2 ;; esac
if [ -x "$TERMUX_PREFIX/bin/aapt2" ]; then
  # Termux's ARM64 aapt2 avoids trying to execute the x86_64 SDK copy on Android.
  "$GRADLE_BIN" --no-daemon --stacktrace \
    -Dorg.gradle.jvmargs="-Xmx$GRADLE_HEAP -Dfile.encoding=UTF-8" \
    -Pandroid.aapt2FromMavenOverride="$TERMUX_PREFIX/bin/aapt2" \
    :app:assembleRelease
else
  "$GRADLE_BIN" --no-daemon --stacktrace \
    -Dorg.gradle.jvmargs="-Xmx$GRADLE_HEAP -Dfile.encoding=UTF-8" \
    :app:assembleRelease
fi

APK="$APP/app/build/outputs/apk/release/app-release.apk"
[ -s "$APK" ] || { echo "ERROR: APK release tidak dihasilkan." >&2; exit 4; }
APKSIGNER="${APKSIGNER:-}"
if [ -z "$APKSIGNER" ]; then
  for candidate in "$ANDROID_HOME"/build-tools/*/apksigner; do
    [ -x "$candidate" ] || continue
    APKSIGNER=$candidate
  done
fi
[ -n "$APKSIGNER" ] && [ -x "$APKSIGNER" ] || APKSIGNER=$(command -v apksigner 2>/dev/null || true)
[ -n "$APKSIGNER" ] && [ -x "$APKSIGNER" ] || { echo "ERROR: apksigner tidak ditemukan; signature APK tidak dapat diverifikasi." >&2; exit 4; }
"$APKSIGNER" verify --verbose "$APK"

mkdir -p "$OUT"
cp "$APK" "$OUT/HanniBomb-Manager-1.2.3-release.apk"
python3 "$ROOT/tools/package_kernelsu_module.py" \
  --apk "$OUT/HanniBomb-Manager-1.2.3-release.apk" \
  --apksigner "$APKSIGNER" \
  --output "$OUT/HanniBomb-1.2.3-Integrated-KernelSU-Module.zip"
sha256sum "$OUT/HanniBomb-Manager-1.2.3-release.apk" "$OUT/HanniBomb-1.2.3-Integrated-KernelSU-Module.zip"
echo "BUILD SUCCESS: signed Manager APK + integrated auto-install KernelSU module in $OUT"
