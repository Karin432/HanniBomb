# HanniBomb 1.2.3 · Final Stabilization Release

## Notification presentation
- Event notifications now use a new `hannibomb_hb_status_v3` channel created at `IMPORTANCE_LOW`, with sound and vibration disabled.
- The obsolete v2 default-importance channel is retired, and only active notifications tied to that legacy channel are cleared.
- Queued event notifications are grouped on Android 7.0+ to reduce clutter in the notification shade.
- Per-event foreground WebView snackbars are removed. One-shot permission/delivery error notices remain.
- The background relay yields while the Manager Activity is foreground to prevent service/WebView delivery races.

## Background operation
- The existing user-enabled special-use foreground service continues while another app is foreground, subject to Android/ColorOS policy and user settings.
- No `SYSTEM_ALERT_WINDOW` overlay was added. HanniBomb remains a background service, not a floating window that covers other apps.

## Unchanged
- Public release remains 1.2.3; Manager `versionCode=116` at this earlier release checkpoint; module API `versionCode=204`.
- No CPU/GPU/thermal/touch/display tuning policy, KernelSU allow-list, module config, or CoreNext activation was changed. CoreNext stays shadow-only.
