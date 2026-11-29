> Historical checkpoint: this document describes an earlier source layout/installation workflow. Current releases use `AndroidProject/` as the sole native source and an integrated, signed Manager APK inside the KernelSU ZIP.

# HanniBomb 1.2.3 — integrated package notes

This package aligns the Manager and module display versions to 1.2.3 while
preserving the Module API 203 runtime and command contract at that historical checkpoint; the current coordinated contract is API 204 (see the final section).

- Synced Manager `versionName` and KernelSU module `version` to 1.2.3.
- Bumped Android `versionCode` to 110 (from debug code 109) so this patched APK installs as an update; kept module API `versionCode=203` for app/module compatibility.
- Replaced the default Home banner with the user-provided Hanni portrait.
- Replaced the generic gamepad status-bar glyph with a monochrome Hanni silhouette.
  Foreground-service and event notifications use the same small-icon resource.
- Mirrored the WebUI, banner, and notification icon assets between Manager and module.
- Removed the outdated precompiled companion Manager APK from the module source.
  The Manager app is installed separately to avoid signing-key conflicts.
- Added a minimal flashable-module packaging script; source-only Rust/native
  integration examples remain in the full source bundle, not the install ZIP.

Static validation is included. Device installation, background-service
persistence, and notification rendering still require testing on the target ROM.


## Native background relay and event completeness (Manager code 111)

- All module events are delivered through the Manager app process and Android `NotificationManager`; module shell notification posting was removed.
- Profile transitions (Balance, Multitasking, Battery Saver, Performance), game entry/exit, and feature setting transitions are preserved in an acknowledged queue until the app confirms delivery.
- Turning notifications OFF queues a final OFF event and drains the queue before stopping the relay.
- The app uses a persistent `specialUse` foreground service, sticky restart behavior, and a boot/package-update receiver when the user has enabled notifications.
- Added user-initiated battery optimization exemption and app-details actions. Android/ColorOS can still enforce force-stop, Restricted battery state, or OEM autostart policy.

- Background service is independent from event notifications; it defaults ON, remains user-toggleable, and keeps its native relay after the event toggle is OFF.


## Integrated source patch — Manager code 111 / Module API 203
- Native app-owned NotificationManager delivery is the only status-bar event path; the module only queues events and no longer posts notifications through shell.
- Profile transitions, game entry/exit, and committed feature/config changes are queued for native Manager delivery. A final OFF event is queued when event notifications are turned off.
- Event notifications and the persistent background relay have independent ON/OFF controls. The relay defaults ON, is sticky, and retries after boot/unlock/package replacement.
- Unacknowledged events are retained until the app successfully posts them; notification permission/channel failures do not create false acknowledgements.
- HanniMemory may reacquire a node/property only when it returns to the exact original baseline Hanni recorded; third-party values remain untouched.
- Governor reconciliation follows the selected profile and ownership journal, and writes only `scaling_governor`; it does not set CPU frequency limits. CoreNext remains shadow-only.
- Background continuation remains subject to Android/ColorOS restrictions, user force-stop, notification permission and channel state.


## Notification artwork and source cleanup (Manager code 112)

- Replaced the Android small notification glyph with the supplied monochrome character artwork, emitted as a white-alpha mask for Android status-bar tinting.
- Replaced the notification large portrait and Manager header avatar with the supplied colour character artwork.
- Applied the colour portrait to queued events, direct Manager events, background-service setting confirmations and the persistent foreground-service notification.
- Removed unreferenced legacy `app-icon.png` WebUI assets, the unused AndroidProject preset duplicate, an obsolete recommendation guide superseded by the current root guide, and the superseded `MainActivity.integration.java` staging snippet; preserved the actual launcher resource and required build/runtime source mirrors.
- Manager Android `versionCode` advanced to 112. Display version remains 1.2.3 and module API remains 203.


## Game Auto / notification optimization (Manager code 113)
- Foreground game detection switches to Performance even when Hanni's own advisory Battery/Thermal Guard would previously have downshifted the profile.
- Explicit Performance remains selected in Manual and Hybrid mode; the OS/kernel still retains native thermal throttling.
- Game exit returns to Hybrid with the prior non-game base profile (Balance, Multitasking, Battery Saver); prior Performance returns to Hybrid Balance.
- Successful profile changes and feature config mutations produce status-bar events through the native relay.


## Permanent 1.2.3 line — synchronized reliability build
- Display version remains 1.2.3 permanently.
- Android versionCode advances to 115 solely for update ordering.
- Paired KernelSU module display version remains 1.2.3; Module API 204 is the separate current contract.
- Version metadata, Manager API status, shell fallbacks, WebUI, source manifest, and packaged runtime are validated together.


## Build and package reliability audit
- Gradle heap is now overridden per build invocation; the build script no longer mutates tracked `gradle.properties` after source-manifest verification.
- Build output directory is created explicitly before copying the APK.
- KernelSU packaging now fails closed for missing required runtime files/directories, unsafe world-writable permissions, non-executable shell/runtime files, and Core binaries that are not ELF64 little-endian AArch64.
- Added build-source immutability and package-contract regression tests to the pre-build test sequence.
- Public display version remains 1.2.3; Manager versionCode remains 115 and Module API remains 204.
- Memory Controller's Manager API apply command now propagates a cancelled/failed apply exit code instead of masking it with a later successful status print.
