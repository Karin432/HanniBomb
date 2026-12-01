package com.hannibomb.manager;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.widget.Toast;

import java.util.concurrent.atomic.AtomicLong;
import java.util.regex.Pattern;

/**
 * Single notification presentation and delivery authority for HanniBomb.
 *
 * Foreground WebView and background relay are intentionally separate consumers,
 * but both enter this class so channel policy, idempotency, icon, content and the
 * rolling notification ID cannot drift apart.
 */
final class HanniNotificationCenter {
    static final String EVENT_CHANNEL = "hannibomb_hb_status_v4";
    static final String SERVICE_CHANNEL = "hannibomb_manager_lifecycle";
    static final int EVENT_NOTIFICATION_ID = 42000;
    static final int SERVICE_NOTIFICATION_ID = 41001;

    private static final String TAG = "HanniNotificationCenter";
    private static final String[] LEGACY_EVENT_CHANNELS = {
            "hannibomb_hb_status_v3", "hannibomb_hb_status_v2"
    };
    private static final Pattern EVENT_ID = Pattern.compile("event\\.[A-Za-z0-9_.-]{1,90}");
    private static final AtomicLong LIFECYCLE_SEQUENCE = new AtomicLong();
    private static final Handler MAIN_HANDLER = new Handler(Looper.getMainLooper());

    private HanniNotificationCenter() { }

