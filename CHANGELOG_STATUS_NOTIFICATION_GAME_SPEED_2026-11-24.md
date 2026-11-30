# HanniBomb 1.2.3 — Status, Notifications, and Game Auto Responsiveness

## Release identity
- Display version remains **1.2.3**.
- Android Manager `versionCode=118`.
- KernelSU Module API `versionCode=205` (coordinated Manager/RootBridge/module contract update).

## Status freshness
- Manager status refreshes automatically every 15 seconds while visible; successful actions and Activity resume still refresh immediately.
- Automatic refresh pauses while an action is pending, a TCP apply operation is active, or the user is editing an input/select/textarea.
- Existing single-flight status handling and post-action refresh remain in place.

## Notifications
- Added a fresh Manager-session discard operation for queued events left over while the app was closed. Historical feature events are not replayed in a launch burst; the single final module OFF event is retained for lifecycle visibility.
- New events use one rolling Android notification ID rather than creating one notification row per event.
- Migrated the event channel to `hannibomb_hb_status_v4`; obsolete v2/v3 event channels and their active notifications are retired.
- New event notifications use a non-HIGH channel with sound and vibration disabled, and the monochrome Hanni small-icon asset is normalized for Android status-bar rendering.
- Per-event queue failure toasts are removed. The persistent background relay still uses its separate low-importance foreground-service disclosure.
- Android notification permission, user channel settings, and OEM notification policies remain authoritative. Android notification records may still appear in the notification shade; this change prevents event stacking rather than bypassing Android's notification model.

## Game Auto and processing latency
- Game Auto watcher target interval is 3 seconds when enabled.
- Foreground package discovery checks the ActivityManager activity snapshot first; WindowManager and ActivityTaskManager are parser-empty fallbacks instead of repeated extra calls when ActivityManager already returned an app candidate.
- Existing game allowlist/category checks, thermal and battery safety gates, selected base profile preservation, and game-exit profile restoration are unchanged.
- No CPU/GPU frequency locks, thermal bypasses, or new sysfs tuning were introduced. CoreNext remains shadow-only and Shell Engine remains authoritative.

## Validation
- Updated Manager/module contract, release package fixture, installer tests, and source manifest for Manager code 118 / Module API 205.
- New regression tests cover automatic status refresh, notification cold-start queue discard, and faster game discovery.
- All project shell regression tests, source synchronization validator, shell syntax checks, Python syntax checks, and WebUI JavaScript syntax checks must pass before release packaging.
- Host-side tests do not certify actual display behavior, notification permission/channel state, background survival, or game discovery on the target ROM; those require on-device validation.
