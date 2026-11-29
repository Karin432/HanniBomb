# Third-party notices and design references

## AyundaRisuColorEnhancer — display-color method reference
- Project: https://github.com/LoggingNewMemory/AyundaRisuColorEnhancer
- Upstream license: MIT; full license text is preserved in `licenses/AYUNDARISU_MIT_LICENSE.txt`.
- Reference: SurfaceFlinger transaction `service call SurfaceFlinger 1022 f <scale>` and a simple 1.0×–2.0× slider with an off/restore control.
- HanniBomb implements its own shell functions, journal, validation, rollback, conflict check, and UI. The upstream `ayunda.js`, images, APK, CSS, and shell scripts are not copied.
- Display scaling is ROM/SurfaceFlinger-dependent; an IPS panel remains IPS and the scale is not a hardware OLED conversion.

## PingPimp — network-control UX reference only
- Project: https://github.com/fuckyoustan/PingPimp
- Upstream license: Apache License 2.0.
- Reference: compact preset selection, supported TCP congestion-control picker, and Private DNS provider selection.
- No PingPimp source code, stylesheet, image, binary, shell script, or asset is included. HanniBomb keeps its independently written, allow-listed TCP sysctl operations and Android Private DNS transaction/restore functions.
- Aggressive or device-specific PingPimp boot operations (Wi-Fi power-save changes, qdisc replacement, txqueuelen, route-cache flush, service stops, WLAN log deletion, forced IPv4, IRQ/softirq changes, and app isolation) are deliberately not imported.

These references do not imply endorsement by either upstream author.


## GED_FPSGo_MTK — FPSGo behavior reference only
- Project: https://github.com/sanndyrmdhn/GED_FPSGo_MTK
- Reference reviewed: README.md and service.sh; repository uses GED/FPSGo sysfs nodes and identifies MediaTek + Mali as its target.
- HanniBomb does not copy upstream scripts. It implements a narrow, independent runtime probe and game-scoped `boost_ta` control with backup/read-back/restore. GED, PPM, GPUFreq limit tables, RTMM, thermal and undocumented FPSGo controls are not modified.
- No explicit license file was found in the inspected repository root; no upstream code is redistributed.



## Legacy KamiGO / FPSGO — retired in Build180
- Historical provenance: `[KamiGO] FPSGO Tweak for MediaTek`, version 3.9 / versionCode 35, original author kaminarich. The executable was supplied in an earlier user ZIP and was previously stored as `bin/hannibomb-fps-engine`.
- Build180 removes the native executable and its apply path because static review identified FPSGO `pwrite`, permission `chmod`, debugfs/fallback scan and mount behavior without a complete value/permission rollback journal. The old `boost_ta` journal restore routine remains solely to recover values from prior installations.
- No upstream executable or source code is redistributed in Build180. The original package did not include an identified license file.
- Supported alternative: Android Game Mode through the documented `cmd game` interface, but only for games and devices that advertise the corresponding mode. This is not a direct replacement for vendor FPSGO; unsupported titles are skipped.

## UC Touch Optimization for MTK V2 — reference only
- Project: `UC-YT-OFFICIAL/UC-Touch-Optimization-For-Mtk`; module listing: https://magisk.dev/modules/uc-touch-optimization-for-mtk/
- The listing describes a 3.49 KB V2 property-based package: `debug.hwui.use_hint_manager=true`, `debug.sf.frame_rate_multiple_threshold=120`, and SurfaceFlinger late durations of 5,000,000 ns. These settings are not a touchscreen driver/sampling-rate change and do not guarantee 120 Hz or 5 ms touch latency.
- The GitHub repository currently exposes README documentation only; no installer/source ZIP was available in the repository listing reviewed. HanniBomb therefore does not synthesize or inject the vendor `build.prop` overlay.

