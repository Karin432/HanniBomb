> Historical checkpoint: this document describes an earlier source layout/installation workflow. Current releases use `AndroidProject/` as the sole native source and an integrated, signed Manager APK inside the KernelSU ZIP.

# HanniBomb 1.2.3 — Comprehensive Bug Fix and Reliability Patch

**Public display version:** 1.2.3 (permanent)  
**Android Manager versionCode at this report checkpoint (historical):** 116  
**KernelSU Module API:** 204

## Patch scope

### 1. Game Auto and CPU performance application
- Removed the observe-only branch that skipped Hanni's cpufreq governor when an Android Game Mode journal existed.
- Game Auto now attempts the configured Performance governor independently of Android/OEM Game Mode.
- All CPU policies are preflighted before the first write. The requested governor must be available/readable/writable on every policy; conflicts, external ownership changes, incomplete journal writes and read-back failures are reported explicitly.
- Writes are limited to `scaling_governor`; no `scaling_min_freq` or `scaling_max_freq` writes are made. No Android/OEM/kernel thermal limits are bypassed.
- Removed the obsolete `HANNIBOMB_GAME_CPU_FALLBACK` control path from the watcher.

### 2. HanniMemory result integrity
- Aggregates attempts, successes, write failures, unsupported/skipped controls and cancellations.
- A genuine write/read-back failure is returned as partial/failed rather than swallowed.
- Unsupported optional kernel nodes/properties are skipped and reported while independent memory domains continue.
- Module shutdown cancellation and conflict guard results remain distinct.
- Manager API propagates the actual apply/restore return code instead of masking it.

### 3. Notification reliability
- Added a synchronized delivery ledger with atomic `claimPosting`, durable commit, posted marker and 30-second claim lease.
- Preserves compatibility with earlier `event.id|timestamp` ledger rows.
- Foreground WebView and background service share the same claim mechanism, preventing concurrent duplicate notification posts within the app process.
- Android NotificationManager success is treated as delivery success; queue ACK is then attempted and explicitly confirmed. Failed ACK leaves the event queued for idempotent retry.
- RootBridge ignores `.tmp` files in expiry, pending count and event output; temporary files cannot be acknowledged.
- Queue retention is 30 days, hard capacity is 1024 recent events, and overflow is logged/reported instead of silently discarding pending records.
- Background relay uses adaptive polling (15 seconds idle, 3 seconds with pending events, 30 seconds when blocked) instead of fixed 5-second polling.

### 4. Source and build hygiene
- Java notification delivery source is byte-identical between AndroidProject and KernelSU native-source mirror.
- Build script runs all regression tests before Gradle compilation.
- Build configuration no longer edits tracked `gradle.properties`; only invocation arguments set the Gradle heap.
- Module ZIP packaging fails closed on missing runtime files, checks ARM64 ELF identity and executable/safe file modes, then verifies exact member set and CRC.
- Source manifest and version validator enforce display version 1.2.3, Manager code 116 and Module API 204 at this historical checkpoint.

## Default feature posture

CPU Governor Control is enabled in the recommended baseline. Other hardware-specific domains (GPU devfreq, LMK/VM tuning, process whitelist, touch runtime-PM, refresh unlock, DSCP and traffic shaping) remain available and user-opt-in/capability-gated. This is not a performance frequency cap: it avoids writing an unverified kernel ABI. Existing user configuration is preserved by the one-time migration.

## Tests run

- All 14 `tools/test_*.sh` regression scripts passed.
- Game Auto CPU test simulated an active Android Game Mode journal and two CPU policy directories; both governor nodes changed to `performance`, with successful read-back.
- Notification delivery Java class compiled using minimal Android SharedPreferences/Context test stubs; 32 concurrent workers produced exactly one claim. Legacy ledger rows, stale claim recovery and event ID validation passed.
- HanniMemory partial failure/unsupported/cancelled/conflict tests passed.
- Notification queue expiry/capacity/ACK/temp-file checks passed.
- All KernelSU/tools shell files passed `sh -n`.
- Three Python files passed `py_compile`.
- Three Android XML files parsed.
- Inline JavaScript block passed Node syntax check.
- Sync validator, source-manifest SHA-256 check, and KernelSU package-contract test passed.

## Not verified in this environment

- Android Gradle APK build and installation were not run because Android SDK/Gradle are not installed in this audit environment.
- No physical-device/ROM test was possible. Real game foreground detection, OEM Game Mode interactions, governor persistence under PowerHAL, notification channel behavior, background survival, thermal behavior, battery impact and FPS/network performance still require tests on the target handset.
- `hanni-core` legacy binary remains a stripped ARM64 artifact without matching source in this source bundle; this provenance limitation is documented and not treated as proof of malicious behavior.
- CoreNext remains staged/Shadow rather than being declared active.

## Installation pairing

Build the Manager APK from this source, then install that APK and flash the paired KernelSU Module API 204 ZIP together. Do not flash the module with an older Manager that supports only API 203.
