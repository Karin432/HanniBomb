# HanniBomb 1.2.3 — AZenith-style Background Runtime Integration

## Runtime additions

- The existing KernelSU root watcher and Core shadow supervisor are now launched through `nohup` when available, with detached-stdio fallback. They remain independent from the Manager Activity and Recent Apps task.
- Added a root-to-Android background Toast bridge. The module sends only selected state/game/safety messages through an explicit broadcast; a per-install 256-bit token is stored root-only and copied to Manager private preferences through the structured RootBridge handshake.
- The exported Toast receiver validates the 256-bit token in constant time, rejects malformed/unauthenticated broadcasts, caps text length at 120 characters, and rate-limits display to at most one Toast per 2.2 seconds. The RootBridge token action is read-only and permitted as a notification/status exception during module disable/removal.
- Toasts are emitted only when Manager is backgrounded and module notifications are enabled; a fresh Manager foreground lease suppresses Toasts while the Activity is visible. The existing status-bar notification queue remains authoritative and unchanged.
- The existing Android special-use foreground relay now explicitly handles Recents task removal by keeping its service lifecycle and nudging the next queue poll. `stopWithTask=false`, `START_STICKY`, and the boot/package receiver remain in force.

## Preserved boundaries

- No duplicate root tuning daemon was introduced: `service.sh`, `watcher.sh`, and `core-supervisor.sh` already form the module-owned root runtime. CoreNext remains shadow-only.
- Game Auto, profile restoration, notification queue ACK, disabled/remove markers, conflict guards, thermal/battery safety, and rollback journals remain unchanged.
- No new CPU/GPU frequency writes, thermal bypass, forced refresh rate, or task-killing behavior was added.
- Public display version remains `1.2.3`; Manager versionCode is `119`; module/Manager contract API advances to `206`.

## Validation scope

Host shell tests, RootBridge contract checks, Android source/static assertions, source manifest hashes, and module package dry-run are required. Foreground service, Toast presentation, and force-stop behavior still require testing on the target Android/ColorOS build. Android cannot guarantee app operation after the user explicitly force-stops it in system Settings.
