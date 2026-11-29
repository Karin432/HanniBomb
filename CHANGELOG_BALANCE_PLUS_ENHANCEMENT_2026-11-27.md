# Balance+ unified profile enhancement — 2026-11-27

- Unified the main CPU profile set to Balance+, Performance, and Battery Saver.
- Balance+ now represents daily responsiveness and multitasking on one shared governor baseline.
- Preserved adaptive workload hysteresis: temporary Performance governor requests still require confirmed CPU pressure, RAM/I/O headroom, a distinct supported governor pair, and existing battery/thermal/conflict/recovery guards.
- Legacy `PROFILE=multitasking` and `GOVERNOR_MULTITASKING` configuration are accepted as migration aliases; when the legacy Multitasking profile was active its configured governor becomes the shared baseline; when Balance was active, an explicit `GOVERNOR_BALANCED` remains authoritative.
- Legacy Manager API and RootBridge governor/profile actions remain compatibility aliases and route to Balance+; no second CPU profile or picker is exposed.
- HanniMemory `MEMORY_PROFILE=multitasking` remains a separate optional VM/LMKD preset. With `MEMORY_PROFILE=auto`, Balance+ maps to that preset only when Memory Controller is enabled.
- Removed the separate Multitasking governor control from WebUI and merged Hanni AI quick actions/natural-language profile selection into Balance+.
- Preserved Performance, Battery Saver, Game Auto restore, Android/OEM/kernel thermal protections, version name 1.2.3, and existing safety/recovery logic.

This is a source-level implementation change. Device runtime behavior, battery impact, APK signing, and KernelSU installation still require build and on-device validation.
