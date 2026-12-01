package com.hannibomb.manager;

import android.os.SystemClock;
import android.util.Log;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.FutureTask;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/**
 * UI-independent, bounded executor for the installed HanniBomb RootBridge.
 * Only structured argv is accepted; all arguments are quoted separately.
 * The module-side RootBridge allow-list remains the final command authority.
 */
public final class HanniRootExecutor {
    private static final String TAG = "HanniRootExecutor";
    private static final int WORKERS = 2;
    private static final int QUEUE_CAPACITY = 24;
    private static final long MAX_QUEUE_AGE_MS = 5_000L;
    private static final ThreadPoolExecutor EXECUTOR = new ThreadPoolExecutor(
            WORKERS, WORKERS, 0L, TimeUnit.MILLISECONDS,
            new ArrayBlockingQueue<>(QUEUE_CAPACITY), r -> {
                Thread t = new Thread(r, "HanniBomb-RootBridge");
                t.setDaemon(true);
                return t;
            }, new ThreadPoolExecutor.AbortPolicy());

    public interface Callback { void onComplete(Result result); }

    public static final class Result {
        public final int code;
        public final String stdout;
        public final String stderr;
        Result(int code, String stdout, String stderr) {
            this.code = code;
            this.stdout = stdout == null ? "" : stdout;
            this.stderr = stderr == null ? "" : stderr;
        }
        public boolean isSuccess() { return code == 0; }
        public String combinedOutput() {
            if (stderr.isEmpty()) return stdout;
            if (stdout.isEmpty()) return stderr;
            return stdout + "\n" + stderr;
        }
    }

    private HanniRootExecutor() { }

    public static void execute(List<String> rawArgs, Callback callback) {
        if (callback == null) return;
        final List<String> args = new ArrayList<>();
        if (rawArgs == null || rawArgs.size() < 1 || rawArgs.size() > 8) {
            notifyCallback(callback, new Result(2, "", "Invalid RootBridge argument count."));
            return;
        }
        for (String value : rawArgs) {
            if (value == null || value.length() > 256 || value.indexOf('\0') >= 0 || value.isEmpty()) {
                notifyCallback(callback, new Result(2, "", "Invalid structured RootBridge argument."));
                return;
            }
            args.add(value);
        }
        final long queuedAt = SystemClock.elapsedRealtime();
        try {
            EXECUTOR.execute(() -> {
                long queueAge = SystemClock.elapsedRealtime() - queuedAt;
                if (queueAge > MAX_QUEUE_AGE_MS) {
                    notifyCallback(callback, new Result(75, "", "RootBridge request expired in queue; retry the action."));
                    return;
                }
                notifyCallback(callback, runRoot(args));
            });
        } catch (RejectedExecutionException error) {
            notifyCallback(callback, new Result(75, "", "RootBridge sedang sibuk; antrean penuh. Coba lagi."));
        }
    }

    private static void notifyCallback(Callback callback, Result result) {
        try { callback.onComplete(result); }
        catch (RuntimeException error) { Log.w(TAG, "RootBridge callback failed", error); }
    }

    private static Result runRoot(List<String> args) {
        boolean notificationOnly = "manager-notification-poll".equals(args.get(0))
                || "manager-notification-ack".equals(args.get(0))
                || "manager-notification-discard".equals(args.get(0));
        StringBuilder command = new StringBuilder()
                .append("BRIDGE=").append(shellQuote(HanniModuleContract.ROOT_BRIDGE)).append("; ")
                .append("if [ ! -r \"$BRIDGE\" ]; then BRIDGE=")
                .append(shellQuote(HanniModuleContract.ROOT_BRIDGE_UPDATE)).append("; fi; ");
        if (notificationOnly) {
            command.append("if [ ! -r \"$BRIDGE\" ]; then BRIDGE=")
                    .append(shellQuote(HanniModuleContract.PERSISTENT_NOTIFICATION_BRIDGE)).append("; fi; ");
        }
        command.append("[ -r \"$BRIDGE\" ] || { echo 'ERROR=HanniBomb RootBridge not found'; exit 127; }; ")
                .append("exec /system/bin/sh \"$BRIDGE\"");
        for (String arg : args) command.append(' ').append(shellQuote(arg));

        Process process = null;
        FutureTask<String> reader = null;
        try {
            process = new ProcessBuilder("su", "-c", command.toString())
                    .redirectErrorStream(true).start();
            final Process running = process;
            reader = new FutureTask<>(() -> {
                StringBuilder output = new StringBuilder();
                try (BufferedReader in = new BufferedReader(
                        new InputStreamReader(running.getInputStream(), StandardCharsets.UTF_8))) {
                    String line;
                    while ((line = in.readLine()) != null) {
                        if (output.length() < 65_536) output.append(line).append('\n');
                    }
                }
                return output.toString();
            });
            Thread outputThread = new Thread(reader, "HanniBomb-RootOutput");
            outputThread.setDaemon(true);
            outputThread.start();
            if (!HanniProcessCompat.waitFor(process, 32000L)) {
                return new Result(124, "", "RootBridge request timeout");
            }
            String output = reader.get(2, TimeUnit.SECONDS);
            return new Result(process.exitValue(), output == null ? "" : output.trim(), "");
        } catch (Exception error) {
            if (process != null) process.destroy();
            if (reader != null) reader.cancel(true);
            return new Result(1, "", "RootBridge invocation failed: " + error.getMessage());
        }
    }

    private static String shellQuote(String value) {
        return "'" + value.replace("'", "'\\''") + "'";
    }
}