## UC Touch Optimization V2 — user-supplied package audited, not bundled
- User-supplied file: `V2.Touch.zip` (SHA-256: `dcbbfb4d0cbc51fcd1fe678d624e0a000e72da037e2c51258ed151b699e003c4`).
- Module metadata: `Legacy Frame Timing Reference (retired from active execution)`, author `UCYTOFFICIAL`, version V2; description declares Android 11–14 and refers to 165 Hz. Installer text says 5 ms / 120 Hz.
- `system.prop` sets `debug.hwui.use_hint_manager=true`. `customize.sh` copies `/vendor/build.prop` to a module overlay, deletes every line containing `offset`, then appends `debug.sf.use_phase_offsets_as_durations=1`, `debug.sf.late.app.duration=5000000`, `debug.sf.late.sf.duration=5000000`, and `debug.sf.frame_rate_multiple_threshold=120`.
- This is a render/frame-timing property package, not a touchscreen driver, polling-rate, IRQ, or touch-register implementation. It does not change the panel refresh rate to 120/165 Hz.
- Risks found: broad deletion of vendor build.prop lines matching `offset`; stale full-file vendor.prop overlay; static 120 Hz/5 ms values; claimed Android 11–14 support excludes this Android 15/API 35 port; Magisk-specific update-binary and automatic Telegram launch; temporary directory relies on `$NVBASE` being defined before `rm -rf`.
- HanniBomb only adds a read-only compatibility/status view. It does not bundle or execute the upstream installer, copy the vendor build.prop, delete vendor properties, or apply the SurfaceFlinger/HWUI values. No license file was present in the supplied ZIP, so no upstream source code is redistributed.

## Amply — external charging-control alternative (not bundled)
- Project: https://github.com/d4rken-org/amply
- Amply is an independent Android charging-control project. It is not included, invoked, or configured by HanniBomb. Its documented access paths require additional privileged components such as Shizuku or Porter, and project documentation describes limited/experimental device verification.
- Do not assume compatibility with Redmi 13C Gale or a ColorOS/OnePlus ROM port. Use only after reviewing current upstream support and the exact device/ROM. HanniBomb's own AutoCut remains restricted to the standard kernel start/end threshold pair with read-back and rollback.

## LMK-Controller — LMK/VM/ZRAM behavior reference
- Project: https://github.com/ferrdishx/LMK-Controller
- Reviewed files: `README.md`, `service.sh`, `common/psi_lmk.sh`, `LICENSE` on the `main` branch.
- Upstream license: MIT (Copyright 2026 ferrdishx).
- HanniBomb independently implements kernel detection, RAM-tier LMK profiles, VM/ZRAM handling and explicit package whitelist controls with its own ownership journal and restore logic. No upstream script is copied into this package.

## legacy TouchEnhancer V5 — historical refresh/touch behavior reference
- Project: https://github.com/RAAJK20Pro/legacy TouchEnhancer
- Reviewed files: `README.md`, `CHANGELOG.md` (V5, 2026-10-03) and `LICENSE` on the `main` branch.
- Upstream license: Apache License 2.0.
- Build195 removes the imported TouchEnhancer peak-refresh modification from HanniTouch. A one-time migration restores the old setting only when the current value still matches Hanni's saved write; external changes are preserved. Existing HanniTouch Runtime-PM behavior is independent and retained.

## Autocut Charging MYTH V4.0 — bypass charging behavior reference
- Project: https://github.com/LoggingNewMemory/Autocut-Charging-MYTH/releases/tag/V4.0
- Reviewed files: `README.md`, `original script.sh`, and `Sources/acut64.s` at tag `V4.0`.
- The repository is archived and no root `LICENSE` file was found in the inspected revision. Its README explicitly requires device-side bypass-charge support and its source names `/sys/devices/platform/charger/bypass_charger`.
- HanniBomb implements an independent low-frequency controller for that exact node with strict state validation and recovery journaling. The upstream AArch64 executable and scripts are not redistributed.


## AyundaRisuColorEnhancer reference — Hanni Color Enhancer
Build194/195's Hanni Color Enhancer was inspired by the user-interface concept and SurfaceFlinger saturation workflow of LoggingNewMemory/AyundaRisuColorEnhancer (MIT License, Copyright (c) 2025 Kanagawa Yamada). HanniBomb does not bundle the upstream scripts, WebUI source, images, or APK; it retains its separately implemented Hanni SurfaceFlinger backend with ownership journaling, conflict checks, validation, and recovery. The upstream MIT license is preserved at `licenses/AYUNDARISU_MIT_LICENSE.txt`.
