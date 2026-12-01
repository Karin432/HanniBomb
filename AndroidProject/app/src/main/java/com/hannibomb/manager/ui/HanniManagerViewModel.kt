package com.hannibomb.manager.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import com.hannibomb.manager.data.HanniCommandResult
import com.hannibomb.manager.data.HanniManagerRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

internal data class HanniManagerUiState(
    val refreshing: Boolean = false,
    val working: Boolean = false,
    val fields: Map<String, String> = emptyMap(),
    val statusOutput: String = "",
    val diagnosticTitle: String = "",
    val diagnosticOutput: String = "",
    val feedback: String = "",
    val feedbackVersion: Long = 0L,
) {
    val busy: Boolean get() = refreshing || working
    fun enabled(key: String): Boolean = fields[key] == "1"
    fun value(key: String, fallback: String = "—"): String = fields[key]?.takeIf { it.isNotBlank() } ?: fallback
}

/** AZenith-style state/controller layer, with HanniBomb's existing API 211 as the executor. */
internal class HanniManagerViewModel(application: Application) : AndroidViewModel(application) {
    private val repository = HanniManagerRepository()
    private val mutableState = MutableStateFlow(HanniManagerUiState())
    val state: StateFlow<HanniManagerUiState> = mutableState.asStateFlow()

    fun refresh() {
        if (mutableState.value.refreshing) return
        mutableState.update { it.copy(refreshing = true) }
        repository.execute(listOf("status")) { result ->
            val parsed = parseFields(result.output)
            mutableState.update {
                it.copy(
                    refreshing = false,
                    fields = if (result.succeeded) parsed else it.fields,
                    statusOutput = result.output.ifBlank { if (result.succeeded) "Status kosong." else "RootBridge gagal membaca status." },
                    feedback = if (result.succeeded) "Status HanniBomb diperbarui." else result.output.ifBlank { "Status gagal dibaca (kode ${result.code})." },
                    feedbackVersion = it.feedbackVersion + 1,
                )
            }
        }
    }

    fun setProfile(profile: String) {
        if (profile !in setOf("balanced", "multitasking", "performance", "battery")) return
        runAction(listOf("profile", profile), "Profil ${profileLabel(profile)} diterapkan")
    }

    fun setGameAuto(enabled: Boolean) = setBoolean("game-auto", enabled, "Game Auto")
    fun setAdaptive(enabled: Boolean) = setBoolean("adaptive", enabled, "Adaptive Workload")
    fun setGpuAdaptive(enabled: Boolean) = setBoolean("gpu-adaptive", enabled, "Adaptive GPU")
    fun setNetworkAuto(enabled: Boolean) = setBoolean("network-auto", enabled, "Network Auto")
    fun setWifiThrottle(enabled: Boolean) = runAction(listOf("wifi-throttle", if (enabled) "on" else "off"), "Wi-Fi Scan Throttle ${if (enabled) "aktif" else "nonaktif"}")
    fun setMemoryController(enabled: Boolean) = runAction(
        listOf("memory-controller", if (enabled) "on" else "off"),
        "HanniMemory ${if (enabled) "diaktifkan" else "dipulihkan"}",
    )

    fun setMemoryWhitelist(enabled: Boolean) = runAction(
        listOf("memory-whitelist", if (enabled) "on" else "off"),
        "Memory Whitelist ${if (enabled) "diaktifkan" else "dinonaktifkan"}",
    )

    fun setMemoryProfile(profile: String) {
        if (profile !in setOf("auto", "performance", "multitasking", "stability", "default")) return
        runAction(listOf("memory-controller", "profile", profile), "Memory profile ${profileLabel(profile)} dipilih")
    }

    fun setNotifications(enabled: Boolean) = setBoolean("notifications", enabled, "Notifikasi modul")
    fun setConflictProtection(enabled: Boolean) = setBoolean("conflict-protection", enabled, "Conflict Protection")
    fun setBootGuard(enabled: Boolean) = setBoolean("boot-guard", enabled, "Boot Guard")

    private fun setBoolean(command: String, enabled: Boolean, label: String) {
        runAction(listOf(command, if (enabled) "1" else "0"), "$label ${if (enabled) "diaktifkan" else "dinonaktifkan"}")
    }

    fun diagnostic(args: List<String>, title: String) {
        if (mutableState.value.busy) return
        mutableState.update { it.copy(working = true, diagnosticTitle = title, diagnosticOutput = "Menjalankan pemeriksaan…") }
        repository.execute(args) { result ->
            val output = result.output.ifBlank { if (result.succeeded) "Pemeriksaan selesai tanpa output." else "Pemeriksaan gagal (kode ${result.code})." }
            mutableState.update {
                it.copy(
                    working = false,
                    diagnosticTitle = title,
                    diagnosticOutput = output,
                    feedback = if (result.succeeded) "$title selesai." else "$title gagal (kode ${result.code}).",
                    feedbackVersion = it.feedbackVersion + 1,
                )
            }
        }
    }

    private fun runAction(args: List<String>, successMessage: String) {
        if (mutableState.value.busy) return
        mutableState.update { it.copy(working = true) }
        repository.execute(args) { result ->
            mutableState.update {
                it.copy(
                    working = false,
                    feedback = if (result.succeeded) successMessage else result.output.ifBlank { "Aksi gagal (kode ${result.code})." },
                    feedbackVersion = it.feedbackVersion + 1,
                )
            }
            if (result.succeeded) refresh()
        }
    }

    private fun parseFields(output: String): Map<String, String> = output.lineSequence()
        .mapNotNull { line ->
            val split = line.indexOf('=')
            if (split <= 0) null else line.substring(0, split).trim() to line.substring(split + 1).trim()
        }
        .toMap()

    private fun profileLabel(value: String): String = when (value) {
        "balanced" -> "Balance"
        "multitasking" -> "Multitasking"
        "performance" -> "Performance"
        "battery" -> "Battery"
        else -> value
    }
}
