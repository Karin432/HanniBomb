package com.hannibomb.manager.data

import android.os.Handler
import android.os.Looper
import com.hannibomb.manager.HanniRootExecutor

internal data class HanniCommandResult(
    val code: Int,
    val stdout: String,
    val stderr: String,
) {
    val succeeded: Boolean get() = code == 0
    val output: String get() = when {
        stdout.isBlank() -> stderr
        stderr.isBlank() -> stdout
        else -> "$stdout\n$stderr"
    }
}

/** Repository boundary between presentation state and the structured RootBridge executor. */
internal class HanniManagerRepository {
    private val mainHandler = Handler(Looper.getMainLooper())

    fun execute(args: List<String>, onResult: (HanniCommandResult) -> Unit) {
        HanniRootExecutor.execute(args) { result ->
            val mapped = HanniCommandResult(result.code, result.stdout, result.stderr)
            mainHandler.post { onResult(mapped) }
        }
    }
}
