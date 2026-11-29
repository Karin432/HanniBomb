# HanniBomb 1.2.3 — AZenith-inspired application/runtime architecture

**Scope:** architecture-level integration review and compatible refinements in the 27 November 2026 source. This document distinguishes what is implemented from what remains a device-dependent roadmap. It does not claim an Android release build or Redmi 13C runtime validation.

## 1. Design rule

Adopt AZenith's useful separation of observation, decision, execution, presentation and telemetry. Do not transplant its privileged Binder transaction table, BPF programs, thermal actuator paths or app UI as a block. AZenith's public project describes a two-Rust-daemon split (`sysdaemon` observation/FPS client and `archdaemon` profile executor), a Material 3 manager, Game Space, FPS telemetry, per-app tweaks and Thermalcore. HanniBomb has a different existing manager, root contract, hardware target and recovery ownership model. Integration therefore follows the architectural ideas while keeping HanniBomb's own source and safety contracts.

## 2. Current HanniBomb layers

```text
Android user
    │
    ▼
MainActivity (lifecycle / permission / FGS hand-off)
    │
    ├── Liquid Glass WebView (dashboard, settings, per-game rules)
    │       │ structured argv JSON; no free-form shell
    │       ▼
    │   HanniNativeBridge ── bounded executor (2 workers / 24 queued)
    │       │
    │       ▼
    │   RootBridge allow-list ─────────────┐
    │                                      │
    └── HanniNotificationRelayService      │
           │ same queue poll / ACK         │
           ▼                               ▼
      HanniNotificationCenter        manager-api.sh / read-only APIs
           │                               │
           ├── NotificationManager         ├── status / diagnostics
           ├── event-ID delivery ledger    └── validated commands
           └── intent-gated Toast                    │
                                                     ▼
/data/adb/modules/hannibomb/                   common.sh + journals
    │                                               │
    ├── service.sh / post-fs-data.sh                 ├── single tuning owner
    ├── runtime-supervisor.sh ──► watcher.sh ◄──────┤
    └── core-supervisor.sh ─────► CoreNext shadow   │
                                                    ▼
                                          CPU/GPU/network/memory actions
                                          only after capability + conflict
                                          + recovery checks
```

### Presentation and application shell

- `MainActivity` remains a deliberately thin Android lifecycle/permission host. The Liquid Glass WebView remains the product UI; the app is not replaced with an unrelated AZenith UI framework.
- `HanniNativeBridge` accepts structured, bounded arguments and forwards only to the RootBridge allow-list. It does not accept a command-line string supplied by JavaScript.
- Root requests are asynchronous and bounded to two active workers plus 24 queued requests. Rejection returns an explicit busy result instead of starting unbounded threads or shell processes.
- Java/Android source has one authoritative copy in `AndroidProject/`; the module package embeds the built Manager APK. The companion WebUI is maintained byte-identical to the app's WebUI.

### Runtime ownership

- `service.sh` and `post-fs-data.sh` launch the root runtime workers.
- `runtime-supervisor.sh` owns process identity checking/restart for `watcher.sh`.
- `watcher.sh` remains the **only authoritative profile/tuning executor**. It applies verified foreground/Game Auto state and uses existing profile, thermal, conflict, and rollback guards.
- `core-supervisor.sh` supervises CoreNext separately. CoreNext remains read-only shadow/advisory; it does not become a second writer of CPU/GPU/sysfs controls.
- `common.sh` keeps ownership journals, recovery and conflict checks. An AZenith-like daemon split must never create two competing profile writers.

### Event/state path

- Manager commands and module events remain allow-listed RootBridge requests or durable event files.
- Profile/configuration state is stored in the existing module config and runtime journals. The notification queue is separate from tuning state; a delivery failure cannot cause a profile action to be repeated.
- Event records are atomically written under `/data/adb/hannibomb/manager_notifications/`, consumed by foreground or background app delivery and acknowledged only after the native notification center reports success.

## 3. Unified notification architecture implemented in this source

`HanniNotificationCenter` is now the single presentation and event-delivery authority for foreground WebView and background relay:

