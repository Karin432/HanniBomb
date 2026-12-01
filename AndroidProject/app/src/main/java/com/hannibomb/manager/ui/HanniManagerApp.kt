package com.hannibomb.manager.ui

import android.graphics.BitmapFactory
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Memory
import androidx.compose.material.icons.rounded.MonitorHeart
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Speed
import androidx.compose.material.icons.rounded.SportsEsports
import androidx.compose.material.icons.rounded.Thermostat
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.hannibomb.manager.MainActivity

private val HanniBackground = Color(0xFF0F1118)
private val HanniSurface = Color(0xFF1A1E29)
private val HanniSurfaceRaised = Color(0xFF222838)
private val HanniCyan = Color(0xFF73E3E8)
private val HanniViolet = Color(0xFFB7A4FF)
private val HanniPink = Color(0xFFFFA7CF)
private val HanniMuted = Color(0xFF9AA4B8)
private val HanniBorder = Color.White.copy(alpha = 0.105f)
private val HanniDarkScheme = darkColorScheme(
    primary = HanniCyan,
    onPrimary = Color(0xFF071417),
    secondary = HanniViolet,
    tertiary = HanniPink,
    background = HanniBackground,
    onBackground = Color(0xFFF3F5FA),
    surface = HanniSurface,
    onSurface = Color(0xFFF3F5FA),
    surfaceVariant = HanniSurfaceRaised,
    onSurfaceVariant = HanniMuted,
    outline = HanniBorder,
)

private enum class HanniTab(val label: String) {
    HOME("Home"), GAMING("Gaming"), SYSTEM("System"), NETWORK("Network"), SETTINGS("Settings")
}

@Composable
internal fun HanniManagerApp(activity: MainActivity, vm: HanniManagerViewModel = viewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    var selectedTabIndex by rememberSaveable { androidx.compose.runtime.mutableIntStateOf(0) }
    val lifecycleOwner = LocalLifecycleOwner.current

    LaunchedEffect(Unit) { vm.refresh() }
    DisposableEffect(lifecycleOwner, vm) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) vm.refresh()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    BackHandler(enabled = selectedTabIndex != 0) { selectedTabIndex = 0 }

    MaterialTheme(colorScheme = HanniDarkScheme) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Brush.verticalGradient(listOf(Color(0xFF10131C), Color(0xFF171725), Color(0xFF10131B))))
        ) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .size(250.dp)
                    .background(Brush.radialGradient(listOf(Color(0x337F78D8), Color.Transparent)), CircleShape)
            )
            Scaffold(
                containerColor = Color.Transparent,
                bottomBar = {
                    HanniFloatingNavigation(
                        selectedIndex = selectedTabIndex,
                        onSelect = { selectedTabIndex = it },
                    )
                },
            ) { innerPadding ->
                Box(Modifier.fillMaxSize().padding(innerPadding)) {
                    when (HanniTab.values()[selectedTabIndex]) {
                        HanniTab.HOME -> HomePage(state, vm)
                        HanniTab.GAMING -> GamingPage(state, vm)
                        HanniTab.SYSTEM -> SystemPage(state, vm)
                        HanniTab.NETWORK -> NetworkPage(state, vm)
                        HanniTab.SETTINGS -> SettingsPage(state, vm, activity)
                    }
                }
            }
        }
    }
}

