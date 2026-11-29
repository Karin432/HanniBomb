# HanniBomb 1.2.3 — Profile, Game Auto & Bottom Notification Fix

- Android Battery Saver (`LOW_POWER=1`) is now advisory only; it no longer forces Hanni's Battery profile. Android continues to enforce its own power restrictions.
- Hanni hard Battery Guard is based on actual battery level and hysteresis; thermal guards remain authoritative.
- Fixed the hard-guard predicate so Android Battery Saver (`LOW_POWER=1`) alone cannot latch Hanni Battery Guard or block Game Auto Performance. Game Auto remains held by actual low-battery and thermal guards.
- Free Fire MAX (`com.dts.freefiremax`) is included in the default game list; explicit package matching now works correctly in comma-separated multi-game lists.
- First applied profile state now emits a change notification as well as writing history.
- Module notification queue events now appear as a branded bottom snackbar while Manager is foreground, even when Android notification permission/channel is blocked; OS delivery remains separately permission-gated.
- Feature configuration changes continue to enter the module notification queue; the Manager now shows an honest saved-vs-runtime-held message for blocked/unsupported runtime results.
- Bottom snackbar is raised above the app dock and no longer calls Android's unrelated native Toast surface.
- Manager display version remains 1.2.3; Android versionCode increases to 110 so this debug APK upgrades 1.2.3 code 109. Module display version remains 1.2.3 and Module API remains 203.

Safety limits: true low-battery and thermal guards still withhold unsafe Performance; Android Battery Saver is never disabled by HanniBomb. CPU governor, CPU/GPU frequency and thermal settings are not force-enabled.


## Superseded by Game Auto → Performance / Hybrid return optimization
- From Manager 1.2.3 build 113, a verified foreground game is always promoted to HanniBomb Performance regardless of Hanni's advisory Battery/Thermal profile selector. This does not disable Android/OEM/kernel thermal throttling or hardware protection.
- On game exit, the module returns to Hybrid and restores the pre-game Balance + Multitasking or Battery Saver preference; legacy saved Multitasking and pre-game Performance values map to Hybrid Balance + Multitasking.
