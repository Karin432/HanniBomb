# Manager ↔ KernelSU synchronization contract

This bundle contains the Android Manager source and its paired KernelSU module.
All active release surfaces are locked to the permanent display version `1.2.3`.

- Module identity: `hannibomb`.
- Display/release version: `1.2.3` on both Manager and module.
- Android Manager `versionCode`: `122` (monotonic install/update counter).
- KernelSU module API `versionCode`: `211` (compatibility contract; not release version).
- Manager debug application ID: `com.hannibomb.manager.debug`.

The Manager app WebUI and module companion `index.html` plus artwork are
byte-identical. Android Java, manifest and drawable assets have one authoritative
source under `AndroidProject/`; the integrated module ZIP embeds the signed
Manager APK. The obsolete duplicate `native-source/` tree has been removed.
The source manifest records file sizes and SHA-256 checksums. Run:

```sh
python3 tools/validate_manager_module_sync.py
python3 tools/update_source_manifest.py --check
```

The Termux release build runs the validators and regression tests, compiles and
verifies the signed Manager APK, then embeds that exact APK and its SHA-256
sidecar in a single flashable KernelSU module ZIP. `customize.sh` installs the
normal user app during module flash, with a boot-time retry if needed. Android
`versionCode` may increase for install ordering while the visible release
version remains 1.2.3. Module API 211 changes only with a coordinated contract
migration.

## Native notification relay

The Manager's event queue is posted by the app-owned `NotificationManager`
relay. Events are acknowledged only after posting succeeds; a disabled feature
notification preference does not silently stop the separate user-enabled
background service. During module disable/removal, RootBridge permits status and notification discard/poll/ACK plus a legacy read-only Toast-token action; no tuning action is admitted. A standalone notification-only
helper is retained under `/data/adb/hannibomb` so the final OFF event can be
read and acknowledged after the module's RootBridge has been removed.

RootBridge requests run through a fixed two-worker executor and a bounded
24-entry queue. Foreground Service success is recorded only after
`startForeground()` succeeds; stale persisted `running` values after process
death are not presented as a live service.

Android notification permission, notification channels, force-stop, battery
restrictions, and OEM autostart policy remain controlled by Android/the user.

## Automatic Manager installation
The signed release APK is bundled at `companion/HanniBombManager.apk` with a SHA-256 sidecar. KernelSU `customize.sh` attempts a normal user install during module flash; the module `service.sh` retries in a detached process after `sys.boot_completed=1`. Production package identity and paths are fixed. The installer never force-downgrades or uninstalls an existing app, preserves data on signing conflict, verifies the staged copy, and skips reinstall when the installed base APK hash already matches the bundle. The Manager remains installed when the module is removed.

## Unified event notification delivery

The module's durable queue stores timestamp/title/message plus a Toast intent bit. The foreground WebView and persistent background relay both parse this metadata and call the same `HanniNotificationCenter`, which owns the channel, one rolling status-bar slot, event-ID validation, atomic claim/posted ledger, and Toast policy. A Toast is displayed only after Android accepted the status notification, the durable posted marker was committed, the event was explicitly eligible, and Manager is backgrounded. Permission/channel failure retains the event without ACK; previously written three-field records default to Toast-off. Explicit Manager profile/feature mutations, verified Game Auto transitions, and critical warning/error/battery events are eligible. Passive watcher/service/boot/Adaptive Workload events remain quiet status-bar updates. The old authenticated `HanniToastReceiver` token path remains for compatibility with older app/module pairs but is not invoked by the current event producer; current `refreshForegroundLease()` no longer performs a second token-fetch root command.

The root watcher and Core supervisor remain the existing module-owned workers; `service.sh` launches them independently with `nohup` where available. CoreNext remains shadow-only. The Manager's existing special-use foreground relay remains `stopWithTask=false` / `START_STICKY` and handles `onTaskRemoved` without relying on the Activity task.


## Runtime resilience and immediate status
`runtime-supervisor.sh` is packaged as an independent root worker and supervises the existing `watcher.sh` process by PID/cmdline identity. It restarts a missing/dead watcher and exits on module disable/removal. Manager status exposes this supervisor separately. Android Force stop is not bypassed.

The native Activity requests status on `onResume()` and on WebView page completion. The WebUI runs an immediate authoritative status query after successful actions and prioritizes queued urgent refreshes. The visible dashboard status refresh is 15 seconds and single-flight; user actions and Activity resume still trigger an immediate refresh, while event queue polling remains 2 seconds. The foreground lease heartbeat is throttled to 5 seconds (with an 8-second root lease) instead of making a second RootBridge request on every queue poll.
