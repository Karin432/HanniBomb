#!/data/data/com.termux/files/usr/bin/bash
# Build HanniCoreX Next natively inside Termux on ARM64 Android.
# This does not modify a running Core, configuration, sysfs, or properties.
set -Eeuo pipefail

MODDIR="$(cd "$(dirname "$0")" && pwd -P)"
CRATE="$MODDIR/core-next"
TARGET="aarch64-linux-android"
EXPECTED_VERSION="hanni-core/0.4.0-next"
OUT="$MODDIR/bin/hanni-core-next"

fail() { printf 'ERROR=%s\n' "$*" >&2; exit 1; }
command -v rustc >/dev/null 2>&1 || fail 'rustc is missing; install Rust in Termux first.'
command -v cargo >/dev/null 2>&1 || fail 'cargo is missing; install Rust in Termux first.'
command -v readelf >/dev/null 2>&1 || command -v llvm-readelf >/dev/null 2>&1 || fail 'readelf or llvm-readelf is required for ELF validation.'

HOST="$(rustc -vV | sed -n 's/^host: //p' | head -n 1)"
[ "$HOST" = "$TARGET" ] || fail "This helper must run inside native ARM64 Termux (rustc host=$HOST). Do not build a host Linux binary for Android."

mkdir -p "$MODDIR/bin"
printf '%s\n' '[1/4] Checking Rust package and formatting...'
if command -v rustfmt >/dev/null 2>&1; then
  cargo fmt --manifest-path "$CRATE/Cargo.toml" -- --check
fi
printf '%s\n' '[2/4] Running CoreNext unit tests...'
cargo test --locked --manifest-path "$CRATE/Cargo.toml" --target "$TARGET"
printf '%s\n' '[3/4] Building optimized ARM64 CoreNext...'
cargo build --locked --manifest-path "$CRATE/Cargo.toml" --release --target "$TARGET"
BUILT="$CRATE/target/$TARGET/release/hanni-core-next"
[ -x "$BUILT" ] || fail "Cargo did not produce executable: $BUILT"

READELF="$(command -v readelf || command -v llvm-readelf)"
HEADER="$("$READELF" -h "$BUILT" 2>/dev/null)" || fail 'Cannot read CoreNext ELF header.'
printf '%s\n' "$HEADER" | grep -Eq 'Machine:[[:space:]]+AArch64' || fail 'Built binary is not ELF AArch64.'
BUILT_VERSION="$("$BUILT" --version 2>/dev/null | head -n 1)"
[ "$BUILT_VERSION" = "$EXPECTED_VERSION" ] || fail "Unexpected CoreNext version: ${BUILT_VERSION:-unreadable}"

TMP="$OUT.tmp.$$"
trap 'rm -f "$TMP"' EXIT
cp "$BUILT" "$TMP"
chmod 0755 "$TMP"
COPIED_VERSION="$("$TMP" --version 2>/dev/null | head -n 1)"
[ "$COPIED_VERSION" = "$EXPECTED_VERSION" ] || fail 'Staged CoreNext executable failed the version check.'
mv -f "$TMP" "$OUT"
trap - EXIT
chmod 0755 "$OUT"
printf 'CORE_NEXT_BUILD=success\nCORE_NEXT_VERSION=%s\nCORE_NEXT_TARGET=%s\nCORE_NEXT_PATH=%s\n' "$EXPECTED_VERSION" "$TARGET" "$OUT"
printf '%s\n' 'CoreNext is staged but not activated. Reboot or restart HanniBomb supervisor to perform the lock-protected handoff; legacy Core remains quarantined and will never be auto-launched; the Shell Engine remains authoritative if CoreNext fails.'
