#!/system/bin/sh
# Install the bundled HanniBomb Manager without risking user data.
# This helper is called once during module flash and retried after boot.

MODULE_DIR=${1:-${0%/*}/..}
MODULE_DIR=$(CDPATH= cd -- "$MODULE_DIR" 2>/dev/null && pwd) || exit 2
# Test-only path overrides are ignored in production, where package identity and
# writable locations must remain fixed and cannot be supplied by a caller env.
if [ "${HANNIBOMB_INSTALL_TEST_MODE:-0}" = "1" ]; then
  APP_ID=${HANNIBOMB_APP_ID:-com.hannibomb.manager}
  EXPECTED_CODE=${HANNIBOMB_MANAGER_VERSION_CODE:-122}
  APK=${HANNIBOMB_MANAGER_APK_PATH:-$MODULE_DIR/companion/HanniBombManager.apk}
  SHA_FILE=${HANNIBOMB_MANAGER_SHA_PATH:-$MODULE_DIR/companion/HanniBombManager.apk.sha256}
  TMP_DIR=${HANNIBOMB_INSTALL_TMP_DIR:-/data/local/tmp}
  DATA_DIR=${HANNIBOMB_INSTALL_DATA_DIR:-/data/adb/hannibomb/manager-installer}
  LOG_FILE=${HANNIBOMB_INSTALL_LOG:-$DATA_DIR/install.log}
else
  APP_ID=com.hannibomb.manager
  EXPECTED_CODE=122
  APK=$MODULE_DIR/companion/HanniBombManager.apk
  SHA_FILE=$MODULE_DIR/companion/HanniBombManager.apk.sha256
  TMP_DIR=/data/local/tmp
  DATA_DIR=/data/adb/hannibomb/manager-installer
  LOG_FILE=$DATA_DIR/install.log
fi
LOCK_DIR="$DATA_DIR/manager-install.lock"
BLOCKED_FILE="$DATA_DIR/manager-install-signature-conflict"

log() {
  _msg="HanniBomb Manager installer: $*"
  printf '%s\n' "$_msg"
  if [ ! -L "${DATA_DIR%/*}" ] && [ ! -L "$DATA_DIR" ]; then
    mkdir -p "$DATA_DIR" 2>/dev/null || :
    [ ! -L "$DATA_DIR" ] && printf '%s\n' "$_msg" >> "$LOG_FILE" 2>/dev/null || :
  fi
}

fail() { log "ERROR: $*"; exit 1; }

case "$EXPECTED_CODE" in ''|*[!0-9]*) fail "invalid expected versionCode" ;; esac
[ "$EXPECTED_CODE" -gt 0 ] || fail "invalid expected versionCode"
[ -f "$APK" ] && [ ! -L "$APK" ] && [ -s "$APK" ] || fail "bundled APK is missing or unsafe"
[ -f "$SHA_FILE" ] && [ ! -L "$SHA_FILE" ] || fail "APK checksum sidecar is missing or unsafe"

_expected_hash=$(awk 'NR==1 {print $1; exit}' "$SHA_FILE" 2>/dev/null)
case "$_expected_hash" in
  ''|*[!0-9a-fA-F]*) fail "invalid APK checksum sidecar" ;;
esac
[ "${#_expected_hash}" -eq 64 ] || fail "invalid APK checksum length"
_actual_hash=$(sha256sum "$APK" 2>/dev/null | awk '{print $1}')
[ -n "$_actual_hash" ] && [ "$_actual_hash" = "$_expected_hash" ] || fail "bundled APK SHA-256 mismatch; install refused"

[ ! -L "${DATA_DIR%/*}" ] || fail "manager installer parent directory must not be a symlink"
[ ! -L "$DATA_DIR" ] || fail "manager installer directory must not be a symlink"
[ ! -L "$TMP_DIR" ] || fail "APK staging directory must not be a symlink"
mkdir -p "$DATA_DIR" "$TMP_DIR" 2>/dev/null || fail "cannot prepare private install directories"
[ ! -L "$DATA_DIR" ] && [ ! -L "$TMP_DIR" ] || fail "unsafe install directory symlink detected"
chmod 700 "$DATA_DIR" 2>/dev/null || :

# A repeated signature mismatch is not retried every boot. A different bundled
# APK hash automatically clears the block and is offered as a new update.
if [ -f "$BLOCKED_FILE" ] && [ ! -L "$BLOCKED_FILE" ]; then
  _blocked_hash=$(cat "$BLOCKED_FILE" 2>/dev/null)
  _existing_path=$(pm path "$APP_ID" 2>/dev/null || :)
  if [ "$_blocked_hash" = "$_expected_hash" ] && [ -n "$_existing_path" ]; then
    log "previous signature conflict is unchanged; keeping the installed app/data and skipping retry"
    exit 3
  fi
  # If the user manually removed the conflicting app, allow this APK to be
  # installed on the next boot. A new APK hash also invalidates the block.
  rm -f "$BLOCKED_FILE" 2>/dev/null || :
fi

# Serialize the installer across customize.sh and the boot-time retry.
[ ! -L "$LOCK_DIR" ] || fail "installer lock path is a symlink"
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  _owner=$(cat "$LOCK_DIR/pid" 2>/dev/null)
  case "$_owner" in ''|*[!0-9]*) _owner= ;; esac
  if [ -n "$_owner" ] && kill -0 "$_owner" 2>/dev/null; then
    _owner_cmd=$(tr '\000' ' ' < "/proc/$_owner/cmdline" 2>/dev/null)
    case "$_owner_cmd" in
      *install_manager.sh*) log "another installation attempt is active; this attempt is deferred"; exit 0 ;;
      *) _owner= ;; # PID was reused by an unrelated process; treat this lock as stale.
    esac
  fi
  _stale="$LOCK_DIR.stale.$$"
  mv "$LOCK_DIR" "$_stale" 2>/dev/null || { log "installer lock is busy; retry will occur after boot"; exit 0; }
  rm -rf "$_stale" 2>/dev/null || :
  mkdir "$LOCK_DIR" 2>/dev/null || { log "could not acquire installer lock; retry will occur after boot"; exit 0; }
fi
printf '%s\n' "$$" > "$LOCK_DIR/pid" 2>/dev/null || { rmdir "$LOCK_DIR" 2>/dev/null || :; fail "cannot record installer lock owner"; }
_TMP_APK=""
cleanup() {
  [ -z "$_TMP_APK" ] || rm -f "$_TMP_APK" 2>/dev/null || :
  _lock_owner=$(cat "$LOCK_DIR/pid" 2>/dev/null)
  [ "$_lock_owner" = "$$" ] && rm -rf "$LOCK_DIR" 2>/dev/null || :
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Avoid needless PackageManager work on every reboot and never downgrade.
_installed_line=$(dumpsys package "$APP_ID" 2>/dev/null | grep -m 1 'versionCode=' || :)
_installed_code=$(printf '%s\n' "$_installed_line" | sed -n 's/.*versionCode=\([0-9][0-9]*\).*/\1/p')
case "$_installed_code" in
  ''|*[!0-9]*) _installed_code=0 ;;
esac
if [ "$_installed_code" -gt "$EXPECTED_CODE" ]; then
  log "newer versionCode=$_installed_code is already installed; no downgrade attempted"
  exit 0
fi
if [ "$_installed_code" -eq "$EXPECTED_CODE" ]; then
  _installed_path_line=$(pm path "$APP_ID" 2>/dev/null | sed -n '1p')
  _installed_apk=${_installed_path_line#package:}
  if [ -n "$_installed_apk" ] && [ -f "$_installed_apk" ] && [ ! -L "$_installed_apk" ]; then
    _installed_hash=$(sha256sum "$_installed_apk" 2>/dev/null | awk '{print $1}')
    if [ -n "$_installed_hash" ] && [ "$_installed_hash" = "$_expected_hash" ]; then
      log "the exact bundled Manager APK (versionCode=$EXPECTED_CODE) is already installed; PackageManager reinstall skipped"
      exit 0
    fi
  fi
fi

_TMP_APK="$TMP_DIR/hannibomb-manager-install-$$.apk"
rm -f "$_TMP_APK" 2>/dev/null || :
cp "$APK" "$_TMP_APK" || fail "could not stage bundled APK"
chmod 644 "$_TMP_APK" || fail "could not set staged APK permissions"
_staged_hash=$(sha256sum "$_TMP_APK" 2>/dev/null | awk '{print $1}')
[ -n "$_staged_hash" ] && [ "$_staged_hash" = "$_expected_hash" ] || fail "staged APK SHA-256 mismatch; PackageManager install refused"

_install_output=$(pm install -r --user 0 "$_TMP_APK" 2>&1)
_install_status=$?
case "$_install_output" in
  *Success*) ;;
  *)
    _fallback_output=$(cmd package install -r --user 0 "$_TMP_APK" 2>&1)
    _fallback_status=$?
    if [ "$_fallback_status" -eq 0 ] || printf '%s' "$_fallback_output" | grep -q 'Success'; then
      _install_output=$_fallback_output
      _install_status=0
    else
      _install_output="$_install_output; fallback: $_fallback_output"
      _install_status=$_fallback_status
    fi
    ;;