    static void ensureChannels(Context context) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null) return;
        retireLegacyEventChannels(manager);

        if (manager.getNotificationChannel(EVENT_CHANNEL) == null) {
            NotificationChannel events = new NotificationChannel(EVENT_CHANNEL,
                    "HanniBomb · Status bar", NotificationManager.IMPORTANCE_DEFAULT);
            events.setDescription("Pembaruan HanniBomb yang tenang; tanpa suara atau getaran.");
            events.setShowBadge(false);
            events.enableVibration(false);
            events.setSound(null, null);
            manager.createNotificationChannel(events);
        }
        if (manager.getNotificationChannel(SERVICE_CHANNEL) == null) {
            NotificationChannel service = new NotificationChannel(SERVICE_CHANNEL,
                    "HanniBomb · Layanan latar", NotificationManager.IMPORTANCE_LOW);
            service.setDescription("Menjaga relay HanniBomb tetap berjalan di latar.");
            service.enableVibration(false);
            service.setSound(null, null);
            manager.createNotificationChannel(service);
        }
    }

    static boolean areNotificationsEnabledCompat(NotificationManager manager) {
        return manager != null && (Build.VERSION.SDK_INT < 24 || manager.areNotificationsEnabled());
    }

    static boolean canPostEvents(Context context) {
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) return false;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (!areNotificationsEnabledCompat(manager)) return false;
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel channel = manager.getNotificationChannel(EVENT_CHANNEL);
            return channel != null && channel.getImportance() != NotificationManager.IMPORTANCE_NONE;
        }
        return true;
    }

    /**
     * Posts one rolling status item. A paired Toast dispatch is queued before
     * the durable posted marker, so a rejected main-Looper enqueue remains retryable.
     */
    static boolean postEvent(Context context, String title, String message, String eventId) {
        return postEvent(context, title, message, eventId, false);
    }

    static boolean postEvent(Context context, String title, String message, String eventId,
                             boolean toastEligible) {
        if (context == null || title == null || message == null || eventId == null
                || !EVENT_ID.matcher(eventId).matches()) return false;
        ensureChannels(context);
        if (!canPostEvents(context)) return false;
        if (HanniNotificationDeliveryStore.wasPosted(context, eventId)) return true;
        if (!HanniNotificationDeliveryStore.claimPosting(context, eventId)) return false;

        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null) {
            HanniNotificationDeliveryStore.releaseClaim(context, eventId);
            return false;
        }

        try {
            String safeTitle = clean(title, 64);
            String safeMessage = clean(message, 180);
            String expandedMessage = clean(message, 500);
            if (safeTitle.isEmpty() || safeMessage.isEmpty()) {
                HanniNotificationDeliveryStore.releaseClaim(context, eventId);
                return false;
            }
            Intent open = new Intent(context, MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent content = PendingIntent.getActivity(context, EVENT_NOTIFICATION_ID, open,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(context, EVENT_CHANNEL) : new Notification.Builder(context);
            builder.setSmallIcon(R.drawable.ic_stat_hb)
                    .setContentTitle(safeTitle)
                    .setContentText(safeMessage)
                    .setStyle(new Notification.BigTextStyle().bigText(expandedMessage))
                    .setCategory(Notification.CATEGORY_STATUS)
                    .setAutoCancel(true)
                    .setOnlyAlertOnce(true)
                    .setShowWhen(true)
                    .setContentIntent(content);
            if (Build.VERSION.SDK_INT < 26) {
                builder.setPriority(Notification.PRIORITY_DEFAULT).setSound(null).setVibrate(null);
            }
            Bitmap large = BitmapFactory.decodeResource(context.getResources(), R.drawable.hanni_notification_photo);
            if (large != null) builder.setLargeIcon(large);

            manager.notify(EVENT_NOTIFICATION_ID, builder.build());
            // Enqueue the paired Toast before committing the durable posted marker.
            // If the main Looper rejects the callback, leave the event retryable;
            // notify() reuses the same rolling ID, so retry does not stack alerts.
            if (toastEligible && !MainActivity.isManagerForeground()) {
                boolean toastQueued = MAIN_HANDLER.post(() -> {
                    if (!MainActivity.isManagerForeground()) {
                        Toast.makeText(context.getApplicationContext(), clean(safeMessage, 120), Toast.LENGTH_SHORT).show();
                    }
                });
                if (!toastQueued) {
                    HanniNotificationDeliveryStore.releaseClaim(context, eventId);
                    Log.w(TAG, "Status notification accepted but Toast dispatch queue rejected event: " + eventId);
                    return false;
                }
            }
            if (!HanniNotificationDeliveryStore.markPosted(context, eventId)) {
                Log.w(TAG, "Notification/Toast dispatch accepted; durable posted marker could not be committed: " + eventId);
                // The app accepted both presentation requests; ACK is safe to avoid repeats.
            }
            return true;
        } catch (RuntimeException error) {
            HanniNotificationDeliveryStore.releaseClaim(context, eventId);
            Log.e(TAG, "Android rejected HanniBomb event " + eventId, error);
            return false;
        }
    }

    /** Lifecycle confirmation uses the same style and one rolling status slot. */
    static boolean postLifecycleEvent(Context context, boolean enabled) {
        long sequence = LIFECYCLE_SEQUENCE.incrementAndGet();
        String eventId = "event.service." + System.currentTimeMillis() + "." + sequence;
        return postEvent(context, "HanniBomb · Layanan latar",
                enabled ? "Layanan latar diaktifkan oleh pengguna."
                        : "Layanan latar dinonaktifkan oleh pengguna.", eventId);
    }

    private static String clean(String value, int max) {
        String cleaned = value.replace('\r', ' ').replace('\n', ' ').replace('\t', ' ').trim();
        return cleaned.substring(0, Math.min(max, cleaned.length()));
    }

    private static void retireLegacyEventChannels(NotificationManager manager) {
        if (Build.VERSION.SDK_INT < 26) return;
        for (String legacyId : LEGACY_EVENT_CHANNELS) {
            NotificationChannel legacy = manager.getNotificationChannel(legacyId);
            if (legacy == null) continue;
            try {
                for (android.service.notification.StatusBarNotification active : manager.getActiveNotifications()) {
                    Notification notification = active.getNotification();
                    if (notification != null && legacyId.equals(notification.getChannelId())) {
                        manager.cancel(active.getTag(), active.getId());
                    }
                }
            } catch (RuntimeException ignored) {
                // Deleting the old channel remains the authoritative migration.
            }
            manager.deleteNotificationChannel(legacyId);
        }
    }
}
