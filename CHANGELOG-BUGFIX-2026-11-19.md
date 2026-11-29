# HanniBomb 1.2.3 — bug-fix pass (19 November 2026)

## Fixed in source
- Manual profile selection now honors the user's explicit Multitasking, Battery Saver, Balance, or Performance choice. Hanni's advisory Battery/Thermal selector no longer silently changes a manual selection. Android/kernel/OEM thermal and battery protections remain authoritative.
- Game Auto now evaluates multiple resumed/focused/obscuring activity candidates, so a HanniBomb floating overlay does not automatically hide a game underneath it. Candidate packages still require an explicit allowlist entry or Android `CATEGORY_GAME` evidence.
- The watcher publishes a boot-scoped, time-limited live game-detection snapshot. The Manager shows live game detection/package separately from the profile-override journal, rather than conflating an active game with an override file.
- The notification UI now reports native status-bar delivery failures using a separate one-shot delivery flag; previously the fallback was unreachable because the snackbar event ID had already been marked as shown.

## Validation scope
- Regression tests cover manual profiles under Battery/Thermal guard signals, candidate resolution behind the HanniBomb overlay, and existing queued feature-change notifications.
- This source pass cannot prove device-specific PackageManager classification, notification permission/channel state, or OEM background-service survival. Verify those on the target Android device after installing the rebuilt APK and KernelSU module.


## Permanent 1.2.3 synchronization pass
- Kept the public display version at 1.2.3 across Manager, KernelSU module, WebUI, status and package names.
- Set Android versionCode to 115 for safe monotonic upgrade ordering; retained Module API 204 as a distinct compatibility contract.
- Reconciled stale API/version metadata and mirrored documentation.
- Regenerated and verified the full source SHA-256 manifest; expanded validation to version identity, source-manifest integrity and app/module mirror equality.
