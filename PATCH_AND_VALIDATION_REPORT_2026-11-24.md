# HanniBomb 1.2.3 — Reliability patch and validation report

Date: 2026-11-24

## Release contract

| Component | Value |
|---|---|
| Visible release | 1.2.3 (unchanged) |
| Android Manager package | `com.hannibomb.manager` |
| Android Manager versionCode | 117 |
| KernelSU module ID | `hannibomb` |
| KernelSU Module API | 204 (unchanged) |
| CoreNext | Shadow-only |

## Implemented fixes

### Notification queue during OFF/REMOVE
- Disabled/removal-pending RootBridge permits only `status`, `manager-notification-poll`, and `manager-notification-ack`; tuning/state-changing commands remain blocked.
- A standalone notification-only helper is copied atomically to `/data/adb/hannibomb/manager_notification_bridge.sh` with mode 0700.
- Manager and background relay fall back to the persistent helper when active and update RootBridge files are no longer available.
- Uninstall no longer deletes `manager_notifications`; it ensures a final OFF event exists when event notifications are enabled.
- Poll/ACK validates IDs, bounds the batch, expires events older than 30 days, ACK is idempotent, and the helper fails closed for symlinked data/queue paths.
- The helper cannot execute profile changes, shell text, or any tuning action.

### RootBridge concurrency
- Replaced the unbounded cached pool with a fixed 2-worker `ThreadPoolExecutor` and a 24-entry `ArrayBlockingQueue`.
- Excess requests receive explicit result code 75 / busy message; maintenance tasks are also submitted through the bounded executor.

### Foreground Service truthfulness
- Notification/channel setup and `startForeground()` are within the guarded startup block.
- Runtime `running` state and user confirmation are only set after `startForeground()` succeeds.
- Startup exceptions persist `failed`; a queued start that arrives after the user switches OFF is stopped without a false success.
- Explicit ON confirmation is one-shot. Boot/automatic restarts stay quiet.
- Persisted `running/starting` values are not trusted after process death; without a live in-process service/start request the state is `not_running` (or `failed` when that was the last result).
- UI says the service request is pending rather than announcing it as already enabled.

### Version and build hygiene
- Manager update counter is now 117; visible version 1.2.3 and module API 204 stay unchanged.
- Current docs consistently describe 117; 115/116 references remain only in explicitly historical checkpoints.
- Release build script enforces JDK 17, Gradle 8.9/8.10.x, SDK Platform 35, a user-owned signing keystore and `apksigner` verification. It prefers Termux's ARM64 `aapt2` when available.
- Source archive excludes build output, local signing properties, private keystores and transient cache files. Unix executable permissions are explicitly preserved in the source ZIP.

## Host-side tests

**22/22 regression scripts passed**:

1. `test_build_gradle_compatibility.sh`
2. `test_build_script_source_immutability.sh`
3. `test_core_event_bridge.sh`
4. `test_foreground_service_truth.sh`
5. `test_game_cpu_governor_apply.sh`
6. `test_game_detection_integration.sh`
7. `test_hannimemory_apply_truth.sh`
8. `test_manager_api_failure_propagation.sh`
9. `test_memory_ownership_reconcile.sh`
10. `test_notification_ack_idempotency.sh`
11. `test_notification_config_events.sh`
12. `test_notification_delivery_store.sh`
13. `test_notification_off_remove_bridge.sh`
14. `test_notification_presentation.sh`
15. `test_notification_queue_bounds.sh`
16. `test_package_contract.sh`
17. `test_profile_balance_multitasking_merge.sh`
18. `test_profile_guard_logic.sh`
19. `test_recommended_settings_migration.sh`
20. `test_release_build_contract.sh`
21. `test_root_bridge_backpressure.sh`
22. `test_ui_runtime_truth.sh`

Additional checks passed: 40 shell scripts parse, 3 Python files compile, 5 XML files parse, and the inline WebView JavaScript passes Node syntax validation. Manager/module validator passed for 72 RootBridge actions, 50 WebUI action references and 15 native bridge methods. Source manifest SHA-256 inventory passed for 125 tracked files before this report is added; final manifest is regenerated at packaging time.

## Not performed / release blockers

This container has Java 21 but no Gradle executable/distribution, no Android SDK Platform 35, no `adb`, no `apksigner`, and no user release keystore. Consequently:
- No APK was compiled, signed, installed or verified here.
- No KernelSU flash/reboot or live RootBridge/Foreground Service test was run on the physical Redmi 13C.
- Game Auto on actual games, notification rendering/ACK, process death, reboot recovery, governor restore and uninstall recovery remain unverified on-device.

The source and module package are prepared. The signed APK must be built with `tools/build-termux-release.sh` in Termux after the user supplies the private keystore. Run `DEVICE_VALIDATION_PLAN.md` on the Redmi 13C before calling the build device-verified.

No live device configuration, governor, sysfs node, thermal policy or module installation was changed by this work.
