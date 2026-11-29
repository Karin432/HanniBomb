package com.hannibomb.manager;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.view.View;
import android.view.Window;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

/**
 * Reconstructed HanniBomb Manager host Activity for the supplied Patch3 WebUI.
 * The original historical MainActivity.java was not included in the supplied kit.
 */
public final class MainActivity extends Activity {
    private static final int REQUEST_POST_NOTIFICATIONS = 41003;
    private static final String PREFS = "hannibomb_manager";
    private static final String PREF_PERMISSION_REQUESTED = "notification_permission_requested";
    private static volatile boolean managerForeground;
    private WebView webView;
    private HanniGalleryWebChromeClient galleryChrome;
    private HanniNativeBridge nativeBridge;
    private volatile boolean resumed;

    @Override protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // Yield the background relay before WebView startup; the first UI poll
        // clears old queued events before it starts delivering live events.
        managerForeground = true;
        Window window = getWindow();
        window.setStatusBarColor(Color.rgb(17, 15, 12));
        window.setNavigationBarColor(Color.rgb(17, 15, 12));
        if (Build.VERSION.SDK_INT >= 29) {
            window.setNavigationBarContrastEnforced(false);
        }

        webView = new WebView(this);
        webView.setBackgroundColor(Color.rgb(17, 15, 12));
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setAllowFileAccess(true); // Needed for app-bundled file:///android_asset UI.
        settings.setAllowContentAccess(true); // User-selected images arrive as content:// URIs.
        settings.setAllowFileAccessFromFileURLs(false);
        settings.setAllowUniversalAccessFromFileURLs(false);
        settings.setSupportMultipleWindows(false);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setMediaPlaybackRequiresUserGesture(true);
        if (Build.VERSION.SDK_INT >= 21) {
            settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        }
        if (Build.VERSION.SDK_INT >= 26) settings.setSafeBrowsingEnabled(true);

