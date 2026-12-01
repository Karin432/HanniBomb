package com.hannibomb.manager;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Foreground half of the existing durable event queue. It yields on Activity pause,
 * allowing HanniNotificationRelayService to resume ownership in the background.
 */
final class HanniForegroundNotificationConsumer {
    private static final String TAG = "HanniForegroundEvents";
    private static final long POLL_ACTIVE_MS = 2_000L;
    private static final long POLL_IDLE_MS = 8_000L;
    private static final long POLL_BLOCKED_MS = 20_000L;
    private static final Object SESSION_LOCK = new Object();
    private static volatile boolean sessionPrepared;
    private static boolean sessionPreparing;
    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    private final Context appContext;
    private final AtomicBoolean polling = new AtomicBoolean(false);
    private volatile boolean running;
    private final Runnable pollRunnable = this::poll;
    private final Runnable prepareRetry = this::start;

    HanniForegroundNotificationConsumer(Context context) {
        appContext = context.getApplicationContext();
    }

    void start() {
        running = true;
        synchronized (SESSION_LOCK) {
            if (sessionPrepared) {
                schedule(1_000L);
                return;
            }
            if (sessionPreparing) {
                MAIN.postDelayed(prepareRetry, 1_000L);
                return;
            }
            sessionPreparing = true;
        }
        // Preserve the original cold-start rule: discard stale backlog once per
        // process session before consuming live events. The final OFF event survives.
        HanniRootExecutor.execute(Arrays.asList("manager-notification-discard"), result -> MAIN.post(() -> {
            synchronized (SESSION_LOCK) { sessionPreparing = false; }
            if (result.code != 0) {
                Log.w(TAG, "Cold-start queue preparation failed: " + result.combinedOutput());
                if (running) MAIN.postDelayed(prepareRetry, POLL_BLOCKED_MS);
                return;
            }
            synchronized (SESSION_LOCK) { sessionPrepared = true; }
            if (running) schedule(1_000L);
        }));
    }

    void stop() {
        running = false;
        MAIN.removeCallbacks(pollRunnable);
        MAIN.removeCallbacks(prepareRetry);
    }

    private void schedule(long delayMs) {
        if (!running) return;
        MAIN.removeCallbacks(pollRunnable);
        MAIN.postDelayed(pollRunnable, delayMs);
    }

    private void poll() {
        if (!running) return;
        if (!polling.compareAndSet(false, true)) {
            schedule(POLL_ACTIVE_MS);
            return;
        }
        HanniRootExecutor.execute(Arrays.asList("manager-notification-poll"), result -> MAIN.post(() -> {
            polling.set(false);
            if (!running) return;
            if (result.code != 0) {
                Log.w(TAG, "Foreground notification poll failed: " + result.combinedOutput());
                schedule(POLL_BLOCKED_MS);
                return;
            }
            List<QueuedEvent> events = parseEvents(result.stdout + "\n" + result.stderr);
            boolean notificationsOff = (result.stdout + result.stderr).contains("MODULE_NOTIFICATIONS=0");
            if (notificationsOff) {
                for (java.util.Iterator<QueuedEvent> it = events.iterator(); it.hasNext();) {
                    if (!isLifecycleEvent(it.next())) it.remove();
                }
            }
            if (!events.isEmpty() && !HanniNotificationCenter.canPostEvents(appContext)) {
                schedule(POLL_BLOCKED_MS);
                return;
            }
            for (QueuedEvent event : events) {
                if (!event.id.matches("event\\.[A-Za-z0-9_.-]{1,90}")) continue;
                boolean posted = HanniNotificationCenter.postEvent(
                        appContext, event.title, event.message, event.id, event.toastEligible);
                if (posted) {
                    HanniRootExecutor.execute(Arrays.asList("manager-notification-ack", event.id), ack -> {
                        String ackOutput = ack.stdout + "\n" + ack.stderr;
                        boolean confirmed = ackOutput.contains("MANAGER_EVENT_ACK=" + event.id)
                                || ackOutput.contains("MANAGER_EVENT_ACK_ALREADY_REMOVED=" + event.id);
                        if (ack.code != 0 || !confirmed) Log.w(TAG, "Notification ACK was not confirmed for " + event.id + ": " + ack.combinedOutput());
                    });
                }
            }
            schedule(events.isEmpty() ? POLL_IDLE_MS : POLL_ACTIVE_MS);
        }));
    }

    private static List<QueuedEvent> parseEvents(String output) {
        List<QueuedEvent> events = new ArrayList<>();
        String currentId = null;
        boolean toastEligible = false;
        for (String line : output.split("\\r?\\n")) {
            if (line.startsWith("MANAGER_EVENT_ID=")) {
                currentId = line.substring("MANAGER_EVENT_ID=".length()).trim();
                toastEligible = false;
            } else if (line.startsWith("MANAGER_EVENT_TOAST=") && currentId != null) {
                toastEligible = "1".equals(line.substring("MANAGER_EVENT_TOAST=".length()).trim());
            } else if (line.startsWith("MANAGER_EVENT=") && currentId != null) {
                String value = line.substring("MANAGER_EVENT=".length());
                int split = value.indexOf('|');
                if (split > 0) {
                    String title = value.substring(0, split).trim();
                    String message = value.substring(split + 1).trim();
                    if (!title.isEmpty() && !message.isEmpty()) events.add(new QueuedEvent(currentId, title, message, toastEligible));
                }
                currentId = null;
                toastEligible = false;
            }
        }
        return events;
    }

    private static boolean isLifecycleEvent(QueuedEvent event) {
        return (event.title.contains("Notifikasi") && event.message.startsWith("Notifikasi OFF"))
                || (event.title.contains("Status") && event.message.startsWith("HanniBomb OFF"));
    }

    private static final class QueuedEvent {
        final String id, title, message;
        final boolean toastEligible;
        QueuedEvent(String id, String title, String message, boolean toastEligible) {
            this.id = id;
            this.title = title;
            this.message = message;
            this.toastEligible = toastEligible;
        }
    }
}
