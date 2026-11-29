> Historical checkpoint: this document describes an earlier source layout/installation workflow. Current releases use `AndroidProject/` as the sole native source and an integrated, signed Manager APK inside the KernelSU ZIP.

# HanniBomb 1.2.3 — synchronization and optimization audit

## Release identity

The visible HanniBomb release version is fixed at **1.2.3** across Android
Manager, WebUI, KernelSU module metadata, Manager API status output, shell
fallbacks, documentation and build artifact names.

Two independent counters are intentionally not the display version:

- Android Manager `versionCode=120`: monotonically increasing update/install
  ordering. This is greater than earlier debug builds 113, 114 and 115, so the
  new APK can update those builds without changing the visible 1.2.3 label.
- KernelSU `versionCode=207`: Manager/RootBridge module API contract. It is
  not a release version. It must only change together with a coordinated API
  migration and compatibility tests.

## Synchronization surfaces audited

- Gradle application ID, display version and update code.
- KernelSU `module.prop` identity, display version and API code.
- HanniModuleContract Java constants and mirrored native-source contract.
- RootBridge accepted API range and action allow-list.
- Manager API status version and module status fallback values.
- WebUI title, version pill, runtime status fallback and API compatibility gate.
- Android app WebUI versus module companion WebUI byte-for-byte.
- Android native Java bridge, notification relay, boot receiver, gallery client
  and contract mirrors versus KernelSU `native-source/` copies.
- Status-bar icon, colour notification photo and recommendation preset mirrors.
- Source manifest path set, file sizes and SHA-256 hashes.
- KernelSU package layout and member checksums.

## Build and safety behavior retained

The app and module remain separate install artifacts. The KernelSU module does
not embed or overwrite the Manager APK. RootBridge accepts structured commands
and retains its allow-list; Manager/native and shell components continue using
the same active/update RootBridge paths. Optional hardware controls remain
conservatively gated. Android/OEM/kernel thermal safety is not disabled.

## Regression tests executed

- `test_game_detection_integration.sh`
- `test_memory_ownership_reconcile.sh`
- `test_notification_config_events.sh`
- `test_profile_guard_logic.sh`
- `test_recommended_settings_migration.sh`
- `validate_manager_module_sync.py`
- `update_source_manifest.py --check`
- Shell syntax checks for module and tool scripts.
- Python AST/compile checks and Node syntax check for inline WebUI JavaScript.
- Byte equality checks for all required WebUI, Java, notification artwork and
  recommended preset mirrors.
- KernelSU ZIP CRC and source-member content checks.

All of the checks above passed during this audit.

## Not claimed as complete

This environment does not have Android SDK/Gradle installed, so no new APK was
compiled here. Static/regression tests do not prove live KernelSU root access,
actual CPU/GPU profile writes, target-ROM background survival, game detection
on a running device, or status-bar notifications on the target ROM. Those
require installing the paired artifacts on the phone and collecting runtime
logs. `hanni-core-next` remains staged according to the source's shadow-mode
configuration; this audit does not claim it is active on-device.