@Composable
private fun HomePage(state: HanniManagerUiState, vm: HanniManagerViewModel) {
    val context = LocalContext.current
    val banner = remember {
        runCatching {
            context.assets.open("appui/mascot-banner.webp").use { BitmapFactory.decodeStream(it)?.asImageBitmap() }
        }.getOrNull()
    }
    PageColumn {
        PageHeader(
            title = "HanniBomb",
            subtitle = "Gaming Performance Specialist",
            refreshing = state.refreshing,
            onRefresh = vm::refresh,
        )
        FeedbackCard(state)
        GlassCard {
            Box(Modifier.fillMaxWidth().height(176.dp).clip(RoundedCornerShape(22.dp))) {
                if (banner != null) {
                    Image(bitmap = banner, contentDescription = "HanniBomb mascot banner", contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                } else {
                    Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(Color(0xFF27344A), Color(0xFF39304F), Color(0xFF202B3B)))))
                }
                Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(listOf(Color(0xCC10131D), Color(0x3310131D), Color(0x9910131D)))))
                Column(Modifier.align(Alignment.CenterStart).padding(18.dp)) {
                    Text("HANNI PERFORMANCE", color = HanniCyan, fontSize = 10.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.7.sp)
                    Spacer(Modifier.height(8.dp))
                    Text("Play smooth.\nStay in control.", color = Color.White, fontSize = 25.sp, lineHeight = 29.sp, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.height(7.dp))
                    Text("Adaptive control · Safety first", color = Color.White.copy(alpha = 0.78f), fontSize = 11.sp)
                }
                Surface(
                    modifier = Modifier.align(Alignment.TopEnd).padding(12.dp),
                    shape = CircleShape,
                    color = Color.Black.copy(alpha = 0.30f),
                    border = BorderStroke(1.dp, Color.White.copy(alpha = 0.18f)),
                ) {
                    Text("v1.2.3", modifier = Modifier.padding(horizontal = 11.dp, vertical = 6.dp), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        SectionHeading("Performance profile", "Pilih profil sesuai aktivitas")
        ProfileSelector(state, vm)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SummaryTile("PROFILE", profileName(state.value("SELECTED_PROFILE", state.value("PROFILE", "unknown"))), Icons.Rounded.Speed, Modifier.weight(1f))
            SummaryTile("GAME AUTO", if (state.enabled("ENABLE_GAME_AUTO_PROFILE")) "Active" else "Off", Icons.Rounded.SportsEsports, Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SummaryTile("ADAPTIVE", onOff(state.value("AI_ADAPTIVE", "0")), Icons.Rounded.AutoAwesome, Modifier.weight(1f))
            SummaryTile("GPU AI", onOff(state.value("ENABLE_GPU_ADAPTIVE", "0")), Icons.Rounded.MonitorHeart, Modifier.weight(1f))
        }
        GlassCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Module connection", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        state.value("MODULE_API", "KernelSU RootBridge · API 211"),
                        color = HanniMuted,
                        fontSize = 12.sp,
                    )
                    Text(
                        if (state.statusOutput.contains("ERROR=")) "RootBridge perlu diperiksa" else if (state.statusOutput.isBlank()) "Menunggu status perangkat" else "Status perangkat berhasil dibaca",
                        color = if (state.statusOutput.contains("ERROR=")) HanniPink else HanniCyan,
                        fontSize = 11.sp,
                    )
                }
                if (state.refreshing) CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.dp, color = HanniCyan)
                else Icon(Icons.Rounded.Security, contentDescription = null, tint = HanniCyan, modifier = Modifier.size(28.dp))
            }
        }
    }
}

