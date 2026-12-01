package com.hannibomb.manager.ui

import android.graphics.BitmapFactory
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.geometry.Offset
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.absoluteValue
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

// Sakura Gold Liquid Glass palette: espresso base, antique-gold highlights,
// bronze secondary accents and a restrained sakura-pink detail.
private val HanniBackground = Color(0xFF100D08)
private val HanniSurface = Color(0xFF1D1911)
private val HanniSurfaceRaised = Color(0xFF292318)
private val HanniCyan = Color(0xFFE5C477)
private val HanniViolet = Color(0xFFC89A58)
private val HanniPink = Color(0xFFE2A8B2)
private val HanniMuted = Color(0xFFB7AA91)
private val HanniBorder = Color(0xFFE9D39E).copy(alpha = 0.18f)
private val HanniDarkScheme = darkColorScheme(
    primary = HanniCyan,
    onPrimary = Color(0xFF1B150A),
    secondary = HanniViolet,
    tertiary = HanniPink,
    background = HanniBackground,
    onBackground = Color(0xFFF7F1E5),
    surface = HanniSurface,
    onSurface = Color(0xFFF7F1E5),
    surfaceVariant = HanniSurfaceRaised,
    onSurfaceVariant = HanniMuted,
    outline = HanniBorder,
)

private enum class HanniTab(val label: String) {
    HOME("Home"), GAMING("Gaming"), SYSTEM("System"), NETWORK("Network"), SETTINGS("Settings")
}

private val LocalHanniScrollToTop = compositionLocalOf { 0 }

