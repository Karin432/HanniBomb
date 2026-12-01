package com.hannibomb.manager;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Build;
import android.os.IBinder;
import android.util.Log;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executors;
import java.util.concurrent.FutureTask;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * App-owned notification relay for the HanniBomb KernelSU module.
 * Every queued event is posted through this application process/NotificationManager.
 * The module never posts notifications through Android shell commands.
 * Events are acknowledged only after notify() succeeds. Event-notification and
 * background-service preferences are independent; the service stays enabled until
 * the user explicitly turns its own background switch OFF.
 */
public final class HanniNotificationRelayService extends Service {
    private static final String TAG = "HanniNotifyRelay";
    private static final String PREFS = "hannibomb_manager";
    // Background service state is deliberately independent from ENABLE_NOTIFICATIONS.
    // Turning event notifications OFF must not stop the user-requested app service.
    private static final String PREF_BACKGROUND_ENABLED = "background_service_enabled";
    private static final String PREF_RUNTIME_STATE = "background_service_runtime_state";
    private static final String PREF_CONFIRM_START = "background_service_confirm_start";
    private static final String EVENT_CHANNEL = HanniNotificationCenter.EVENT_CHANNEL;
    private static final String SERVICE_CHANNEL = HanniNotificationCenter.SERVICE_CHANNEL;
    private static final int FOREGROUND_ID = HanniNotificationCenter.SERVICE_NOTIFICATION_ID;
    private static final long POLL_IDLE_SECONDS = 8L;
    private static final long POLL_ACTIVE_SECONDS = 2L;
    private static final long POLL_BLOCKED_SECONDS = 20L;
    private static final String ROOT_BRIDGE = HanniModuleContract.ROOT_BRIDGE;

    private ScheduledExecutorService executor;
    private java.util.concurrent.ScheduledFuture<?> nextPoll;
    private final AtomicBoolean polling = new AtomicBoolean(false);
    private static volatile boolean startRequested;
    private static volatile boolean serviceRunning;

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    public static boolean isBackgroundServiceEnabled(Context context) {
        // Default ON after the user opens Manager once; the switch remains available.
        return prefs(context).getBoolean(PREF_BACKGROUND_ENABLED, true);
    }

    public static boolean isRunningOrStarting() {
        return serviceRunning || startRequested;
    }

    public static String backgroundServiceState(Context context) {
        if (!isBackgroundServiceEnabled(context)) return "off";
        if (serviceRunning) return "running";
        if (startRequested) return "starting";
        // Persisted "running/starting" may be stale after Android kills the
        // process without onDestroy(). Only live in-process flags prove activity.
        String lastState = prefs(context).getString(PREF_RUNTIME_STATE, "not_running");
        return "failed".equals(lastState) ? "failed" : "not_running";
    }

    private static void setRuntimeState(Context context, String state) {
        prefs(context).edit().putString(PREF_RUNTIME_STATE, state).apply();
    }

