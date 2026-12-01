#!/usr/bin/env python3
"""Static contract check for HanniBomb Manager and KernelSU module sources."""
from __future__ import annotations
import re
import sys
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "AndroidProject"
MODULE = ROOT / "KernelSUModuleSource"
HTML = APP / "app/src/main/assets/appui/index.html"
NATIVE = APP / "app/src/main/java/com/hannibomb/manager"

def fail(message: str) -> None:
    print(f"FAIL: {message}")
    raise SystemExit(1)

def command_labels(text: str, marker: str) -> set[str]:
    start = text.find(marker)
    if start < 0:
        fail(f"cannot find command case marker: {marker}")
    # Count nested case/esac tokens so inline validation cases do not truncate
    # the outer public command allow-list. Quoted strings/comments are removed
    # before counting control tokens.
    labels: set[str] = set()
    depth = 1
    for line in text[start:].splitlines()[1:]:
        scan = line.split("#", 1)[0]
        if depth == 1:
            m = re.match(r"\s*([a-z][a-z0-9_-]*(?:\|[a-z][a-z0-9_-]*)*)\)", line)
            if m:
                labels.update(m.group(1).split("|"))
        depth += len(re.findall(r"\bcase\s+", scan))
        depth -= len(re.findall(r"\besac\b", scan))
        if depth <= 0:
            break
    return labels

prop = (MODULE / "module.prop").read_text()
module_id = re.search(r"^id=(.+)$", prop, re.M)
module_code = re.search(r"^versionCode=(\d+)$", prop, re.M)
if not module_id or module_id.group(1).strip() != "hannibomb":
    fail("module.prop identity is not hannibomb")
if not module_code or int(module_code.group(1)) != 211:
    fail("module.prop must declare current API versionCode 211")

contract = (NATIVE / "HanniModuleContract.java").read_text()
for token in [
    'MODULE_ID = "hannibomb"',
    "MODULE_API_MIN = 180",
    "MODULE_API_MAX = 211",
    "MODULE_API_CURRENT = 211",
    'ROOT_BRIDGE = MODULE_DIR + "/companion/root_bridge.sh"',
    'ROOT_BRIDGE_UPDATE = MODULE_UPDATE_DIR + "/companion/root_bridge.sh"',
]:
    if token not in contract:
        fail(f"Java contract missing {token}")

root_bridge = (MODULE / "companion/root_bridge.sh").read_text()
root_api_case = re.search(r'case "\$mod_ver" in ([0-9|]+)\) ;;', root_bridge)
if not root_api_case:
    fail("RootBridge module API compatibility allow-list is missing")
root_api_values = root_api_case.group(1).split("|")
expected_root_api_values = [str(value) for value in range(180, 212)]
if root_api_values != expected_root_api_values:
    fail("RootBridge must accept every coordinated module API from 180 through 211")
root_actions = command_labels(root_bridge, 'case "$cmd" in')

manager_api = (MODULE / "manager-api.sh").read_text()
api_actions = command_labels(manager_api, 'case "${1:-status}" in')
# These are consumed directly by RootBridge and deliberately do not enter manager-api.sh.
root_only = {"manager-foreground", "manager-notification-poll", "manager-notification-ack", "manager-notification-discard", "manager-toast-token", "status"}
missing_api = sorted(root_actions - root_only - api_actions)
if missing_api:
    fail("RootBridge commands missing from manager-api.sh: " + ", ".join(missing_api))

html = HTML.read_text()
ui_actions = set(re.findall(r"(?:run|moduleCommand)\(\s*\[\s*['\"]([a-z][a-z0-9_-]+)['\"]", html))
missing_bridge = sorted(ui_actions - root_actions)
if missing_bridge:
    fail("WebUI commands missing from RootBridge allow-list: " + ", ".join(missing_bridge))

# Native JavaScript interface must cover every method invoked by WebUI.
js_methods = set(re.findall(r"nativeApi\.([A-Za-z_$][\w$]*)", html))
java_methods = set(re.findall(r"@JavascriptInterface\s+public\s+(?:[\w<>\[\].]+)\s+([A-Za-z_$][\w$]*)\s*\(",
                              (NATIVE / "HanniNativeBridge.java").read_text()))
missing_js = sorted(js_methods - java_methods)
if missing_js:
    fail("WebView native methods missing from HanniNativeBridge: " + ", ".join(missing_js))

executor = (NATIVE / "HanniRootExecutor.java").read_text()
relay = (NATIVE / "HanniNotificationRelayService.java").read_text()
bridge = (NATIVE / "HanniNativeBridge.java").read_text()

if "HanniRootExecutor.execute(" not in bridge:
    fail("HanniNativeBridge does not delegate to shared RootBridge executor")

for file, body in [
    ("HanniRootExecutor.java", executor),
    ("HanniNotificationRelayService.java", relay),
]:
    if "HanniModuleContract.ROOT_BRIDGE" not in body:
        fail(f"{file} missing active RootBridge path")
    if "HanniModuleContract.ROOT_BRIDGE_UPDATE" not in body:
        fail(f"{file} missing update RootBridge path")

if "MODULE_VERSION_CODE" not in root_bridge or "MODULE_STATE" not in root_bridge:
    fail("RootBridge status does not export module version/state")
for marker in ["HANNI_MODULE_API_MIN=180", "HANNI_MODULE_API_MAX=211", "HANNI_MODULE_API_CURRENT=211"]:
    if marker not in html:
        fail(f"WebUI missing module compatibility marker: {marker}")
if "state.MODULE_VERSION_CODE" not in html:
    fail("WebUI does not validate MODULE_VERSION_CODE")
