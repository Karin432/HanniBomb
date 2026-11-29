> Historical audit checkpoint before the comprehensive patch: Manager versionCode 115 / Module API 204. See `COMPREHENSIVE_PATCH_REPORT_1.2.3.md` for the latest patch and validation.

# HanniBomb 1.2.3 — comprehensive source, integration and packaging audit

Audit date: 2026-11-20  
Permanent public version: **1.2.3**  
Android Manager versionCode: **115**  
KernelSU Module API versionCode: **204**

## Executive summary

The latest 1.2.3 permanent source bundle passed the complete source-level
regression suite, synchronization validator, source-manifest SHA-256 check,
shell syntax checks, inline WebUI JavaScript syntax check, and KernelSU package
contract checks. This pass also repaired two build/package reliability issues
and one Manager API error-propagation issue found during review.

This is a source and package audit, not a certification of runtime behavior on
a particular Android ROM. No APK was compiled in this environment because
Gradle, Android SDK/build-tools, and Rust toolchain are not installed here.

## Audited areas

- Android Manager build identity, WebView configuration and JavaScript bridge.
- Native notification foreground service, permission/channel reporting,
  boot receiver, event queue polling and ACK behavior.
- Shared Java/native Module API contract and active/update RootBridge paths.
- RootBridge API compatibility gate, argument validation and allow-list.
- Manager API actions and WebUI command references.
- KernelSU boot/service lifecycle, watcher, profile selection, Game Auto,
  game-session journaling and Hybrid restoration.
- CPU governor, GPU, memory/LMKD, ZRAM, Wi-Fi scan, network, DSCP/TC,
  touch Runtime-PM, Frame Pacing and conflict/ownership gates.
- Core supervisor and CoreNext shadow-mode integration.
- Recommended-settings migration, source manifest, build process and ZIP layout.

## Fixes in this audit pass

### 1. Build no longer mutates tracked source

The previous Termux build script changed `AndroidProject/gradle.properties`
with `sed -i` after validating `SOURCE_MANIFEST.json`. That could make the
source tree fail its own manifest check after the build and made repeated
builds non-reproducible.

The build now uses a per-invocation `-Dorg.gradle.jvmargs` override. The
`GRADLE_HEAP` setting accepts only `1024m`, `1536m`, `2048m`, or `3072m` and
defaults to `1536m`. The Download output directory is created before copying
the APK. Tracked Gradle configuration is left untouched.

### 2. KernelSU package generation fails closed

The package tool previously skipped missing declared runtime files/directories
and could still produce a ZIP that passed its smaller required-member check.
It now fails if any required runtime file or runtime directory is missing or
empty. It also verifies:

- Both Core binaries are ELF64, little-endian AArch64 (`EM_AARCH64=183`).
- Shell/runtime executables retain the owner execute bit.
- Packaged files are not group- or world-writable.
- ZIP CRC, unique member names, exact package member set and source/member
  byte equality remain valid.

### 3. Memory Controller apply status is no longer masked

The Manager API `memory-controller apply` action previously ran the status
printer after the apply function without preserving the apply exit code. A
cancelled operation could therefore be reported as successful if the later
status command returned zero. The action now exits with the original apply
failure/cancellation code before printing status.

### 4. Added regression coverage

New tests cover build-source immutability, complete KernelSU package/ELF
contract, and Memory Controller API failure propagation. These are included in
the normal pre-build test sequence.

## Validation results

- Display-version contract: Manager and module both show **1.2.3**.
- Manager Android `versionCode`: **115**.
- Module API: **204**; the API counter is intentionally not a public release
  version.
- RootBridge allow-list: **72 actions** match Manager API actions.
- WebUI references: **51 commands** resolve to RootBridge actions.
- Native WebView bridge: **15 methods** match JavaScript references.
- App/module WebUI, Java native mirrors, artwork and recommended settings are
  byte-identical where required.
- Source manifest: **95 tracked files**, file sizes and SHA-256 verified.
- Regression scripts: **8 passed** (Game Auto, profile guards, notification
  events, memory ownership, recommendation migration, build immutability,
  package contract and API error propagation).
- Shell syntax: **24 scripts passed**.
- Inline WebUI JavaScript: **1 script parsed successfully** with Node.
- Python tool sources: compile check passed.
- KernelSU package: **28 runtime/legal files**, CRC and exact-member checks
  passed; both Core binaries verified AArch64 and executable.

## Feature state and safety policy

The recommended Gale daily baseline remains deliberately conservative:
Hybrid/Balance, Smart Auto, Game Auto, notifications, conflict protection and
Boot Guard enabled; TCP remains on the Balance preset. CPU Governor Control,
GPU Adaptive, Memory Controller/Whitelist, Auto Cache, Wi-Fi scan throttle,
Touch Runtime-PM, legacy refresh unlock, DSCP and traffic shaping remain OFF by
default unless the user explicitly enables them and their capability/ownership
gates pass.

This is intentional. “Maximize” does not mean forcing undocumented CPU/GPU,
thermal, memory, charging or display nodes. Android/OEM/kernel thermal
protections remain authoritative. Frame Pacing and Android Game Mode are
capability-gated and must be audited per game/device. CoreNext remains
read-only Shadow Mode; this audit does not activate its tuning authority.

## Remaining limitations / required device verification

- Android SDK, Gradle, AAPT2, `apksigner`, `zipalign` and Rust/Cargo are absent
  from this audit environment. No APK compile/sign/install or Rust test rerun
  is claimed here.
- Runtime authorization through KernelSU, Manager API 204 handshake, service
  survival after screen-off, notification delivery with Manager closed,
  Game Auto on a real foreground game, profile hardware writes, and recovery
  after reboot/update need verification on the target phone.
- The shipped legacy `bin/hanni-core` is a stripped ARM64 binary with no
  corresponding source implementation in this bundle. Its presence is not
  evidence of malicious behavior, but it remains a supply-chain transparency
  limitation. Keep legacy Core available until CoreNext is independently
  validated on-device.
- No FPS benchmark, frame-time capture, thermal soak, battery rundown or
  long-duration stability test was performed in this environment.

## Reproducible build on Termux

Run the instructions in `BUILD_IN_TERMUX.md`. The pre-build sequence now runs
all eight regression tests and the source/package validators before Gradle.
The paired APK and KernelSU module remain separate install artifacts.
