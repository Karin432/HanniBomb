# HanniBomb 1.2.3 — permanent release line

This synchronized source bundle contains the Android Manager and its paired
KernelSU module. It is a development/source archive, not itself a flashable ZIP.

## Components
- `AndroidProject/` — Android Manager source, WebView UI, gallery picker,
  RootBridge integration, and native notification relay.
- `KernelSUModuleSource/` — KernelSU runtime, Manager API, RootBridge, mirrored
  WebUI, Core executables, safe configuration defaults, and license notices.
- `tools/validate_manager_module_sync.py` — validates app/module commands,
  version contract, WebUI mirrors and source-manifest integrity.
- `tools/test_*.sh` — profile, Game Auto, memory ownership, notification,
  RootBridge backpressure, foreground-service lifecycle, auto-install safety and release-package guard tests.
- `tools/build-termux-release.sh` — validates/tests, builds a signed release APK (requires the user's private release keystore), and embeds it into one integrated KernelSU module ZIP.
- `tools/build-termux-debug.sh` — optional debug build for development only.

## Permanent version policy
| Component | Display version | Internal/API code |
|---|---:|---:|
| Android Manager | **1.2.3 (permanent)** | `versionCode=122` |
| KernelSU module | **1.2.3 (permanent)** | `versionCode=211` (Module API) |

The visible release version deliberately remains 1.2.3. Android `versionCode`
is an internal monotonic update counter and may increase without changing the
visible release version. KernelSU `versionCode=211` is the Manager/module API
contract; it is not a release version and must only change with a coordinated
RootBridge/API migration.

## Synchronization contract
The app WebUI and module companion UI are byte-identical. Android Java,
manifest and drawable sources are maintained once under `AndroidProject/`;
the module ships only the signed Manager APK, not a duplicate Java source tree.
The source manifest records SHA-256 digests for every tracked source file.

## Install workflow
1. Follow `BUILD_IN_TERMUX.md` and prepare `AndroidProject/keystore.properties` with the existing private release key.
2. Keep the properties file and keystore private; `tools/validate_release_signing.py` rejects blank/placeholders or a missing keystore before Gradle runs.
3. Run `sh tools/build-termux-release.sh`.
4. Flash `HanniBomb-1.2.3-Integrated-KernelSU-Module.zip` through the KernelSU Manager.
5. The module installer verifies and installs the bundled release APK as a normal user app; the service retries after Android boot if PackageManager was not ready during flashing.
6. Open HanniBomb Manager and grant Superuser when KernelSU prompts.

The standalone signed APK is also copied to Download as a backup. The module
installer never uninstalls an existing Manager and never uses downgrade flags.
If the installed app has a different signing certificate, it leaves the app and
its data untouched and reports a manual signature conflict. Uninstalling the
module deliberately leaves the Manager app/data installed; remove it yourself
from Android Settings if you also want to delete its user data.

## Runtime behavior and safety
- Game Auto can switch a verified game session to Performance, then restore
  the selected non-game profile, including the unified Balance+ profile.
- The main CPU profile set is **Balance+**, Performance, and Battery Saver.
  Balance+ unifies daily responsiveness and multitasking on one persistent
  `GOVERNOR_BALANCED` baseline. Adaptive Workload may request a temporary
  Performance governor only after confirmed CPU pressure and RAM/I/O headroom.
  Legacy `PROFILE=multitasking` and `GOVERNOR_MULTITASKING` values migrate to
  Balance+; HanniMemory's optional VM/LMKD Multitasking preset remains separate.
  Android/OEM/kernel thermal protections stay active.
- The stripped legacy Core binary is quarantined and is never launched, queried,
  or used as fallback. Only validated CoreNext may run; Shell Engine remains the
  authoritative runtime when CoreNext is unavailable or rejected.
- Feature/profile/game events use one rolling silent Android status notification
  with the Hanni monochrome status-bar glyph; new events replace its text instead
  of stacking shade rows. Bottom-floating WebUI toasts are disabled; brief action
  feedback remains in the in-page status panel. Android permission, channel
  preferences and OEM background policies remain authoritative.
- When event notifications are switched OFF, stale feature events are pruned
  and only the final OFF lifecycle confirmation is retained/delivered. The
  notification-only persistent bridge also preserves the final OFF event after
  module disable/removal; it cannot execute tuning commands.
- The Android app uses a thin Activity + Liquid Glass WebView + allow-listed
  structured RootBridge. Root calls use a 2-worker / 24-queue executor; the
  module watcher remains the sole tuning executor and CoreNext remains advisory.
- Foreground WebView and background relay share `HanniNotificationCenter` and
  one durable event-ID ledger. Toast intent travels inside the notification
  queue record; Toast scheduling is attempted before the durable posted marker,
  and a rejected main-Looper enqueue releases the claim for retry. Legacy queue
  records default to no Toast. Android/OEM may still suppress or defer Toast UI.
- RootBridge work is bounded to 2 active workers and 24 queued requests; excess
  requests report a busy response rather than spawning unbounded threads.
- CPU Governor Control is enabled in the recommended baseline. Game Auto applies
  the configured Performance governor independently from Android Game Mode after
  all CPU policies pass capability/conflict checks and the rollback journal is
  committed. HanniBomb does not write CPU min/max frequency limits or disable
  Android/OEM/kernel thermal safety.
- HanniMemory reports applied, partial, unsupported, blocked and cancelled
  outcomes separately. Unsupported kernel nodes are skipped while independent
  supported controls continue; user-enabled features remain available.
- On Manager session start, stale queued events are discarded so old events do
  not replay in a burst. New events use durable delivery claims and idempotent ACK.
  The background relay retains the separate foreground-service disclosure required by Android.
- GPU, LMK/VM, whitelist, touch and advanced network controls remain separately
  guarded by their own settings and capability checks; unsupported interfaces
  are not written merely because another control is available.

## Latest patch status
See `PATCH_REPORT_1.2.3_COMPLETE.md` for the 2026-11-27 remediation record.
The report supersedes earlier audit notes about the combined Balance +
Multitasking profile and executable legacy Core fallback.

## Validation boundary
Static validation proves source pairing, command references, syntax and
regression scenarios. It does not prove runtime behavior on a specific ROM.
Root access, profile writes, app background survival, notification display,
boot behavior and game detection still require on-device verification.


## Reliability hotfix and device validation
- [CHANGELOG_STATUS_NOTIFICATION_GAME_SPEED_2026-11-24.md](CHANGELOG_STATUS_NOTIFICATION_GAME_SPEED_2026-11-24.md) — automatic status refresh, single rolling status-bar notification, stale queue cleanup, and faster Game Auto detection.
- [CHANGELOG_HOTFIX_2026-11-24.md](CHANGELOG_HOTFIX_2026-11-24.md) — OFF/REMOVE notification bridge, bounded RootBridge, and truthful Foreground Service startup state.
- [FINAL_RELEASE_VALIDATION_1.2.3.md](FINAL_RELEASE_VALIDATION_1.2.3.md) — host-side validation results and explicit release limitations.
- [DEVICE_VALIDATION_PLAN.md](DEVICE_VALIDATION_PLAN.md) — manual Redmi 13C install/reboot/Game Auto/notification/recovery acceptance plan.


## AZenith runtime & responsiveness patch (2026-11-25)
- A root-side runtime supervisor identity-checks and restarts the module-owned Shell Engine watcher if it exits. It is independent from the Manager task; Android explicit Force stop remains an OS boundary.
- Manager refreshes authoritative status immediately on Activity resume, WebView load, and after successful feature/profile commands. Normal visible refresh is a 15-second single-flight check; successful actions and Activity resume still refresh immediately.
- Performance profile transitions avoid the disabled/no-journal HanniMemory pass and skip governor reconciliation writes/conflict scans when all CPU policies already read back the requested governor. Hardware performance still requires on-device validation.
- See `CHANGELOG_AZENITH_RUNTIME_RESPONSIVENESS_2026-11-25.md` and `AZENITH_RUNTIME_RESPONSIVENESS_VALIDATION_2026-11-25.md`.

## Intent-aware Android Toast policy (2026-11-26)
- Brief authenticated Android Toasts remain enabled for explicit Manager profile/feature changes when delivery occurs after the app backgrounds, verified Game Auto entry/exit, and critical warnings.
- Passive watcher, boot, service, and Adaptive Workload profile changes remain in the status-bar event relay without unsolicited Toasts. Read-only status/diagnostic calls cannot authorize a Toast.
- The event channel is `hannibomb_hb_status_v4` at `IMPORTANCE_DEFAULT`, with sound and vibration disabled; legacy v2/v3 event channels are retired.
- See `CHANGELOG_FIX_IDLE_GAME_AUTO_TOAST_2026-11-26.md` and `AndroidProject/NOTIFICATION_RELAY.md`.