@Composable
private fun GamingPage(state: HanniManagerUiState, vm: HanniManagerViewModel) {
    PageColumn {
        PageHeader("Gaming control", "Adaptive game session")
        FeedbackCard(state)
        GlassCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.SportsEsports, contentDescription = null, tint = HanniCyan, modifier = Modifier.size(28.dp))
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text("Game Auto", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
                    Text("Deteksi game dan atur profil otomatis", color = HanniMuted, fontSize = 12.sp)
                }
                StatusTag(if (state.enabled("ENABLE_GAME_AUTO_PROFILE")) "ON" else "OFF", state.enabled("ENABLE_GAME_AUTO_PROFILE"))
            }
        }
        NativeToggleCard(
            title = "Game Auto",
            description = "Alihkan profil saat sesi game terdeteksi. Profil akan kembali melalui watcher HanniBomb.",
            checked = state.enabled("ENABLE_GAME_AUTO_PROFILE"),
            enabled = !state.busy,
            onCheckedChange = vm::setGameAuto,
        )
        NativeToggleCard(
            title = "Adaptive Workload",
            description = "Adaptasi workload berdasarkan kondisi perangkat dan beban aplikasi.",
            checked = state.enabled("AI_ADAPTIVE"),
            enabled = !state.busy,
            onCheckedChange = vm::setAdaptive,
        )
        NativeToggleCard(
            title = "Adaptive GPU",
            description = "Kontrol GPU adaptif hanya melalui jalur kapabilitas dan recovery module.",
            checked = state.enabled("ENABLE_GPU_ADAPTIVE"),
            enabled = !state.busy,
            onCheckedChange = vm::setGpuAdaptive,
        )
        SectionHeading("Quick profile", "Kontrol manual tetap tersedia")
        ProfileSelector(state, vm)
        GlassCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Speed, contentDescription = null, tint = HanniViolet)
                Spacer(Modifier.width(10.dp))
                Column {
                    Text("Frame pacing & HanniTouch", color = Color.White, fontWeight = FontWeight.SemiBold)
                    Text("Status/recovery only hingga ABI driver perangkat tervalidasi. Tidak ada pemaksaan refresh rate.", color = HanniMuted, fontSize = 12.sp)
                }
            }
        }
    }
}

