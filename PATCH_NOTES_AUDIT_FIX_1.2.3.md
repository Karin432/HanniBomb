# HanniBomb 1.2.3 — Audit Fix Patch

## Runtime fixes
- Added the missing `hanni_core_notify_event` API, separate from the Android notification queue function, with an explicit event/value allow-list and bounded token validation.
- Core events continue through the selected packaged Core client and shared Core socket/state directory; Core remains `shadow` and advisory.
- Removed the permanent two-second Core resync polling branch. Core synchronization now follows the existing watcher cadence: 5 seconds during an active game/session, 10 seconds for idle Game Auto discovery, and 30 seconds for the idle fallback. This preserves game detection and profile restoration cadence during Core restarts.

## Build and integration fixes
- Added the previously omitted Balance + Multitasking regression test to the Termux pre-build suite.
- Added a regression test for Core event forwarding, input validation, and watcher cadence.
- Updated the standalone Android build script to enforce Gradle 8.9/8.10.x compatibility with AGP 8.7.3.
- Aligned the manifest merge fragment's boot receiver export flag and notification service subtype with the canonical Manager manifest.
- Added a provenance note for the stripped legacy Core binary. Its source is not in this archive, so reproducibility is explicitly not claimed.

## Performance policy preserved
- No CPU governor, CPU/GPU frequency, min/max frequency, frame-rate, thermal threshold, or scheduler caps were added or lowered.
- Manual/Hybrid Performance selection and Game Auto's temporary Performance promotion remain unchanged.
- Android/OEM/kernel thermal and battery protections remain enabled and authoritative. CoreNext remains shadow-only; Shell Engine remains the tuning authority.
