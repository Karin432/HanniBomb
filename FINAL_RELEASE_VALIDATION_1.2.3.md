# HanniBomb 1.2.3 — Stabilization and Release Validation

**Checkpoint:** 2026-11-29  
**Validation type:** source archive audit, targeted fixes and host-side regression tests.

## Current release identity

- Manager package: `com.hannibomb.manager`.
- Manager display version: `1.2.3`; Android `versionCode=122`.
- KernelSU module: `hannibomb`; display version `1.2.3`; Module API `versionCode=211`.
- RootBridge accepts API 180–211; CoreNext remains Shadow Mode and Shell Engine remains authoritative.

## Changes in this pass

- Guarded missing Memory Whitelist and applied-journal files; added a fresh-install/partial-state regression test.
- Advanced the coordinated module API contract from 208 to 211 so the source does not roll back the previously reported Build 210 device state. Display version stays 1.2.3.
- Tightened native RootBridge argument validation so malformed or oversized calls return an explicit failure to a valid callback.
- Aligned WebUI/native timeout budgets and added a short queue-age limit so stale queued root actions are rejected rather than executed after a long delay.
- Updated current metadata, build validation and source-manifest inventory.

## Host-side result

- Manager/module synchronization validator: PASS (70 RootBridge actions, 52 UI command references, 16 native bridge methods).
- Source manifest SHA-256 verification: PASS (144 tracked files).
- Regression scripts: **36/36 PASS**.
- Shell syntax: **56/56 PASS**.
- Python AST/compile: **4/4 PASS**.
- Android XML parse: **3/3 PASS**.
- WebView inline JavaScript syntax: PASS.
- Source ZIP integrity: PASS.

The package contract test uses a synthetic APK and a stub `apksigner`; it is
not a cryptographic signature check. No production Manager APK or integrated
flashable module was built in this environment.

## Still required for a production release

The build workspace does not have Android SDK Platform 35, Gradle 8.9/8.10,
the Termux JDK 17 environment, or the user's private release signing
configuration. Build in Termux using the existing private key as described in
`BUILD_IN_TERMUX.md`; do not replace the signing key. Then follow
`DEVICE_VALIDATION_PLAN.md` on the Redmi 13C / ColorOS 15 port.

Runtime release status is **source-validated, not device-verified**. Actual APK
signature verification, installation, reboot recovery, KernelSU authorization,
background service behavior, notifications, Game Auto entry/exit, governor
read-back, thermal behavior, and performance/battery results still require
on-device validation.