@Composable
private fun SystemPage(state: HanniManagerUiState, vm: HanniManagerViewModel) {
    PageColumn {
        PageHeader("System intelligence", "Diagnostics · Memory · Thermal")
        FeedbackCard(state)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SummaryTile("SOC TEMP", temperature(state.fields["THERMAL_SOC_TENTHS"]), Icons.Rounded.Thermostat, Modifier.weight(1f))
            SummaryTile("BATTERY", state.value("BATTERY_LEVEL", "—") + if (state.fields.containsKey("BATTERY_LEVEL")) "%" else "", Icons.Rounded.BatteryChargingFull, Modifier.weight(1f))
        }
        GlassCard {
            Text("Read-only diagnostics", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            Text("Pemeriksaan tidak mengubah governor, thermal limit, atau parameter kernel.", color = HanniMuted, fontSize = 12.sp)
            Spacer(Modifier.height(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                DiagnosticButton("Thermal", Icons.Rounded.Thermostat, !state.busy) { vm.diagnostic(listOf("thermal-report"), "Thermal report") }
                DiagnosticButton("Memory", Icons.Rounded.Memory, !state.busy) { vm.diagnostic(listOf("memory-controller", "status"), "HanniMemory status") }
            }
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                DiagnosticButton("Conflicts", Icons.Rounded.Security, !state.busy) { vm.diagnostic(listOf("conflicts-scan"), "Conflict scan") }
                DiagnosticButton("Core", Icons.Rounded.AutoAwesome, !state.busy) { vm.diagnostic(listOf("core-status"), "HanniCoreX status") }
            }
        }
        if (state.diagnosticOutput.isNotBlank()) OutputCard(state.diagnosticTitle, state.diagnosticOutput)
        SectionHeading("HanniMemory intelligence", "Explicit controls · module-owned rollback")
        GlassCard {
            Text("Memory Controller", color = Color.White, fontWeight = FontWeight.SemiBold)
            Text("Aktifkan controller atau pulihkan konfigurasi sebelumnya. Hasil aktual ditampilkan dari API module.", color = HanniMuted, fontSize = 12.sp)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { vm.setMemoryController(true) }, enabled = !state.busy, modifier = Modifier.weight(1f)) { Text("Enable") }
                OutlinedButton(onClick = { vm.setMemoryController(false) }, enabled = !state.busy, modifier = Modifier.weight(1f)) { Text("Restore") }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { vm.setMemoryWhitelist(true) }, enabled = !state.busy, modifier = Modifier.weight(1f)) { Text("Whitelist ON") }
                OutlinedButton(onClick = { vm.setMemoryWhitelist(false) }, enabled = !state.busy, modifier = Modifier.weight(1f)) { Text("Whitelist OFF") }
            }
            Text("Memory profile · ${state.value("MEMORY_PROFILE", "check status")}", color = HanniMuted, fontSize = 11.sp)
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                listOf("auto", "performance", "multitasking", "stability", "default").forEach { profile ->
                    FilterChip(
                        selected = state.value("MEMORY_PROFILE", "unknown") == profile,
                        onClick = { vm.setMemoryProfile(profile) },
                        enabled = !state.busy,
                        label = { Text(profile.replaceFirstChar { it.uppercase() }, fontSize = 11.sp) },
                    )
                }
            }
            DiagnosticButton("Memory Controller status", Icons.Rounded.Memory, !state.busy) { vm.diagnostic(listOf("memory-controller", "status"), "HanniMemory status") }
            DiagnosticButton("Memory Whitelist status", Icons.Rounded.Security, !state.busy) { vm.diagnostic(listOf("memory-whitelist", "status"), "Memory Whitelist status") }
        }
        GlassCard {
            Text("Hanni AI Advisor", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            Text("State: ${state.value("CORE_AI_STATE", "advisory / unavailable")}", color = HanniCyan, fontSize = 12.sp)
            Text("Workload: ${state.value("CORE_AI_WORKLOAD", "—")} · Risk: ${state.value("CORE_AI_RISK_SCORE", "—")}", color = HanniMuted, fontSize = 12.sp)
            Text("Recommended: ${profileName(state.value("CORE_RECOMMENDED_PROFILE", "—"))} · Confidence: ${state.value("CORE_AI_CONFIDENCE", "—")}", color = HanniMuted, fontSize = 12.sp)
            Text(state.value("CORE_DECISION_REASON", "Advisor reads the module's latest safe snapshot."), color = HanniMuted, fontSize = 11.sp, maxLines = 3, overflow = TextOverflow.Ellipsis)
        }
        GlassCard {
            Text("Display & touch diagnostics", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            Text("Read-only until display and touch driver capabilities are verified. No refresh-rate forcing.", color = HanniMuted, fontSize = 12.sp)
            DiagnosticButton("Color enhancer status", Icons.Rounded.MonitorHeart, !state.busy) { vm.diagnostic(listOf("color", "status"), "Color enhancer status") }
            DiagnosticButton("Frame pacing status", Icons.Rounded.Speed, !state.busy) { vm.diagnostic(listOf("frame-pacing", "status"), "Frame pacing status") }
            DiagnosticButton("HanniTouch status", Icons.Rounded.Memory, !state.busy) { vm.diagnostic(listOf("touch-power", "status"), "HanniTouch status") }
        }
        GlassCard {
            Text("Safety & recovery", color = Color.White, fontWeight = FontWeight.SemiBold)
            Text("HanniBomb mempertahankan satu pemilik tuning (watcher). CoreNext tetap advisory/shadow; kontrol yang belum tervalidasi tidak diaktifkan.", color = HanniMuted, fontSize = 12.sp)
        }
    }
}

