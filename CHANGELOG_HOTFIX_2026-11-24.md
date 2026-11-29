# Reliability hotfix — 2026-11-24

## Release identity
- Public product version remains **1.2.3**.
- Android Manager `versionCode=117` (current build/update counter).
- KernelSU Module API `versionCode=204` (unchanged contract).

## Changes
- Disabled/removal-pending RootBridge accepts only `status`, `manager-notification-poll`, and `manager-notification-ack`; all tuning actions remain blocked.
- Added a persistent notification-only bridge in `/data/adb/hannibomb/manager_notification_bridge.sh`, copied before uninstall and retained while the queue drains.
- Uninstall keeps the durable `manager_notifications` queue and commits a final OFF event when event notifications are enabled.
- RootBridge Java executor is bounded to 2 workers and 24 queued requests, with explicit busy/backpressure response.
- Foreground-service success confirmation is emitted only after notification/channel preparation and `startForeground()` succeed. Startup errors are persisted as `failed`.
- Manager UI remains in a pending state until Android's foreground-service start is confirmed; it no longer announces success on request acceptance alone.
- Updated current documentation to Manager code 117; 115/116 values remain only as historical checkpoints.
- Release build script enforces JDK 17, Gradle 8.9/8.10, SDK 35, a user-provided signing key, and `apksigner` verification.

## Validation
- All `tools/test_*.sh` regression tests are run by `tools/build-termux-release.sh`.
- Additional syntax checks: shell, Python, XML, and JavaScript.
- Physical install/reboot/Game Auto/notification/recovery tests remain pending on a Redmi 13C. No claim of on-device pass is made.
- This source was not installed to or applied on a device during this patch.

## Integrated Manager installer and source cleanup
- The signed release Manager APK is embedded in the KernelSU ZIP with a SHA-256 sidecar; KernelSU `customize.sh` installs it as a normal user app and `service.sh` retries once Android boot/PackageManager is ready.
- Installer never uses `-d`, never silently uninstalls on signature mismatch, preserves existing Manager data, and leaves the Manager installed when the module is uninstalled.
- `AndroidProject/` is the single authoritative native Java/manifest/resource source; removed the unused duplicate `KernelSUModuleSource/native-source/` tree. WebUI assets remain mirrored because both APK and module use them.
- Debug builds no longer emit a misleading flashable KernelSU module. Only the signed release build can create the integrated module ZIP.

- Manager installer hardening: production package ID, versionCode and filesystem targets are fixed; test overrides are accepted only in explicit host-test mode. Installer state/log/lock live under `/data/adb/hannibomb/manager-installer` rather than changing permissions on the shared HanniBomb data root.
- APK checksum is verified both in the module and again after staging to `/data/local/tmp`; concurrent stale locks check the recorded process command to avoid PID-reuse false positives.
- On boot, a Manager whose installed `base.apk` hash exactly matches the bundled APK is left untouched; same-version but different APK bytes still go through PackageManager signature validation.
