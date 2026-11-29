package com.hannibomb.manager;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.util.Log;
import android.widget.Toast;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/**
 * Receives short status Toasts from the root-owned HanniBomb engine while the
 * Manager Activity is not visible. Export is necessary for the root shell's
 * explicit am-broadcast; a per-install 256-bit token authenticates every event.
 */
public final class HanniToastReceiver extends BroadcastReceiver {
    public static final String ACTION = "com.hannibomb.manager.action.ROOT_TOAST";
    static final String PREFS = "hanni_toast_bridge";
    static final String TOKEN_KEY = "auth_token";
    private static final String LAST_TOAST_KEY = "last_toast_elapsed";
    private static final String TAG = "HanniToastReceiver";
    private static final long MIN_INTERVAL_MS = 2200L;
    private static final int MAX_MESSAGE_CHARS = 120;

    @Override public void onReceive(Context context, Intent intent) {
        if (intent == null || !ACTION.equals(intent.getAction())) return;
        String supplied = intent.getStringExtra("auth");
        String message = intent.getStringExtra("message");
        if (message == null) return;
        message = message.replace('\r', ' ').replace('\n', ' ').replace('\t', ' ').trim();
        if (message.isEmpty()) return;
        if (message.length() > MAX_MESSAGE_CHARS) message = message.substring(0, MAX_MESSAGE_CHARS);

        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        String expected = prefs.getString(TOKEN_KEY, "");
        if (!constantTimeEquals(expected, supplied)) {
            Log.w(TAG, "Rejected unauthenticated background Toast request");
            return;
        }

        long now = SystemClock.elapsedRealtime();
        long previous = prefs.getLong(LAST_TOAST_KEY, 0L);
        if (previous > 0L && now >= previous && now - previous < MIN_INTERVAL_MS) return;
        if (!prefs.edit().putLong(LAST_TOAST_KEY, now).commit()) {
            Log.w(TAG, "Toast throttle marker could not be persisted");
            return;
        }
        Toast.makeText(context, message, Toast.LENGTH_SHORT).show();
    }

    private static boolean constantTimeEquals(String expected, String supplied) {
        if (expected == null || supplied == null || expected.length() != 64 || supplied.length() != 64) return false;
        if (!expected.matches("[0-9a-f]{64}") || !supplied.matches("[0-9a-f]{64}")) return false;
        return MessageDigest.isEqual(expected.getBytes(StandardCharsets.US_ASCII),
                supplied.getBytes(StandardCharsets.US_ASCII));
    }
}