if "STATUS_AUTO_REFRESH_MS=15000" not in html or "startAutomaticStatusRefresh()" not in html:
    fail("WebUI does not refresh live status automatically while visible")
if "window.hanniRefreshStatusNow=requestImmediateStatusRefresh" not in html or "requestImmediateStatusRefresh();" not in html:
    fail("WebUI does not expose an immediate latest-status refresh action")
compose_app = (NATIVE / "ui/HanniManagerApp.kt").read_text()
view_model = (NATIVE / "ui/HanniManagerViewModel.kt").read_text()
if "Lifecycle.Event.ON_RESUME) vm.refresh()" not in compose_app:
    fail("Native Manager does not refresh live status on resume")
if "LaunchedEffect(Unit) { vm.refresh() }" not in compose_app:
    fail("Native Manager does not request initial live status")
if "fun refresh()" not in view_model:
    fail("Native Manager ViewModel has no live refresh operation")
if "statusRefreshQueuedImmediate?0:fallbackDelay" not in html:
    fail("in-flight status refresh does not prioritize queued immediate refreshes")
if "manager-notification-discard" not in html or "managerNotificationSessionPrepared" not in html:
    fail("WebUI does not clear stale notification events before its first session poll")

# Main-profile contract: Balance+ unifies daily and multitasking CPU behavior;
# HanniMemory's optional VM/LMKD Multitasking preset remains separate.
profile_common = (MODULE / "common.sh").read_text()
config_text = (MODULE / "config.conf").read_text()
if 'PROFILE) case "$value" in balanced|performance|battery) PROFILE=$value ;; multitasking) PROFILE=balanced ;; esac ;;' not in profile_common:
    fail("config loading does not normalize legacy PROFILE=multitasking to Balance+")
if '[ "$cfg_key" != GOVERNOR_MULTITASKING ] || cfg_key=GOVERNOR_BALANCED' not in profile_common:
    fail("legacy Multitasking governor setter is not mapped to the Balance+ governor")
if 'case "$cfg_value" in multitasking) cfg_value=balanced ;; esac; case "$cfg_value" in balanced|performance|battery)' not in profile_common:
    fail("set_config does not canonicalize the legacy Multitasking profile alias")
if 'case "$pair_value2" in multitasking) pair_value2=balanced ;; esac' not in profile_common:
    fail("atomic profile-pair writes do not canonicalize the legacy profile alias")
if 'multitasking) requested=$GOVERNOR_BALANCED' not in profile_common:
    fail("legacy Multitasking governor path is not redirected to the Balance+ baseline")
if 'GOVERNOR_MULTITASKING=schedutil' in config_text:
    fail("module config still declares a separate Multitasking CPU governor")
if 'PROFILE=balanced' not in config_text or 'GOVERNOR_BALANCED=' not in config_text:
    fail("module config is missing the Balance+ profile baseline")
if 'data-profile="balanced">Balance+' not in html or 'data-profile="multitasking"' in html:
    fail("WebUI must expose Balance+ as the only daily/multitasking CPU profile")
if 'id="manualMultitaskingGovernor"' in html or 'saveManualMultitaskingGovernorBtn' in html:
    fail("WebUI still exposes a separate Multitasking CPU governor control")
if 'data-hanni-ai="profile:multitasking"' in html:
    fail("Hanni AI still exposes a duplicate Multitasking CPU profile action")
if "multitasking|multitugas" not in html:
    fail("WebUI natural-language parser must keep legacy Multitasking as a Balance+ alias")
if 'HANNI_PROFILE_GOVERNOR_MULTITASKING=$GOVERNOR_BALANCED' not in manager_api:
    fail("Manager API compatibility status field is not mapped to the shared Balance+ governor")
if 'case "${2:-}" in balanced|multitasking|performance|battery)' not in manager_api:
    fail("Manager API must accept legacy Multitasking profile actions as a compatibility alias")
if 'MEMORY_PROFILE) case "$value" in auto|performance|multitasking|stability|default)' not in profile_common:
    fail("independent HanniMemory Multitasking preset must remain available")
if 'MEMORY_PROFILE=auto' not in config_text:
    fail("module config does not retain automatic HanniMemory selection")
integrations = (MODULE / "integrations.sh").read_text()
if 'balanced) echo multitasking' not in integrations:
    fail("Balance+ auto profile is not mapped to the optional HanniMemory multitasking preset")
# The Wi-Fi scan policy already exists in the module API; ensure the Manager exposes it.
for element_id in ["wifiScanThrottleToggle", "wifiScanThrottlePreferenceValue", "wifiScanThrottleState",
                   "wifiScanThrottleAuditBtn", "wifiScanThrottleRestoreBtn"]:
    if not re.search(r'id=[\"\']' + re.escape(element_id) + r'[\"\']', html):
        fail(f"WebUI is missing Wi-Fi scan control element {element_id}")
if "wifi-throttle" not in ui_actions or "wifi-throttle" not in root_actions or "wifi-throttle" not in api_actions:
    fail("Wi-Fi scan throttle is not wired end-to-end from WebUI through RootBridge to Manager API")
if "WIFI_THROTTLE_STATE" not in html or "WIFI_SCAN_THROTTLE_STATUS" not in html:
    fail("WebUI does not display module and Android Wi-Fi throttle state")

