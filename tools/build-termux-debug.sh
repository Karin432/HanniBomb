#!/data/data/com.termux/files/usr/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PROJECT="$ROOT/AndroidProject"

export JAVA_HOME="${JAVA_HOME:-$PREFIX/lib/jvm/java-17-openjdk}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$JAVA_HOME/bin:$PATH"

if [ ! -x "$JAVA_HOME/bin/java" ]; then
  echo "ERROR: JDK 17 tidak ditemukan di $JAVA_HOME" >&2; exit 1
fi
if [ ! -d "$ANDROID_HOME/platforms/android-35" ]; then
  echo "ERROR: Android SDK Platform 35 tidak ditemukan di $ANDROID_HOME" >&2; exit 1
fi
# Prefer the user's known Gradle 8.9 install, then 8.10.2, then a caller-provided
# GRADLE_BIN or PATH executable. AGP 8.7.3 needs Gradle 8.9+; reject Gradle 9.x.
GRADLE_BIN="${GRADLE_BIN:-}"
if [ -z "$GRADLE_BIN" ]; then
  for candidate in "$HOME/gradle-8.9/bin/gradle" "$HOME/.local/gradle-8.10.2/bin/gradle" "$(command -v gradle 2>/dev/null || true)"; do
    [ -n "$candidate" ] && [ -x "$candidate" ] || continue
    version=$("$candidate" --version 2>/dev/null | sed -n 's/^Gradle //p' | head -n 1)
    case "$version" in 8.9|8.9.*|8.10|8.10.*) GRADLE_BIN=$candidate; break ;; esac
  done
fi
[ -n "$GRADLE_BIN" ] && [ -x "$GRADLE_BIN" ] || {
  echo "ERROR: Gradle 8.9/8.10 tidak ditemukan. Atur GRADLE_BIN atau pasang di ~/gradle-8.9/bin/gradle." >&2
  exit 1
}
GRADLE_VERSION=$("$GRADLE_BIN" --version 2>/dev/null | sed -n 's/^Gradle //p' | head -n 1)
case "$GRADLE_VERSION" in 8.9|8.9.*|8.10|8.10.*) ;; *) echo "ERROR: Gradle $GRADLE_VERSION tidak didukung oleh AGP 8.7.3 dalam source ini." >&2; exit 1 ;; esac

python3 "$ROOT/tools/validate_manager_module_sync.py"
python3 "$ROOT/tools/update_source_manifest.py" --check
for test_script in \
  test_profile_guard_logic.sh \
  test_notification_config_events.sh \
  test_memory_ownership_reconcile.sh \
  test_game_detection_integration.sh \
  test_game_cpu_governor_apply.sh \
  test_recommended_settings_migration.sh \
  test_build_script_source_immutability.sh \
  test_manager_auto_install.sh \
  test_manager_api_failure_propagation.sh \
  test_hannimemory_apply_truth.sh \
  test_notification_queue_bounds.sh \
  test_notification_ack_idempotency.sh \
  test_notification_delivery_store.sh \
  test_notification_presentation.sh \
  test_notification_off_remove_bridge.sh \
  test_root_bridge_backpressure.sh \
  test_foreground_service_truth.sh \
  test_ui_runtime_truth.sh \
  test_profile_balance_multitasking_merge.sh \
  test_core_event_bridge.sh \
  test_build_gradle_compatibility.sh; do
  echo "== Regression: $test_script =="
  sh "$ROOT/tools/$test_script"
done

cd "$PROJECT"
printf 'sdk.dir=%s\n' "$ANDROID_HOME" > local.properties
# Override the Gradle daemon heap for this invocation only. Never edit the
# tracked gradle.properties: doing so would invalidate SOURCE_MANIFEST.json
# after the pre-build verification and make subsequent builds non-reproducible.
GRADLE_HEAP="${GRADLE_HEAP:-1536m}"
case "$GRADLE_HEAP" in 1024m|1536m|2048m|3072m) ;; *)
  echo "ERROR: GRADLE_HEAP must be one of 1024m, 1536m, 2048m or 3072m" >&2; exit 1 ;;
esac
"$GRADLE_BIN" --no-daemon --stacktrace \
  -Dorg.gradle.jvmargs="-Xmx$GRADLE_HEAP -Dfile.encoding=UTF-8" \
  :app:assembleDebug

APK="$PROJECT/app/build/outputs/apk/debug/app-debug.apk"
[ -s "$APK" ] || { echo "ERROR: APK tidak dihasilkan" >&2; exit 1; }
DOWNLOAD_DIR="$HOME/storage/shared/Download"
mkdir -p "$DOWNLOAD_DIR"
OUT="$DOWNLOAD_DIR/HanniBomb-Manager-1.2.3-debug.apk"
cp "$APK" "$OUT"
echo "BUILD SUCCESS: $OUT"

if command -v sha256sum >/dev/null 2>&1; then sha256sum "$OUT"; fi
