# Keep the WebView JavaScript bridge methods; they are invoked by name from JavaScript.
-keepclassmembers class com.hannibomb.manager.HanniNativeBridge {
    @android.webkit.JavascriptInterface <methods>;
}
