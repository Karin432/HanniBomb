> Historical checkpoint: this document describes an earlier source layout/installation workflow. Current releases use `AndroidProject/` as the sole native source and an integrated, signed Manager APK inside the KernelSU ZIP.

# HanniBomb 1.2.3 — Audit & Patch Report

Audit date: 2026-11-20  
Public version: **1.2.3 (unchanged)**  
Android Manager at that historical checkpoint: `versionCode=116`  
KernelSU module API: `versionCode=204`

## Scope

Reviewed the uploaded integrated source and notification-relay-patched source. The audit covered notification queue/RootBridge/Java relay, profile configuration and selection, Game Auto restoration, WebUI/native source pairing, Manager command contracts, packaging, source manifest and regression tests.

## Confirmed defects and fixes

### Notification queue parser

Android `/system/bin/sh` interpreted unescaped literal pipe characters in parameter-expansion patterns as alternatives. Expressions such as `${record%%|*}` returned an empty timestamp. RootBridge therefore counted queued files but skipped their contents, matching the supplied device diagnostics (128 pending events, no parsed event records).

Fixed delimiter extraction in the native notification poll path for timestamp, title and message. Common queue-pruning and other affected pipe-delimited shell parsers now escape the delimiter too. The patch does not ACK, delete or clear any device queue data.

### Notification relay diagnostics

The native relay previously returned silently when RootBridge timed out or exited non-zero. Added warning logs for timeout and non-zero exit (operation and output byte count only; no event contents). This makes relay failures diagnosable while pending events remain unacknowledged. Android Java and native-source Java mirrors are byte-identical.

### Main profile consolidation

The main profile set is now **Balance + Multitasking**, **Performance**, and **Battery Saver**. Legacy `PROFILE=multitasking` is a compatibility alias for canonical `PROFILE=balanced`. Profile writes and paired writes persist only `balanced`; old Game Auto journal values restore to Balance + Multitasking. The legacy Multitasking governor setter configures the shared Balance governor.

The WebUI shows one combined main-profile selector and one shared governor selector. Adaptive Workload remains eligible on Hybrid + Balance + Multitasking and may request a temporary, capability-checked Performance governor only when its existing PSI/headroom/safety prerequisites pass. No CPU frequency min/max limits are added.

HanniMemory `MEMORY_PROFILE=multitasking` remains a separate optional VM/LMKD preset and is not enabled automatically by this merge. The unrelated legacy network preset alias remains compatible.

### Source pairing and release identity

The Android WebUI mirror matches the module companion WebUI. Manager native Java relay and module native-source mirror are identical. Public version remains **1.2.3**, Android code at that checkpoint was **116**, and Module API remains **204**.

## Validation

- **15/15** `tools/test_*.sh` regression scripts passed, including the new profile-merge test.
- **30/30** shell scripts passed `sh -n` syntax checks.
- **3/3** Python tool files compiled; **3/3** Android XML files parsed.
- The WebUI inline JavaScript passed `node --check`.
- Manager/module synchronization validator passed: 72 RootBridge actions, 50 WebUI command references and 15 native bridge methods matched.
- Source manifest passed SHA-256 verification for **107 tracked files**.
- KernelSU module packaging contract passed: **28** runtime/legal files, valid ZIP CRC, exact member set, ARM64 ELF checks and safe executable/file permissions.
- Android app/module WebUI and native Java mirrors passed byte-for-byte equality checks.

## Validation boundary

These are source-level and host-side regression checks. The Android APK was not built here because this environment has no Android SDK, Gradle installation or Gradle wrapper in the source bundle. The KernelSU module ZIP was packaged and validated. The patch has not been installed on the Android device during this session. Real status-bar delivery, OEM background survival, channel behavior, supported CPU governors, Game Auto detection, thermal behavior and game performance still require on-device verification. The 128 queued events reported in the device diagnostics have not been ACKed or removed by this source patch.

## Upgrade compatibility

Existing `PROFILE=multitasking`, old Game Auto journals and the legacy Multitasking governor command are normalized to the shared Balance + Multitasking profile. Existing `MEMORY_PROFILE=multitasking` remains a separate HanniMemory setting.
