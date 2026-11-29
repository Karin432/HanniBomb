#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys
r=Path(sys.argv[1])
s=(r/'tools/build-termux-release.sh').read_text()
g=(r/'AndroidProject/app/build.gradle').read_text()
assert 'java-17-openjdk' in s and 'case "$JAVA_VERSION"' in s, 'JDK 17 is not enforced'
assert '8.9|8.9.*|8.10|8.10.*' in s, 'supported Gradle versions are not constrained'
assert 'platforms/android-35' in s, 'SDK 35 is not required'
assert 'validate_release_signing.py' in s and 'assembleRelease' in s, 'signed release build guard missing'
assert s.index('validate_release_signing.py') < s.index(':app:assembleRelease'), 'signing preflight must run before Gradle'
assert 'verify --verbose' in s and 'APKSIGNER' in s, 'APK signature verification missing'
assert 'aapt2FromMavenOverride' in s, 'Termux ARM64 aapt2 override missing'
assert '--apk' in s and '--apksigner' in s and 'Integrated-KernelSU-Module.zip' in s, 'signed Manager APK is not bundled into the module ZIP'
assert 'versionCode 122' in g and "versionName '1.2.3'" in g, 'current APK identity is incorrect'
assert 'if (releaseSigningFile.exists()) signingConfig signingConfigs.release' in g, 'release signing config missing'
print('PASS: release build enforces toolchain/signing and emits one integrated APK+KernelSU module package')
PY
