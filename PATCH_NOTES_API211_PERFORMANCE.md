# HanniBomb 1.2.3 · API211 Full Repair — Game Performance + Balance+

## Release identity preserved

- KernelSU module ID: `hannibomb`
- Public module/app version: `1.2.3`
- Module API / module versionCode: `211`
- Manager Android versionCode: `122`
- Android Manager + Liquid Glass WebView + Java RootBridge architecture retained.

## Repairs applied

### Game Auto / mandatory Performance

- Game Auto uses a bounded 2-second foreground detection cadence. ActivityManager is preferred; expensive WindowManager/activity-top fallbacks are only used when the primary foreground snapshot is inconclusive.
- `CATEGORY_GAME` is positive classification; undefined metadata falls through to validated Android GameManager `list-modes` support. Negative categories are cached for 24 hours; ambiguous/unsupported classifications are cached for only 60 seconds.
- Every positively identified/explicitly registered game enters the single mandatory Performance profile. The prior per-game profile policy has been removed from Manager UI, Manager API, RootBridge and runtime selection.
- Previous profile is journaled and restored after game exit. Game-to-game switches retain the original profile journal while sending exactly one old-game exit and new-game entry event.
- Android Game Mode PERFORMANCE is applied only where the game/ROM advertises support, using a compare-and-restore journal. Manual mode now supports this path too.

### Game performance / CPU and GPU

- Performance uses the common `performance` governor only when it is advertised and writable/readable on every CPU policy; otherwise it stays on supported `schedutil`. This is governor-only: no CPU min/max frequency locks are written. Android/OEM thermal protection is never bypassed.
- GPU Adaptive defaults ON but remains capability-, conflict-, thermal-, journal- and read-back-gated. It changes only a verified dynamic devfreq governor; unsupported or vendor-specific GPU/DDR nodes remain read-only. No GPU frequency floors/ceilings, DDR OPP forcing, SurfaceFlinger debug properties, or forced 120 Hz changes were introduced.
- The former per-game Frame Stability/FPS target panel is replaced with Hanni Universal Game Stability. Android Game Mode is opportunistic and the universal guaranteed fallback is the Hanni Performance profile request—not a universal FPS cap or FPS intervention.

### Game-entry governor handoff and reconciliation

- The watcher now attempts Hanni's verified Performance governor/profile before invoking Android Game Mode PERFORMANCE. This prevents an early Android GameManager/PowerHAL transition from being immediately overwritten by Hanni's entry apply.
- While a game is foregrounded, governor reconciliation runs at a bounded 10-second interval instead of the 30-second idle interval. The existing no-op read-back fast path avoids conflict scans, journal rewrites and sysfs writes when every CPU policy already matches.
- The change remains governor-only: no CPU min/max locks, GPU/DDR OPP forcing, thermal-policy changes, cache dropping or forced refresh-rate writes. Android/OEM thermal protection remains authoritative.

### Balance+ multitasking

- Balance+ baseline remains `schedutil`; its workload boost is independent from Game Auto and uses a separate configured governor.
- Workload sampling runs at a bounded 2-second cadence. PSI is preferred; legacy kernels such as 4.19 use `/proc/stat`, load, iowait and MemAvailable fallback.
- A boost requires repeated CPU contention, adequate RAM headroom, low I/O wait/pressure, supported governor on every policy, and clear Battery/Thermal Guard state. Two recovery samples release it.
- Game entry releases Hanni-owned Balance+ boost and resets CPU counter baselines; no Balance+ boost runs while a game is active. It will not force LMKD/VM writes or kill background apps. HanniMemory/LMKD controller remains opt-in because its runtime ABI must be verified on the target ROM.
- UI copy now matches the 2-second workload cadence.

### Wi-Fi Scan Throttle / toggle

- Toggle persistence is separated from Android runtime state. A successful preference save does not revert the switch merely because the ROM rejects the runtime write.
- Manager reads actual status using `WifiManager.isScanThrottleEnabled()` on API 30+ with `ACCESS_WIFI_STATE`. Android documents the getter and permission requirement.
- The legacy `Settings.Global` writer is best-effort and accepted only as a preference write; it is not proof of runtime activation. Android's setter is system-restricted (`NETWORK_SETTINGS`), so no hidden permission or false success claim is used. Compare-and-restore only reverts a value Hanni demonstrably changed.

### Notifications / WebView / status icon

- Toast eligibility is restricted to exactly four transition types: entering/exiting Performance and entering/exiting a game. Routine changes, warnings, errors and battery messages remain status-bar notifications. Game-to-game transitions issue one exit/entry pair; retrying recovery cannot spam exit Toasts.
- Manager notification builder uses the dedicated monochrome `ic_stat_hb` small icon.
- Fixed duplicate `const hgoModeState` declaration that prevented the whole WebView script from parsing; both Manager and module WebView copies are identical and pass Node syntax check.

## Host validation

- Full regression suite: **44/44 PASS** (after the CoreNext packaging guard and responsive UI changes).
- Manager/Module synchronization validator: PASS.
- Source manifest: refreshed after the v0.5 build step; current checked-in source inventory is independently hash-verified.
- Shell syntax: checked separately with POSIX `sh -n` / Bash `bash -n` for the new CI cross-build helper.
- Python source compilation: PASS.
- Both inline WebView JavaScript bundles: `node --check` PASS; byte-identical mirror: PASS.
- Safety scan: no active `debug.sf.*` writes, fixed 120 Hz override, CPU/GPU frequency limit writes, or thermal bypass added.

## CoreNext 0.5.0 / Manager responsiveness addendum

- Crate metadata and lockfile are both set to `0.5.0`; runtime protocol reports `hanni-core/0.5.0-next`.
- Supervisor and UI version contracts point to v0.5.0. Transition events avoid sensor scans; sensor snapshots are collected once per sample.
- Added `tools/build-core-next-ci.sh`: host unit tests, Android ARM64 NDK cross-build, ELF machine/version marker verification, stage binary, and refresh manifest. GitHub Actions now calls it in both jobs.
- Integrated packager refuses a stale CoreNext binary unless its ELF contains the v0.5.0 version marker. Package contract test covers both accepted v0.5 and rejected v0.4 fixtures.
- Manager visible status polling is 15 seconds; user actions/page resume remain immediate; notification queue poll remains 2 seconds. Mobile Liquid Glass blur is overridden at the end of the final stylesheet with 3px blur.

## Remaining verification boundaries

- This is a source archive. The local audit runner does not have Rust/Cargo, Android SDK 35, or Gradle, so it did not compile CoreNext 0.5.0 or build a new APK/flashable ZIP. The CI and Termux paths now perform those builds and the packager fails closed when the v0.5 binary is stale. A real CI green run is still required before installation.
- Physical game frametime/FPS, SoC temperature, Android Game Mode behavior, notification presentation and boot/restore behavior must still be verified on the target Redmi 13C/ColorOS port. A governor or Game Mode request is not a guarantee of a fixed FPS.
- Android apps that omit game category metadata and are not exposed by GameManager cannot always be distinguished safely from normal apps. Register such apps with **Tambahkan game**; this is a detection allowlist, not a per-game profile selector.
- Wi-Fi Scan Throttle runtime mutation remains platform-permission dependent; Hanni preserves the preference and reports actual Android readback honestly.
