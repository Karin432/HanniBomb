# HanniBomb 1.2.3 — Comprehensive Source Audit & Integrated Manager Installer

**Audit date:** 2026-11-24  
**Public version:** 1.2.3 (unchanged)  
**Android Manager:** `com.hannibomb.manager`, `versionCode=117`  
**KernelSU Module API:** `versionCode=204` (unchanged)

## Executive result

The uploaded Reliability Hotfix source has been audited and patched for the requested single-ZIP installation workflow. The release build now creates one KernelSU module ZIP containing the signed release Manager APK. KernelSU's `customize.sh` hook attempts to install the app as a normal user application while the module is flashed; the module's `service.sh` retries in a detached background process after Android reports `sys.boot_completed=1` if PackageManager was unavailable during the flash.

**This source archive is not itself a flashable integrated module ZIP.** The audit environment has no Gradle, Android SDK, `apksigner`, or release APK, and cannot access the user's private signing key or Redmi 13C through ADB. The final signed APK and integrated flashable ZIP must be produced by `tools/build-termux-release.sh` in the user's Termux environment. No placeholder APK or synthetic test APK is shipped as a release artifact.

## Findings and fixes

### 1. Manager was not integrated in the module ZIP

The prior source packager explicitly rejected a Manager APK input and the module service stated that companion app installation was skipped. As a result, installing the module ZIP could not install the Manager application.

**Fixed:**
- Added `KernelSUModuleSource/customize.sh` as the KernelSU install hook.
- Added `KernelSUModuleSource/companion/install_manager.sh` as a shared, idempotent installer.
- Updated `tools/package_kernelsu_module.py` to require a real signed APK, verify it with `apksigner`, inspect its compiled Android manifest, and embed the exact APK bytes plus a SHA-256 sidecar.
- Updated `tools/build-termux-release.sh` to build the signed APK first and then create one integrated KernelSU ZIP. Debug builds no longer create a misleading module ZIP without the production Manager.
- Updated module `service.sh` to retry a failed/temporarily unavailable installation after boot, in a detached process that does not delay the tuning/service startup path.

### 2. Installer safety and reliability

The new installer:
- Fixes production package identity to `com.hannibomb.manager` and expected Android `versionCode=117`.
- Uses fixed production paths; test-only path overrides are accepted only when explicit host-test mode is enabled.
- Verifies APK SHA-256 from the module before use and verifies the staged APK again after copying to `/data/local/tmp`.
- Uses `pm install -r --user 0`, with `cmd package install -r --user 0` fallback. It does not use `-d` and does not call `pm uninstall`.
- Skips installation when a newer Manager version is already installed.
- Skips repeated PackageManager work on later boots only when the installed `base.apk` is byte-identical to the embedded APK. A same-version but different APK still goes through PackageManager signature verification.
- Serializes concurrent attempts with a lock and detects stale PID reuse by checking the recorded process command line.
- Stores its own lock, log and signature-conflict marker under `/data/adb/hannibomb/manager-installer`; it does not change permissions on the shared `/data/adb/hannibomb` data root.
- On a signing-certificate conflict, preserves the currently installed Manager and all its data. It records the conflicting APK hash to avoid repeating the same failed attempt at every boot.
- Leaves the Manager installed when the KernelSU module is uninstalled. Removing the app remains an explicit Android Settings action, avoiding unintended app-data deletion.

**Signing-key requirement:** updating an already-installed Manager requires the same release signing key used for that installed app. If a different key is supplied, Android rejects the update; this installer intentionally preserves the existing app/data rather than silently uninstalling it. Keep the private keystore local and do not upload it.

### 3. Source cleanup

Removed the obsolete `KernelSUModuleSource/native-source/` directory (12 files): 10 files were byte-identical copies of native Java/manifest/image sources already maintained under `AndroidProject/`; the remaining README and manifest-merge fragment were superseded by the actual Android manifest and current build documentation. `AndroidProject/` is now the only authoritative native Java, manifest and Android resource source.

