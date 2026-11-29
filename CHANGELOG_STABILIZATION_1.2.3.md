# HanniBomb 1.2.3 — Stabilization Patch

Historical stabilization checkpoint: public release identity (`1.2.3`, Manager `versionCode 116`,
KernelSU module API `204`) and does not enable new tuning features.

## Changes

- KernelSU package builder now assigns deterministic Unix modes to runtime files:
  shell scripts and `bin/*` are `0755`; other packaged files are `0644`. This fixes
  source archives that lost executable metadata during extraction. Symlink runtime
  members are rejected.
- Package contract test now checks executable permission on every packaged shell
  script and binary, not only the two Core executables.
- Notification delivery claim lease reduced from 90 to 30 seconds. A process crash
  after a claim now delays retry for at most the shorter lease window, while a live
  claim remains protected. Event IDs, ledger format, ACK contract, channel IDs, and
  polling cadence are unchanged.
- Foreground/background delivery-store sources remain byte-identical.

## Validation limits

Host-side source and package regression tests are run as part of this patch. This
patch does not claim a physical-device test of Android foreground-service policy,
notification permission state, KernelSU root execution, boot restoration, or game
profile behavior. CoreNext remains shadow-only; Shell Engine remains authoritative.