    /** State reports app service runtime separately from Android notification permission. */
    public static String relayState(Context context) {
        if (!isBackgroundServiceEnabled(context)) return "background_off";
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) return "permission_required";
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null) return "unknown";
        if (!HanniNotificationCenter.areNotificationsEnabledCompat(manager)) return "app_blocked";
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel serviceChannel = manager.getNotificationChannel(SERVICE_CHANNEL);
            if (serviceChannel == null) return "unknown";
            if (serviceChannel.getImportance() == NotificationManager.IMPORTANCE_NONE) return "service_channel_blocked";
            NotificationChannel eventChannel = manager.getNotificationChannel(EVENT_CHANNEL);
            if (eventChannel == null) return "unknown";
            if (eventChannel.getImportance() == NotificationManager.IMPORTANCE_NONE) return "channel_blocked";
        }
        String runtimeState = backgroundServiceState(context);
        if ("running".equals(runtimeState) || "starting".equals(runtimeState)
                || "failed".equals(runtimeState)) return runtimeState;
        return "not_running";
    }

    /** Explicit user control for the persistent app-owned background service. */
    public static synchronized boolean setBackgroundServiceEnabled(Context context, boolean enabled) {
        SharedPreferences p = prefs(context);
        p.edit().putBoolean(PREF_BACKGROUND_ENABLED, enabled).apply();
        if (enabled) {
            if (serviceRunning) {
                p.edit().putBoolean(PREF_CONFIRM_START, false).apply();
                setRuntimeState(context, "running");
                return true;
            }
            p.edit().putBoolean(PREF_CONFIRM_START, true).apply();
            setRuntimeState(context, "starting");
            boolean accepted = startIfEnabled(context);
            if (!accepted) p.edit().putBoolean(PREF_CONFIRM_START, false).apply();
            return accepted;
        }
        p.edit().putBoolean(PREF_CONFIRM_START, false).apply();
        setRuntimeState(context, "off");
        // Post the OFF confirmation before stopping the relay. This is a native
        // app notification, independent from the module's ENABLE_NOTIFICATIONS flag.
        postBackgroundSettingEvent(context, false);
        try {
            context.stopService(new Intent(context, HanniNotificationRelayService.class));
            return true;
        } catch (RuntimeException e) {
            Log.w(TAG, "Unable to stop background relay service", e);
            return false;
        }
    }

    private static void postBackgroundSettingEvent(Context context, boolean enabled) {
        if (!HanniNotificationCenter.postLifecycleEvent(context, enabled)) {
            Log.w(TAG, "Background-service lifecycle event could not be posted; Android permission/channel may be blocked");
        }
    }

    /** Idempotent startup check; module notification preference does not stop this service. */
    public static synchronized boolean ensureBackgroundService(Context context) {
        return startIfEnabled(context);
    }

    /** Starts a user-enabled specialUse foreground service; permission gates event posting, not queue ownership. */
    public static synchronized boolean startIfEnabled(Context context) {
        if (!isBackgroundServiceEnabled(context)) {
            setRuntimeState(context, "off");
            return false;
        }
        if (serviceRunning || startRequested) return true;
        Intent intent = new Intent(context, HanniNotificationRelayService.class);
        try {
            ensureChannels(context);
            startRequested = true;
            setRuntimeState(context, "starting");
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent);
            else context.startService(intent);
            return true; // Accepted by Android; actual success is recorded in onCreate().
        } catch (RuntimeException e) {
            startRequested = false;
            setRuntimeState(context, "failed");
            Log.e(TAG, "Unable to start notification foreground service; Android/OEM policy may have denied it", e);
            return false;
        }
    }

    @Override public void onCreate() {
        super.onCreate();
        if (!isBackgroundServiceEnabled(this)) {
            serviceRunning = false;
            startRequested = false;
            prefs(this).edit().putBoolean(PREF_CONFIRM_START, false).apply();
            setRuntimeState(this, "off");
            stopSelf();
            return;
        }
        try {
            ensureChannels(this);
            Notification foreground = buildForegroundNotification();
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(FOREGROUND_ID, foreground, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
            } else {
                startForeground(FOREGROUND_ID, foreground);
            }
            serviceRunning = true;
            startRequested = true;
            setRuntimeState(this, "running");
            // Confirm only an explicit user enable request, and only after startForeground()
            // has returned successfully. Boot/automatic restarts stay quiet.
            if (prefs(this).getBoolean(PREF_CONFIRM_START, false)) {
                prefs(this).edit().putBoolean(PREF_CONFIRM_START, false).apply();
                postBackgroundSettingEvent(this, true);
            }
        } catch (RuntimeException e) {
            serviceRunning = false;
            startRequested = false;
            prefs(this).edit().putBoolean(PREF_CONFIRM_START, false).apply();
            setRuntimeState(this, "failed");
            Log.e(TAG, "Android rejected foreground service startup or notification preparation", e);
            stopSelf();
            return;
        }
        executor = Executors.newSingleThreadScheduledExecutor(r -> {
            Thread thread = new Thread(r, "HanniBomb-NotificationRelay");
            thread.setDaemon(true);
            return thread;
        });
        scheduleNextPoll(1L);
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (!isBackgroundServiceEnabled(this)) {
            prefs(this).edit().putBoolean(PREF_CONFIRM_START, false).apply();
            setRuntimeState(this, "off");
            stopSelf(startId);
            return START_NOT_STICKY;
        }
        // Keep the service alive when the event-notification preference is OFF too.
        // The module's final OFF event is still delivered by this app-owned process.
        return START_STICKY;
    }

    static void ensureChannels(Context context) {
        HanniNotificationCenter.ensureChannels(context);
    }

    private Notification buildForegroundNotification() {
        Intent open = new Intent(this, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent content = PendingIntent.getActivity(this, 41001, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                ? new Notification.Builder(this, SERVICE_CHANNEL) : new Notification.Builder(this);
        builder.setSmallIcon(R.drawable.ic_stat_hb)
                .setContentTitle("HanniBomb · layanan latar aktif")
                .setContentText("Relay tetap bekerja saat aplikasi lain dibuka")
                .setCategory(Notification.CATEGORY_SERVICE)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(content);
        Bitmap large = BitmapFactory.decodeResource(getResources(), R.drawable.hanni_notification_photo);
        if (large != null) builder.setLargeIcon(large);
        return builder.build();
    }

    private synchronized void scheduleNextPoll(long delaySeconds) {
        if (executor == null || executor.isShutdown()) return;
        if (nextPoll != null) nextPoll.cancel(false);
        nextPoll = executor.schedule(this::pollQueueSafely, Math.max(1L, delaySeconds), TimeUnit.SECONDS);
    }

    private boolean acknowledgeEvent(String eventId) {
        String output = runRoot("ack " + eventId);
        boolean acknowledged = output != null && (output.contains("MANAGER_EVENT_ACK=" + eventId)
                || output.contains("MANAGER_EVENT_ACK_ALREADY_REMOVED=" + eventId));
        if (!acknowledged) Log.w(TAG, "Notification delivered but queue ACK was not confirmed: " + eventId);
        return acknowledged;
    }

    private void pollQueueSafely() {
        if (!polling.compareAndSet(false, true)) {
            scheduleNextPoll(POLL_IDLE_SECONDS);
            return;
        }
        long nextDelay = POLL_IDLE_SECONDS;
        try {
            if (!isBackgroundServiceEnabled(this)) return;
            // Never drain/post queued events from the background relay while the
            // Manager Activity is visible; the WebView owns the foreground queue.
            if (MainActivity.isManagerForeground()) return;
            String output = runRoot("poll");
            if (output == null) return;
            // The foreground WebView owns delivery while visible; do not race its poll/ACK.
            if (output.contains("MANAGER_FOREGROUND=1")) return;
            boolean moduleNotificationsOff = output.contains("MODULE_NOTIFICATIONS=0");
            List<QueuedEvent> events = parseQueue(output);
            if (moduleNotificationsOff) {
                // Defense in depth: only lifecycle confirmations may pass while
                // the module preference is OFF. Both queue poll implementations
                // also prune non-lifecycle backlog before reporting pending events.
                for (java.util.Iterator<QueuedEvent> it = events.iterator(); it.hasNext();) {
                    if (!isNotificationLifecycleEvent(it.next())) it.remove();
                }
            }
            if (output.contains("MANAGER_MODULE_PRESENT=0") && output.contains("MANAGER_QUEUE_PENDING=0")) {
                // The module has been removed and its final OFF event is drained.
                // Stop the app-owned relay so an uninstall cannot leave an orphan FGS.
                prefs(this).edit().putBoolean(PREF_BACKGROUND_ENABLED, false).apply();
                setRuntimeState(this, "off");
                stopSelf();
                return;
            }
            if (!events.isEmpty()) {
                nextDelay = POLL_ACTIVE_SECONDS;
                if (!notificationsAvailable()) {
                    nextDelay = POLL_BLOCKED_SECONDS;
                    return; // retain queue; never fake an ACK
                }
                for (QueuedEvent event : events) {
                    if (!isSafeEventId(event.id)) continue;
                    if (postEvent(event)) acknowledgeEvent(event.id);
                }
            }
        } catch (Throwable t) {
            Log.w(TAG, "Queue poll failed; app-owned events remain queued for retry", t);
            nextDelay = POLL_BLOCKED_SECONDS;
        } finally {
            polling.set(false);
            scheduleNextPoll(nextDelay);
        }
    }

    private boolean notificationsAvailable() {
        return HanniNotificationCenter.canPostEvents(this);
    }

    private boolean postEvent(QueuedEvent event) {
        return HanniNotificationCenter.postEvent(this, event.title, event.message, event.id, event.toastEligible);
    }

    private static boolean isNotificationLifecycleEvent(QueuedEvent event) {
        if (event == null || event.title == null || event.message == null) return false;
        return (event.title.contains("Notifikasi") && event.message.startsWith("Notifikasi OFF"))
                || (event.title.contains("Status") && event.message.startsWith("HanniBomb OFF"));
    }

    /** App background service yields to WebView poller while Manager is resumed. */
    private String runRoot(String operation) {
        String command;
        String bridgePrelude = "BRIDGE='" + ROOT_BRIDGE + "'; if [ ! -r \"$BRIDGE\" ]; then BRIDGE='" +
                HanniModuleContract.ROOT_BRIDGE_UPDATE + "'; fi; if [ ! -r \"$BRIDGE\" ]; then BRIDGE='" +
                HanniModuleContract.PERSISTENT_NOTIFICATION_BRIDGE + "'; fi; [ -r \"$BRIDGE\" ] || { " +
                "echo 'ERROR=HanniBomb notification bridge not found'; exit 127; }; ";
        if ("poll".equals(operation)) {
            command = "if [ -r /data/adb/hannibomb/manager_foreground ]; then " +
                    "set -- $(cat /data/adb/hannibomb/manager_foreground 2>/dev/null); " +
                    "now=$(date +%s 2>/dev/null); " +
                    "case \"$1:$2:$now\" in *[!0-9:]*|:*|*::*) ;; *) " +
                    "if [ \"$1\" = 1 ] && [ \"$now\" -ge \"$2\" ] && [ $((now-$2)) -le 8 ]; then echo MANAGER_FOREGROUND=1; exit 0; fi ;; esac; fi; " +
                    bridgePrelude + "exec /system/bin/sh \"$BRIDGE\" manager-notification-poll";
        } else if (operation.startsWith("ack ")) {
            String id = operation.substring(4);
            if (!isSafeEventId(id)) return null;
            command = bridgePrelude + "exec /system/bin/sh \"$BRIDGE\" manager-notification-ack '" + id + "'";
        } else return null;

        Process process = null;
        FutureTask<String> outputTask = null;
        try {
            process = new ProcessBuilder("su", "-c", command).redirectErrorStream(true).start();
            final Process running = process;
            outputTask = new FutureTask<>(() -> {
                StringBuilder output = new StringBuilder();
                try (BufferedReader reader = new BufferedReader(new InputStreamReader(
                        running.getInputStream(), StandardCharsets.UTF_8))) {
                    String line;
                    while ((line = reader.readLine()) != null) {
                        if (output.length() < 32768) output.append(line).append('\n');
                    }
                }
                return output.toString();
            });
            Thread readerThread = new Thread(outputTask, "HanniBomb-RootBridgeOutput");
            readerThread.setDaemon(true);
            readerThread.start();
            if (!HanniProcessCompat.waitFor(process, 6000L)) {
                Log.w(TAG, "RootBridge " + operation + " timed out; queued events remain pending");
                outputTask.cancel(true);
                return null;
            }
            int exitCode = process.exitValue();
            String output = outputTask.get(1, TimeUnit.SECONDS);
            if (exitCode != 0) {
                Log.w(TAG, "RootBridge " + operation + " exited with code " + exitCode
                        + "; outputBytes=" + (output == null ? 0 : output.length()));
                return null;
            }
            return output;
        } catch (Exception e) {
            Log.w(TAG, "Root bridge invocation failed", e);
            if (process != null) process.destroy();
            if (outputTask != null) outputTask.cancel(true);
            return null;
        }
    }

    private static boolean isSafeEventId(String id) {
        return id != null && id.matches("event\\.[A-Za-z0-9_.-]{1,90}");
    }

    private static List<QueuedEvent> parseQueue(String output) {
        List<QueuedEvent> events = new ArrayList<>();
        String currentId = null;
        boolean currentToastEligible = false;
        for (String line : output.split("\\r?\\n")) {
            if (line.startsWith("MANAGER_EVENT_ID=")) {
                currentId = line.substring("MANAGER_EVENT_ID=".length()).trim();
                currentToastEligible = false;
            } else if (line.startsWith("MANAGER_EVENT_TOAST=") && currentId != null) {
                currentToastEligible = "1".equals(line.substring("MANAGER_EVENT_TOAST=".length()).trim());
            } else if (line.startsWith("MANAGER_EVENT=") && currentId != null) {
                String value = line.substring("MANAGER_EVENT=".length());
                int separator = value.indexOf('|');
                if (separator > 0) {
                    String title = value.substring(0, separator).trim();
                    String message = value.substring(separator + 1).trim();
                    if (!title.isEmpty() && !message.isEmpty()) {
                        events.add(new QueuedEvent(currentId, title, message, currentToastEligible));
                    }
                }
                currentId = null;
                currentToastEligible = false;
            }
        }
        return events;
    }

    @Override public void onTaskRemoved(Intent rootIntent) {
        // stopWithTask=false plus START_STICKY keeps this foreground service independent
        // from the Manager task. Nudge its queue poll after a user swipes Recents away.
        if (isBackgroundServiceEnabled(this)) {
            Log.i(TAG, "Manager task removed from Recents; background foreground-service relay remains active");
            scheduleNextPoll(1L);
        }
        super.onTaskRemoved(rootIntent);
    }

    @Override public void onDestroy() {
        serviceRunning = false;
        startRequested = false;
        if ("running".equals(prefs(this).getString(PREF_RUNTIME_STATE, ""))) {
            setRuntimeState(this, isBackgroundServiceEnabled(this) ? "not_running" : "off");
        }
        if (executor != null) {
            executor.shutdownNow();
            executor = null;
        }
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    private static final class QueuedEvent {
        final String id, title, message;
        final boolean toastEligible;
        QueuedEvent(String id, String title, String message, boolean toastEligible) {
            this.id = id; this.title = title; this.message = message; this.toastEligible = toastEligible;
        }
    }
}