@Composable
private fun NetworkPage(state: HanniManagerUiState, vm: HanniManagerViewModel) {
    PageColumn {
        PageHeader("Network intelligence", "Automatic tuning · No manual TCP selector")
        FeedbackCard(state)
        NativeToggleCard(
            title = "Network Auto",
            description = "Profil jaringan adaptif untuk game, multitasking, dan penggunaan normal.",
            checked = state.enabled("ENABLE_NETWORK_AUTO_PROFILE"),
            enabled = !state.busy,
            onCheckedChange = vm::setNetworkAuto,
        )
        NativeToggleCard(
            title = "Wi-Fi scan throttle",
            description = "Gunakan kebijakan scan latar yang disimpan module dan dibaca balik dari Android.",
            checked = state.enabled("ENABLE_WIFI_SCAN_THROTTLE"),
            enabled = !state.busy,
            onCheckedChange = vm::setWifiThrottle,
        )
        SectionHeading("Network diagnostics", "Semua pemeriksaan bersifat read-only")
        GlassCard {
            DiagnosticButton("DNS status", Icons.Rounded.Wifi, !state.busy) { vm.diagnostic(listOf("dns-status"), "DNS status") }
            Spacer(Modifier.height(8.dp))
            DiagnosticButton("TCP status", Icons.Rounded.Speed, !state.busy) { vm.diagnostic(listOf("tcp-status"), "TCP status") }
            Spacer(Modifier.height(8.dp))
            DiagnosticButton("Wi-Fi throttle status", Icons.Rounded.Wifi, !state.busy) { vm.diagnostic(listOf("wifi-throttle", "status"), "Wi-Fi scan throttle") }
        }
        if (state.diagnosticOutput.isNotBlank()) OutputCard(state.diagnosticTitle, state.diagnosticOutput)
        GlassCard {
            Text("Automatic by design", color = Color.White, fontWeight = FontWeight.SemiBold)
            Text("Pemilihan TCP congestion control dan socket buffer tetap otomatis. Tidak ada dropdown algoritma TCP manual di UI native.", color = HanniMuted, fontSize = 12.sp)
        }
    }
}

@Composable
private fun SettingsPage(state: HanniManagerUiState, vm: HanniManagerViewModel, activity: MainActivity) {
    var relayEnabled by rememberSaveable { androidx.compose.runtime.mutableStateOf(activity.isBackgroundRelayEnabled()) }
    PageColumn {
        PageHeader("Settings", "Safety, notifications & app access")
        FeedbackCard(state)
        NativeToggleCard(
            title = "Background notification relay",
            description = "Relay antrean notifikasi tetap berjalan saat HanniBomb ditutup. Status runtime: ${activity.backgroundRelayState()}.",
            checked = relayEnabled,
            enabled = !state.busy,
            onCheckedChange = { enabled ->
                val accepted = activity.setBackgroundRelayEnabled(enabled)
                if (accepted) relayEnabled = enabled
            },
        )
        NativeToggleCard(
            title = "Module notifications",
            description = "Event module tampil pada status bar. Toast hanya untuk transisi game dan Performance.",
            checked = state.enabled("ENABLE_NOTIFICATIONS"),
            enabled = !state.busy,
            onCheckedChange = vm::setNotifications,
        )
        NativeToggleCard(
            title = "Conflict Protection",
            description = "Jaga konflik eksternal dan lindungi ownership setting sistem.",
            checked = state.enabled("ENABLE_CONFLICT_PROTECTION"),
            enabled = !state.busy,
            onCheckedChange = vm::setConflictProtection,
        )
        NativeToggleCard(
            title = "Boot Guard",
            description = "Pantau proses startup dan jalur pemulihan module.",
            checked = state.enabled("ENABLE_BOOT_GUARD"),
            enabled = !state.busy,
            onCheckedChange = vm::setBootGuard,
        )
        GlassCard {
            Text("Android permissions", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            Text("Kontrol izin tetap melalui dialog dan Settings Android; aplikasi tidak mengubah kebijakan OEM secara diam-diam.", color = HanniMuted, fontSize = 12.sp)
            Spacer(Modifier.height(10.dp))
            OutlinedButton(onClick = activity::requestNotificationAccess, modifier = Modifier.fillMaxWidth()) {
                Icon(Icons.Rounded.Notifications, contentDescription = null)
                Spacer(Modifier.width(8.dp)); Text("Notification access")
            }
            Spacer(Modifier.height(6.dp))
            OutlinedButton(onClick = activity::requestBackgroundExemption, modifier = Modifier.fillMaxWidth()) {
                Icon(Icons.Rounded.BatteryChargingFull, contentDescription = null)
                Spacer(Modifier.width(8.dp)); Text("Battery optimization")
            }
            Spacer(Modifier.height(6.dp))
            OutlinedButton(onClick = activity::openBackgroundSettings, modifier = Modifier.fillMaxWidth()) {
                Icon(Icons.Rounded.Settings, contentDescription = null)
                Spacer(Modifier.width(8.dp)); Text("Background / autostart settings")
            }
            TextButton(onClick = activity::openNotificationSettings, modifier = Modifier.fillMaxWidth()) {
                Text("Open notification settings")
            }
        }
        GlassCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.AutoAwesome, tint = HanniPink, contentDescription = null, modifier = Modifier.size(28.dp))
                Spacer(Modifier.width(12.dp))
                Column {
                    Text("HanniBomb Manager", color = Color.White, fontWeight = FontWeight.SemiBold)
                    Text("Display version 1.2.3 · Module API 211", color = HanniMuted, fontSize = 12.sp)
                    Text("Native Compose · Sakura Glass", color = HanniCyan, fontSize = 11.sp)
                }
            }
        }
    }
}

