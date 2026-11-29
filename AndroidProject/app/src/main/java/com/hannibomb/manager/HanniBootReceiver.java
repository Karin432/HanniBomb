package com.hannibomb.manager;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

/** Restarts the user-enabled native relay after boot or an app package update. */
public final class HanniBootReceiver extends BroadcastReceiver {
    private static final String TAG = "HanniBootReceiver";

    @Override public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String action = intent.getAction();
        if (!Intent.ACTION_BOOT_COMPLETED.equals(action)
                && !Intent.ACTION_USER_UNLOCKED.equals(action)
                && !Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)) return;
        if (!HanniNotificationRelayService.isBackgroundServiceEnabled(context)) return;
        boolean started = HanniNotificationRelayService.ensureBackgroundService(context);
        if (!started) Log.w(TAG, "Relay restart deferred by Android/OEM background-service policy");
    }
}