# The preset is a reference-only settings profile and must retain cautious defaults.
preset = (ROOT / "recommendations/GALE_DAILY_BALANCED.conf").read_text()
safe_settings = ["MODE=hybrid", "PROFILE=balanced", "ENABLE_GOVERNOR_CONTROL=1", "ENABLE_GPU_ADAPTIVE=1",
                 "ENABLE_MEMORY_CONTROLLER=0", "ENABLE_MEMORY_WHITELIST=0", "ENABLE_AUTO_CACHE_CLEAN=0",
                 "ENABLE_NETWORK_AUTO_PROFILE=0", "ENABLE_WIFI_SCAN_THROTTLE=0", "ENABLE_TOUCH_RUNTIME_ON=0",
                 "ENABLE_HANNI_REFRESH_UNLOCK=0", "UNIFIED_CORE_MODE=shadow", "ENABLE_CONFLICT_PROTECTION=1"]
for line in safe_settings:
    if line not in preset:
        fail(f"recommended Gale preset missing conservative setting: {line}")

# First-install defaults and the reference preset must agree on the safe gates.
config = (MODULE / "config.conf").read_text()
common = (MODULE / "common.sh").read_text()
load_defaults = common.split("while IFS='=' read -r key value; do", 1)[0]
for line in safe_settings:
    if line.startswith("ENABLE_") or line.startswith("UNIFIED_CORE_MODE=") or line.startswith("MODE=") or line.startswith("PROFILE="):
        if line not in config:
            fail(f"module first-install config disagrees with preset: {line}")
        if not re.search(r"\b" + re.escape(line) + r"\b", load_defaults):
            fail(f"common.sh fallback default disagrees with preset: {line}")


# The new advanced network controls must be wired to their allow-listed backend actions.
for element_id in ["featureControlCenter", "featureControlRefreshBtn", "dscpToggle", "dscpPort", "dscpValue", "dscpProtocol", "dscpSaveBtn", "dscpAuditBtn", "tcApplyBtn", "tcAuditBtn", "tcRestoreBtn"]:
    if not re.search(r'id=[\"\']' + re.escape(element_id) + r'[\"\']', html):
        fail(f"WebUI is missing Control Center element {element_id}")
for action in ["dscp-config", "dscp", "tc-status", "tc-apply", "tc-restore"]:
    if action not in ui_actions or action not in root_actions or action not in api_actions:
        fail(f"advanced network action is not wired end-to-end: {action}")
if "Number(value('MODULE_VERSION_CODE','0'))<202" not in html:
    fail("DSCP activation must be gated on module API 202+")
if "refreshStatus();" not in html or "featureControlRefreshBtn" not in html:
    fail("Feature Control Center refresh action is missing")
if not (APP / "app/src/main/assets/appui/index.html").read_bytes() == (MODULE / "companion/appui/index.html").read_bytes():
    fail("Android app WebUI and module companion WebUI are not byte-identical")
for element_id in ["fcGovernorState", "fcAdaptiveState", "fcGpuState", "fcGameState", "fcHgoState", "fcTcpState", "fcAiTcpState", "fcWifiState", "fcDscpState", "fcTcState", "fcMemoryState", "fcWhitelistState", "fcCacheState", "fcTouchState", "fcRefreshState", "fcNotificationState", "fcBootState", "fcConflictState"]:
    if not re.search(r'id=[\"\']' + re.escape(element_id) + r'[\"\']', html):
        fail(f"Feature Control Center is missing runtime state {element_id}")
for marker in ["MEMORY_CONTROLLER_STATUS", "MEMORY_WHITELIST_APPLIED_COUNT", "HANNI_WORKLOAD_ADAPTIVE_STATE", "HANNI_GPU_JOURNAL_PRESENT", "TOUCH_RUNTIME_STATE", "REFRESH_UNLOCK_STATUS", "BOOT_GUARD_STATUS"]:
    if marker not in html:
        fail(f"Feature Control Center is missing runtime field {marker}")

# Notification relay and initial activation contract.
for method in ["notificationRelayState", "setBackgroundServiceEnabled", "ensureBackgroundService", "backgroundServiceEnabled", "backgroundServiceState"]:
    if method not in java_methods or f"nativeApi.{method}" not in html:
        fail(f"Notification relay native method is not wired end-to-end: {method}")
for method in ["backgroundPolicyState", "requestBackgroundExemption", "openBackgroundSettings"]:
    if method not in java_methods or f"nativeApi.{method}" not in html:
        fail(f"Background policy native method is not wired end-to-end: {method}")
boot_receiver = NATIVE / "HanniBootReceiver.java"
if not boot_receiver.exists() or "ACTION_BOOT_COMPLETED" not in boot_receiver.read_text():
    fail("Native boot receiver is missing")
manifest = (APP / "app/src/main/AndroidManifest.xml").read_text()
for permission in ["RECEIVE_BOOT_COMPLETED", "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"]:
    if permission not in manifest:
        fail(f"Android manifest missing {permission}")
if "HanniBootReceiver" not in manifest or "foregroundServiceType=\"specialUse\"" not in manifest:
    fail("Background relay boot receiver / specialUse service declaration is missing")
if "cmd notification post" in (MODULE / "common.sh").read_text():
    fail("Module common.sh must not post notifications as Android shell")
if "post_android_notification" in (MODULE / "common.sh").read_text() or "notification_exec()" in (MODULE / "common.sh").read_text():
    fail("Shell notification fallback must remain removed")
if "age -gt 600" in (MODULE / "companion/root_bridge.sh").read_text():
    fail("Native relay queue must not silently expire unacknowledged events")
if "HANNIBOMB_FORCE_NOTIFY" not in (MODULE / "common.sh").read_text():
    fail("Final OFF notification must be queued even as event notifications turn OFF")
if "MANAGER_EVENT" not in (MODULE / "companion/root_bridge.sh").read_text():
    fail("RootBridge native notification queue API is missing")
