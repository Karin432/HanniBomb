#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hanni-manager-install.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/module/companion" "$TMP/tmp" "$TMP/data" "$TMP/bin"
printf 'signed apk test fixture\n' > "$TMP/module/companion/HanniBombManager.apk"
sha256sum "$TMP/module/companion/HanniBombManager.apk" | awk '{print $1 "  HanniBombManager.apk"}' > "$TMP/module/companion/HanniBombManager.apk.sha256"
cp "$ROOT/KernelSUModuleSource/companion/install_manager.sh" "$TMP/module/companion/install_manager.sh"
cat > "$TMP/bin/dumpsys" <<'STUB'
#!/bin/sh
[ -n "${DUMPSYS_VERSION:-}" ] && printf '  versionCode=%s minSdk=23 targetSdk=35\n' "$DUMPSYS_VERSION"
exit 0
STUB
cat > "$TMP/bin/pm" <<'STUB'
#!/bin/sh
case "$1" in
  install)
    printf '%s\n' "$*" >> "$PM_CALLS"
    printf '%s\n' "${PM_INSTALL_OUTPUT:-Failure [no result]}"
    exit "${PM_INSTALL_EXIT:-1}"
    ;;
  path)
    [ "${PM_PATH_OK:-0}" = 1 ] || exit 1
    printf 'package:%s\n' "${PM_APK_PATH:-/data/app/com.hannibomb.manager/base.apk}"
    ;;
  uninstall) printf 'uninstall-called\n' >> "$PM_CALLS"; exit 0 ;;
esac
exit 1
STUB
cat > "$TMP/bin/cmd" <<'STUB'
#!/bin/sh
[ "$1" = package ] && [ "$2" = install ] || exit 2
printf '%s\n' "$*" >> "$PM_CALLS"
printf '%s\n' "${CMD_INSTALL_OUTPUT:-Failure [no fallback result]}"
exit "${CMD_INSTALL_EXIT:-1}"
STUB
chmod 0755 "$TMP/bin/pm" "$TMP/bin/cmd" "$TMP/bin/dumpsys"
export PATH="$TMP/bin:$PATH"
export PM_CALLS="$TMP/pm.calls"
export HANNIBOMB_INSTALL_TEST_MODE=1
export HANNIBOMB_INSTALL_TMP_DIR="$TMP/tmp"
export HANNIBOMB_INSTALL_DATA_DIR="$TMP/data"
export HANNIBOMB_INSTALL_LOG="$TMP/data/install.log"

# Fresh package succeeds and is verified after installation.
PM_INSTALL_OUTPUT=Success PM_INSTALL_EXIT=0 PM_PATH_OK=1 \
  sh "$TMP/module/companion/install_manager.sh" "$TMP/module" install > "$TMP/success.out"
grep -q 'installed successfully' "$TMP/success.out"
grep -q -- '--user 0' "$PM_CALLS"
[ -z "$(find "$TMP/tmp" -type f -name "hannibomb-manager-install-*.apk" -print -quit)" ] || exit 1

# Same or newer package is left untouched.
: > "$PM_CALLS"
DUMPSYS_VERSION=123 PM_PATH_OK=1 \
  sh "$TMP/module/companion/install_manager.sh" "$TMP/module" boot > "$TMP/current.out"
grep -q 'newer versionCode=123 is already installed' "$TMP/current.out"
[ ! -s "$PM_CALLS" ]
# An exact same-version APK already installed is verified by its on-device hash; no reinstall on every boot.
mkdir -p "$TMP/installed"
cp "$TMP/module/companion/HanniBombManager.apk" "$TMP/installed/base.apk"
: > "$PM_CALLS"
DUMPSYS_VERSION=122 PM_PATH_OK=1 PM_APK_PATH="$TMP/installed/base.apk" \
  sh "$TMP/module/companion/install_manager.sh" "$TMP/module" same-version > "$TMP/same.out"
grep -q 'exact bundled Manager APK' "$TMP/same.out"
[ ! -s "$PM_CALLS" ]