        galleryChrome = new HanniGalleryWebChromeClient(this);
        nativeBridge = new HanniNativeBridge(this, webView);
        webView.setWebChromeClient(galleryChrome);
        webView.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return routeUrl(request.getUrl());
            }
            @SuppressWarnings("deprecation")
            @Override public boolean shouldOverrideUrlLoading(WebView view, String url) {
                return routeUrl(Uri.parse(url));
            }
            @Override public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                if ("file:///android_asset/appui/index.html".equals(url)) {
                    requestLatestWebStatus(view);
                }
            }
        });
        webView.addJavascriptInterface(nativeBridge, "hanniNative");
        setContentView(webView);
        createNotificationChannels();
        webView.loadUrl("file:///android_asset/appui/index.html");
    }

    private boolean routeUrl(Uri uri) {
        if (uri == null) return true;
        String value = uri.toString();
        if (value.startsWith("file:///android_asset/appui/") || "about:blank".equals(value)) return false;
        // Do not let untrusted web content inherit the JavaScript root bridge.
        if ("http".equalsIgnoreCase(uri.getScheme()) || "https".equalsIgnoreCase(uri.getScheme())) {
            try { startActivity(new Intent(Intent.ACTION_VIEW, uri)); }
            catch (RuntimeException e) { Toast.makeText(this, "Tidak ada aplikasi untuk membuka tautan.", Toast.LENGTH_SHORT).show(); }
        }
        return true;
    }

    private void createNotificationChannels() {
        HanniNativeBridge.ensureNotificationChannels(this);
    }

    public boolean isActivityResumed() { return resumed; }
    static boolean isManagerForeground() { return managerForeground; }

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
                    // Android no longer offers the runtime dialog; let the user re-enable it in Settings.
                    openNotificationSettings();
                }
                return;
            }

            HanniNativeBridge.ensureNotificationChannels(this);
            NotificationManager manager = getSystemService(NotificationManager.class);
            boolean blocked = manager == null || !manager.areNotificationsEnabled();
            if (!blocked && Build.VERSION.SDK_INT >= 26) {
                NotificationChannel event = manager.getNotificationChannel(HanniNativeBridge.EVENT_CHANNEL);
                NotificationChannel service = manager.getNotificationChannel(HanniNativeBridge.SERVICE_CHANNEL);
                blocked = event == null || event.getImportance() == NotificationManager.IMPORTANCE_NONE
                        || service == null || service.getImportance() == NotificationManager.IMPORTANCE_NONE;
            }
            if (blocked) {
                openNotificationSettings();
                return;
            }
        });
    }

    public void openNotificationSettings() {
        runOnUiThread(() -> {
            try {
                Intent intent = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName());
                startActivity(intent);
            } catch (RuntimeException first) {
                try { startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + getPackageName()))); }
                catch (RuntimeException ignored) { }
            }
        });
    }

    /** Request battery-optimization exemption only after an explicit user tap. */
    public void requestBackgroundExemption() {
        runOnUiThread(() -> {
            if (Build.VERSION.SDK_INT < 23) {
                Toast.makeText(this, "Pengaturan optimasi baterai tidak berlaku pada versi Android ini.", Toast.LENGTH_SHORT).show();
                return;
            }
            android.os.PowerManager power = (android.os.PowerManager) getSystemService(POWER_SERVICE);
            if (power != null && power.isIgnoringBatteryOptimizations(getPackageName())) {
                Toast.makeText(this, "Optimasi baterai sudah dikecualikan untuk HanniBomb.", Toast.LENGTH_SHORT).show();
                return;
            }
            try {
                Intent request = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        Uri.parse("package:" + getPackageName()));
                startActivity(request);
            } catch (RuntimeException e) {
                openBackgroundSettings();
            }
        });
    }

    /** Generic app-details page is the portable entry point for OEM autostart controls. */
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
        if (requestCode == REQUEST_POST_NOTIFICATIONS) {
            if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                Toast.makeText(this, "Izin notifikasi HanniBomb diberikan.", Toast.LENGTH_SHORT).show();
            } else {
                Toast.makeText(this, "Izin notifikasi belum diberikan. Relay tetap menunggu izin Android.", Toast.LENGTH_LONG).show();
            }
            refreshNotificationUi();
        }
    }


    private void refreshNotificationUi() {
        WebView target = webView;
        if (target == null) return;
        target.post(() -> target.evaluateJavascript(
                "if(typeof refreshStatus==='function'){refreshStatus();}", null));
    }

    private void requestLatestWebStatus(WebView target) {
        if (target == null) return;
        target.post(() -> target.evaluateJavascript(
                "if(typeof window.hanniRefreshStatusNow==='function'){window.hanniRefreshStatusNow();}else if(typeof refreshStatus==='function'){refreshStatus();}",
                null));
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        managerForeground = true;
        if (nativeBridge != null) nativeBridge.refreshForegroundLease();
        HanniNotificationRelayService.ensureBackgroundService(this);
        if (webView != null) {
            webView.onResume();
            requestLatestWebStatus(webView);
        }
    }

    @Override protected void onPause() {
        resumed = false;
        managerForeground = false;
        if (nativeBridge != null) nativeBridge.releaseForegroundLease();
        if (webView != null) webView.onPause();
        super.onPause();
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (galleryChrome != null && galleryChrome.onActivityResult(requestCode, resultCode, data)) return;
        super.onActivityResult(requestCode, resultCode, data);
    }

    @Override public void onBackPressed() {
        if (webView != null && webView.canGoBack()) webView.goBack();
        else super.onBackPressed();
    }

    @Override protected void onDestroy() {
        resumed = false;
        managerForeground = false;
        if (galleryChrome != null) galleryChrome.cancelPendingSelection();
        if (webView != null) {
            webView.removeJavascriptInterface("hanniNative");
            webView.stopLoading();
            webView.loadUrl("about:blank");
            webView.destroy();
            webView = null;
        }
        if (nativeBridge != null) nativeBridge.detach();
        super.onDestroy();
    }
}