service = (NATIVE / "HanniNotificationRelayService.java").read_text()
activity = (NATIVE / "MainActivity.java").read_text()
notification_center = (NATIVE / "HanniNotificationCenter.java").read_text()
if 'hannibomb_hb_status_v4' not in notification_center:
    fail("Notification channel v4 is missing from the shared notification center")
if 'hannibomb_hb_status_v3' not in notification_center or 'retireLegacyEventChannels' not in notification_center:
    fail("Previous event channel cleanup is missing from the shared notification center")
if "managerForeground = true;" not in activity:
    fail("Activity must hold the relay before WebView cold-start queue cleanup")
if "PREF_BACKGROUND_ENABLED" not in service or "backgroundServiceToggle" not in html:
    fail("Independent default-ON native background service control is missing")
if "setNotificationRelayEnabled" in html or "syncNotificationRelayEnabled" in html:
    fail("Event notification preference must not stop the native background relay")
for relay_state in ["permission_required", "app_blocked", "service_channel_blocked", "channel_blocked", "starting", "running", "not_running"]:
    if relay_state not in service:
        fail(f"Notification relay state is missing: {relay_state}")
if "PREF_PERMISSION_REQUESTED" not in activity or "shouldShowRequestPermissionRationale" not in activity:
    fail("Notification permission prompt state is not persisted")
if "ensureBackgroundService(this)" not in activity:
    fail("MainActivity must ensure the default-ON app-owned background service on resume")
if "ensureBackgroundService(context)" not in boot_receiver.read_text():
    fail("Boot receiver must restart the user-enabled background service")
if "startRequested" not in service or "serviceRunning" not in service:
    fail("Notification service does not expose idempotent runtime start state")
if "notificationRelayState" not in html or "backgroundServiceState" not in html or "relay aplikasi berjalan di latar" not in html:
    fail("Notification UI does not show actual native relay runtime state")
if not (NATIVE / "HanniGalleryWebChromeClient.java").exists() or "indexedDB" not in html:
    fail("Custom banner gallery picker or IndexedDB persistence is missing")
if not (NATIVE / "HanniGalleryWebChromeClient.java").exists():
    fail("Native gallery picker source is missing")
if not (APP / "app/src/main/assets/appui/index.html").read_bytes() == (MODULE / "companion/appui/index.html").read_bytes():
    fail("Android app and module WebUI differ after the notification fix")
if (APP / "app/src/main/assets/appui/index.html").read_bytes() != (MODULE / "companion/appui/index.html").read_bytes():
    fail("App and module WebUI copies differ")
app_gradle = (APP / "app/build.gradle").read_text()
if "versionCode 122" not in app_gradle or "versionName '1.2.3'" not in app_gradle:
    fail("Manager app version must be permanent 1.2.3 / versionCode 122")
if "versionNameSuffix" in app_gradle:
    fail("Manager debug APK must keep the visible versionName exactly 1.2.3")
module_version = re.search(r"^version=(.+)$", prop, re.M)
if not module_version or module_version.group(1).strip() != "1.2.3":
    fail("KernelSU module display version must be permanent 1.2.3")
# HanniMemory must aggregate failures rather than swallowing internal writes.
integrations = (MODULE / "integrations.sh").read_text()
for marker in ["_HMC_APPLY_FAILURES", "_hmc_apply_report_finish partial", "_hmc_apply_report_finish unsupported"]:
    if marker not in integrations:
        fail("HanniMemory does not report truthful aggregated apply status: " + marker)
# Performance selection is independent from Android Game Mode. Do not block
# the validated Hanni governor because Android Game Mode also has a journal.
governor_start = common.find("apply_governor_profile() {")
governor_end = common.find("\nrestore_governor_profile() {", governor_start)
if governor_start < 0 or governor_end < 0:
    fail("CPU governor apply/restore functions are missing")
governor_body = common[governor_start:governor_end]
if "CPU_APPLY_STATUS=game_session_observe_only" in governor_body or "HANNIBOMB_GAME_CPU_FALLBACK" in governor_body:
    fail("Game Auto still suppresses CPU governor application")
if "domain_conflict_guard cpu" not in governor_body or "hanni_profile_governor_option_supported" not in governor_body:
    fail("CPU governor path is missing conflict/capability gates")
if re.search(r"scaling_(?:min|max)_freq.{0,40}(?:>|tee)|(?:>|tee).{0,40}scaling_(?:min|max)_freq", governor_body):
    fail("CPU governor path writes an explicit frequency floor/ceiling")
if 'echo "VERSION=1.2.3"' not in manager_api:
    fail("Manager API status output is not synchronized to permanent release version 1.2.3")
action_source = (MODULE / "action.sh").read_text()
if "hb_version=1.2.3" not in action_source or "hb_status_version=1.2.3" not in common:
    fail("module action/status fallback version is not synchronized to 1.2.3")
if "v1.2.3" not in html or "'VERSION','1.2.3'" not in html:
    fail("WebUI version pill or module fallback is not synchronized to 1.2.3")
if (MODULE / "companion/HanniBombManager.apk").exists():
    fail("compiled APK must be supplied by the signed build, not committed into source")
# Ensure the default artwork and monochrome notification glyph stay identical across app/module.
APP_UI = APP / "app/src/main/assets/appui"
MOD_UI = MODULE / "companion/appui"
for asset in ["index.html", "mascot-banner.webp", "notification-avatar.png", "flower-pattern.svg", "hanni-floral-dark.webp"]:
    if not (APP_UI / asset).exists() or not (MOD_UI / asset).exists():
        fail(f"paired WebUI asset is missing: {asset}")
    if (APP_UI / asset).read_bytes() != (MOD_UI / asset).read_bytes():
        fail(f"paired app/module WebUI asset differs: {asset}")
