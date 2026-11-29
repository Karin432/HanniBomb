# HanniBomb 1.2.3 — Intent-aware Toast correction (2026-11-26)

## User clarification
Toast must remain enabled. The defect is unsolicited background Toasts when the watcher changes a profile or feature state without a user action or active game.

## Root cause
- `notify_event()` sent background Toasts for generic `hannibomb-state` and `hannibomb-game` tags whenever Manager's foreground lease expired.
- `record_mode_transition()` and `notify_config_transition()` also run for automatic watcher/runtime changes, but the event pipeline did not preserve whether the originating operation came from an explicit Manager action.
- An Adaptive Workload Performance governor transition could therefore produce a generic Performance/Adaptive Boost Toast while no game was running.

## Corrections
- Restored the authenticated background Toast path; it is not globally disabled.
- Manager mutation commands mark explicit user intent. The marker is propagated through asynchronous notification workers. Manual profile changes and feature changes still produce Toast feedback if Manager is backgrounded before delivery; the Manager's own foreground UI Toast behavior is unchanged.
- Read-only diagnostics/status requests do not grant Toast eligibility.
- Automatic profile/feature changes made by watcher, service, boot reconciliation, or Adaptive Workload remain visible through the status-bar notification relay and history, but do not emit generic unsolicited Toasts.
- Confirmed Game Auto start/exit and restoration call sites explicitly opt in to Toast after a validated game session. Critical warning/error/battery Toasts remain eligible.
- Foreground detection continues to reject task/history and overlay-only activity records; non-game Adaptive Boost wording remains explicit and is never labeled Game Auto.

## Validation scope
Host-side regression tests validate that Toasts remain available for explicit Manager actions and confirmed Game Auto events, while passive background profile changes remain status-bar-only. Syntax, release contract, and Manager/module synchronization tests are run on this source package. Real-device verification is still required after building and installing the release ZIP.

Visible product version remains 1.2.3. Manager versionCode and Module API contract are unchanged.
