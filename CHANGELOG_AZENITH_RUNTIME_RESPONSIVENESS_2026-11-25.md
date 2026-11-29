# HanniBomb 1.2.3 — AZenith Runtime Resilience & Immediate Status (2026-11-25)

## Runtime resilience
- Added `runtime-supervisor.sh`, a root-side worker launched independently by `service.sh`. It identity-checks the authoritative `watcher.sh` PID/cmdline, re-launches the watcher if the process is missing/dead, and exits cleanly when the module is disabled or removed.
- The supervisor does not kill processes, write CPU/GPU tuning nodes, or bypass Android/OEM safety. It is a watchdog for the existing Shell Engine, not a replacement for AZenith's Binder `IProcessObserver` monitor.
- Manager status now reports `RUNTIME_SUPERVISOR` separately from the watcher state.

## Immediate status refresh
- Android `MainActivity.onResume()` requests a live RootBridge status read immediately. `WebViewClient.onPageFinished()` also requests a read after initial page load.
- The WebUI exposes `hanniRefreshStatusNow`; an urgent refresh cancels any scheduled timer and is prioritized after an in-flight refresh completes.
- Successful feature/profile actions trigger an immediate authoritative status read rather than waiting the former 180 ms delay. The visible 3-second safety refresh remains single-flight and pauses during edits/pending actions.
- No predicted/fabricated status is shown: updated state comes from the module's read-only status response.

## Performance transition overhead
- Profile transitions skip the optional default-OFF HanniMemory Controller pass only when it is disabled and no owned recovery journal exists. If HanniMemory is enabled or a journal is present, the existing apply/compare-restore path remains active.
- Governor reconciliation now has a strictly read-only fast path when all current CPU policies already read back the requested governor. It skips a module-conflict inventory and redundant journaling/sysfs writes; any mismatch follows the normal conflict, all-policy preflight, journal, write, and read-back path.
- No CPU min/max limits, GPU frequency locks, forced refresh rate, thermal bypass, or governor default changes were introduced.

## Version contract
- Public display version remains `1.2.3`.
- Android Manager `versionCode=120`.
- KernelSU / Manager API `versionCode=207`.