@Composable
private fun PageColumn(content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 18.dp)
            .padding(top = 12.dp, bottom = 22.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        content = content,
    )
}

@Composable
private fun PageHeader(
    title: String,
    subtitle: String,
    refreshing: Boolean = false,
    onRefresh: (() -> Unit)? = null,
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 25.sp, letterSpacing = (-0.35).sp)
            Text(subtitle, color = HanniMuted, fontSize = 12.sp)
        }
        if (onRefresh != null) {
            TextButton(onClick = onRefresh, enabled = !refreshing) {
                if (refreshing) CircularProgressIndicator(modifier = Modifier.size(17.dp), strokeWidth = 2.dp)
                else Icon(Icons.Rounded.Refresh, contentDescription = "Refresh", tint = HanniCyan)
            }
        }
    }
}

@Composable
private fun SectionHeading(title: String, subtitle: String) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(title, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
        Text(subtitle, color = HanniMuted, fontSize = 11.sp)
    }
}

/** Lightweight translucent card: glass tint + soft rim, without an always-on expensive backdrop blur. */
@Composable
private fun FeedbackCard(state: HanniManagerUiState) {
    if (state.feedback.isNotBlank()) {
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(15.dp),
            color = HanniSurfaceRaised.copy(alpha = 0.90f),
            border = BorderStroke(1.dp, HanniBorder),
        ) {
            Text(state.feedback, modifier = Modifier.padding(horizontal = 13.dp, vertical = 10.dp), color = HanniCyan, fontSize = 11.sp)
        }
    }
}

@Composable
private fun GlassCard(content: @Composable ColumnScope.() -> Unit) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(25.dp),
        color = HanniSurface.copy(alpha = 0.91f),
        border = BorderStroke(1.dp, HanniBorder),
        shadowElevation = 5.dp,
    ) {
        Column(
            modifier = Modifier
                .background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.035f), Color.Transparent)))
                .padding(15.dp),
            verticalArrangement = Arrangement.spacedBy(7.dp),
            content = content,
        )
    }
}

@Composable
private fun ProfileSelector(state: HanniManagerUiState, vm: HanniManagerViewModel) {
    val profiles = listOf(
        "balanced" to "Balance",
        "multitasking" to "Multitasking",
        "performance" to "Performance",
        "battery" to "Battery",
    )
    Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        profiles.forEach { (id, label) ->
            FilterChip(
                selected = state.value("SELECTED_PROFILE", state.value("PROFILE", "balanced")) == id,
                onClick = { vm.setProfile(id) },
                enabled = !state.busy,
                label = { Text(label, fontSize = 12.sp) },
            )
        }
    }
}