status_icon = APP / "app/src/main/res/drawable-nodpi/ic_stat_hb.png"
if not status_icon.exists():
    fail("Android status-bar notification icon is missing")
if "setSmallIcon(R.drawable.ic_stat_hb)" not in service or "setSmallIcon(R.drawable.ic_stat_hb)" not in notification_center:
    fail("foreground/event notifications do not share the same small status-bar icon")
if "BitmapFactory.decodeResource(context.getResources(), R.drawable.hanni_notification_photo)" not in notification_center:
    fail("status notifications lack the colour notification portrait")
if "BitmapFactory.decodeResource(getResources(), R.drawable.hanni_notification_photo)" not in service:
    fail("persistent foreground-service notification lacks the colour notification portrait")
photo = APP / "app/src/main/res/drawable-nodpi/hanni_notification_photo.png"
if not photo.exists():
    fail("large Android notification artwork is missing")
if photo.read_bytes() != (APP_UI / "notification-avatar.png").read_bytes():
    fail("colour notification portrait and Manager avatar must use the supplied matching artwork")
if status_icon.stat().st_size < 1000 or photo.stat().st_size < 1000:
    fail("notification artwork files appear empty or truncated")
try:
    from PIL import Image
    with Image.open(status_icon) as im:
        if im.mode != "RGBA" or im.size != (192, 192):
            fail("status-bar glyph must be a 192x192 RGBA monochrome asset")
        raw = im.tobytes()
        if any(raw[i] != 255 or raw[i+1] != 255 or raw[i+2] != 255
               for i in range(0, len(raw), 4)):
            fail("status-bar glyph must use white RGB with alpha mask only")
    with Image.open(photo) as im:
        if im.mode != "RGBA" or im.size != (512, 512):
            fail("colour notification portrait must be 512x512 RGBA")
except ImportError:
    pass
if (APP_UI / "ic_stat_hb.png").exists() or (MOD_UI / "ic_stat_hb.png").exists():
    fail("unused status-bar glyph copy remains in WebUI assets; keep the Android drawable as the single native source")
if photo.read_bytes() != (MOD_UI / "notification-avatar.png").read_bytes():
    fail("module companion avatar differs from Android colour notification artwork")
# Catch duplicate IDs: duplicated IDs break WebView selectors and tap-state updates.
ids = re.findall(r"\bid=[\"']([^\"']+)[\"']", html)
if len(ids) != len(set(ids)):
    duplicates = sorted({item for item in ids if ids.count(item) > 1})
    fail("duplicate WebUI element IDs: " + ", ".join(duplicates))
if "sourceElement:e.target" not in html or "activeToggleOrigin" not in html:
    fail("checkbox source tracking/rollback is not wired")
if "requestNotificationAccess()" not in html or "modul belum tersambung" not in html:
    fail("Android-first notification permission flow is missing")

# Game Auto is a mandatory Performance session; profile selectors are retired.
watcher = (MODULE / "watcher.sh").read_text()
if 'game_target_profile=$(hanni_game_profile_target)' not in watcher or 'game_old_profile' not in watcher or 'manual $game_target_profile' not in watcher:
    fail("Game Auto must journal the previous profile and always apply global Performance")
if 'HANNIBOMB_GAME_RETURN=1' not in watcher or 'restore_game_override' not in watcher:
    fail("Game Auto exit must reapply the saved Hybrid profile")
if any(token in common + manager_api + root_bridge + html for token in ("hanni_game_app_profile_set", "hanni_game_app_profile_get", "GAME_APP_PROFILES=", "game-profile", "gameAppProfileCard", "Per-Game Profile Policy")):
    fail("retired per-game profile policy remains exposed or stored")
if 'surfaceflinger-fps-snapshot' not in manager_api or 'HANNI_SF_FPS_SCOPE=global_compositor_estimate' not in common:
    fail("manual SurfaceFlinger compositor snapshot is missing or mislabeled")
if 'id="surfaceFlingerSnapshotBtn"' not in html or 'Hanni Universal Game Stability' not in html:
    fail("adaptive game stability panel or SurfaceFlinger telemetry UI is missing")
if 'target_mode=hybrid' not in common or '[ "$target_profile" != performance ] || target_profile=balanced' not in common or 'game_target_profile' not in common:
    fail("Game Auto exit must return to Hybrid and map prior Performance to Balance")
if '[ "${AI_SAFETY_GUARD_ACTIVE:-0}" != 1 ] || return 0' in common:
    fail("Android Game Mode Performance must not be blocked by Hanni advisory guard")
if 'notify_config_transition' not in common or 'notify_feature_transition' not in common or 'notify_config_pair_transition' not in common:
    fail("Feature/configuration changes must be queued for Android status-bar delivery")
native_text = (NATIVE / "HanniNativeBridge.java").read_text()
manifest_text = (ROOT / "AndroidProject/app/src/main/AndroidManifest.xml").read_text()
if ("wifiScanThrottleState()" not in native_text or "isScanThrottleEnabled()" not in native_text
        or "android.permission.ACCESS_WIFI_STATE" not in manifest_text
        or "readAndroidWifiScanThrottle()" not in html
        or "rollbackOnFailure:false" not in html):
    fail("Wi-Fi Scan Throttle must use Android WifiManager read-back and keep stored preference separate from runtime support")
if ("WIFI_APPLY_STATUS=unsupported_unexposed" not in common
        or "WIFI_APPLY_STATUS=legacy_setting_written_runtime_unverified" not in common
        or 'apply_wifi_scan_throttle "${3:-unknown}"' not in manager_api):
    fail("Wi-Fi Scan Throttle must report unsupported/unverified Android state without falsely claiming success")
