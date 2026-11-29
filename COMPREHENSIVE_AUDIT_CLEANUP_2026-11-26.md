# HanniBomb 1.2.3 — comprehensive source audit and cleanup (2026-11-26)

## Scope
Audited the `HanniBomb-1.2.3-Intent-Aware-Toast-Fix-Source.zip` source archive: KernelSU shell runtime, Manager Java/manifest/Gradle source, mirrored WebUI/assets, CoreNext Rust source, packaged ARM64 Core binaries, build/package scripts, tests, release metadata, and documentation. No device or booted KernelSU runtime was available in this audit environment.

## Cleanup performed
- Removed `AndroidProject/app/src/main/assets/appui/ic_stat_hb.png` and `KernelSUModuleSource/companion/appui/ic_stat_hb.png`. These copies had no HTML/Java asset consumer; the real monochrome notification glyph remains at `AndroidProject/app/src/main/res/drawable-nodpi/ic_stat_hb.png` and is the only native status-icon resource. The validator now prevents the unused WebUI copies from returning.
- Updated `AndroidProject/NOTIFICATION_RELAY.md`: active event channel is v4 at `IMPORTANCE_DEFAULT` (silent/no vibration), not the retired v3 low-importance channel; documented intent-gated Android Toast behavior.
- Updated the root and module READMEs to document current Toast eligibility and status-bar-only passive transitions.
- Regenerated `SOURCE_MANIFEST.json` after cleanup.

## Items inspected and intentionally retained
- `bin/hanni-core` is not dead code: `core-supervisor.sh`, `common.sh`, and uninstall/recovery paths explicitly retain it as the legacy fallback. `LEGACY_CORE_PROVENANCE.md` correctly records that its matching source is unavailable, so it cannot be reproduced or source-audited from this bundle.
- `bin/hanni-core-next`, `core-next/Cargo.lock`, and the native Termux builder are required for the staged CoreNext path. CoreNext remains read-only/advisory; Shell Engine remains authoritative.
- App/module WebUI and artwork mirrors remain byte-identical by design; module packaging includes its companion UI. The avatar copies serve different consumers (WebView and Android notification large icon).
- The paired Gale preset, license texts, build scripts, regression tests, and historical changelog/audit records remain useful and referenced by validation/release history.
- No stale `.apk`, `.zip`, `local.properties`, `keystore.properties`, Gradle build/cache directory, backup, temp, or log file was present in the submitted source archive. Audit-generated Python `__pycache__` files were removed before repackaging and are excluded from the manifest.

## Host validation
- ZIP CRC/integrity: PASS.
- Manager/module synchronization and allow-list checks: PASS.
- Source SHA-256 manifest check: PASS after regeneration.
- Shell syntax checks: PASS for all packaged shell scripts.
- Python bytecode compilation: PASS for all `tools/*.py` (generated cache removed afterward).
- Regression suite: PASS, all 29 `tools/test_*.sh` scripts. This includes authenticated Toast intent policy, foreground game detection, Core event bridge, profile guard, notification reliability, auto-install safety, RootBridge bounds, and integrated package contract.
- Integrated module package contract: PASS in host test with a synthetic signed-APK fixture; exact member set, ZIP CRC, executable permissions, package/version metadata, embedded APK SHA-256 all passed. This is not a real release APK.

## Boundaries / remaining device checks
- This environment does not provide native ARM64 Termux Rust/Cargo, Android SDK Platform 35, Gradle 8.9/8.10, JDK 17, or the user's private release keystore. Therefore CoreNext ARM64 rebuild and real signed Manager release build were not run here.
- ARM64 ELF metadata of both packaged Core binaries was inspected, but binaries were not executed on target hardware. Legacy `hanni-core` source provenance remains incomplete.
- Target-device / OEM-ROM runtime checks remain necessary: install/update signature continuity, boot worker lifecycle, current game foreground detection, manual-action Toasts, no passive idle Toasts, Game Auto entry/exit, status-bar notification permissions/channel behavior, and uninstall/recovery.

## Version contract
Visible version remains `1.2.3`; Manager `versionCode=120`; KernelSU Module API `versionCode=207`. No performance caps, thermal bypass, feature removals, or profile semantics were changed by this cleanup.
