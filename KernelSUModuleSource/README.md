# HanniBomb KernelSU Module 1.2.3 · API 211

This directory is the KernelSU runtime half of the permanent HanniBomb 1.2.3
release line. The paired Android Manager source is in the sibling
`AndroidProject/` directory.

## Version contract
- Display/release version is permanently **1.2.3** in the Manager, WebUI,
  module metadata, status output, and build artifact names.
- Android Manager `versionCode=122` is an internal, monotonically increasing
  installation/update counter. It is not a user-facing release version.
- KernelSU `module.prop versionCode=211` is the Manager/module API contract,
  not a release number. The current coordinated Manager/RootBridge schema is API
  211; increment it only with a fully synchronized migration.
- The validator and source manifest enforce these values before packaging.

## Runtime contents
- `module.prop`: module ID `hannibomb`, display version `1.2.3`, API
  `versionCode=211`.
- Lifecycle entry points: `action.sh`, `post-fs-data.sh`, `service.sh`,
  `uninstall.sh`.
- Runtime policy/API: `common.sh`, `integrations.sh`, `watcher.sh`,
  `core-supervisor.sh`, `runtime-supervisor.sh`, `fpsgo-runner.sh`, `manager-api.sh`, and helpers.
- `bin/hanni-core-next`: the only candidate eligible for launch after ELF,
  machine, version and event-state validation. `bin/hanni-core` is a stripped
  legacy binary retained only for safe identification/retirement of an already
  running old process; it is quarantined and never executed or queried.
- `companion/root_bridge.sh`: structured root-side command bridge called by
  the Manager application.
- `companion/install_manager.sh` and root `customize.sh`: SHA-256-verified,
  data-preserving install/retry path for the embedded release Manager APK.
- Root workers launch independently of the service-hook shell. A root runtime supervisor identity-checks and restarts the authoritative Shell Engine watcher if it exits unexpectedly. The Manager foreground relay is `stopWithTask=false` / `START_STICKY`. Current notification events carry a Toast-intent bit in the same durable queue record as their title/message; foreground WebView and background relay use one native NotificationCenter and event-ID ledger. Toast appears only after successful status-bar delivery, a committed delivery marker, explicit event eligibility, and Manager being backgrounded. Explicit Manager mutations, verified Game Auto transitions and critical warnings may qualify; passive watcher/service/boot/Adaptive Workload events are status-bar-only. The prior authenticated receiver/token route remains compatibility-only.
- `companion/appui/`: WebUI and assets mirrored byte-for-byte from Android.

## Profile and game behavior
- The main CPU profile set is Balance+, Performance, and Battery Saver.
  Balance+ unifies daily responsiveness and multitasking on the shared
  `GOVERNOR_BALANCED` baseline. Legacy `PROFILE=multitasking` maps to `balanced`;
  the old `GOVERNOR_MULTITASKING` value is imported when the old Multitasking
  profile was active, or when no explicit `GOVERNOR_BALANCED` value exists;
  otherwise the explicit Balance governor is preserved.
- HanniMemory's optional VM/LMKD `MEMORY_PROFILE=multitasking` remains a distinct
  memory preset. With `MEMORY_PROFILE=auto`, the unified Balance+ selection uses
  that profile only when the optional Memory Controller is explicitly enabled.
- A verified game session can temporarily select Performance and apply the
  configured CPU governor independently of Android Game Mode after all CPU
  policy capability/conflict checks and journal preparation pass. It then
  restores Hybrid with the saved non-game base profile after exit.
- CPU Governor Control is enabled in the recommended baseline. HanniBomb does
  not write CPU min/max frequency limits, disable thermal protections or bypass
  Android/OEM/kernel throttling. Unsupported governors are reported rather than silently replaced.
- HanniMemory distinguishes applied/partial/unsupported/cancelled states; it
  skips unavailable optional kernel interfaces and continues independent
  supported domains without masking real write/read-back failures.
- Free Fire MAX (`com.dts.freefiremax`) is included in the default package list.