stat_icon = ROOT / "AndroidProject/app/src/main/res/drawable-nodpi/ic_stat_hb.png"
if not stat_icon.is_file() or ".setSmallIcon(R.drawable.ic_stat_hb)" not in notification_center:
    fail("Android status-bar small notification icon resource is missing")
if "HANNI UNIVERSAL GAME STABILITY · GAME AUTO PERFORMANCE" not in html:
    fail("Frame Stability UI must be replaced with the Hanni Universal Game Stability fallback")
if ("GOVERNOR_WORKLOAD_BOOST" not in common or "requested=$GOVERNOR_WORKLOAD_BOOST" not in common
        or 'GOVERNOR_BALANCED "$balanced" GOVERNOR_WORKLOAD_BOOST "$performance"' not in manager_api
        or 'HANNI_WORKLOAD_GOVERNOR_PERFORMANCE=${GOVERNOR_WORKLOAD_BOOST:-unknown}' not in common):
    fail("Balance+ workload boost must use its own short-lived governor, separate from game/manual Performance")
if ('Notification.CATEGORY_STATUS' not in notification_center
        or 'NotificationManager.IMPORTANCE_DEFAULT' not in notification_center
        or 'events.enableVibration(false)' not in notification_center
        or 'events.setSound(null, null)' not in notification_center
        or 'EVENT_NOTIFICATION_ID = 42000' not in notification_center
        or 'HanniNotificationCenter.postEvent' not in native_text
        or 'HanniNotificationCenter.postEvent' not in service
        or 'setGroup(' in service
        or 'setGroupSummary(true)' in notification_center):
    fail("Feature/profile notifications must share one silent status-bar-visible notification without shade stacking")
if ('nap=2' not in watcher or 'if [ -n "$_fg_activity" ]' not in watcher
        or 'if [ -n "$_fg_windows" ]' not in watcher
        or 'dumpsys activity top' not in watcher
        or 'last_tcp_watch' not in watcher or 'last_network_probe' not in watcher
        or 'gpu_retry_stamp' not in watcher):
    fail("Game Auto must use the optimized 2-second cadence with independent slow maintenance probes")
if 'every 2 seconds' not in manager_api:
    fail("Manager API does not report the current Game Auto detection cadence")

# Notification delivery is claim -> notify -> durable posted mark -> idempotent ACK.
delivery_store = NATIVE / "HanniNotificationDeliveryStore.java"
if not delivery_store.is_file():
    fail("atomic notification delivery ledger is missing")
store_text = delivery_store.read_text()
if "claimPosting(Context context, String eventId)" not in store_text or ".commit();" not in store_text or "CLAIM_LEASE_MS" not in store_text:
    fail("notification delivery ledger lacks an atomic durable claim/lease")
if "HanniNotificationDeliveryStore.claimPosting(context, eventId)" not in notification_center or "HanniNotificationDeliveryStore.markPosted(context, eventId)" not in notification_center:
    fail("shared notification center does not claim and durably mark event IDs")
# Status-bar notification and Toast intent must remain one durable queue event.
if ("boolean toastEligible" not in notification_center
        or "boolean toastQueued = MAIN_HANDLER.post(() -> {" not in notification_center
        or "HanniNotificationDeliveryStore.releaseClaim(context, eventId);" not in notification_center
        or notification_center.find("boolean toastQueued = MAIN_HANDLER.post") > notification_center.find("HanniNotificationDeliveryStore.markPosted(context, eventId)")
        or "postModuleNotificationWithIntent" not in native_text
        or "event.toastEligible" not in service
        or "MANAGER_EVENT_TOAST=%s" not in root_bridge
        or "MANAGER_EVENT_TOAST=%s" not in (MODULE / "companion/manager_notification_bridge.sh").read_text()):
    fail("foreground/background notification path does not preserve same-event Toast intent")
notify_fn = (MODULE / "common.sh").read_text()
notify_fn = notify_fn[notify_fn.index("\nnotify_event() {") + 1:notify_fn.index("\nnotify_event_async() {", notify_fn.index("\nnotify_event() {") + 1)]
if ("toast_eligible" not in notify_fn
        or "manager_background_toast \"$NOTIFICATION_MESSAGE\"" in notify_fn
        or "printf '%s|%s|%s|%s\\n'" not in notify_fn):
    fail("module event producer still sends Toast out-of-band instead of durable queue metadata")
if "Temporary notification event cannot be acknowledged" not in root_bridge or root_bridge.count('case "$event_file" in *.tmp) continue ;; esac') < 3:
    fail("RootBridge must ignore temporary queue files and refuse their ACK")
if "HANNIBOMB_GAME_CPU_FALLBACK" in (MODULE / "watcher.sh").read_text():
    fail("obsolete Game Auto governor fallback flag remains in watcher")

# Regression guards: Android Battery Saver is not Hanni's hard low-battery guard.
if 'elif [ "$LOW_POWER" = 1 ] ||' in common:
    fail("Android Battery Saver must not latch the hard Battery Guard")
if 'AI_BATTERY_GUARD_ACTIVE:-0} = 1 ] && [ "${LOW_POWER:-0}" != 1' in common:
    fail("Game Auto hard battery guard still depends on LOW_POWER")
if 'GAME_PACKAGES=com.dts.freefiremax' not in common or 'GAME_PACKAGES=com.dts.freefiremax' not in config:
    fail("Free Fire MAX must be included in device default game detection")
