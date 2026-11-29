# HanniBomb 1.2.3 — AZenith-style Background Runtime Validation

## Release contract
- Display version: `1.2.3` (unchanged).
- Android Manager package: `com.hannibomb.manager`, `versionCode=119`.
- KernelSU module: `hannibomb`, Module API `versionCode=206`.
- CoreNext remains shadow-only; the existing Shell Engine/watcher remains authoritative.

## Implemented
- Existing root watcher and Core supervisor are launched independently of the module service-hook shell (`nohup` when available, detached stdio fallback) and continue to honor disable/remove markers and their own lock/PID protocols.
- Android Manager relay already uses `specialUse` foreground service, `stopWithTask=false`, and `START_STICKY`; `onTaskRemoved()` now explicitly nudges its next queue poll.
- Module provisions a per-install 256-bit random Toast token with mode `0600`.
- Manager retrieves that token through read-only RootBridge action `manager-toast-token`, storing it only in app-private preferences.
- Background root events use an explicit broadcast to `HanniToastReceiver`; the receiver applies constant-time token comparison, ASCII-hex validation, 120-character message cap, and 2.2-second rate limit.
- Background Toast is restricted to selected state/game/warning/error/battery events while Manager is not foreground and module notifications are enabled. The single native status-bar notification queue remains authoritative. The in-WebView bottom toast area remains hidden and action feedback stays inline.

## Host validation
- Manager/module synchronization validator: PASS.
- Source manifest: 125 files, SHA-256 verified.
- RootBridge allow-list: 74 actions; WebUI action references: 50.
- POSIX shell syntax: PASS for module shell and test/build shell scripts.
- Regression suite: **27/27 PASS**, including background Toast bridge, FGS truth, queue cold-start/ACK, disabled/remove bridge, Game Auto, profile restore, and package contract dry-run.
- Integrated module package dry-run: PASS; APK test fixture signature/metadata contract, ZIP CRC, member set, file permissions, and ARM64 binaries verified.

## Validation boundary
The host does not have the required JDK 17 + Android SDK Platform 35 + Gradle 8.9/8.10 toolchain for a signed Android release build. This source kit therefore does not claim a newly compiled APK or installable integrated KernelSU release ZIP. No live Android/ColorOS device test was performed. Validate Toast presentation, Recent Apps behavior, reboot, notification permissions, and OEM background policy on the Redmi 13C after building in Termux.

Android explicit **Force stop** is not bypassed: Android may suppress app receivers/services until the user manually launches the app again. Swiping the Manager task from Recents is a different lifecycle action and does not by itself stop the KernelSU root workers or a foreground service configured with `stopWithTask=false`.