1. Validate event ID and Android notification permission/channel state.
2. Claim the event ID using `HanniNotificationDeliveryStore` (atomic durable claim/lease).
3. Post the one rolling status notification through the app's `NotificationManager` channel.
4. Commit the durable posted marker.
5. If and only if the event carries `toastEligible=true` and Manager is backgrounded, post one short Toast to Android's main looper from the same event.
6. Return delivery success so the consumer can ACK the same queue event.

### Queue compatibility contract

New queue line format:

```text
<unix-seconds>|<title>|<message>|<toast-eligible-0-or-1>
```

Both RootBridge readers publish this as:

```text
MANAGER_EVENT_ID=<event-file-id>
MANAGER_EVENT_TOAST=<0-or-1>
MANAGER_EVENT=<title>|<message>
```

- Old three-field event records are still accepted; their absent Toast field defaults to `0`.
- `HanniNativeBridge.postModuleNotificationWithIntent(...)` carries the event intent into `HanniNotificationCenter`.
- `HanniNotificationRelayService` carries the same bit in `QueuedEvent` and calls the same center.
- `NotificationManager.notify()` must succeed and the posted ledger must commit before a Toast is eligible. A permission/channel failure blocks both surfaces and the event is not ACKed.
- Already-posted IDs never replay the Toast. This prevents a foreground/background consumer race from showing a duplicate Toast.
- Explicit Manager mutations, verified Game Auto entry/exit and critical warning/error/battery events can be Toast-eligible. Passive watcher, boot, service, reconciliation and Adaptive Workload changes remain status-bar-only.
- The previous authenticated Toast broadcast receiver/token action remains compatibility-only. The current producer no longer uses direct `am broadcast` for a Toast; foreground lease refresh no longer performs a second token-fetch root command.
- The WebView queue poll remains 2 seconds. Foreground lease refresh is throttled to 5 seconds (root-side lease lifetime 8 seconds) and Activity `onResume()` also refreshes it. The background relay backs off adaptively: 2 seconds with pending events, 8 seconds idle, 20 seconds when blocked.

## 4. AZenith architecture ideas mapped to HanniBomb

| AZenith pattern | HanniBomb adaptation | Status |
|---|---|---|
| Observation separated from profile executor | Keep Game Auto watcher as one executor; CoreNext stays advisory | Implemented / preserved |
| Binder `IProcessObserver` callbacks + focused-task correction | Keep ActivityManager-first detector and existing foreground fallbacks until ColorOS transaction-code compatibility is demonstrated | Deferred; device-specific |
| inotify + atomic file watch + resync fallback | Use atomic file records and durable queue/ACK now; consider inotify only inside a root-owned observer with periodic resync fallback | Partially adopted; no new Binder daemon |
| One native app manager + separate daemons | Thin Activity/WebView, bounded NativeBridge, independent relay and root supervisors | Implemented in HanniBomb architecture |
| Shared status/app event source | RootBridge status/diagnostic APIs and durable manager event queue | Implemented |
| Per-app game profiles | Per-game `performance`, `balanced`, `battery` policy plus profile journal/restore | Implemented |
| FPS / frametime telemetry | Manual read-only SurfaceFlinger global compositor estimate | Limited implementation; not per-game FPS |
| FPS recorder + histogram/1% low | Requires validated foreground-layer timestamp source and stable frame-time API | Roadmap |
| Game Space / HUD / floating sidepanel | Optional UI feature after overlay permission and touch/accessibility tests | Roadmap; never forced |
| Per-app renderer / resolution / refresh overrides | Capability audit and per-app save/restore journal before any write | Roadmap |
| ThermalCore PID + DVFSRC/cooling actuator | Keep Hanni Safety Guard and read-only telemetry first; no generic DVFSRC actuator transplant | Not ported |
| Game preload | Consider only with RAM headroom budget, foreground confirmation and exit cleanup | Roadmap |
| Per-profile CPU/GPU/I/O governors | Existing capability/conflict/recovery gated controls remain authoritative | Partial; only available supported nodes |

## 5. Why some AZenith components are not copied