Retained mirrored assets that are actually consumed by both runtimes:
- The WebView `index.html`, mascot/banner, floral backgrounds and avatar assets are needed in both the Manager APK and the module companion WebUI.
- Notification status/large-icon assets have distinct Android resource and WebUI use sites.
- The GALE recommendation preset is mirrored because the source documentation/build validator and module runtime need their respective paths.
- `fpsgo-runner.sh` remains because recovery/uninstall compatibility code references it. `gaming-audit.sh` and `hardware-capability.sh` remain as useful read-only diagnostics.

The source tree contains no generated `.apk`, `.class`, `.pyc`, `__pycache__`, `.bak`, `.old`, `.orig`, `.tmp` or `.log` build residue at packaging time. Historical audit/changelog Markdown files are retained as provenance, with older source-layout checkpoints explicitly marked historical.

### 4. Version contract

| Component | Version | Code |
|---|---:|---:|
| Manager | 1.2.3 | Android `versionCode=117` |
| KernelSU module | 1.2.3 | Module API `versionCode=204` |

No display-version or Module API change was made.

## Host-side validation

The following checks passed on 2026-11-24:

- **23/23** regression test scripts passed.
- **43/43** shell scripts passed `sh -n` syntax validation.
- The CoreNext build helper passed `bash -n`.
- **3/3** Python tools passed `py_compile`.
- **3/3** Android XML files parsed successfully.
- **2/2** inline WebView JavaScript blocks passed Node.js syntax checks.
- Source manifest verified **118 tracked files** and all SHA-256 digests (including this audit report).
- Manager/module synchronization validator passed: 72 RootBridge actions, 50 WebUI command references and 15 native bridge methods matched.
- Integrated package contract test created a synthetic APK only as a host test fixture; it verified the binary-manifest parser, package/version checks, embedded bytes, APK SHA sidecar, ZIP CRC, exact member set, Unix permissions and ARM64 ELF headers. Its `apksigner` command is stubbed for host testing, so this test does **not** claim cryptographic verification of a production APK.
- The real release build script runs Android `apksigner verify --verbose` against the actual signed release APK before packaging.

## Not verified in this environment

- No real signed release APK or flashable integrated module ZIP was generated here.
- No KernelSU installation, PackageManager APK installation, app launch, reboot retry, app upgrade, signature-conflict case or module uninstall was executed on the Redmi 13C.
- No physical Game Auto, CPU governor, notification status-bar, boot recovery, or OEM background-policy test was possible.
- Java/Android compilation was not executed because Gradle and Android SDK are unavailable in this environment.

## Build and install on the device

1. Extract this source archive in Termux's private `$HOME` directory.
2. Use the same private release keystore as the currently installed production Manager if you want an in-place update. Copy `AndroidProject/keystore.properties.example` to `AndroidProject/keystore.properties` and edit the local copy; do not share it.
3. Ensure JDK 17, Android SDK Platform 35, Gradle 8.9/8.10.x, Python 3, Termux ARM64 `aapt2` where required, and Android `apksigner` are available.
4. From the source root, run `sh tools/build-termux-release.sh`.
5. The script emits `HanniBomb-Manager-1.2.3-release.apk` as a separate backup and `HanniBomb-1.2.3-Integrated-KernelSU-Module.zip` as the single flashable package in `~/storage/shared/Download/`.
6. Flash the integrated ZIP from the KernelSU Manager while Android is running (not from a custom recovery). Confirm the Manager is installed, launch it, and grant its Superuser request.
7. Run the manual acceptance plan in `DEVICE_VALIDATION_PLAN.md`: fresh install, same-key upgrade, reboot/retry, Game Auto across profiles, status-bar notifications, Manager process/background behavior, module disable/remove and recovery.

KernelSU documents that `customize.sh` is sourced after module extraction and default permission/context setup, and that the KernelSU module installation workflow is intended for the KernelSU Manager rather than a custom recovery. See the official [KernelSU module guide](https://kernelsu.org/guide/module.html).
