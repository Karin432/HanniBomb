#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-sign-guard.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/app"
VALIDATOR="$ROOT/tools/validate_release_signing.py"
printf 'signed-keystore-fixture' > "$TMP/app/release.jks"
cat > "$TMP/app/keystore.properties" <<EOF
storeFile=release.jks
storePassword=not-a-real-password
keyAlias=release-key
keyPassword=not-a-real-password
EOF
python3 "$VALIDATOR" "$TMP/app" >/dev/null
# The validator must fail closed for placeholders and missing keystore files.
sed -i 's/^storePassword=.*/storePassword=REPLACE_ME/' "$TMP/app/keystore.properties"
if python3 "$VALIDATOR" "$TMP/app" >/dev/null 2>&1; then echo 'FAIL: placeholder signing secret accepted'; exit 1; fi
sed -i 's/^storePassword=.*/storePassword=not-a-real-password/' "$TMP/app/keystore.properties"
sed -i 's/^storeFile=.*/storeFile=missing.jks/' "$TMP/app/keystore.properties"
if python3 "$VALIDATOR" "$TMP/app" >/dev/null 2>&1; then echo 'FAIL: missing keystore accepted'; exit 1; fi
# Build entrypoint must run signing preflight before Gradle.
python3 - "$ROOT/tools/build-termux-release.sh" <<'PY'
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
assert 'validate_release_signing.py' in s, 'release builder missing signing preflight'
assert s.index('validate_release_signing.py') < s.index(':app:assembleRelease'), 'signing preflight runs after Gradle'
print('PASS: release signing preflight rejects placeholders/missing keystore before Gradle')
PY
