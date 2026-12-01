package com.hannibomb.manager;

import android.os.SystemClock;

final class HanniProcessCompat {
    private HanniProcessCompat() { }

    static boolean waitFor(Process process, long timeoutMs) {
        if (process == null) return false;
        long deadline = SystemClock.elapsedRealtime() + Math.max(0L, timeoutMs);
        while (true) {
            try {
                process.exitValue();
                return true;
            } catch (IllegalThreadStateException running) {
                if (SystemClock.elapsedRealtime() >= deadline) break;
                SystemClock.sleep(25L);
            }
        }
        process.destroy();
        long grace = SystemClock.elapsedRealtime() + 250L;
        while (SystemClock.elapsedRealtime() < grace) {
            try {
                process.exitValue();
                break;
            } catch (IllegalThreadStateException running) {
                SystemClock.sleep(25L);
            }
        }
        return false;
    }
}
