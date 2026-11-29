# HanniBomb 1.2.3 — Runtime & Responsiveness Validation (2026-11-25)

## Scope
- Public release label: `1.2.3`.
- Manager Android `versionCode=120`; module/Manager API `versionCode=207`.
- CoreNext stays shadow-only; the existing Shell Engine `watcher.sh` remains authoritative.

## Changes
- Root runtime supervisor runs independently from Manager/Recents and restarts a missing or dead watcher after identity validation. It honours `disable`/`remove` markers and does not kill unrelated processes or write tuning nodes.
- Manager `onResume()` and WebView page completion request current status immediately. Successful actions request an immediate follow-up after the authoritative root action returns. Urgent refreshes are queued ahead of normal delayed refreshes without overlapping status RootBridge calls.
- Profile switching avoids the disabled/no-journal HanniMemory pass; periodic governor reconciliation avoids conflict scans and writes when every CPU policy already has the requested governor.

## Validation
- `test_runtime_supervisor.sh`: verifies missing watcher launch, watcher restart after termination, and supervisor shutdown on module disable.
- `test_status_auto_refresh.sh`: verifies immediate status refresh on Activity resume/page load, immediate queued refresh priority, no old action delay, single-flight status and byte-identical WebUI mirror.
- `test_game_cpu_governor_apply.sh`: verifies Performance is applied consistently across synthetic CPU policies; unchanged reconciliation is read-only and skips conflict scanning.
- POSIX shell syntax: PASS. Inline WebUI JavaScript (`node --check`): PASS. Manager/module sync validator: PASS. Source manifest: 130 files, SHA-256 verified. Regression suite: **28/28 PASS**.

## Device validation still required
- Swipe Manager from Recents (not Android Settings → Force stop), then verify the KernelSU watcher/supervisor heartbeat continues and Game Auto still detects foreground games.
- Reopen Manager and verify profile/feature state refreshes immediately from RootBridge.
- Compare Performance frame pacing/temperatures/power on the actual Redmi 13C. Host tests cannot establish real game FPS or thermal behavior on the target kernel.

Android explicit Force stop remains an OS boundary and is not bypassed. OEM battery/autostart policy can still affect the app-owned foreground relay; the root watcher watchdog does not resurrect a force-stopped Android app process.
