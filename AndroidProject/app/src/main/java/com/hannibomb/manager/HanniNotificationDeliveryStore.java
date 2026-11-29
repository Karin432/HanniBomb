package com.hannibomb.manager;

import android.content.Context;
import android.content.SharedPreferences;

import java.util.LinkedHashMap;
import java.util.Map;

/** Atomic idempotency ledger for foreground/background notification delivery. */
final class HanniNotificationDeliveryStore {
    private static final String PREFS = "hannibomb_notification_delivery";
    private static final String KEY = "posted_events_v1";
    private static final long RETENTION_MS = 30L * 24L * 60L * 60L * 1000L;
    private static final long CLAIM_LEASE_MS = 30L * 1000L;
    private static final int MAX_RECORDS = 2048;

    private HanniNotificationDeliveryStore() { }

    static synchronized boolean wasPosted(Context context, String eventId) {
        if (!isValidId(eventId)) return false;
        Record record = read(context, System.currentTimeMillis()).get(eventId);
        return record != null && "P".equals(record.state);
    }

    /**
     * Reserves one event before calling NotificationManager.notify(). Only one
     * caller in this app process may own a live claim. A stale claim expires
     * after 30 seconds so a crashed process can be retried promptly.
     */
    static synchronized boolean claimPosting(Context context, String eventId) {
        if (!isValidId(eventId)) return false;
        long now = System.currentTimeMillis();
        LinkedHashMap<String, Record> records = read(context, now);
        if (records.containsKey(eventId)) return false;
        records.put(eventId, new Record(now, "C"));
        trim(records);
        return write(context, records);
    }

    static synchronized boolean markPosted(Context context, String eventId) {
        if (!isValidId(eventId)) return false;
        long now = System.currentTimeMillis();
        LinkedHashMap<String, Record> records = read(context, now);
        records.put(eventId, new Record(now, "P"));
        trim(records);
        return write(context, records);
    }

    static synchronized void releaseClaim(Context context, String eventId) {
        if (!isValidId(eventId)) return;
        LinkedHashMap<String, Record> records = read(context, System.currentTimeMillis());
        Record existing = records.get(eventId);
        if (existing != null && "C".equals(existing.state)) {
            records.remove(eventId);
            write(context, records);
        }
    }

    private static void trim(LinkedHashMap<String, Record> records) {
        while (records.size() > MAX_RECORDS) {
            String oldestPosted = null;
            for (Map.Entry<String, Record> entry : records.entrySet()) {
                if ("P".equals(entry.getValue().state)) { oldestPosted = entry.getKey(); break; }
            }
            records.remove(oldestPosted != null ? oldestPosted : records.keySet().iterator().next());
        }
    }

    private static boolean isValidId(String id) {
        return id != null && id.matches("event\\.[A-Za-z0-9_.-]{1,90}");
    }

    private static LinkedHashMap<String, Record> read(Context context, long now) {
        LinkedHashMap<String, Record> records = new LinkedHashMap<>();
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        String raw = prefs.getString(KEY, "");
        for (String line : raw.split("\\n")) {
            String[] fields = line.split("\\|", -1);
            if (fields.length < 2 || !isValidId(fields[0])) continue;
            long stamp;
            try { stamp = Long.parseLong(fields[1]); }
            catch (NumberFormatException e) { continue; }
            // Previous ledger rows only contained id|timestamp and mean posted.
            String state = fields.length >= 3 ? fields[2] : "P";
            if (!("P".equals(state) || "C".equals(state))) continue;
            if (stamp <= 0 || stamp > now + 300000L) continue;
            long age = now - stamp;
            if ("P".equals(state) && age > RETENTION_MS) continue;
            if ("C".equals(state) && age > CLAIM_LEASE_MS) continue;
            records.put(fields[0], new Record(stamp, state));
        }
        return records;
    }

    private static boolean write(Context context, LinkedHashMap<String, Record> records) {
        StringBuilder value = new StringBuilder();
        for (Map.Entry<String, Record> entry : records.entrySet()) {
            if (value.length() > 0) value.append('\n');
            value.append(entry.getKey()).append('|').append(entry.getValue().timestamp)
                    .append('|').append(entry.getValue().state);
        }
        // commit() makes the claim durable before notify() and avoids a crash
        // window in which both foreground and background workers post the same ID.
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(KEY, value.toString()).commit();
    }

    private static final class Record {
        final long timestamp;
        final String state;
        Record(long timestamp, String state) { this.timestamp = timestamp; this.state = state; }
    }
}