# Same version but a different APK (e.g. a different signing identity) is still checked by PackageManager.
printf 'different signed APK\n' > "$TMP/installed/base.apk"
: > "$PM_CALLS"
DUMPSYS_VERSION=122 PM_PATH_OK=1 PM_APK_PATH="$TMP/installed/base.apk" \
PM_INSTALL_OUTPUT='Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match]' PM_INSTALL_EXIT=1 \
CMD_INSTALL_OUTPUT='Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]' CMD_INSTALL_EXIT=1 \
  sh "$TMP/module/companion/install_manager.sh" "$TMP/module" same-version-conflict > "$TMP/same-conflict.out" || rc=$?
[ "${rc:-0}" -eq 3 ]
grep -q 'INSTALL_FAILED_UPDATE_INCOMPATIBLE' "$PM_CALLS" || grep -q 'install -r --user 0' "$PM_CALLS"
! grep -q -- ' -d ' "$PM_CALLS"
rm -f "$TMP/data/manager-install-signature-conflict"

# Signature conflict never uninstalls an existing installation or its data.
: > "$PM_CALLS"
set +e
PM_PATH_OK=1 PM_INSTALL_OUTPUT='Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match]' \
PM_INSTALL_EXIT=1 CMD_INSTALL_OUTPUT='Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]' CMD_INSTALL_EXIT=1 \
  sh "$TMP/module/companion/install_manager.sh" "$TMP/module" install > "$TMP/conflict.out"
rc=$?
set -e
[ "$rc" -eq 3 ]
grep -q 'NOT uninstalled' "$TMP/conflict.out"
! grep -q uninstall "$PM_CALLS"
# The same signature conflict is memoized by APK hash and is not retried each boot.
: > "$PM_CALLS"
set +e
PM_PATH_OK=1 PM_INSTALL_OUTPUT='Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]' PM_INSTALL_EXIT=1 \
CMD_INSTALL_OUTPUT='Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]' CMD_INSTALL_EXIT=1 \
  sh "$TMP/module/companion/install_manager.sh" "$TMP/module" boot > "$TMP/conflict-repeat.out"
rc=$?
set -e
[ "$rc" -eq 3 ]
grep -q 'previous signature conflict is unchanged' "$TMP/conflict-repeat.out"
[ ! -s "$PM_CALLS" ]

# A transient PackageManager failure can be retried and succeed via cmd package.
: > "$TMP/data/manager-install-signature-conflict"
: > "$PM_CALLS"
PM_INSTALL_OUTPUT='Failure [INSTALL_FAILED_INTERNAL_ERROR]' PM_INSTALL_EXIT=1 \
CMD_INSTALL_OUTPUT='Success' CMD_INSTALL_EXIT=0 PM_PATH_OK=1 \
  sh "$TMP/module/companion/install_manager.sh" "$TMP/module" retry > "$TMP/fallback.out"
grep -q 'installed successfully' "$TMP/fallback.out"

# Corrupt APK is rejected before any PackageManager call.
: > "$PM_CALLS"
printf 'tamper' >> "$TMP/module/companion/HanniBombManager.apk"
set +e
sh "$TMP/module/companion/install_manager.sh" "$TMP/module" install > "$TMP/hash.out" 2>&1
rc=$?
set -e
[ "$rc" -ne 0 ]
grep -q 'SHA-256 mismatch' "$TMP/hash.out"
[ ! -s "$PM_CALLS" ]

# Detect an APK that changes between the source checksum and staging copy.
sha256sum "$TMP/module/companion/HanniBombManager.apk" | awk '{print $1 "  HanniBombManager.apk"}' > "$TMP/module/companion/HanniBombManager.apk.sha256"
REAL_CP=$(command -v cp)
cat > "$TMP/bin/cp" <<STUB
#!/bin/sh
if [ "\$1" = "$TMP/module/companion/HanniBombManager.apk" ]; then
  printf 'tampered staged copy\n' > "\$2"
  exit 0
fi
exec "$REAL_CP" "\$@"
STUB
chmod 0755 "$TMP/bin/cp"
: > "$PM_CALLS"
set +e
sh "$TMP/module/companion/install_manager.sh" "$TMP/module" install > "$TMP/staged-hash.out" 2>&1
rc=$?
set -e
rm -f "$TMP/bin/cp"
[ "$rc" -ne 0 ]
grep -q 'staged APK SHA-256 mismatch' "$TMP/staged-hash.out"
[ ! -s "$PM_CALLS" ]

echo 'PASS: fresh install, newer-version guard, signature-conflict preservation, source/staging APK integrity and tamper rejection'