@Composable
private fun SummaryTile(label: String, value: String, icon: androidx.compose.ui.graphics.vector.ImageVector, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(21.dp),
        color = HanniSurface.copy(alpha = 0.86f),
        border = BorderStroke(1.dp, HanniBorder),
    ) {
        Column(Modifier.padding(13.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(icon, contentDescription = null, tint = HanniViolet, modifier = Modifier.size(17.dp))
                Spacer(Modifier.width(6.dp))
                Text(label, color = HanniMuted, fontSize = 9.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.7.sp, maxLines = 1)
            }
            Text(value, color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun NativeToggleCard(
    title: String,
    description: String,
    checked: Boolean,
    enabled: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    GlassCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(title, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.height(3.dp))
                Text(description, color = HanniMuted, fontSize = 11.sp, lineHeight = 16.sp)
            }
            Switch(checked = checked, onCheckedChange = onCheckedChange, enabled = enabled)
        }
    }
}

@Composable
private fun DiagnosticButton(
    label: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    OutlinedButton(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.fillMaxWidth(),
        colors = ButtonDefaults.outlinedButtonColors(contentColor = HanniCyan),
        border = BorderStroke(1.dp, HanniBorder),
        shape = RoundedCornerShape(15.dp),
    ) {
        Icon(icon, contentDescription = null, modifier = Modifier.size(17.dp))
        Spacer(Modifier.width(7.dp))
        Text(label, fontSize = 12.sp)
    }
}

@Composable
private fun OutputCard(title: String, output: String) {
    GlassCard {
        Text(title, color = Color.White, fontWeight = FontWeight.SemiBold)
        Text(output.take(2400), color = HanniMuted, fontSize = 10.sp, lineHeight = 15.sp)
    }
}

@Composable
private fun StatusTag(label: String, active: Boolean) {
    Surface(
        shape = CircleShape,
        color = (if (active) HanniCyan else HanniMuted).copy(alpha = 0.13f),
        border = BorderStroke(1.dp, (if (active) HanniCyan else HanniMuted).copy(alpha = 0.22f)),
    ) {
        Text(label, color = if (active) HanniCyan else HanniMuted, modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp), fontSize = 10.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun HanniFloatingNavigation(selectedIndex: Int, onSelect: (Int) -> Unit) {
    val items = listOf(
        Triple(HanniTab.HOME, Icons.Rounded.Home, "Home"),
        Triple(HanniTab.GAMING, Icons.Rounded.SportsEsports, "Game"),
        Triple(HanniTab.SYSTEM, Icons.Rounded.Memory, "System"),
        Triple(HanniTab.NETWORK, Icons.Rounded.Wifi, "Network"),
        Triple(HanniTab.SETTINGS, Icons.Rounded.Settings, "Settings"),
    )
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 15.dp, vertical = 8.dp)
            .navigationBarsPadding(),
        shape = RoundedCornerShape(27.dp),
        color = Color(0xE51D2230),
        border = BorderStroke(1.dp, Color.White.copy(alpha = 0.13f)),
        shadowElevation = 12.dp,
    ) {
        Row(Modifier.padding(6.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            items.forEachIndexed { index, item ->
                val active = selectedIndex == index
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(21.dp))
                        .background(if (active) Color.White.copy(alpha = 0.12f) else Color.Transparent)
                        .clickable { onSelect(index) }
                        .padding(vertical = 9.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    Icon(item.second, contentDescription = item.third, tint = if (active) HanniCyan else HanniMuted, modifier = Modifier.size(21.dp))
                    Text(item.third, color = if (active) Color.White else HanniMuted, fontSize = 9.sp, fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal, maxLines = 1)
                }
            }
        }
    }
}

private fun profileName(raw: String): String = when (raw.lowercase()) {
    "balanced" -> "Balance"
    "multitasking" -> "Multitasking"
    "performance" -> "Performance"
    "battery" -> "Battery"
    "unknown" -> "Unknown"
    else -> raw.replaceFirstChar { it.uppercase() }
}

private fun onOff(raw: String): String = if (raw == "1") "ON" else if (raw == "0") "OFF" else "—"
private fun temperature(raw: String?): String = raw?.toIntOrNull()?.let { "%.1f°C".format(it / 10f) } ?: "—"