if "toast((title?title+': ':'')+message);" in html or 'managerNotificationSnackShown' in html:
    fail("Manager foreground queue must not create a popup for every queued event")
if '.toastarea{display:none!important}' not in html or "const status=$('actionStatus')" not in html or 'pendingToast' in html:
    fail("Bottom floating toasts must be hidden while inline action feedback remains")

# Integrated Manager APK contract: only the signed release APK is embedded
# at packaging time, and the runtime installer must preserve existing app data.
manager_installer = MODULE / "companion/install_manager.sh"
customize_hook = MODULE / "customize.sh"
module_service = MODULE / "service.sh"
if not manager_installer.is_file() or not customize_hook.is_file():
    fail("integrated Manager installer/customize hook is missing")
installer_text = manager_installer.read_text()
customize_text = customize_hook.read_text()
service_text = module_service.read_text()
for marker in ["sha256sum", "pm install -r --user 0", "versionCode", "INSTALL_FAILED_UPDATE_INCOMPATIBLE", "manager-install-signature-conflict"]:
    if marker not in installer_text:
        fail("Manager installer safety contract is missing: " + marker)
if "pm uninstall" in installer_text or re.search(r"\bpm\s+install[^\n]*\s-d(?:\s|$)", installer_text):
    fail("Manager installer must never uninstall the old app or force a downgrade")
if 'sh "$MODPATH/companion/install_manager.sh" "$MODPATH" install' not in customize_text:
    fail("KernelSU customize hook does not attempt Manager installation during module flash")
if 'sh "$MODDIR/companion/install_manager.sh" "$MODDIR" boot' not in service_text or 'scheduled in background' not in service_text:
    fail("KernelSU service does not retry Manager installation in the background after boot")
if (MODULE / "companion/HanniBombManager.apk").exists():
    fail("signed Manager APK must be supplied to release packaging, not committed into source")
release_build = (ROOT / "tools/build-termux-release.sh").read_text()
if "--apk" not in release_build or "--apksigner" not in release_build or "Integrated-KernelSU-Module.zip" not in release_build:
    fail("release builder does not embed the signed Manager APK into one integrated module ZIP")

# Toast eligibility is carried with the same durable event as the status-bar notification.
notify_start = common.index("\nnotify_event() {") + 1
notify_fn = common[notify_start:common.index("\nnotify_event_async() {", notify_start)]
async_start = common.index("\nnotify_event_async() {") + 1
async_fn = common[async_start:common.index("\nrecord_mode_transition() {", async_start)]
if 'manager_background_toast "$NOTIFICATION_MESSAGE"' in notify_fn or "HANNIBOMB_TOAST_REASON" not in notify_fn or "toast_eligible" not in notify_fn or "HANNIBOMB_USER_ACTION" not in notify_fn:
    fail("notification producer must persist eligibility instead of directly dispatching Toast")
if "status-bar and optional Toast intent queued together" not in notify_fn:
    fail("passive profile events must remain status-bar-only in the unified queue")
if 'case "$async_reason" in game_enter|game_exit|performance_enter|performance_exit' not in async_fn or "HANNIBOMB_TOAST_ELIGIBLE" in async_fn:
    fail("async notification worker does not preserve explicit Manager Toast intent")
if "manager_background_toast()" not in common:
    fail("legacy authenticated Toast compatibility helper was unexpectedly removed")
bridge_source = (MODULE / "companion/root_bridge.sh").read_text()
if "HANNIBOMB_USER_ACTION=1" not in bridge_source or "manager_read_only=1" not in bridge_source:
    fail("Manager mutation commands must be distinguished from passive read-only queries")
if "hanni_extract_top_activity_package()" not in common or "mObscuringWindow" in common[common.index("hanni_extract_activity_packages() {"):common.index("hanni_extract_top_activity_package() {")]:
    fail("Game Auto foreground parser still accepts non-resumed overlay/history activity records")
if "Ini bukan Game Auto" not in common or "HanniBomb · Adaptive Boost" not in common:
    fail("non-game Adaptive Workload Performance transition is not clearly distinguished")
if 'android:stopWithTask="false"' not in manifest or 'return START_STICKY;' not in service:
    fail("Manager background relay must remain independent of Recents task removal")
if "@Override public void onTaskRemoved(Intent rootIntent)" not in service or "scheduleNextPoll(1L)" not in service:
    fail("Manager relay does not resume its poll after Recents task removal")
if "service_launch_root_worker" not in service_text or "nohup /system/bin/sh" not in service_text:
    fail("module root workers are not detached from the service-hook shell")
if 'service_launch_root_worker "$MODDIR/watcher.sh" watcher' not in service_text or 'service_launch_root_worker "$MODDIR/core-supervisor.sh"' not in service_text:
    fail("existing watcher/Core shadow supervisor are not launched as independent root workers")
if 'service_launch_root_worker "$MODDIR/runtime-supervisor.sh"' not in service_text:
    fail("root runtime supervisor is not launched independently from Manager/Recents")
runtime_supervisor = (MODULE / "runtime-supervisor.sh").read_text()
for marker in ["watcher_is_alive()", "process_matches_script", "watcher restart requested", "shutdown_requested"]:
    if marker not in runtime_supervisor:
        fail("runtime supervisor contract missing " + marker)
if "RUNTIME_SUPERVISOR" not in manager_api or "RUNTIME_SUPERVISOR" not in html:
    fail("Manager does not expose the root runtime supervisor state")
governor_apply = common[common.index("apply_governor_profile() {"):common.index("\nrestore_governor_profile() {")]
for marker in ["CPU_APPLY_STATUS=already_active", "_fast_all_active", "domain_conflict_guard cpu"]:
    if marker not in governor_apply:
        fail("Performance governor fast reconciliation is missing " + marker)
