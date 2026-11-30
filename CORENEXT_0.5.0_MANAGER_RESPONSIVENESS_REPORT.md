# HanniBomb 1.2.3 / Module API 211 — CoreNext 0.5.0 + Manager responsiveness

## Scope

This is an updated source/build bundle, not a flashable KernelSU ZIP. Public app/module version remains `1.2.3`; Manager `versionCode` remains `122`; module API remains `211`.

## Changes

### Manager and Liquid Glass

- Dashboard status polling changes from 3 seconds to 15 seconds while visible. Successful actions, Activity resume, and WebView page completion still request immediate status, so manual controls do not wait for the periodic poll.
- Notification queue delivery remains separate and adaptive (idle/background relay 8 seconds; pending events 2 seconds; blocked/failure 20 seconds). The visible WebView owns delivery while the Activity is foregrounded.
- Mobile Glass blur is overridden in the final stylesheet at 3px with a lighter shadow pass; this keeps the appearance while reducing phone-sized WebView GPU/overdraw cost.
- Android hardware acceleration is explicitly enabled in the application manifest.
- Core advisor UI now displays the workload score and CPU/I/O pressure EWMA values from the v0.5 telemetry.

### HanniCoreX Next 0.5.0

- Crate metadata and lockfile move to `0.5.0`; runtime protocol is `hanni-core/0.5.0-next`.
- Lifecycle events (`GAME_START`, `GAME_END`, `PROFILE_CHANGE`, etc.) only update the small durable event journal. They no longer trigger full `/proc`, PSI and thermal-zone scans or rewrite AI/policy snapshots.
- Full telemetry collection runs on explicit sample ticks. Each sample reads battery, thermal zones, `/proc/meminfo`, load, PSI and uptime once and serializes from the same snapshot.
- Core supervisor pauses CoreNext sensor sampling while a foreground game owns the context. Game Auto, Shell Engine and thermal guard remain independent and authoritative.
- AI advisor v3 combines normalized per-core load, CPU PSI, IO PSI and memory pressure with bounded online EWMA context. It exposes a 0–100 workload score plus CPU/I/O pressure EWMA metrics. It is local statistical analysis, not an LLM and not a device-control executor.
- CoreNext remains read-only shadow mode. It does not write governors, CPU/GPU frequencies, thermal nodes, Android properties, SurfaceFlinger settings or memory-killer controls.

### Binary/build safety

- The stale prebuilt CoreNext v0.4 executable has been removed from this source bundle. No fake replacement binary is included.
- `tools/build-core-next-ci.sh` runs Rust formatting and host unit tests, cross-compiles `aarch64-linux-android` with Android NDK 27.2, checks ELF64/AArch64 and the v0.5 version marker, stages the binary and refreshes the manifest.
- GitHub Actions invokes the CoreNext builder in both verify/debug and signed-release jobs before validating the final source manifest or packaging.
- The ARM64 Termux builder compiles and verifies the v0.5 binary before the release script packages the module.
- The integrated packager refuses a missing, non-AArch64 or version-mismatched CoreNext binary. It cannot silently ship v0.4 under a v0.5 label.
- Termux release flow builds CoreNext before the final manifest check, so an old binary left by an overlaid source update is replaced first.

## Validation performed in this environment

- Manager/module synchronization validator: PASS.
- Source manifest: **158 files**, SHA-256 verified.
- Regression suite: **44/44 PASS**.
- POSIX shell syntax: **64 files PASS**; Bash syntax: **2 files PASS**.
- Inline WebView JavaScript syntax test: PASS; both WebView mirrors are byte-identical.
- Python tools: `py_compile` PASS.
- GitHub Actions workflow YAML parsed; both jobs invoke the CoreNext Android cross-build step.
- Package contract: valid v0.5 AArch64 fixture accepted; stale v0.4 fixture rejected; embedded Manager APK hash/ZIP CRC/permissions checked. The fixture does not test cryptographic APK signing.

## Not built or device-verified here

This execution environment has no `rustc`, `cargo`, Android SDK or Gradle. Therefore it did **not** compile CoreNext 0.5.0, build a new Manager APK, or create a flashable KernelSU release ZIP. Those steps are now explicit in GitHub Actions and the ARM64 Termux release script; a successful CI run is required before installation.

No real-device FPS/frametime, touch latency, thermal, battery, boot or Game Mode measurements were possible here. A governor request or Game Mode hint is not a guarantee of a particular FPS. Android/OEM thermal protection remains authoritative.