- **Binder transaction codes / `IProcessObserver`:** Android/OEM transaction layouts and access differ. A wrong parcel layout can corrupt focus detection. The current detector already has ActivityManager-first logic and validated fallbacks; native Binder should be added only after resolving transactions on the target ROM and testing all focus transitions.
- **BPF uprobe:** availability depends on kernel BPF/uprobes, tracefs and ABI details. HanniBomb's device kernel is not assumed to expose a usable uprobe path. Do not ship a false-positive FPS source.
- **Privileged WindowManager FPS callback:** requires the framework permission path. It cannot be assumed available to a normal Manager app.
- **Continuous SurfaceFlinger dumpsys polling:** a full `dumpsys` loop can add overhead. The current implementation is manual, two-sample and explicitly labeled global compositor estimate. It is not used for Game Auto/profile decisions.
- **Thermalcore/DVFSRC:** AZenith's own Thermalcore description is tied to an MT6893/Dimensity 8050 implementation and a set of actuator nodes. HanniBomb's target hardware/ROM differs. Never transplant the actuation path based on SoC family similarity alone.
- **Game preload / bypass charging:** these features can consume memory or manipulate charger nodes. They require measured resource budgets, node diagnostics, pre-write recovery records and real-device testing before adoption.

## 6. Development roadmap

### P0 — finish and validate current architecture

- Build signed Manager APK and integrated KernelSU ZIP in Termux using the existing release key.
- Install/update on the Redmi 13C/ColorOS 15 port; validate notification permission, channel migration, same-ID Toast/status delivery, service lifecycle, background/foreground race, queue retry and OFF/removal delivery.
- Validate Game Auto focus transitions, three per-game profiles and restoration of manual base profiles.
- Measure CPU use and wakeups of the 2-second foreground queue poll / adaptive background relay before reducing cadence further.

### P1 — observer and frame telemetry, read-only first

- Add a target-ROM capability probe for `IProcessObserver` / focused RootTaskInfo, record the resolved SDK/OEM transaction map, and keep the current watcher parser as a fallback. Do not let a new observer write profiles.
- Resolve SurfaceFlinger layer attribution for the foreground package. If the ROM exposes per-layer frame stats, add a confidence-labelled source and an explicit `unknown`/stale state. Only then consider per-game FPS recording.
- Add a session recorder for FPS, frame-time, CPU/GPU load, SoC/battery temperature, governor state and profile transitions. Clearly label unavailable data; never derive frametime from an FPS number.

### P2 — game UX and per-app controls

- Optional Game Space/HUD with user-granted overlay permission, safe touch pass-through, explicit enable/disable and automatic teardown on game exit.
- Per-game display/renderer/resolution controls only after reading available modes/nodes and verifying a pre-change snapshot/rollback. Respect OEM display policy and do not force 120 Hz.
- Optional game preload with a strict RAM budget, no blanket background-app killing, and guaranteed cleanup on game exit or low-memory state.

### P3 — deeper adaptive runtime

- Keep CoreNext in shadow until correlated with real device telemetry. Compare recommendations against profile writes and safety vetoes; only promote a narrow action after an A/B trial and recovery test.
- Improve Balance/Multitasking decisions with CPU runqueue/load, memory pressure, I/O wait, foreground state and thermal headroom. Preserve two-sample confirmation/hysteresis and hard vetoes.
- Build thermal sensor fusion and learning from the device's verified temperature nodes first. Do not add actuator writes until supported cooling devices, kernel ownership, thermal HAL interaction and rollback are individually tested.

## 7. Validation status and limits

The architecture and notification changes are covered by source regression tests and static synchronization checks. The full Termux release build, Android framework compilation against the device SDK, install, reboot, game workload, frame-time accuracy, thermals and battery A/B measurements still require the target Redmi 13C. Do not describe this source as device-verified until that acceptance plan is completed.

## 8. AZenith source reference

Architecture ideas were reviewed from the public AZenith repository and its `README.md`, `archdaemon/README.md`, `sysdaemon/README.md` and `thermalcore/README.md`. No AZenith source files were copied into HanniBomb as part of this integration.

- Repository: <https://github.com/Liliya2727/AZenith>
- Public release observed during this review: `AZenith-5.3` (October 2026).
