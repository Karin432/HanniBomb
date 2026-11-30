# HanniCoreX Next 0.5.0 — responsiveness upgrade

- Bumped CoreNext protocol/version to `hanni-core/0.5.0-next`.
- Lifecycle events use a lightweight journal-only fast path; thermal/procfs/PSI collection is reserved for explicit SAMPLE ticks.
- One-pass telemetry snapshot: meminfo, battery, thermal zone metadata and uptime are collected once and reused by the writer.
- Core supervisor pauses advisory sensor sampling while a foreground game is active. Shell Engine, Game Auto and thermal protection remain independent and authoritative.
- AI advisor v3 adds normalized CPU load, CPU PSI and IO PSI pressure signals with EWMA context and a bounded workload score. It is local/statistical, not an LLM or a device-control executor.
- Manager status polling is reduced from 3s to 15s; user-triggered actions and page resume still refresh immediately.
- Phone-size Liquid Glass uses 3px blur and lighter shadow passes to reduce WebView GPU cost without removing the design.
- Termux release build now rebuilds CoreNext before packaging. GitHub CI receives an explicit ARM64 Android cross-build step.

No clock locks, thermal bypass, forced refresh rate, `debug.sf.*`, GPU frequency writes, or automatic LMKD mutation are introduced by CoreNext.

- The stale checked-in v0.4 CoreNext binary is removed from the source bundle; CI/Termux must produce the v0.5 AArch64 executable before packaging. The packager refuses missing or version-mismatched output.