## Notifications and background relay
- Module events are queued and delivered through the Android Manager's
  `NotificationManager` relay; shell code does not issue Android notifications.
- Foreground and background delivery share an atomic durable claim ledger;
  event ACK is idempotent, and an incomplete `.tmp` queue item is never polled
  or acknowledged. A fresh Manager session discards stale queued events before polling. A single
rolling Android notification replaces older event content rather than stacking
multiple rows; the Android notification shade still retains the active item.
- Adaptive polling uses a shorter interval while events are pending and backs
  off while idle/blocked. Android permission, channel, force-stop and OEM
  background restrictions remain user-controlled.

## App pairing and installation
The signed release Manager APK is embedded by `tools/package_kernelsu_module.py`
inside `companion/HanniBombManager.apk`. KernelSU's `customize.sh` hook attempts
to install it as a normal user app (`com.hannibomb.manager`) during flashing;
`service.sh` retries after Android boot if PackageManager was temporarily
unavailable. The helper validates a SHA-256 sidecar, skips newer versions, revalidates equal-version installs with PackageManager,
never uses downgrade flags, and never uninstalls an existing
app on signature mismatch. Existing app data is therefore preserved. The
standalone APK is also emitted as a backup. Uninstalling the module leaves the
Manager app installed intentionally; remove it separately in Android Settings
only when you also intend to remove its app data.

## Audit patch included in permanent 1.2.3 line
- Android abbreviated `package/.Activity` records are parsed and candidates
  behind the Manager overlay are considered only with positive game-category
  evidence or explicit package allowlisting.
- Game Auto exposes fresh session state, retries incomplete Performance
  application, and restores the pre-game Hybrid base profile.
- The recommended baseline is applied once with a pre-migration backup while
  preserving custom game packages and unrelated user settings.
- Notification queue delivery and blocked permission/channel states are
  diagnosed separately.


## AZenith-style runtime resilience & status refresh
`runtime-supervisor.sh` runs as a separate root worker and restarts `watcher.sh` only when its PID/cmdline identity is missing or dead. It stops when the module receives `disable` or `remove`. This does not bypass Android Settings → Force stop and does not guarantee that ColorOS will keep the Manager's app-owned foreground relay alive under all OEM policies.

The Manager requests a fresh RootBridge status on Android Activity resume and WebView page completion. Successful actions request an immediate authoritative read; a visible 15-second single-flight refresh remains as a safety net. Successful actions and Activity resume still refresh immediately; notification queue polling remains 2 seconds.

## 2026-11-27 remediation status
- Notification OFF prunes queued feature events and permits only the final lifecycle confirmation through both RootBridge and the native background relay.
- Core legacy execution/fallback is disabled; only validated CoreNext may launch, with Shell Engine remaining authoritative.
- Release signing preflight validates all four required properties and a real non-empty keystore file before Gradle.
- Run `python3 ../tools/validate_manager_module_sync.py` and every `../tools/test_*.sh` before creating a release. Device verification is still required.


## CoreNext 0.5.0 responsiveness and multi-signal advisor

- CoreNext transition events now update only the durable event journal; full sensor/PSI collection and learning persistence run on explicit SAMPLE ticks.
- Telemetry collection reads battery, thermal zones, meminfo, load and PSI once per sample and serializes from the same cached snapshot.
- Supervisor pauses CoreNext sensor sampling while a game is active; Shell Engine and its thermal guard remain authoritative.
- The bounded local advisor combines normalized load, CPU PSI and IO PSI with EWMA context. It remains advisory and never writes governors, frequencies, GPU, thermal or sysfs controls.


### CoreNext v0.5 binary provenance
The source archive intentionally does not ship the stale v0.4 executable. `build-core-next-termux.sh` or `tools/build-core-next-ci.sh` must compile `hanni-core/0.5.0-next` for AArch64 Android and stage it at `bin/hanni-core-next`. The integrated packager rejects a missing, non-AArch64, or version-mismatched binary. Until the new binary is built, the module keeps the existing Shell Engine active and does not launch CoreNext.
