# Historical module change records (before package version alignment)

# HanniBomb change history

## Sync Rev1 historical notes
- Added Manager Network UI for the existing Wi-Fi scan throttle API, with status, audit and ownership-safe restore.
- Aligned new-install template and missing-config fallback defaults with the conservative Gale Daily Balanced preset.
- Existing user config is preserved; the module seeds `config.conf` only when it does not already exist.
- At Sync Rev1, the API was 201 and Manager source revision was 104.

# HanniBomb Build100 Patch3

Patch3 applies the final navigation and notification-art direction confirmed by the user.

## Changes
- Bottom navigation is a floating dock with transparent clearance on the left, right and bottom.
- Home and System remain separate circular glass controls.
- Gaming and Network remain two actions inside one continuous shared capsule; child buttons have no independent pill backgrounds.
- The dock uses the existing black/gold palette and preserves the Android gesture area.
- The notification feature page remains text-only; artwork is not repeated as a large in-page decoration.
- The same circular chibi artwork is used as the Android notification large icon resource and the WebUI avatar asset.
- Home banner artwork stays clipped inside the Home banner card and cannot escape into another page.

## Not changed
- HanniBomb core, tuning behavior, shell bridge and module API version are unchanged.
- Existing launcher icon and status-bar monochrome glyph remain unchanged.
- Native foreground notification service and gallery picker still require the original Android Gradle project and MainActivity integration; this patch does not claim those native features have been compiled or device-tested.

## Validation
- HTML parser and duplicate ID check.
- JavaScript syntax check.
- CSS parse check.
- Shell syntax check on module scripts.
- ZIP integrity and APK signature verification.
- A static mobile WebView preview is rendered for layout review; final ColorOS behavior still requires device testing.


## v1.2.5 · Module API 203 · Feature Control Center Patch3
- Completed runtime-aware Feature Control Center labels for CPU, adaptive workload, GPU, game detection, HanniGO, network, DSCP, TC, memory, cache, touch, refresh, notifications, Boot Guard and conflict protection.
- Added a manual refresh action for all status/preference values.
- Added API gating for DSCP configuration; old compatible modules can still be restored safely but cannot submit new DSCP parameters.
- DSCP activation now saves the visible port/value/protocol before apply, then reads back firewall state.
- TC apply/restore now immediately audits qdisc read-back and shows verified/pending status.
- Corrected missing-key UI fallbacks to OFF for GPU, Memory Controller, Memory Whitelist and AI TCP, matching safe first-install defaults.
- Added/updated static source contract validation.
