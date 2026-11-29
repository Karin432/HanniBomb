# HanniBomb 1.2.3 — Audit fix addendum

- Fixed Android shell parsing of pipe-delimited notification queue records in RootBridge and queue-pruning helpers.
- Added native relay root-command timeout/non-zero diagnostics without logging event contents.
- Consolidated the main Balance and Multitasking profiles into one **Balance + Multitasking** profile. Legacy main-profile and governor requests normalize to the shared Balance configuration.
- Preserved HanniMemory's independent optional `MEMORY_PROFILE=multitasking` VM/LMKD preset.
- Updated UI labels, AI quick actions, adaptive-workload text, Game Auto return labels, regression tests and source documentation.
- At that checkpoint the public version was `1.2.3`, Android `versionCode=116`, and KernelSU Module API `versionCode=204`.
