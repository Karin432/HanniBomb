# HanniBomb 1.2.3 — Game Auto, Hybrid return & status-bar notifications

## Profile behavior
- Game Auto now promotes a verified foreground game to the HanniBomb Performance profile without being silently downshifted by Hanni's own low-battery/advisory thermal policy.
- Explicit Performance selection remains Performance in both Manual and Hybrid modes.
- Android/OEM thermal services and hardware throttling remain authoritative. HanniBomb does not disable thermal controls, lock CPU frequencies, or write vendor thermal nodes.
- When a game closes, HanniBomb returns to Hybrid and restores the last non-game base profile: Balance + Multitasking or Battery Saver. A legacy saved Multitasking value and a saved Performance base map to Hybrid Balance + Multitasking.
- An explicit profile/mode change made by the user while a game is open supersedes the temporary game journal and is not overwritten on exit.

## Notifications
- Profile transitions produce a status-bar event after a successful profile apply. Game entry and game exit use concise, specific event text.
- All configuration mutations continue through the common post-commit notification path; unclassified config keys receive a generic feature-change event. Existing direct feature-operation notifications remain in place.
- Notification delivery continues through the Android app NotificationManager relay. The app must have notification permission, notifications enabled, and the HanniBomb event channel unblocked. Android/OEM background restrictions can still delay delivery.

## Build
- Manager display version: 1.2.3; Android versionCode: 115 (monotonic update counter).
- KernelSU module display version/API: 1.2.3 / API 204 (the current coordinated RootBridge/API contract).
