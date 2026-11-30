package com.hannibomb.manager;

import android.Manifest;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.SystemClock;
import android.os.PowerManager;
import android.util.Log;
import android.provider.Settings;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.lang.ref.WeakReference;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.FutureTask;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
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
    // Root requests can block while waiting for KernelSU. Bound both active
    // workers and queued requests so a noisy WebView cannot spawn unlimited su
    // processes/threads. Excess UI calls receive an explicit busy response.
    private static final int ROOT_WORKERS = 2;
    private static final int ROOT_QUEUE_CAPACITY = 24;
    private static final long ROOT_MAX_QUEUE_AGE_MS = 5_000L;
    private static final ThreadPoolExecutor ROOT_EXECUTOR = new ThreadPoolExecutor(
            ROOT_WORKERS, ROOT_WORKERS, 0L, TimeUnit.MILLISECONDS,
            new ArrayBlockingQueue<>(ROOT_QUEUE_CAPACITY), r -> {
                Thread t = new Thread(r, "HanniBomb-RootBridge");
                t.setDaemon(true);
                return t;
            }, new ThreadPoolExecutor.AbortPolicy());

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
            deliver(callbackId, new RootResult(2, "", "Structured root arguments are missing or too large."));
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
            deliver(callbackId, new RootResult(2, "", "Invalid structured root arguments: " + e.getMessage()));
            return;
        }
        final long queuedAt = SystemClock.elapsedRealtime();
        try {
            ROOT_EXECUTOR.execute(() -> {
                long queueAge = SystemClock.elapsedRealtime() - queuedAt;
                if (queueAge > ROOT_MAX_QUEUE_AGE_MS) {
                    deliver(callbackId, new RootResult(75, "", "RootBridge request expired in queue; retry the action."));
                    return;
                }
                deliver(callbackId, runRoot(args));
            });
        } catch (RejectedExecutionException e) {
            deliver(callbackId, new RootResult(75, "", "RootBridge sedang sibuk; antrean permintaan penuh. Coba lagi sebentar."));
        }
    }

    private void deliver(String callbackId, RootResult result) {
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

    private static RootResult runRoot(List<String> args) {
        boolean notificationOnly = "manager-notification-poll".equals(args.get(0))
                || "manager-notification-ack".equals(args.get(0))
                || "manager-notification-discard".equals(args.get(0));
        StringBuilder command = new StringBuilder()
                .append("BRIDGE=").append(shellQuote(ROOT_BRIDGE)).append("; ")
                .append("if [ ! -r \"$BRIDGE\" ]; then BRIDGE=")
                .append(shellQuote(HanniModuleContract.ROOT_BRIDGE_UPDATE)).append("; fi; ");
        if (notificationOnly) {
            command.append("if [ ! -r \"$BRIDGE\" ]; then BRIDGE=")
                    .append(shellQuote(HanniModuleContract.PERSISTENT_NOTIFICATION_BRIDGE)).append("; fi; ");
        }
        command.append("[ -r \"$BRIDGE\" ] || { echo 'ERROR=HanniBomb RootBridge not found'; exit 127; }; ")
                .append("exec /system/bin/sh \"$BRIDGE\"");
        for (String arg : args) command.append(' ').append(shellQuote(arg));
        Process process = null;
        FutureTask<String> reader = null;
        try {
            process = new ProcessBuilder("su", "-c", command.toString()).redirectErrorStream(true).start();
            final Process running = process;
            reader = new FutureTask<>(() -> {
                StringBuilder output = new StringBuilder();
                try (BufferedReader in = new BufferedReader(new InputStreamReader(running.getInputStream(), StandardCharsets.UTF_8))) {
                    String line;
                    while ((line = in.readLine()) != null) {
                        if (output.length() < 65536) output.append(line).append('\n');
                    }
                }
                return output.toString();
            });
            Thread outputThread = new Thread(reader, "HanniBomb-RootOutput");
            outputThread.setDaemon(true); outputThread.start();
            if (!process.waitFor(32, TimeUnit.SECONDS)) {
                process.destroyForcibly();
                return new RootResult(124, "", "Root request timeout");
            }
            String output = reader.get(2, TimeUnit.SECONDS);
            int code = process.exitValue();
            return new RootResult(code, output == null ? "" : output.trim(), "");
        } catch (Exception e) {
            if (process != null) process.destroyForcibly();
            if (reader != null) reader.cancel(true);
            return new RootResult(1, "", "RootBridge invocation failed: " + e.getMessage());
        }
    }

    private static String shellQuote(String value) {
        return "'" + value.replace("'", "'\\''") + "'";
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
        if (manager == null || !manager.areNotificationsEnabled()) return "app_blocked";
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
        submitMaintenanceRootTask(
                () -> runRoot(java.util.Arrays.asList("manager-foreground", "1")),
                "foreground lease refresh");
    }

    void releaseForegroundLease() {
        submitMaintenanceRootTask(() -> runRoot(java.util.Arrays.asList("manager-foreground", "0")), "foreground lease release");
    }

    private static void submitMaintenanceRootTask(Runnable task, String label) {
        try {
            ROOT_EXECUTOR.execute(task);
        } catch (RejectedExecutionException e) {
            Log.w(TAG, "RootBridge queue full; skipped " + label);
        }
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

    private static final class RootResult {
        final int code; final String stdout, stderr;
        RootResult(int code, String stdout, String stderr) { this.code = code; this.stdout = stdout; this.stderr = stderr; }
    }
}
