# HanniBomb 1.2.3 — Current Source Validation Report

**Audit date:** 2026-11-29  
**Scope:** uploaded `HanniBomb-1.2.3-BalancePlus-Enhanced-Source.zip`, extracted, audited and patched.  
**Result:** source validation passes; production APK build and device acceptance remain pending.

## Authoritative release identity

| Component | Identity |
|---|---|
| Android package | `com.hannibomb.manager` |
| Manager display version | `1.2.3` (permanent) |
| Manager Android version counter | `versionCode=122` |
| KernelSU module ID | `hannibomb` |
| Module display version | `1.2.3` (permanent) |
| Module API counter | `versionCode=211` |
| Source manifest | `144` tracked files; manifest file itself is excluded from its own inventory |

The Module API was advanced from 208 to 211 so this source line is newer than
Build 210 previously reported on the target device. RootBridge accepts the
coordinated compatibility range 180–211. Android Manager update ordering remains
at `versionCode=122`; the user-visible version remains `1.2.3`.

## Findings and patches

1. **Memory Whitelist status emitted shell errors on fresh installs.** The status
   code redirected missing whitelist/journal files as command input; shell input
   redirection fails before a command's `2>/dev/null` can suppress the error.
   File existence/readability is now checked before reading, with zero/empty
   defaults. A new regression test covers both files missing and either file
   independently present.
2. **Module API 208 was behind the previously reported installed Build 210.**
   The Manager compatibility gate would reject API 210, and a module update could
   roll the installation backwards. The module metadata, Java contract, both
   WebUI mirrors, RootBridge allow-list, package builder, validators and current
   documentation now agree on API 211 while preserving version 1.2.3.
3. **Native root argument guard could silently drop malformed/oversized calls.**
   A valid callback now receives an explicit validation error instead of waiting
   for the WebUI timeout.
4. **WebUI timeout was shorter than the native process timeout.** The Java
   executor waits up to 32 seconds for RootBridge plus up to 2 seconds for output;
   the UI timeout is now 45 seconds. Queued requests older than 5 seconds are
   rejected before shell execution to avoid stale actions running long after
   their initiating UI request.

## Static synchronization checks

`tools/validate_manager_module_sync.py` passed and confirmed:

- 70 RootBridge allow-listed actions.
- 52 WebUI command references, all represented in RootBridge.
- 16 JavaScript-interface methods, all represented in `HanniNativeBridge`.
- RootBridge supports every Module API version from 180 through 211.
- Manager, module, RootBridge and WebUI agree on version 1.2.3 / Module API 211.
- App/module WebUI and recommendation mirrors match byte-for-byte.
- APK auto-install hash checks and no-downgrade/no-uninstall safeguards remain wired.

`tools/update_source_manifest.py --check` passed: all 144 tracked files match
their recorded sizes and SHA-256 hashes.

## Regression and syntax checks

- Regression scripts: **36/36 PASS**.
- Shell syntax: **56/56 PASS**.
- Python AST/compile: **4/4 PASS**.
- Android XML parsing: **3/3 PASS**.
- WebView inline JavaScript: **PASS** with Node.js `--check`.
- Source ZIP CRC/integrity: **PASS**.
- Manager/module synchronization validator: **PASS**.

The package-contract regression uses a synthetic APK and a stub `apksigner`.
It checks package/version parsing, archive content, hash sidecar, CRC,
permissions and AArch64 ELF headers; it does **not** verify a real APK signature.
The two Core binaries are ARM64 ELF files, but they were not executed on the
Android target.

## Build and device validation — not completed

No production-signed Manager APK or integrated flashable KernelSU ZIP was
created here. This environment has no Android SDK Platform 35, Gradle 8.9/8.10,
JDK 17 Termux toolchain, or private release keystore/configuration. The source
archive intentionally excludes `AndroidProject/keystore.properties` and the
private signing key. The existing release key must be reused in Termux; do not
generate a replacement key for an update.

No claims are made for actual APK signature verification, installation, reboot,
KernelSU permissions, ColorOS background survival, live governor changes,
Game Auto detection during gameplay, notifications on-device, or FPS/battery
improvements. Those still require paired build artifacts and target-device tests.

## Runtime policy retained

- Balance+ remains the shared daily/multitasking CPU profile; legacy
  `PROFILE=multitasking` maps to Balance+. The optional HanniMemory
  `MEMORY_PROFILE=multitasking` remains separate.
- CPU governor changes remain capability/conflict checked and journaled; no
  CPU min/max frequency caps, thermal bypass, forced 120 Hz, or blanket process
  killing were introduced.
- GPU adaptive, HanniMemory controller/whitelist, Wi-Fi scan throttle and
  HanniTouch keep-awake remain opt-in/off by default; the code paths are present
  and capability/ownership gated.
- CoreNext remains Shadow Mode. Shell Engine remains the authoritative executor.
- Notifications continue through the paired Android Manager's native
  NotificationManager relay; this is not the KernelSU-native WebUI branch.

Older changelog snapshots intentionally retain historical version codes and
counts. This report, `README.md`, `BUILD_IN_TERMUX.md` and `DEVICE_VALIDATION_PLAN.md`
represent the current source state.
