# HanniBomb 1.2.3 — patch report

**Date:** 2026-11-27  
**Source:** `HanniBomb-1.2.3-AZenith-Architecture-Source.zip`  
**Result:** patched source bundle; not yet a signed APK or flashable KernelSU ZIP.

## Changes applied

### 1. Notification OFF backlog
- Turning `ENABLE_NOTIFICATIONS` OFF now queues the final OFF confirmation, then suppresses subsequent ordinary feature/profile events.
- The persistent notification helper removes stale queued feature events while retaining only the canonical OFF lifecycle confirmation.
- RootBridge foreground polling applies the same filter and queue-pruning rule.
- The Android background relay applies a second lifecycle-only filter whenever the module reports notifications OFF.
- Module disable/removal retains the final OFF event through the notification-only helper; that helper still cannot execute tuning actions.

### 2. Status-bar notification and Toast coordination
- Foreground Manager and background relay continue to use the same native notification center and durable event-ID ledger.
- Toast dispatch is enqueued before the durable posted marker is committed.
- If Android's main Handler rejects the Toast enqueue, the event claim is released so the queue can retry instead of being acknowledged as fully delivered.
- The rolling notification ID and `setOnlyAlertOnce` behavior remain in place to avoid repeated shade alerts during retries.
- This is a reliable dispatch/queue ordering improvement; Android/OEM policy can still suppress or defer the actual Toast presentation.

### 3. Separate Multitasking CPU profile
- `PROFILE=multitasking` is preserved by config loading, `set_config`, and atomic profile-pair restoration.
- `GOVERNOR_MULTITASKING=schedutil` is a distinct persistent setting and is surfaced through Manager API and WebUI.
- Balance and Multitasking now have separate profile buttons and governor control; Hanni AI profile actions recognize both.
- Game Auto returns to the previously selected profile, including Multitasking, after a game session ends.
- HanniMemory's `MEMORY_PROFILE=multitasking` remains an independent VM/LMKD preset.

### 4. Legacy Core quarantine
- Only validated CoreNext (`hanni-core-next`) is eligible to execute or receive Core IPC.
- The stripped legacy `hanni-core` binary is not launched, queried, selected as a fallback, or used by common Core telemetry helpers.
- An already-running legacy process may only be retired after `/proc` executable identity and process start-time checks; the old binary is not called to shut itself down.
- When CoreNext is unavailable or rejected, the Shell Engine remains authoritative. CoreNext remains advisory/shadow-only with respect to hardware tuning.

### 5. Release-signing preflight
- Added `tools/validate_release_signing.py`.
- Release build now requires non-empty `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`; obvious placeholders are rejected.
- The configured non-empty keystore file must exist before Gradle is invoked. Secret values are never printed by the validator.
- Added regression coverage for placeholder secrets, missing keystore files, and pre-Gradle ordering.

### 6. Documentation and test contract
- Updated current README/build/device-validation instructions to describe the separate profiles, Core quarantine, notification OFF behavior, and signing preflight.
- Updated source manifest after all source and documentation changes.
- Kept visible version `1.2.3`, Android `versionCode=122`, and Module API `208` unchanged.

## Validation results

- Manager/module integration validator: **PASS**.
- Host regression tests: **34/34 PASS**.
- Shell syntax: **54 files, 0 parse failures**.
- Python compile: **4 files, 0 failures**.
- Android XML parse: **3 files, 0 failures**.
- Source manifest: **140 tracked files**, SHA-256 check passes.
- WebUI app/module mirror: byte-identical.
- RootBridge/Manager action mapping and native bridge mapping: validated by integration validator.

## Not completed / still required

A real release build could not be performed in this build workspace:
- Available Java is OpenJDK 21, while this project release script requires JDK 17.
- Gradle 8.9/8.10 is not installed in this workspace.
- Android SDK Platform 35 is not present.
- The private release keystore and `AndroidProject/keystore.properties` are intentionally absent from the supplied source archive.

Therefore no signed APK or integrated flashable ZIP is claimed or included. Run `sh tools/build-termux-release.sh` in the project's prepared Termux environment with the existing private signing key to produce those release artifacts.

The patched source has not been installed or exercised on the Redmi 13C / ColorOS 15 device. The device acceptance plan must still verify notification OFF/ON and REMOVE, Toast behavior, independent profiles, Game Auto restoration, recovery journals, thermal ownership, and boot/background behavior. Network performance improvements and the visual result of Color Enhancer presets require on-device measurement; the Color Enhancer Verify action checks backend state, not panel colorimetry.

**Original source ZIP was not modified.** This report describes changes in the separate patched copy.