if "disabled_no_pending_journal" not in common or "memory_controller.state" not in common:
    fail("profile transition does not skip disabled HanniMemory work only when no recovery journal exists")

# Permanent release identity and independent internal/API counters.
source_manifest_path = ROOT / "SOURCE_MANIFEST.json"
if not source_manifest_path.exists():
    fail("SOURCE_MANIFEST.json is missing")
source_manifest = json.loads(source_manifest_path.read_text())
if source_manifest.get("display_version") != "1.2.3":
    fail("source manifest display version must remain permanently 1.2.3")
if source_manifest.get("manager_version_code") != 122:
    fail("source manifest Manager versionCode must be 122")
if source_manifest.get("module_api_version_code") != 211:
    fail("source manifest Module API versionCode must be 211")
if source_manifest.get("file_count") != len(source_manifest.get("files", [])):
    fail("source manifest file_count does not match its entries")
manifest_files = {entry["path"]: entry for entry in source_manifest.get("files", [])}
actual_source_files = {}
for path in ROOT.rglob("*"):
    if not path.is_file():
        continue
    rel = path.relative_to(ROOT)
    if any(part in {".git", ".gradle", "build", "target", "__pycache__"} for part in rel.parts):
        continue
    if path.name in {"SOURCE_MANIFEST.json", ".DS_Store", "local.properties", "keystore.properties"} or path.suffix in {".pyc", ".class", ".apk"}:
        continue
    actual_source_files[rel.as_posix()] = path
if set(actual_source_files) != set(manifest_files):
    missing = sorted(set(actual_source_files) - set(manifest_files))
    stale = sorted(set(manifest_files) - set(actual_source_files))
    fail("source manifest file set differs; untracked=" + ",".join(missing[:8]) + " missing=" + ",".join(stale[:8]))
for rel, path in actual_source_files.items():
    data = path.read_bytes()
    entry = manifest_files[rel]
    if entry.get("size_bytes") != len(data) or entry.get("sha256") != hashlib.sha256(data).hexdigest():
        fail("source manifest size/SHA-256 mismatch: " + rel)

# Verify all maintained app/module mirrors, not only the high-level WebView contract.
for asset in ["index.html", "flower-pattern.svg", "hanni-floral-dark.webp", "mascot-banner.webp", "notification-avatar.png"]:
    app_asset = APP / "app/src/main/assets/appui" / asset
    mod_asset = MODULE / "companion/appui" / asset
    if not app_asset.is_file() or not mod_asset.is_file() or app_asset.read_bytes() != mod_asset.read_bytes():
        fail("app/module WebUI asset mirror differs: " + asset)
# Native Java, Android manifest and drawable resources live only in AndroidProject.
# The module ships the prebuilt, release-signed APK; maintaining a second Java tree
# here caused stale source mirrors and was never consumed by the module runtime.
if (MODULE / "native-source").exists():
    fail("obsolete native-source mirror remains; AndroidProject must be the single native source")
for app_asset, mod_asset in [
    (ROOT / "recommendations/GALE_DAILY_BALANCED.conf", MODULE / "recommendations/GALE_DAILY_BALANCED.conf"),
]:
    if not app_asset.is_file() or not mod_asset.is_file() or app_asset.read_bytes() != mod_asset.read_bytes():
        fail("paired app/module resource mirror differs: " + str(app_asset.relative_to(ROOT)))

# The public 1.2.3 label is immutable; API 211 and Android versionCode are separate.
if "versionName '1.2.3'" not in app_gradle or "versionCode 122" not in app_gradle:
    fail("Gradle release/versionCode contract mismatch")
if not re.search(r"^version=1\.2\.3$", prop, re.M) or not re.search(r"^versionCode=211$", prop, re.M):
    fail("module.prop release/API contract mismatch")
if "echo \"VERSION=1.2.3\"" not in manager_api or "hb_version=1.2.3" not in action_source or "hb_status_version=1.2.3" not in common:
    fail("module status/version fallbacks are not locked to 1.2.3")
if "v1.2.3" not in html or "'VERSION','1.2.3'" not in html:
    fail("WebUI visible/fallback release version is not locked to 1.2.3")

print("PASS: module identity hannibomb / permanent display version 1.2.3 / API 211")
print("PASS: Manager permanent display version 1.2.3 / Android versionCode 122")
print("PASS: signed APK integration hook, SHA-256 check, no-uninstall policy and boot retry")
print("PASS: Manager notification artwork is sourced once from AndroidProject")
print(f"PASS: RootBridge command allow-list ({len(root_actions)} actions) matches Manager API")
print(f"PASS: WebUI command references ({len(ui_actions)}) exist in RootBridge")
print(f"PASS: native WebView methods ({len(js_methods)}) exist in Java bridge")
print("PASS: app and background relay share active/update RootBridge paths")
print("PASS: WebUI validates module API 180–211 and marks API 211 current")
print("PASS: Wi-Fi scan setting is wired through WebUI → RootBridge → Manager API")
print("PASS: recommended Gale preset and first-install/fallback defaults share safe gates")
print("PASS: independent default-ON background relay, persisted permission handling and runtime states")
print("PASS: banner gallery picker and IndexedDB persistence remain present")
print("PASS: permanent 1.2.3 / Manager code 122 / Module API 211 contract")
print("PASS: unified Balance+ CPU profile, legacy migration aliases and optional HanniMemory preset")
print("PASS: source manifest file set and SHA-256 inventory")
print("PASS: WebUI and required recommendation mirrors are byte-identical; AndroidProject is the sole native source")