@Composable
internal fun HanniManagerApp(activity: MainActivity, vm: HanniManagerViewModel = viewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val appContext = LocalContext.current
    val floralBackdrop = remember {
        runCatching {
            appContext.assets.open("appui/hanni-floral-dark.webp").use {
                BitmapFactory.decodeStream(it)?.asImageBitmap()
            }
        }.getOrNull()
    }
    val pagerState = rememberPagerState(initialPage = 0, pageCount = { HanniTab.values().size })
    val stateHolder = rememberSaveableStateHolder()
    val scope = rememberCoroutineScope()
    var scrollToTopSignal by remember { mutableIntStateOf(0) }
    val navCollapsedState = remember { mutableStateOf(false) }
    val navCollapsed by navCollapsedState
    val navScrollConnection = remember {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (abs(available.y) > 3f) navCollapsedState.value = available.y < 0f
                return Offset.Zero
            }
        }
    }
    val lifecycleOwner = LocalLifecycleOwner.current
    val selectedTabIndex = pagerState.currentPage

    LaunchedEffect(Unit) { vm.refresh() }
    DisposableEffect(lifecycleOwner, vm) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) vm.refresh()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    BackHandler(enabled = selectedTabIndex != 0) {
        scope.launch { pagerState.animateScrollToPage(0) }
    }

    MaterialTheme(colorScheme = HanniDarkScheme) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0xFF0B0906), Color(0xFF1B160E), Color(0xFF100D08))
                    )
                )
        ) {
            if (floralBackdrop != null) {
                Image(
                    bitmap = floralBackdrop,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().graphicsLayer { alpha = 0.17f },
                )
            }
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .size(280.dp)
                    .background(
                        Brush.radialGradient(listOf(Color(0x33B18A43), Color.Transparent)),
                        CircleShape
                    )
            )
            Box(
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .size(240.dp)
                    .background(
                        Brush.radialGradient(listOf(Color(0x22A65E72), Color.Transparent)),
                        CircleShape
                    )
            )
            Scaffold(
                containerColor = Color.Transparent,
                topBar = {
                    HanniFloatingTopBar(
                        state = state,
                        collapsed = navCollapsed,
                        onRefresh = vm::refresh,
                    )
                },
                bottomBar = {
                    HanniFloatingNavigation(
                        selectedIndex = selectedTabIndex,
                        collapsed = navCollapsed,
                        onSelect = { index ->
                            if (index == pagerState.currentPage) {
                                scrollToTopSignal += 1
                                navCollapsedState.value = false
                            } else {
                                scope.launch { pagerState.animateScrollToPage(index) }
                            }
                        },
                    )
                },
            ) { innerPadding ->
                Box(
                    Modifier
                        .fillMaxSize()
                        .padding(innerPadding)
                        .nestedScroll(navScrollConnection)
                ) {
                    HorizontalPager(
                        state = pagerState,
                        modifier = Modifier.fillMaxSize(),
                        beyondViewportPageCount = 1,
                        key = { it },
                    ) { page ->
                        val pageOffset = (
                            pagerState.currentPage - page + pagerState.currentPageOffsetFraction
                        ).absoluteValue
                        Box(
                            Modifier
                                .fillMaxSize()
                                .graphicsLayer {
                                    val progress = pageOffset.coerceIn(0f, 1f)
                                    alpha = 1f - progress * 0.20f
                                    scaleX = 1f - progress * 0.018f
                                    scaleY = 1f - progress * 0.018f
                                }
                        ) {
                            stateHolder.SaveableStateProvider(page) {
                                CompositionLocalProvider(
                                    LocalHanniScrollToTop provides
                                        if (page == pagerState.currentPage) scrollToTopSignal else 0
                                ) {
                                    when (HanniTab.values()[page]) {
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
            }
        }
    }
}

@Composable
private fun HomePage(state: HanniManagerUiState, vm: HanniManagerViewModel) {
    val context = LocalContext.current
    val banner = remember {
        runCatching {
            context.assets.open("appui/mascot-banner.webp").use {
                BitmapFactory.decodeStream(it)?.asImageBitmap()
            }
        }.getOrNull()
    }
    PageColumn {
        // Greeting-led hero, warm olive/gold tint and a fine translucent glass rim.
        GlassCard {
            Box(Modifier.fillMaxWidth().height(224.dp).clip(RoundedCornerShape(24.dp))) {
                if (banner != null) {
                    Image(
                        bitmap = banner,
                        contentDescription = "HanniBomb mascot banner",
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize(),
                    )
                } else {
                    Box(
                        Modifier.fillMaxSize().background(
                            Brush.linearGradient(
                                listOf(Color(0xFF5B4929), Color(0xFF8B7040), Color(0xFF251E12))
                            )
                        )
                    )
                }
                Box(
                    Modifier.fillMaxSize().background(
                        Brush.horizontalGradient(
                            listOf(Color(0xE518140B), Color(0x553A2D17), Color(0xC916120A))
                        )
                    )
                )
                Box(
                    Modifier.fillMaxSize().background(
                        Brush.verticalGradient(
                            listOf(Color(0x20F1D99A), Color.Transparent, Color(0xAA100C07))
                        )
                    )
                )
                Column(
                    Modifier.align(Alignment.CenterStart).padding(horizontal = 19.dp, vertical = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(7.dp),
                ) {
                    Text(
                        "HANNI PERFORMANCE SPECIALIST",
                        color = Color(0xFFF0D58F),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = 1.45.sp,
                    )
                    Spacer(Modifier.height(3.dp))
                    Text(
                        "Hai, aku Hanni!",
                        color = Color(0xFFFFF7E9),
                        fontSize = 27.sp,
                        lineHeight = 32.sp,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        "Aku temani gamingmu tetap smooth dan aman.",
                        color = Color.White.copy(alpha = 0.88f),
                        fontSize = 11.sp,
                        lineHeight = 16.sp,
                    )
                    Surface(
                        shape = CircleShape,
                        color = Color(0x55251D10),
                        border = BorderStroke(1.dp, Color(0x66F0D58F)),
                    ) {
                        Text(
                            "ADAPTIVE PERFORMANCE  ·  SAFETY FIRST",
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                            color = Color(0xFFF2DDAA),
                            fontSize = 8.sp,
                            fontWeight = FontWeight.Bold,
                            letterSpacing = 0.45.sp,
                        )
                    }
                }
                Surface(
                    modifier = Modifier.align(Alignment.TopEnd).padding(12.dp),
                    shape = CircleShape,
                    color = Color(0xB5262013),
                    border = BorderStroke(1.dp, HanniBorder),
                ) {
                    Text(
                        "v1.2.3",
                        modifier = Modifier.padding(horizontal = 11.dp, vertical = 6.dp),
                        color = Color(0xFFFFF4D9),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }
        }
        FeedbackCard(state)

        SectionHeading("Hanni Performance Specialist", "Ringkasan perangkat dan kendali utama")
        GlassCard {
            Text(
                "Performa adaptif, kontrol yang aman",
                color = Color.White,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                "HanniBomb menyesuaikan profil berdasarkan aktivitas. Status yang belum tersedia tetap ditampilkan sebagai belum terbaca, bukan dianggap aktif.",
                color = HanniMuted,
                fontSize = 11.sp,
                lineHeight = 17.sp,
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SummaryTile(
                "PROFILE",
                profileName(state.value("SELECTED_PROFILE", state.value("PROFILE", "unknown"))),
                Icons.Rounded.Speed,
                Modifier.weight(1f),
            )
            SummaryTile(
                "SOC TEMP",
                temperature(state.fields["THERMAL_SOC_TENTHS"]),
                Icons.Rounded.Thermostat,
                Modifier.weight(1f),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SummaryTile(
                "GAME AUTO",
                if (state.enabled("ENABLE_GAME_AUTO_PROFILE")) "Active" else "Off",
                Icons.Rounded.SportsEsports,
                Modifier.weight(1f),
            )
            SummaryTile(
                "BATTERY",
                state.value("BATTERY_LEVEL", "—") + if (state.fields.containsKey("BATTERY_LEVEL")) "%" else "",
                Icons.Rounded.BatteryChargingFull,
                Modifier.weight(1f),
            )
        }

        SectionHeading("Hanni Boost Profile", "Pilih profil sesuai aktivitas harian")
        ProfileSelector(state, vm)

        SectionHeading("Gaming Performance", "Game Auto dan workload adaptif")
        NativeToggleCard(
            title = "Game Auto",
            description = "Alihkan profil saat sesi game terdeteksi dan pulihkan profil setelah sesi selesai.",
            checked = state.enabled("ENABLE_GAME_AUTO_PROFILE"),
            enabled = !state.busy,
            onCheckedChange = vm::setGameAuto,
        )
        NativeToggleCard(
            title = "Adaptive Workload",
            description = "Sesuaikan workload berdasarkan kondisi perangkat dan beban aplikasi.",
            checked = state.enabled("AI_ADAPTIVE"),
            enabled = !state.busy,
            onCheckedChange = vm::setAdaptive,
        )
        NativeToggleCard(
            title = "Adaptive GPU",
            description = "Kontrol GPU adaptif mengikuti kapabilitas perangkat dan jalur recovery module.",
            checked = state.enabled("ENABLE_GPU_ADAPTIVE"),
            enabled = !state.busy,
            onCheckedChange = vm::setGpuAdaptive,
        )
        GlassCard {
            Text("Hanni AI Advisor", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            Text("State: ${state.value("CORE_AI_STATE", "advisory / unavailable")}", color = HanniCyan, fontSize = 12.sp)
            Text(
                "Workload: ${state.value("CORE_AI_WORKLOAD", "—")}  ·  Risk: ${state.value("CORE_AI_RISK_SCORE", "—")}",
                color = HanniMuted,
                fontSize = 11.sp,
            )
            Text(
                "Recommended: ${profileName(state.value("CORE_RECOMMENDED_PROFILE", "—"))}  ·  Confidence: ${state.value("CORE_AI_CONFIDENCE", "—")}",
                color = HanniMuted,
                fontSize = 11.sp,
            )
            Text(
                state.value("CORE_DECISION_REASON", "Advisor membaca snapshot aman terakhir dari module."),
                color = HanniMuted,
                fontSize = 11.sp,
                lineHeight = 16.sp,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis,
            )
        }

        SectionHeading("Hanni Memory Intelligence", "Kontrol eksplisit dengan pemulihan konfigurasi")
        GlassCard {
            Text("Memory Controller", color = Color.White, fontWeight = FontWeight.SemiBold)
            Text(
                "Memory profile · ${state.value("MEMORY_PROFILE", "check status")}",
                color = HanniMuted,
                fontSize = 11.sp,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(
                    onClick = { vm.setMemoryController(true) },
                    enabled = !state.busy,
                    modifier = Modifier.weight(1f),
                ) { Text("Enable") }
                OutlinedButton(
                    onClick = { vm.setMemoryController(false) },
                    enabled = !state.busy,
                    modifier = Modifier.weight(1f),
                ) { Text("Restore") }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(
                    onClick = { vm.setMemoryWhitelist(true) },
                    enabled = !state.busy,
                    modifier = Modifier.weight(1f),
                ) { Text("Whitelist ON") }
                OutlinedButton(
                    onClick = { vm.setMemoryWhitelist(false) },
                    enabled = !state.busy,
                    modifier = Modifier.weight(1f),
                ) { Text("Whitelist OFF") }
            }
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
            DiagnosticButton("Memory Controller status", Icons.Rounded.Memory, !state.busy) {
                vm.diagnostic(listOf("memory-controller", "status"), "HanniMemory status")
            }
        }

        SectionHeading("Display & HanniTouch", "Read-only sampai kapabilitas driver tervalidasi")
        GlassCard {
            Text("Display intelligence", color = Color.White, fontWeight = FontWeight.SemiBold)
            Text(
                "Preset warna, frame pacing, dan HanniTouch ditampilkan melalui status module. Tidak ada pemaksaan refresh rate atau tuning driver yang belum tervalidasi.",
                color = HanniMuted,
                fontSize = 11.sp,
                lineHeight = 16.sp,
            )
            DiagnosticButton("Color enhancer status", Icons.Rounded.MonitorHeart, !state.busy) {
                vm.diagnostic(listOf("color", "status"), "Color enhancer status")
            }
            DiagnosticButton("Frame pacing status", Icons.Rounded.Speed, !state.busy) {
                vm.diagnostic(listOf("frame-pacing", "status"), "Frame pacing status")
            }
            DiagnosticButton("HanniTouch status", Icons.Rounded.Memory, !state.busy) {
                vm.diagnostic(listOf("touch-power", "status"), "HanniTouch status")
            }
        }

        SectionHeading("Network Intelligence", "Automatic tuning · no manual TCP selector")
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
        GlassCard {
            DiagnosticButton("DNS status", Icons.Rounded.Wifi, !state.busy) {
                vm.diagnostic(listOf("dns-status"), "DNS status")
            }
            DiagnosticButton("TCP status", Icons.Rounded.Speed, !state.busy) {
                vm.diagnostic(listOf("tcp-status"), "TCP status")
            }
        }

        SectionHeading("Safety & Recovery", "Proteksi konflik dan kontrol pemulihan")
        GlassCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Security, contentDescription = null, tint = HanniCyan, modifier = Modifier.size(27.dp))
                Spacer(Modifier.width(11.dp))
                Column(Modifier.weight(1f)) {
                    Text("Hanni Safety Guard", color = Color.White, fontWeight = FontWeight.SemiBold)
                    Text(
                        "Ownership tuning tetap pada watcher module. Kontrol yang belum tervalidasi tidak dipaksakan.",
                        color = HanniMuted,
                        fontSize = 11.sp,
                        lineHeight = 16.sp,
                    )
                }
            }
            Text(
                "Conflict Protection · ${if (state.enabled("ENABLE_CONFLICT_PROTECTION")) "ON" else "OFF"}    Boot Guard · ${if (state.enabled("ENABLE_BOOT_GUARD")) "ON" else "OFF"}",
                color = HanniCyan,
                fontSize = 11.sp,
            )
        }

        GlassCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Text("Module connection", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                    Text(
                        state.value("MODULE_API", "KernelSU RootBridge · API 211"),
                        color = HanniMuted,
                        fontSize = 12.sp,
                    )
                    Text(
                        if (state.statusOutput.contains("ERROR=")) "RootBridge perlu diperiksa"
                        else if (state.statusOutput.isBlank()) "Menunggu status perangkat"
                        else "Status perangkat berhasil dibaca",
                        color = if (state.statusOutput.contains("ERROR=")) HanniPink else HanniCyan,
                        fontSize = 11.sp,
                    )
                }
                if (state.refreshing) {
                    CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.dp, color = HanniCyan)
                } else {
                    Icon(Icons.Rounded.Security, contentDescription = null, tint = HanniCyan, modifier = Modifier.size(28.dp))
                }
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
    val scrollState = rememberScrollState()
    val scrollToTopRequest = LocalHanniScrollToTop.current
    LaunchedEffect(scrollToTopRequest) {
        if (scrollToTopRequest > 0) scrollState.animateScrollTo(0)
    }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(scrollState)
            .padding(horizontal = 16.dp)
            .padding(top = 10.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(15.dp),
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
            color = Color(0xE52C2418),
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
        shape = RoundedCornerShape(24.dp),
        color = Color(0xD91C180F),
        border = BorderStroke(1.dp, HanniBorder),
        shadowElevation = 2.dp,
    ) {
        Column(
            modifier = Modifier
                .background(
                    Brush.verticalGradient(
                        listOf(
                            Color(0x26E8D09A),
                            Color(0x0DD1AB68),
                            Color.Transparent
                        )
                    )
                )
                .padding(15.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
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
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        profiles.chunked(2).forEach { pair ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                pair.forEach { (id, label) ->
                    FilterChip(
                        selected = state.value("SELECTED_PROFILE", state.value("PROFILE", "balanced")) == id,
                        onClick = { vm.setProfile(id) },
                        enabled = !state.busy,
                        modifier = Modifier.weight(1f),
                        label = { Text(label, fontSize = 12.sp, maxLines = 1) },
                    )
                }
            }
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
private fun HanniFloatingTopBar(
    state: HanniManagerUiState,
    collapsed: Boolean,
    onRefresh: () -> Unit,
) {
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .windowInsetsPadding(WindowInsets.statusBars)
            .padding(top = 7.dp, bottom = 6.dp)
            .animateContentSize(spring(dampingRatio = 0.88f, stiffness = 480f)),
        shape = RoundedCornerShape(24.dp),
        color = Color(0xD9231D12),
        border = BorderStroke(1.dp, HanniBorder),
        shadowElevation = 7.dp,
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = if (collapsed) 8.dp else 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .size(35.dp)
                    .clip(CircleShape)
                    .background(
                        Brush.linearGradient(listOf(HanniCyan.copy(alpha = 0.30f), HanniPink.copy(alpha = 0.22f)))
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Rounded.Speed, contentDescription = null, tint = HanniCyan, modifier = Modifier.size(20.dp))
            }
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                Text("HanniBomb", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                AnimatedVisibility(
                    visible = !collapsed,
                    enter = fadeIn() + expandVertically(),
                    exit = fadeOut() + shrinkVertically(),
                ) {
                    Text("Gaming Performance Specialist", color = HanniMuted, fontSize = 10.sp)
                }
            }
            StatusTag(
                label = when {
                    state.statusOutput.contains("ERROR=") -> "OFFLINE"
                    state.refreshing || state.statusOutput.isBlank() -> "SYNC"
                    else -> "API 211"
                },
                active = !state.statusOutput.contains("ERROR=") && state.statusOutput.isNotBlank(),
            )
            Spacer(Modifier.width(8.dp))
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(enabled = !state.refreshing, onClick = onRefresh),
                contentAlignment = Alignment.Center,
            ) {
                if (state.refreshing) {
                    CircularProgressIndicator(modifier = Modifier.size(17.dp), strokeWidth = 2.dp, color = HanniCyan)
                } else {
                    Icon(Icons.Rounded.Refresh, contentDescription = "Refresh status", tint = HanniCyan, modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

@Composable
private fun HanniFloatingNavigation(
    selectedIndex: Int,
    collapsed: Boolean,
    onSelect: (Int) -> Unit,
) {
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
            .padding(horizontal = 16.dp, vertical = 6.dp)
            .navigationBarsPadding()
            .animateContentSize(spring(dampingRatio = 0.86f, stiffness = 520f)),
        shape = RoundedCornerShape(30.dp),
        color = Color(0xE020190F),
        border = BorderStroke(1.dp, HanniBorder),
        shadowElevation = 9.dp,
    ) {
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxWidth()
                .height(if (collapsed) 54.dp else 66.dp)
                .padding(5.dp)
        ) {
            val tabWidth = maxWidth / items.size.toFloat()
            val indicatorOffset by animateDpAsState(
                targetValue = tabWidth * selectedIndex.toFloat(),
                animationSpec = spring(dampingRatio = 0.78f, stiffness = 470f),
                label = "Hanni tab indicator",
            )
            Box(
                modifier = Modifier
                    .offset(x = indicatorOffset)
                    .width(tabWidth)
                    .fillMaxHeight()
                    .padding(2.dp)
                    .clip(RoundedCornerShape(23.dp))
                    .background(
                        Brush.verticalGradient(
                            listOf(Color(0x38E8D098), HanniCyan.copy(alpha = 0.10f))
                        )
                    )
            )
            Row(Modifier.fillMaxSize()) {
                items.forEachIndexed { index, item ->
                    val active = selectedIndex == index
                    val scale by animateFloatAsState(
                        targetValue = if (active) 1.035f else 0.96f,
                        animationSpec = spring(dampingRatio = 0.76f, stiffness = 520f),
                        label = "Hanni tab scale",
                    )
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(23.dp))
                            .clickable { onSelect(index) }
                            .graphicsLayer { scaleX = scale; scaleY = scale },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        Icon(
                            item.second,
                            contentDescription = item.third,
                            tint = if (active) HanniCyan else HanniMuted,
                            modifier = Modifier.size(if (collapsed) 20.dp else 21.dp),
                        )
                        AnimatedVisibility(
                            visible = !collapsed || active,
                            enter = fadeIn() + expandVertically(),
                            exit = fadeOut() + shrinkVertically(),
                        ) {
                            Text(
                                item.third,
                                color = if (active) Color.White else HanniMuted,
                                fontSize = 9.sp,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                                maxLines = 1,
                            )
                        }
                    }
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
