package com.hannibomb.manager;

import android.Manifest;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.PowerManager;
import android.provider.Settings;
import android.view.Window;

import androidx.activity.ComponentActivity;
import androidx.compose.ui.platform.ComposeView;

import com.hannibomb.manager.ui.HanniComposeHost;

/** Native Compose host; Android lifecycle and notification ownership remain here. */
public final class MainActivity extends ComponentActivity {
    private static final int REQUEST_POST_NOTIFICATIONS = 41003;
    private static final String PREFS = "hannibomb_manager";
    private static final String PREF_PERMISSION_REQUESTED = "notification_permission_requested";
    private static volatile boolean managerForeground;

    private HanniForegroundNotificationConsumer notificationConsumer;
    private volatile boolean resumed;

    @Override protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        managerForeground = true;

        Window window = getWindow();
        window.setStatusBarColor(Color.rgb(15, 17, 24));
        window.setNavigationBarColor(Color.rgb(15, 17, 24));
        if (Build.VERSION.SDK_INT >= 29) window.setNavigationBarContrastEnforced(false);

        createNotificationChannels();
        notificationConsumer = new HanniForegroundNotificationConsumer(this);

        ComposeView composeView = new ComposeView(this);
        HanniComposeHost.attach(composeView, this);
        setContentView(composeView);
    }

    private void createNotificationChannels() {
        HanniNotificationCenter.ensureChannels(this);
    }

    private void updateForegroundLease(boolean foreground) {
        HanniRootExecutor.execute(java.util.Arrays.asList("manager-foreground", foreground ? "1" : "0"), result -> {
            if (result.code != 0) android.util.Log.w("HanniMainActivity", "Foreground lease update failed: " + result.combinedOutput());
        });
    }

    public boolean isActivityResumed() { return resumed; }
    static boolean isManagerForeground() { return managerForeground; }

    public boolean isBackgroundRelayEnabled() {
        return HanniNotificationRelayService.isBackgroundServiceEnabled(this);
    }

    public String backgroundRelayState() {
        return HanniNotificationRelayService.backgroundServiceState(this);
    }

    public boolean setBackgroundRelayEnabled(boolean enabled) {
        return HanniNotificationRelayService.setBackgroundServiceEnabled(this, enabled);
    }

    public void requestNotificationAccess() {
        runOnUiThread(() -> {
            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) {
                SharedPreferences prefs = getSharedPreferences(PREFS, MODE_PRIVATE);
                boolean askedBefore = prefs.getBoolean(PREF_PERMISSION_REQUESTED, false);
                boolean rationale = shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS);
                if (!askedBefore || rationale) {
                    prefs.edit().putBoolean(PREF_PERMISSION_REQUESTED, true).apply();
                    requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, REQUEST_POST_NOTIFICATIONS);
                } else {
                    openNotificationSettings();
                }
                return;
            }

            HanniNotificationCenter.ensureChannels(this);
            NotificationManager manager = getSystemService(NotificationManager.class);
            boolean blocked = !HanniNotificationCenter.areNotificationsEnabledCompat(manager);
            if (!blocked && Build.VERSION.SDK_INT >= 26) {
                NotificationChannel event = manager.getNotificationChannel(HanniNotificationCenter.EVENT_CHANNEL);
                NotificationChannel service = manager.getNotificationChannel(HanniNotificationCenter.SERVICE_CHANNEL);
                blocked = event == null || event.getImportance() == NotificationManager.IMPORTANCE_NONE
                        || service == null || service.getImportance() == NotificationManager.IMPORTANCE_NONE;
            }
            if (blocked) openNotificationSettings();
        });
    }

    public void openNotificationSettings() {
        runOnUiThread(() -> {
            try {
                Intent intent = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName());
                startActivity(intent);
            } catch (RuntimeException first) {
                try {
                    startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:" + getPackageName())));
                } catch (RuntimeException ignored) { }
            }
        });
    }

    /** Request exemption only after an explicit user action; Android owns the policy. */
    public void requestBackgroundExemption() {
        runOnUiThread(() -> {
            if (Build.VERSION.SDK_INT < 23) return;
            PowerManager power = (PowerManager) getSystemService(POWER_SERVICE);
            if (power != null && power.isIgnoringBatteryOptimizations(getPackageName())) return;
            try {
                startActivity(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        Uri.parse("package:" + getPackageName())));
            } catch (RuntimeException error) {
                openBackgroundSettings();
            }
        });
    }

    /** Portable entry point for OEM autostart/background controls. */
    public void openBackgroundSettings() {
        runOnUiThread(() -> {
            try {
                startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + getPackageName())));
            } catch (RuntimeException first) {
                try { startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)); }
                catch (RuntimeException ignored) { }
            }
        });
    }

    @Override public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        // Compose observes ON_RESUME and refreshes live notification/module state.
        // No unrelated bottom Toast is emitted for permission changes.
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        managerForeground = true;
        updateForegroundLease(true);
        HanniNotificationRelayService.ensureBackgroundService(this);
        if (notificationConsumer != null) notificationConsumer.start();
    }

    @Override protected void onPause() {
        resumed = false;
        managerForeground = false;
        if (notificationConsumer != null) notificationConsumer.stop();
        updateForegroundLease(false);
        super.onPause();
    }

    @Override protected void onDestroy() {
        resumed = false;
        managerForeground = false;
        if (notificationConsumer != null) notificationConsumer.stop();
        super.onDestroy();
    }
}
