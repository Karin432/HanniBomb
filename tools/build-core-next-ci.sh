#!/usr/bin/env bash
set -euo pipefail
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CRATE="$ROOT/KernelSUModuleSource/core-next"
MODULE_BIN="$ROOT/KernelSUModuleSource/bin/hanni-core-next"
TARGET="aarch64-linux-android"
NDK_VERSION="${ANDROID_NDK_VERSION:-27.2.12479018}"
SDK_ROOT="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
NDK="$SDK_ROOT/ndk/$NDK_VERSION"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
LINKER="$TOOLCHAIN/aarch64-linux-android24-clang"
READELF="$TOOLCHAIN/llvm-readelf"

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 2; }
command -v cargo >/dev/null 2>&1 || fail 'cargo is required'
command -v rustc >/dev/null 2>&1 || fail 'rustc is required'
command -v rustup >/dev/null 2>&1 || fail 'rustup is required'
[ -x "$LINKER" ] || fail "Android NDK linker not found: $LINKER"
[ -x "$READELF" ] || fail "Android NDK llvm-readelf not found: $READELF"

printf '%s\n' '[1/5] Format and run CoreNext host unit tests'
cargo fmt --manifest-path "$CRATE/Cargo.toml"
cargo test --locked --manifest-path "$CRATE/Cargo.toml"
printf '%s\n' '[2/5] Add Android ARM64 target'
rustup target add "$TARGET"
printf '%s\n' '[3/5] Build optimized Android ARM64 CoreNext'
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$LINKER"
cargo build --locked --manifest-path "$CRATE/Cargo.toml" --release --target "$TARGET"
BUILT="$CRATE/target/$TARGET/release/hanni-core-next"
[ -s "$BUILT" ] || fail "CoreNext build output missing: $BUILT"
HEADER=$("$READELF" -h "$BUILT")
printf '%s\n' "$HEADER" | grep -Eq 'Machine:[[:space:]]+AArch64' || fail 'CoreNext target is not AArch64'
python3 - "$BUILT" <<'PYTHON_CHECK'
from pathlib import Path
import struct, sys
p = Path(sys.argv[1])
data = p.read_bytes()
if len(data) < 64 or data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
    raise SystemExit("ERROR: CoreNext output is not ELF64 little-endian")
if struct.unpack_from("<H", data, 18)[0] != 183:
    raise SystemExit("ERROR: CoreNext output is not AArch64")
if b"hanni-core/0.5.0-next" not in data:
    raise SystemExit("ERROR: CoreNext output does not embed version marker 0.5.0-next")
PYTHON_CHECK
printf '%s\n' '[4/5] Stage the version-verified binary'
install -D -m 0755 "$BUILT" "$MODULE_BIN"
printf '%s\n' '[5/5] Refresh and verify the source hash manifest'
python3 "$ROOT/tools/update_source_manifest.py"
python3 "$ROOT/tools/update_source_manifest.py" --check
printf 'CORE_NEXT_CI_BUILD=PASS\nCORE_NEXT_VERSION=hanni-core/0.5.0-next\nCORE_NEXT_TARGET=%s\n' "$TARGET"
