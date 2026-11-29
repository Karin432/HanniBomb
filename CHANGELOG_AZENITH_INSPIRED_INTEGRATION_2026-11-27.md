# HanniBomb 1.2.3 — AZenith-inspired integration · 2026-11-27

## Implemented

- Per-game profile policies: each validated Android package can select `performance`, `balanced`, or `battery`; no rule defaults to the existing Game Auto `performance` behavior.
- Policy storage is data-only (`package|profile`), never sourced as shell, written atomically in the private HanniBomb data directory, and rejects invalid package/profile values and symlink targets.
- Game Auto journals the selected per-app profile as a fourth field, applies that profile for the active game, retries partial applies against the same selected profile, and restores the saved non-game profile on exit. Legacy three-line journals remain compatible by defaulting their missing target profile to `performance`.
- Android Game Mode Performance and Hanni's optional game network override are only entered for per-app `performance` rules; Balanced/Battery rules do not request those Performance-specific integrations.
- A manual SurfaceFlinger two-sample telemetry action reads `totalFrames` without enabling timestats or running in the watcher. It reports a global compositor estimate, not per-game FPS, and is not used for profile decisions.
- Manager UI and RootBridge expose per-game rule list/set/remove and the read-only SurfaceFlinger snapshot.
- Manager `versionCode=122`, Module API `versionCode=208`; public display version remains `1.2.3`.

## Deliberately not ported

- AZenith's Binder `IProcessObserver` / `IPowerManager` observer is not copied into the shell watcher. Hanni's existing ActivityManager-first foreground detector and fallback path are retained; OEM Binder transaction codes and privileged signatures need direct target-ROM validation before a native Binder daemon is safe.
- No Rust archdaemon/sysdaemon replacement, BPF uprobe, privileged WindowManager FPS client, or continuous `dumpsys SurfaceFlinger` loop is added in this patch.
- AZenith Thermalcore's DVFSRC/cooling PID controller is not ported. Its own documentation describes an MT6893-specific actuator path; Hanni does not write thermal cooling or DVFSRC controls on this device without a separately verified ABI and rollback design.
- FPSGO, custom GPU/DDR governors, game preload and bypass charging remain unchanged; no retired FPSGO engine is re-enabled.

## Validation boundary

Host tests and static contract checks can validate policy storage, argument validation, source synchronization and the bounded telemetry parser. Only a real-device run can confirm SurfaceFlinger stats exposure, frame telemetry quality, actual game profile response, thermal behavior and battery impact on the Redmi 13C / ColorOS 15 port.


## Application / notification architecture refinement (2026-11-27)

- Consolidated current foreground and background event presentation under `HanniNotificationCenter`; both consumers now use the same channel policy, rolling notification ID, event-ID validation and durable delivery ledger.
- The queue record now stores `timestamp|title|message|toastEligible`. RootBridge and the persistent notification helper publish `MANAGER_EVENT_TOAST` next to the event ID. Existing three-field queue records are backward-compatible and default to Toast disabled.
- Moved current Toast delivery out of the direct root `am broadcast` producer path. The native center displays a Toast only after `NotificationManager.notify()` succeeds, `markPosted()` commits, the event is eligible, and Manager is backgrounded. A notification permission/channel failure blocks both surfaces and preserves the queue for retry.
- Kept explicit user actions, verified Game Auto transitions, and critical warning/error/battery events eligible. Passive watcher, boot, service, profile reconciliation and Adaptive Workload changes remain Toast-quiet.
- Reduced redundant foreground-lease root work: WebView event polling remains 2 seconds, while lease refresh is throttled to 5 seconds; Activity resume still refreshes it immediately.
- The old authenticated `HanniToastReceiver`/token endpoint remains only for compatibility with older app/module pairs; the current producer no longer invokes it.
- Regression tests cover queue intent, legacy-record default, foreground/background parser contract, single center and passive-event suppression.
