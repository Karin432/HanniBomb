# HanniBomb 1.2.3 permanent release line · Module API 211

## 2026-11-29 BalancePlus stabilization / API 211
- Fixed fresh-install Memory Whitelist status output when optional whitelist/journal files do not exist.
- RootBridge and both Manager/WebUI sides now share Module API 211, which is newer than the previously installed Build 210; display version remains 1.2.3.
- Invalid/oversized native RootBridge arguments now return an explicit callback error.
- Bounded native queue age and aligned the WebUI timeout with the native process/output wait budget.
- Added regression coverage for missing whitelist files and stale RootBridge request handling.

## Current synchronized build
- Manager display version and module display version are both permanently 1.2.3.
- Android Manager `versionCode=122` is the current monotonic app update counter.
- KernelSU `versionCode=211` is the Manager/module API contract, not a release
  version. RootBridge, native contract, WebUI compatibility gates, and module
  metadata all agree on API 211.
- App/module WebUI and required native Java/resource mirrors are validated
  byte-for-byte before packaging.

## Status, notification and game-detection patch
- Manager status is refreshed automatically every fifteen seconds while visible;
  polling pauses during edits/actions and remains single-flight.
- Manager cold start discards stale queued events before live polling, preventing
  a burst of old notifications. Foreground/background event delivery updates one
  rolling silent status notification, with the monochrome Hanni small icon.
- Event channel v4 is recreated at silent DEFAULT importance so the status glyph
  can appear without sound, vibration, or HIGH-priority heads-up behavior.
- Game Auto checks foreground state every two seconds, checks ActivityManager
  first, and calls slower WindowManager/ActivityTaskManager fallbacks only when
  the first snapshot has no positively identified game.

## Reliability and synchronization patch
- Fixed Android short activity component parsing and game candidates behind
  the Manager overlay; expose diagnostic Game Auto session state.
- Keep Game Auto Performance retry/return behavior and Hybrid pre-game profile
  journal synchronized between watcher, common profile logic, Manager API,
  and WebUI status.
- Keep profile and feature-change events on the app-owned NotificationManager
  queue; acknowledgements occur only after successful posting.
- Apply the conservative recommended baseline once with backup and preserve
  custom game lists and unrelated settings.
- Regenerate the source SHA-256 manifest and validate every mirror before build.

## Historical notes
Earlier Manager builds and Module API 180–203 compatibility history are
retained in the integrated changelog files. They do not change the current
permanent display version 1.2.3 or current API 211 contract.

## Comprehensive reliability patch (public version remains 1.2.3)
- Historical checkpoint before the 2026-11-24 responsiveness patch: Manager code 117 / Module API 204. Current release identity is listed at the top of this changelog.
- Game Auto no longer suppresses Hanni CPU governor application when an Android
  Game Mode journal exists; all CPU policies are still preflighted together,
  conflict-checked, journaled and read-back verified. No min/max frequency caps
  or thermal bypass are written.
- HanniMemory aggregates partial failures, distinguishes unsupported controls,
  preserves cancellation/conflict outcomes and never treats a failed write as
  applied.
- Notification delivery now uses a durable atomic claim/lease ledger across
  foreground WebView and background relay, idempotent ACK, `.tmp` exclusion,
  adaptive polling and bounded queue retention.
- Added regression tests for concurrent notification delivery, Game Mode plus
  CPU governor application, UI runtime truth, HanniMemory status aggregation
  and queue capacity.


## AZenith runtime & responsiveness patch (2026-11-25)
- Added root `runtime-supervisor.sh` to restart the existing Shell Engine watcher if it exits; module disable/remove markers remain authoritative.
- Manager status refresh is immediate on resume/page completion and after successful actions, with single-flight/urgent-queue behavior.
- Performance transition overhead is reduced by skipping disabled HanniMemory work with no recovery journal and by a read-only already-active governor reconcile path.
- No CPU frequency limits, GPU locks, or thermal bypass were added.


## CoreNext 0.5.0 / Manager responsiveness upgrade
- CoreNext v0.5.0 adds bounded multi-signal CPU/load/IO pressure scoring with EWMAs and keeps all tuning advisory; Shell Engine remains authoritative.
- Transition events update only the event journal; full sensor and PSI collection runs on sample ticks, with one-pass telemetry reuse. Supervisor pauses CoreNext sampling while a game is foreground.
- Manager status polling is reduced to 15 seconds, while successful actions and Activity resume remain immediate. Notification queue delivery remains event-driven/adaptive.
- Phone Liquid Glass blur is reduced to 3px on narrow screens; hardware acceleration is explicitly enabled.
- The stale prebuilt CoreNext v0.4 binary is not shipped in source; CI or ARM64 Termux compiles and verifies v0.5 before packaging.
