package com.hannibomb.manager;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebView;

/** WebView file chooser implementation for the dashboard's <input type="file">. */
public final class HanniGalleryWebChromeClient extends WebChromeClient {
    public static final int REQUEST_GALLERY_IMAGE = 41002;
    private final Activity activity;
    private ValueCallback<Uri[]> pendingCallback;

    public HanniGalleryWebChromeClient(Activity activity) {
        this.activity = activity;
    }

    @Override
    public boolean onShowFileChooser(WebView webView,
                                     ValueCallback<Uri[]> filePathCallback,
                                     FileChooserParams fileChooserParams) {
        if (pendingCallback != null) pendingCallback.onReceiveValue(null);
        pendingCallback = filePathCallback;
        try {
            Intent pick = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            pick.addCategory(Intent.CATEGORY_OPENABLE);
            pick.setType("image/*");
            pick.putExtra(Intent.EXTRA_MIME_TYPES,
                    new String[]{"image/png", "image/jpeg", "image/webp", "image/avif"});
            pick.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            activity.startActivityForResult(pick, REQUEST_GALLERY_IMAGE);
            return true;
        } catch (RuntimeException e) {
            if (pendingCallback != null) pendingCallback.onReceiveValue(null);
            pendingCallback = null;
            return false;
        }
    }

    /** Forward MainActivity.onActivityResult(...) here before calling super. */
    public boolean onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_GALLERY_IMAGE) return false;
        if (pendingCallback != null) {
            Uri[] selected = FileChooserParams.parseResult(resultCode, data);
            pendingCallback.onReceiveValue(selected);
            pendingCallback = null;
        }
        return true;
    }

    public void cancelPendingSelection() {
        if (pendingCallback != null) pendingCallback.onReceiveValue(null);
        pendingCallback = null;
    }
}