esac

if [ "$_install_status" -eq 0 ] && printf '%s' "$_install_output" | grep -q 'Success'; then
  _installed_path=$(pm path "$APP_ID" 2>/dev/null || :)
  if [ -n "$_installed_path" ]; then
    rm -f "$BLOCKED_FILE" 2>/dev/null || :
    log "installed successfully (versionCode=$EXPECTED_CODE)"
    exit 0
  fi
  log "PackageManager reported success, but package path is not visible yet; retrying after boot"
  exit 1
fi

case "$_install_output" in
  *INSTALL_FAILED_UPDATE_INCOMPATIBLE*|*INCONSISTENT_CERTIFICATES*|*signatures\ do\ not\ match*)
    printf '%s\n' "$_expected_hash" > "$BLOCKED_FILE.tmp.$$" && chmod 600 "$BLOCKED_FILE.tmp.$$" 2>/dev/null && mv -f "$BLOCKED_FILE.tmp.$$" "$BLOCKED_FILE" 2>/dev/null || rm -f "$BLOCKED_FILE.tmp.$$" 2>/dev/null || :
    log "SIGNATURE CONFLICT: existing $APP_ID was NOT uninstalled and its data was NOT removed. Keep the existing app; install the matching signed APK manually after backing up if you choose to replace it."
    exit 3
    ;;
esac
case "$_install_output" in
  *INSTALL_FAILED_VERSION_DOWNGRADE*|*version\ downgrade*)
    log "newer $APP_ID already installed; no downgrade attempted and existing app/data preserved"
    exit 0
    ;;
esac
log "installation deferred (exit=$_install_status): $_install_output"
exit 1
