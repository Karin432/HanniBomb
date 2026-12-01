package com.hannibomb.manager;

import android.Manifest;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.PowerManager;
import android.os.SystemClock;
import android.util.Log;
import android.provider.Settings;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Local WebView bridge for HanniBomb Manager.
 * It only forwards structured argv to the installed module's allow-listed root_bridge.sh.
 * No arbitrary shell string is accepted from JavaScript.
 */
public final class HanniNativeBridge {
    private static final String TAG = "HanniNativeBridge";
    private static final String ROOT_BRIDGE = HanniModuleContract.ROOT_BRIDGE;
    static final String EVENT_CHANNEL = HanniNotificationCenter.EVENT_CHANNEL;
    static final String SERVICE_CHANNEL = HanniNotificationCenter.SERVICE_CHANNEL;
    static final int EVENT_NOTIFICATION_ID = HanniNotificationCenter.EVENT_NOTIFICATION_ID;
    private static final Pattern CALLBACK = Pattern.compile("hb_callback_[A-Za-z0-9_]{1,100}");
    private static final Pattern EVENT_ID = Pattern.compile("event\\.[A-Za-z0-9_.-]{1,90}");


    private final WeakReference<MainActivity> activityRef;
    private volatile WebView webView;

    HanniNativeBridge(MainActivity activity, WebView view) {
        activityRef = new WeakReference<>(activity);
        webView = view;
    }

    void detach() { webView = null; }

    @JavascriptInterface public void execAsync(String argsJson, String callbackId) {
        if (callbackId == null || !CALLBACK.matcher(callbackId).matches()) return;
        if (argsJson == null || argsJson.length() > 4096) {
            deliver(callbackId, new HanniRootExecutor.Result(2, "", "Structured root arguments are missing or too large."));
            return;
        }
        final List<String> args;
        try {
            JSONArray json = new JSONArray(argsJson);
            if (json.length() < 1 || json.length() > 8) throw new IllegalArgumentException("Invalid argument count");
            args = new ArrayList<>();
            for (int i = 0; i < json.length(); i++) {
                Object item = json.get(i);
                if (!(item instanceof String)) throw new IllegalArgumentException("Only string arguments are accepted");
                String value = (String) item;
                if (value.length() > 256 || value.indexOf('\0') >= 0) throw new IllegalArgumentException("Invalid argument");
                args.add(value);
            }
        } catch (Exception e) {
            deliver(callbackId, new HanniRootExecutor.Result(2, "", "Invalid structured root arguments: " + e.getMessage()));
            return;
        }
        final long queuedAt = SystemClock.elapsedRealtime();
        HanniRootExecutor.execute(args, result -> deliver(callbackId, result));
    }

    private void deliver(String callbackId, HanniRootExecutor.Result result) {
        WebView target = webView;
        if (target == null) return;
        try {
            JSONObject payload = new JSONObject();
            payload.put("code", result.code);
            payload.put("stdout", result.stdout);
            payload.put("stderr", result.stderr);
            String js = "if(window.__hanniNativeComplete){window.__hanniNativeComplete(" +
                    JSONObject.quote(callbackId) + "," + payload.toString() + ");}";
            target.post(() -> {
                WebView current = webView;
                if (current != null) current.evaluateJavascript(js, null);
            });
        } catch (Exception ignored) { }
    }

    @JavascriptInterface public void toast(String message) {
        MainActivity activity = activityRef.get();
        if (activity == null) return;
        String safe = message == null ? "" : message.substring(0, Math.min(220, message.length()));
        activity.runOnUiThread(() -> Toast.makeText(activity, safe, Toast.LENGTH_SHORT).show());
    }

    @JavascriptInterface public boolean isManagerResumed() {
        MainActivity activity = activityRef.get();
        return activity != null && activity.isActivityResumed();
    }

