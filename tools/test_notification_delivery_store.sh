#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hb-notif-store.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/src/android/content" "$TMP/src/com/hannibomb/manager" "$TMP/classes"
cat > "$TMP/src/android/content/SharedPreferences.java" <<'JAVA'
package android.content;
public interface SharedPreferences {
    String getString(String key, String fallback);
    Editor edit();
    interface Editor { Editor putString(String key, String value); boolean commit(); }
}
JAVA
cat > "$TMP/src/android/content/Context.java" <<'JAVA'
package android.content;
public abstract class Context {
    public static final int MODE_PRIVATE = 0;
    public abstract SharedPreferences getSharedPreferences(String name, int mode);
}
JAVA
cat > "$TMP/src/com/hannibomb/manager/HanniNotificationDeliveryStoreTest.java" <<'JAVA'
package com.hannibomb.manager;
import android.content.Context;
import android.content.SharedPreferences;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicInteger;
public final class HanniNotificationDeliveryStoreTest {
    static final class FakeContext extends Context implements SharedPreferences {
        final Map<String,String> values = new HashMap<>();
        public SharedPreferences getSharedPreferences(String name, int mode) { return this; }
        public synchronized String getString(String key, String fallback) { return values.getOrDefault(key, fallback); }
        public Editor edit() { return new FakeEditor(this); }
        synchronized void seed(String key, String value) { values.put(key, value); }
    }
    static final class FakeEditor implements SharedPreferences.Editor {
        final FakeContext context; String key, value;
        FakeEditor(FakeContext context) { this.context=context; }
        public SharedPreferences.Editor putString(String key, String value) { this.key=key; this.value=value; return this; }
        public boolean commit() { synchronized(context) { context.values.put(key,value); } return true; }
    }
    static void check(boolean value, String message) { if (!value) throw new AssertionError(message); }
    public static void main(String[] args) throws Exception {
        FakeContext context = new FakeContext();
        String id = "event.concurrent.1";
        int threads = 32;
        CountDownLatch ready = new CountDownLatch(threads), start = new CountDownLatch(1), done = new CountDownLatch(threads);
        AtomicInteger claims = new AtomicInteger();
        for (int i=0;i<threads;i++) new Thread(() -> {
            ready.countDown();
            try { start.await(); if (HanniNotificationDeliveryStore.claimPosting(context,id)) claims.incrementAndGet(); }
            catch (InterruptedException e) { Thread.currentThread().interrupt(); }
            finally { done.countDown(); }
        }).start();
        ready.await(); start.countDown(); done.await();
        check(claims.get()==1, "concurrent claim count must be exactly one, got "+claims.get());
        check(!HanniNotificationDeliveryStore.wasPosted(context,id), "claim must not be marked posted");
        check(!HanniNotificationDeliveryStore.claimPosting(context,id), "second live claim must be rejected");
        check(HanniNotificationDeliveryStore.markPosted(context,id), "durable posted mark failed");
        check(HanniNotificationDeliveryStore.wasPosted(context,id), "posted event not recognized");
        check(!HanniNotificationDeliveryStore.claimPosting(context,id), "posted event was claimable again");

        long now=System.currentTimeMillis();
        context.seed("posted_events_v1", "event.legacy|"+now+"\n"+
                "event.live|"+(now-10000)+"|C\n"+
                "event.stale|"+(now-31000)+"|C");
        check(HanniNotificationDeliveryStore.wasPosted(context,"event.legacy"), "legacy ledger row must remain compatible");
        check(!HanniNotificationDeliveryStore.claimPosting(context,"event.live"), "live claim must not be reclaimed early");
        check(HanniNotificationDeliveryStore.claimPosting(context,"event.stale"), "30-second expired claim lease must be reclaimable");
        check(!HanniNotificationDeliveryStore.claimPosting(context,"bad id"), "invalid event ID must be rejected");
        System.out.println("PASS: durable delivery claim is atomic under 32 concurrent workers");
        System.out.println("PASS: posted IDs, legacy rows, 30-second stale-claim recovery and event ID validation");
    }
}
JAVA
cp "$ROOT/AndroidProject/app/src/main/java/com/hannibomb/manager/HanniNotificationDeliveryStore.java" "$TMP/src/com/hannibomb/manager/"
javac -d "$TMP/classes" $(find "$TMP/src" -name '*.java')
java -cp "$TMP/classes" com.hannibomb.manager.HanniNotificationDeliveryStoreTest
