# HanniBomb 1.2.3 reliability hotfix — Redmi 13C device validation

This is a manual acceptance plan, not a claim that these tests were executed.

## Expected identities
- Manager release package: `com.hannibomb.manager`
- Manager display version: `1.2.3`, Android `versionCode=122`
- KernelSU module: `hannibomb`, display `1.2.3`, Module API `versionCode=211`
- CoreNext remains `shadow`; Shell Engine remains the executor.

## Before installing
1. Save the current Manager configuration and KernelSU module backup.
2. Build the signed release APK with the user's private key and verify it with `apksigner`.
3. Confirm whether the current Manager is the debug package `com.hannibomb.manager.debug`. Debug and release package IDs differ; do not assume the release APK updates the debug app.
4. Keep the module's existing recovery journals. Do not clear `/data/adb/hannibomb` manually.

## Install and reboot
1. Install the signed release APK and grant its notification permission when Android asks.
2. Install/update the matching KernelSU module ZIP and reboot.
3. Open Manager, approve KernelSU root access for `com.hannibomb.manager`, and check that module API 211 is detected.
4. In Manager, confirm background service transitions `starting` → `running`. The success confirmation must not appear before the foreground service starts.
5. Reboot a second time. Confirm service and watcher return without duplicate processes or repeated notifications.

## Notification acceptance
1. With notification permission and the Hanni event channel enabled, trigger one profile change.
2. Confirm one silent status-bar notification appears; no heads-up banner, sound, vibration, bottom snackbar, or per-event toast should cover the Manager UI.
3. Open Manager and confirm the background relay yields to the WebView queue poller; leave Manager and confirm the background relay resumes.
4. Block notification permission or the event channel temporarily. Events must remain queued and must not be ACKed. Restore permission and confirm delivery then ACK.
5. Switch event notifications OFF while feature events are queued. Confirm stale feature events are removed and only the OFF confirmation remains; then switch ON and confirm newly generated events deliver normally.
6. Disable the module in KernelSU. Confirm only status and notification poll/ACK remain available through RootBridge, all tuning actions are refused, and a final OFF event is delivered once.
7. Remove the module. Confirm the persistent notification-only helper delivers/ACKs the final OFF event after `root_bridge.sh` disappears. Once the module is absent and the queue is empty, the app-owned relay should stop itself.

## Game Auto acceptance
Also verify a one-time migration from legacy `PROFILE=multitasking` and `GOVERNOR_MULTITASKING` to Balance+ without losing a custom governor.

For each saved base profile — Balance+, Performance, and Battery Saver:
1. Launch an allow-listed game and confirm Game Auto selects Performance while preserving the saved base profile, including Balance+ as the unified daily/multitasking baseline.
2. Exit the game and confirm the previous base profile is restored exactly, including Balance+.
3. Repeat with thermal/battery guard states. Hard Android/kernel safety remains authoritative; Hanni must not change thermal protections or frequency caps.

## Recovery and safety acceptance
1. Enable only features that the device reports as supported; keep a backup before each reversible action.
2. Apply the CPU governor feature, verify only `scaling_governor` is written and no min/max frequency cap is created, then disable/restore and verify the original governor is recovered.
3. Exercise disable, reboot, and uninstall recovery. Compare the observed values with HanniBomb's ownership journals; externally changed values must be preserved rather than overwritten.
4. Confirm no CPU/GPU/touch/display/thermal sysfs settings are modified by CoreNext. CoreNext must remain shadow-only.
5. Burst more than 26 asynchronous Manager root requests in a test session. At most 2 root jobs may run at once and at most 24 may queue; excess requests must report a busy result without spawning more workers.

## Evidence to record
- Manager `versionName`, `versionCode`, package name and APK signer.
- KernelSU module version/API and module state after reboot.
- `backgroundServiceState` and `notificationRelayState` before/after app backgrounding.
- Event ID, notification count, and ACK result for normal, OFF and REMOVE flows.
- Game package, selected base profile, active Game Auto profile and restored profile.
- Before/after governor values and matching recovery journal entries.
- `logcat` / HanniBomb logs for FGS denial, RootBridge queue-full response, watcher restart and recovery.

Do not mark this release device-verified until these steps are actually executed on the Redmi 13C.

## AZenith-style background runtime / Toast bridge

1. Install the integrated release ZIP and open HanniBomb Manager once. Grant KernelSU root access and Android notification permission; leave the HanniBomb notification switch ON and the background relay enabled.
2. In Manager Settings, verify the background relay reports `running` after `startForeground()` succeeds.
3. Swipe HanniBomb Manager away from Recent Apps (do not use Android Settings → Force stop). Open another app and let Hybrid/Adaptive Workload update in the background without launching a game. Confirm no unsolicited Performance/Game Auto Toast appears; the event may remain in status-bar/history. Then trigger an explicit Manager profile/feature change and confirm its short Toast is still eligible if delivery occurs after the app backgrounds.
4. With Game Auto enabled, launch a configured/recognized game and confirm one Game Mode Toast appears only after the foreground game is validated. Exit the game and confirm the return/exit notice appears once. Reopen Manager and confirm its foreground lease suppresses background Toasts while the app is visible; queued status events still use the single app-native status-bar notification.
5. Turn HanniBomb notifications OFF and trigger a harmless event. Confirm no background Toast is emitted. Re-enable notifications and confirm event Toast intent stays synchronized with the one rolling status notification after a reboot; old three-field queue records must default to Toast-off.
6. Verify that the WebView's old bottom floating toast area remains hidden and all action feedback stays inline in the Manager status panel.
7. Review logs for `HanniToastReceiver` authentication rejection only when deliberately testing an invalid token; do not print or share the real token.

Android's explicit Force stop is outside the guarantee: Android can block a stopped package's receivers/services until the user launches it again. OEM battery/autostart controls may also affect the Android foreground relay. The KernelSU root workers are independently launched by the module service hook, subject to module disable/remove markers and kernel/root manager lifecycle.


## AZenith runtime / responsiveness patch (2026-11-25)
1. Reboot after installing the paired API 211 module/Manager. Confirm `WATCHER=running` and `RUNTIME_SUPERVISOR=running` in Manager status.
2. Open a non-game app, then swipe HanniBomb from Recents (do not use Force stop). Wait at least 10 seconds, launch a game, and verify Game Auto still detects it and selects temporary Performance.
3. Reopen Manager and confirm the dashboard reflects the latest profile/feature state immediately, without waiting for the next 15-second periodic refresh.
4. Select Performance while idle, then launch the same repeatable game workload. Compare FPS/frametime, CPU/SoC temperature and battery drain against the previous build. Do not treat a governor label alone as proof of higher FPS.
5. Repeat with Battery Saver and high thermal load; confirm Safety Guard/thermal throttling remains authoritative and game exit restores the saved base profile.
6. Separately test Android Settings → Force stop: no module claims to bypass this OS action. Relaunching Manager should restore its foreground relay and refresh its status.
