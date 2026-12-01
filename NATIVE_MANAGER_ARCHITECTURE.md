# HanniBomb Native Manager — AZenith architecture / BitChord-inspired visual system

**Migration target:** HanniBomb Manager 1.2.3, Module API 211. This is a native application migration; it does not replace the KernelSU module runtime or tune hardware independently.

## Architecture

The architecture adopts AZenith's separation of observation, policy/state, execution, and presentation while preserving HanniBomb's existing single-writer safety model.

```text
Native Compose UI
    │
    ▼
HanniManagerViewModel (screen state + UI actions)
    │
    ▼
HanniManagerRepository (fixed action requests + result mapping)
    │
    ▼
HanniRootExecutor (2 workers, 24 queued, 5s queue age, 32s command timeout)
    │ structured argv only; shell-quotes each argument
    ▼
RootBridge allow-list (Module API 211)
    │
    ▼
manager-api.sh / read-only diagnostics / validated actions
    │
    ▼
KernelSU module runtime: watcher remains the only profile/tuning writer
```

`MainActivity` is a thin Android lifecycle and permission host. `HanniNotificationCenter`, `HanniNotificationDeliveryStore`, `HanniNotificationRelayService`, and `HanniBootReceiver` remain the shared notification/relay/boot path. `HanniForegroundNotificationConsumer` owns the existing queue while the Activity is resumed, prepares the cold-start queue once per process, and yields on pause so the durable background relay can take over. The RootBridge executor is independent of a WebView and shared by the legacy JavaScript adapter and the native repository during migration.

The native UI is separated into presentation (`ui`), repository/data (`data`), and platform/command execution (`HanniRootExecutor`). HanniCoreX/CoreNext remains advisory/shadow-only; no second tuning writer or daemon was introduced. The runtime watcher, conflict protection, ownership journal, recovery, and capability gates remain the system of record.

## Visual direction

Routine action feedback remains inline in the relevant page; no bottom-screen queue Snackbar/Toast is used. The screen composition uses original HanniBomb assets (`ic_launcher`, notification artwork, and `appui/mascot-banner.webp`) with a custom Hanni palette, large editorial headings, rounded cards, translucent surfaces, hairline highlights, and a floating capsule navigation bar. These are independently implemented visual patterns inspired by BitChord's frosted surfaces and floating navigation; no BitChord source files or assets are copied.

Glass panels use a lightweight translucent tint and border rather than continuous backdrop capture/blur. This keeps rendering cost bounded on lower-end devices and does not depend on SurfaceFlinger blur support.

## Compatibility and deliberate limits

- Display version remains **1.2.3**; Manager versionCode remains 122; Module API remains 211.
- Package identity remains `com.hannibomb.manager` for release (debug suffix stays as before).
- Original app launcher icon, HanniBomb mascot/banner, notification avatar, notification photo, and small status icon are not replaced.
- Root commands remain fixed structured argv and are finally checked by `companion/root_bridge.sh`; no UI field accepts raw shell text.
- Root execution remains bounded to two workers and 24 queued commands, with queue expiry and command timeout.
- Game Auto, Adaptive Workload, Adaptive GPU, Network Auto, Wi-Fi throttle, notifications, Conflict Protection, and Boot Guard use the existing API 211 command surface.
- Diagnostics (thermal, Memory Controller status, conflict scan, Core status, DNS, TCP, and Wi-Fi throttle status) are read-only.
- TCP congestion control and socket buffer remain automatic; the native UI intentionally has no manual TCP algorithm selector.
- HanniTouch and frame-pacing driver actions remain read-only/recovery-only until device ABI and runtime behavior are verified.
- WebUI assets are kept as a rollback/reference copy and remain byte-identical with the module companion UI; they are no longer the launcher presentation.
- Native UI migration is not a device-validation claim. Build and test the debug APK, install beside the existing manager if desired, and validate permissions, relay lifecycle, profile actions, and notification delivery before using a release package.