    @JavascriptInterface public String notificationState() {
        MainActivity activity = activityRef.get();
        if (activity == null) return "unknown";
        if (Build.VERSION.SDK_INT >= 33 && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) return "permission_required";
        NotificationManager manager = (NotificationManager) activity.getSystemService(Context.NOTIFICATION_SERVICE);
        if (!HanniNotificationCenter.areNotificationsEnabledCompat(manager)) return "app_blocked";
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel channel = manager.getNotificationChannel(EVENT_CHANNEL);
            if (channel == null) return "unknown";
            if (channel.getImportance() == NotificationManager.IMPORTANCE_NONE) return "channel_blocked";
        }
        return "ready";
    }

    @JavascriptInterface public void requestNotificationAccess() {
        MainActivity activity = activityRef.get();
        if (activity != null) activity.requestNotificationAccess();
    }

    @JavascriptInterface public void openNotificationSettings() {
        MainActivity activity = activityRef.get();
        if (activity != null) activity.openNotificationSettings();
    }

    /**
     * Read the live Android Wi-Fi background-scan throttle state.
     * The public getter is available on Android 11+ and requires ACCESS_WIFI_STATE.
     * The companion does not call the system-only setter; root Settings.Global
     * writes remain best-effort and are accepted only after Android read-back.
     */
    @JavascriptInterface public String wifiScanThrottleState() {
        MainActivity activity = activityRef.get();
        if (activity == null) return "unknown";
        if (Build.VERSION.SDK_INT < 30) return "unavailable_api";
        if (activity.checkSelfPermission(Manifest.permission.ACCESS_WIFI_STATE)
                != PackageManager.PERMISSION_GRANTED) return "permission_denied";
        try {
            WifiManager wifi = (WifiManager) activity.getApplicationContext()
                    .getSystemService(Context.WIFI_SERVICE);
            if (wifi == null) return "unknown";
            return wifi.isScanThrottleEnabled() ? "enabled" : "disabled";
        } catch (RuntimeException error) {
            Log.w(TAG, "Unable to read WifiManager scan throttle state", error);
            return "unknown";
        }
    }

    /** Battery-optimization status is advisory; OEM autostart/force-stop policy remains system-owned. */
    @JavascriptInterface public String backgroundPolicyState() {
        MainActivity activity = activityRef.get();
        if (activity == null) return "unknown";
        if (Build.VERSION.SDK_INT < 23) return "not_applicable";
        PowerManager manager = (PowerManager) activity.getSystemService(Context.POWER_SERVICE);
        if (manager == null) return "unknown";
        return manager.isIgnoringBatteryOptimizations(activity.getPackageName()) ? "unrestricted" : "optimized";
    }

    /** Opens Android's explicit user-consent flow; never changes battery policy silently. */
    @JavascriptInterface public void requestBackgroundExemption() {
        MainActivity activity = activityRef.get();
        if (activity != null) activity.requestBackgroundExemption();
    }

    /** Opens app details so the user can configure OEM autostart/background settings. */
    @JavascriptInterface public void openBackgroundSettings() {
        MainActivity activity = activityRef.get();
        if (activity != null) activity.openBackgroundSettings();
    }

    @JavascriptInterface public boolean postModuleNotification(String title, String message, String eventId) {
        return postModuleNotificationWithIntent(title, message, eventId, false);
    }

    @JavascriptInterface public boolean postModuleNotificationWithIntent(
            String title, String message, String eventId, boolean toastEligible) {
        MainActivity activity = activityRef.get();
        return activity != null && HanniNotificationCenter.postEvent(
                activity, title, message, eventId, toastEligible);
    }

    @JavascriptInterface public void refreshForegroundLease() {
        HanniRootExecutor.execute(java.util.Arrays.asList("manager-foreground", "1"), result -> {
            if (result.code != 0) Log.w(TAG, "Foreground lease refresh failed: " + result.combinedOutput());
        });
    }

    void releaseForegroundLease() {
        HanniRootExecutor.execute(java.util.Arrays.asList("manager-foreground", "0"), result -> {
            if (result.code != 0) Log.w(TAG, "Foreground lease release failed: " + result.combinedOutput());
        });
    }

    @JavascriptInterface public boolean setBackgroundServiceEnabled(boolean enabled) {
        MainActivity activity = activityRef.get();
        return activity != null && HanniNotificationRelayService.setBackgroundServiceEnabled(activity, enabled);
    }

    /** Starts the default-ON background relay without coupling it to event notifications. */
    @JavascriptInterface public boolean ensureBackgroundService() {
        MainActivity activity = activityRef.get();
        return activity != null && HanniNotificationRelayService.ensureBackgroundService(activity);
    }

    @JavascriptInterface public boolean backgroundServiceEnabled() {
        MainActivity activity = activityRef.get();
        return activity != null && HanniNotificationRelayService.isBackgroundServiceEnabled(activity);
    }

    @JavascriptInterface public String backgroundServiceState() {
        MainActivity activity = activityRef.get();
        if (activity == null) return "unknown";
        return HanniNotificationRelayService.backgroundServiceState(activity);
    }

    /** Returns disabled/permission_required/app_blocked/channel_blocked/starting/running/not_running. */
    @JavascriptInterface public String notificationRelayState() {
        MainActivity activity = activityRef.get();
        return activity == null ? "unknown" : HanniNotificationRelayService.relayState(activity);
    }

    static void ensureNotificationChannels(Context context) {
        HanniNotificationCenter.ensureChannels(context);
    }

}
