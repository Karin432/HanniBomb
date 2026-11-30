//! HanniCoreX Next -- compatible, event-driven, read-only Android core.
//!
//! Compatibility contract:
//!   --version
//!   --mode shadow --state-dir PATH
//!   --request PING|STATUS|SHUTDOWN --state-dir PATH
//!   --event NAME --value VALUE --state-dir PATH
//!
//! All adaptation is advisory. This process never writes Android properties,
//! CPU governors, frequencies, thermal nodes, charging nodes, or kernel knobs.

#![forbid(unsafe_code)]

mod ai;

use ai::{AiExpert, Decision, Observation};
use std::collections::BTreeMap;
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::fs::{FileTypeExt, MetadataExt, PermissionsExt};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const VERSION: &str = "hanni-core/0.5.0-next";
const SOCKET_NAME: &str = "core.sock";
const MAX_REQUEST_BYTES: usize = 4096;
const MAX_EVENT_VALUE: usize = 200;
const MAX_SOCKET_PATH: usize = 100;

#[derive(Clone, Debug)]
struct RuntimeState {
    event_count: u64,
    last_event: String,
    last_event_value: String,
    last_event_unix: i64,
    active_game: String,
    active_game_unix: i64,
    thermal_guard: String,
    thermal_guard_unix: i64,
    network_state: String,
    selected_profile: String,
    boot_ready: bool,
}

impl Default for RuntimeState {
    fn default() -> Self {
        Self {
            event_count: 0,
            last_event: "none".to_string(),
            last_event_value: "none".to_string(),
            last_event_unix: 0,
            active_game: "none".to_string(),
            active_game_unix: 0,
            thermal_guard: "normal".to_string(),
            thermal_guard_unix: 0,
            network_state: "unknown".to_string(),
            selected_profile: "balanced".to_string(),
            boot_ready: false,
        }
    }
}

struct CoreRuntime {
    state_dir: PathBuf,
    state: RuntimeState,
    ai: AiExpert,
    boot_id: String,
    started_unix: i64,
}

struct SocketCleanup {
    path: PathBuf,
    device: u64,
    inode: u64,
}

impl SocketCleanup {
    fn new(path: &Path) -> Result<Self, String> {
        let metadata = fs::symlink_metadata(path)
            .map_err(|e| format!("cannot identify bound core.sock: {e}"))?;
        if !metadata.file_type().is_socket() {
            return Err("bound core.sock is not a Unix socket".to_string());
        }
        Ok(Self {
            path: path.to_path_buf(),
            device: metadata.dev(),
            inode: metadata.ino(),
        })
    }
}

impl Drop for SocketCleanup {
    fn drop(&mut self) {
        // Never unlink a replacement pathname created by another process.
        if let Ok(metadata) = fs::symlink_metadata(&self.path) {
            if metadata.file_type().is_socket()
                && metadata.dev() == self.device
                && metadata.ino() == self.inode
            {
                let _ = fs::remove_file(&self.path);
            }
        }
    }
}

fn main() {
    if let Err(error) = run() {
        eprintln!("HanniCoreX Next: {error}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), String> {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() || args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_help();
        return Ok(());
    }
    if args.len() == 1 && args[0] == "--version" {
        println!("{VERSION}");
        return Ok(());
    }

    let options = parse_args(&args)?;
    let state_dir = options
        .get("state-dir")
        .map(PathBuf::from)
        .ok_or_else(|| "--state-dir is required".to_string())?;

    match options.get("command").map(String::as_str) {
        Some("mode") => {
            let mode = options.get("mode").map(String::as_str).unwrap_or("");
            if mode != "shadow" {
                return Err(
                    "unsupported mode: only read-only shadow mode is enabled in this build"
                        .to_string(),
                );
            }
            serve(&state_dir)
        }
        Some("request") => {
            let request = options.get("request").map(String::as_str).unwrap_or("");
            client_request(&state_dir, request)
        }
        Some("event") => {
            let event = options.get("event").map(String::as_str).unwrap_or("");
            let value = options.get("value").map(String::as_str).unwrap_or("");
            client_event(&state_dir, event, value)
        }
        _ => Err("unsupported command; use --help".to_string()),
    }
}

fn parse_args(args: &[String]) -> Result<BTreeMap<String, String>, String> {
    let mut options = BTreeMap::new();
    let mut index = 0;
    while index < args.len() {
        let flag = args[index].as_str();
        let key = match flag {
            "--mode" => "mode",
            "--request" => "request",
            "--event" => "event",
            "--value" => "value",
            "--state-dir" => "state-dir",
            other => return Err(format!("unknown argument: {other}")),
        };
        index += 1;
        let value = args
            .get(index)
            .ok_or_else(|| format!("missing value for {flag}"))?
            .clone();
        if (value.is_empty() && key != "value") || value.len() > 1024 {
            return Err(format!("invalid value for {flag}"));
        }
        if options.contains_key(key) {
            return Err(format!("duplicate argument: {flag}"));
        }
        options.insert(key.to_string(), value);
        index += 1;
    }

    let command_count = ["mode", "request", "event"]
        .iter()
        .filter(|k| options.contains_key(**k))
        .count();
    if command_count != 1 {
        return Err("exactly one of --mode, --request, or --event is required".to_string());
    }
    if options.contains_key("mode") {
        if options.len() != 2 || !options.contains_key("state-dir") {
            return Err("--mode accepts only --mode and --state-dir".to_string());
        }
        options.insert("command".to_string(), "mode".to_string());
    }
    if options.contains_key("request") {
        if options.len() != 2 || !options.contains_key("state-dir") {
            return Err("--request accepts only --request and --state-dir".to_string());
        }
        options.insert("command".to_string(), "request".to_string());
    }
    if options.contains_key("event") {
        if !options.contains_key("state-dir")
            || options.len() > 4
            || options
                .keys()
                .any(|k| !["event", "value", "state-dir"].contains(&k.as_str()))
        {
            return Err(
                "--event accepts only --event, optional --value, and --state-dir".to_string(),
            );
        }
        options
            .entry("value".to_string())
            .or_insert_with(String::new);
        options.insert("command".to_string(), "event".to_string());
    }
    Ok(options)
}

fn print_help() {
    println!("HanniCoreX Next {VERSION}\n\nUSAGE:\n  hanni-core-next --version\n  hanni-core-next --mode shadow --state-dir PATH\n  hanni-core-next --request PING|STATUS|SHUTDOWN --state-dir PATH\n  hanni-core-next --event NAME --value VALUE --state-dir PATH\n\nCoreNext is read-only and advisory. Shell Engine remains authoritative.");
}

fn serve(state_dir: &Path) -> Result<(), String> {
    prepare_state_dir(state_dir)?;
    let socket_path = state_dir.join(SOCKET_NAME);
    let socket_text = socket_path.to_string_lossy();
    if socket_text.len() >= MAX_SOCKET_PATH {
        return Err(format!("socket path is too long ({})", socket_text.len()));
    }
    prepare_socket_path(&socket_path)?;
    let listener =
        UnixListener::bind(&socket_path).map_err(|e| format!("cannot bind core.sock: {e}"))?;
    // Arm inode-aware cleanup immediately after bind, including chmod failures.
    let _socket_cleanup = SocketCleanup::new(&socket_path)?;
    fs::set_permissions(&socket_path, fs::Permissions::from_mode(0o600))
        .map_err(|e| format!("cannot secure core.sock: {e}"))?;

    let mut runtime = CoreRuntime::load(state_dir);
    runtime
        .refresh_and_persist(true)
        .map_err(|e| format!("initial telemetry failed: {e}"))?;
    eprintln!("{VERSION} started in read-only shadow mode");

    for incoming in listener.incoming() {
        match incoming {
            Ok(stream) => {
                let stop = runtime
                    .handle_stream(stream)
                    .map_err(|e| format!("IPC request failed: {e}"))?;
                if stop {
                    break;
                }
            }
            Err(error) => {
                eprintln!("IPC accept warning: {error}");
                thread::sleep(Duration::from_millis(100));
            }
        }
    }
    Ok(())
}

fn prepare_state_dir(path: &Path) -> Result<(), String> {
    fs::create_dir_all(path).map_err(|e| format!("cannot create state directory: {e}"))?;
    let metadata =
        fs::symlink_metadata(path).map_err(|e| format!("cannot inspect state directory: {e}"))?;
    if metadata.file_type().is_symlink() || !metadata.is_dir() {
        return Err("state directory must be a real directory, not a symlink".to_string());
    }
    fs::set_permissions(path, fs::Permissions::from_mode(0o700))
        .map_err(|e| format!("cannot secure state directory: {e}"))?;
    Ok(())
}

fn prepare_socket_path(path: &Path) -> Result<(), String> {
    match fs::symlink_metadata(path) {
        Ok(metadata) => {
            if !metadata.file_type().is_socket() {
                return Err(
                    "core.sock exists but is not a Unix socket; refusing to remove it".to_string(),
                );
            }
            let observed_device = metadata.dev();
            let observed_inode = metadata.ino();
            match UnixStream::connect(path) {
                Ok(_) => Err("another Hanni Core instance is already accepting connections".to_string()),
                Err(error) if error.kind() == std::io::ErrorKind::ConnectionRefused => {
                    // Only ECONNREFUSED is a stale-socket candidate. Revalidate the
                    // same pathname inode before unlink; all other errors fail closed.
                    let current = fs::symlink_metadata(path)
                        .map_err(|e| format!("cannot re-inspect core.sock before stale cleanup: {e}"))?;
                    if !current.file_type().is_socket()
                        || current.dev() != observed_device
                        || current.ino() != observed_inode
                    {
                        return Err("core.sock changed during stale recovery; refusing to unlink replacement".to_string());
                    }
                    fs::remove_file(path).map_err(|e| format!("cannot remove confirmed stale socket: {e}"))?;
                    Ok(())
                }
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                    match fs::symlink_metadata(path) {
                        Err(after) if after.kind() == std::io::ErrorKind::NotFound => Ok(()),
                        Ok(_) => Err("core.sock still exists after a NotFound connect result; refusing to unlink it".to_string()),
                        Err(after) => Err(format!("cannot re-inspect core.sock after NotFound: {after}")),
                    }
                }
                Err(error) => Err(format!("cannot safely probe existing core.sock ({error}); refusing to remove it")),
            }
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(format!("cannot inspect core.sock: {error}")),
    }
}

impl CoreRuntime {
    fn load(state_dir: &Path) -> Self {
        let event_path = state_dir.join("event.state");
        let saved = read_kv(&event_path);
        let now = now_unix();
        let boot_id = read_trimmed(Path::new("/proc/sys/kernel/random/boot_id"))
            .unwrap_or_else(|| "unknown".to_string());
        let saved_boot = saved.get("BOOT_ID").cloned().unwrap_or_default();
        // An unavailable boot-id source must never make stale state appear current.
        let same_boot = same_boot_id(&saved_boot, &boot_id);
        let active_game = if same_boot {
            saved
                .get("ACTIVE_GAME")
                .cloned()
                .unwrap_or_else(|| "none".to_string())
        } else {
            "none".to_string()
        };
        let active_game_unix = if same_boot {
            parse_i64(saved.get("ACTIVE_GAME_UNIX"))
        } else {
            now
        };
        let state = RuntimeState {
            event_count: parse_u64(saved.get("EVENT_COUNT")),
            last_event: saved
                .get("LAST_EVENT")
                .cloned()
                .unwrap_or_else(|| "none".to_string()),
            last_event_value: saved
                .get("LAST_VALUE")
                .cloned()
                .unwrap_or_else(|| "none".to_string()),
            last_event_unix: parse_i64(saved.get("LAST_EVENT_UNIX")),
            active_game,
            active_game_unix,
            thermal_guard: if same_boot {
                saved
                    .get("THERMAL_GUARD")
                    .cloned()
                    .unwrap_or_else(|| "normal".to_string())
            } else {
                "normal".to_string()
            },
            thermal_guard_unix: if same_boot {
                parse_i64(saved.get("THERMAL_GUARD_UNIX"))
            } else {
                now
            },
            network_state: if same_boot {
                saved
                    .get("NETWORK_STATE")
                    .cloned()
                    .unwrap_or_else(|| "unknown".to_string())
            } else {
                "unknown".to_string()
            },
            selected_profile: if same_boot {
                saved
                    .get("SELECTED_PROFILE")
                    .cloned()
                    .unwrap_or_else(|| "balanced".to_string())
            } else {
                "balanced".to_string()
            },
            boot_ready: same_boot && saved.get("BOOT_READY").map(|v| v == "1").unwrap_or(false),
        };
        let ai = AiExpert::load(&state_dir.join("ai-next.learning"), &boot_id);
        Self {
            state_dir: state_dir.to_path_buf(),
            state,
            ai,
            boot_id,
            started_unix: now,
        }
    }

    fn handle_stream(&mut self, mut stream: UnixStream) -> std::io::Result<bool> {
        let _ = stream.set_read_timeout(Some(Duration::from_secs(3)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(3)));
        let mut cloned = stream.try_clone()?;
        let mut reader = BufReader::new(&mut cloned);
        let mut request = String::new();
        let bytes = reader
            .take(MAX_REQUEST_BYTES as u64)
            .read_line(&mut request)?;
        if bytes == 0 {
            stream.write_all(b"ERROR empty_request\n")?;
            return Ok(false);
        }
        let request = request.trim_end_matches(|ch| ch == '\r' || ch == '\n');
        if request == "PING" {
            stream.write_all(format!("PONG {VERSION}\n").as_bytes())?;
            return Ok(false);
        }
        if request == "STATUS" {
            stream.write_all(format!("STATUS OK {VERSION}\n").as_bytes())?;
            return Ok(false);
        }
        if request == "SHUTDOWN" {
            stream.write_all(b"SHUTDOWN OK\n")?;
            return Ok(true);
        }
        if let Some(payload) = request.strip_prefix("EVENT\t") {
            let mut parts = payload.splitn(2, '\t');
            let event = parts.next().unwrap_or("");
            let value = parts.next().unwrap_or("");
            match self.apply_event(event, value) {
                Ok(()) => stream.write_all(b"EVENT OK\n")?,
                Err(error) => {
                    stream.write_all(format!("ERROR {}\n", clean_field(&error)).as_bytes())?
                }
            }
            return Ok(false);
        }
        stream.write_all(b"ERROR unsupported_command\n")?;
        Ok(false)
    }

    fn apply_event(&mut self, event: &str, value: &str) -> Result<(), String> {
        if !valid_event_name(event) {
            return Err("invalid event name".to_string());
        }
        if value.len() > MAX_EVENT_VALUE
            || value
                .chars()
                .any(|ch| matches!(ch, '\n' | '\r' | '\t' | '\0'))
        {
            return Err("invalid event value".to_string());
        }
        let now = now_unix();
        match event {
            "GAME_START" => {
                if !valid_package_or_token(value) {
                    return Err("invalid game package".to_string());
                }
                self.state.active_game = value.to_string();
                self.state.active_game_unix = now;
            }
            "GAME_END" => {
                if value.is_empty() || self.state.active_game == value {
                    self.state.active_game = "none".to_string();
                    self.state.active_game_unix = now;
                }
            }
            "THERMAL_GUARD" => {
                match value {
                    "hot" => self.state.thermal_guard = "hot".to_string(),
                    "normal" => self.state.thermal_guard = "normal".to_string(),
                    _ => return Err("invalid thermal guard state".to_string()),
                }
                self.state.thermal_guard_unix = now;
            }
            "NETWORK_CHANGE" => self.state.network_state = clean_field(value),
            "PROFILE_CHANGE" => match value {
                "balanced" | "performance" | "battery" => {
                    self.state.selected_profile = value.to_string()
                }
                _ => return Err("invalid profile".to_string()),
            },
            "BOOT_READY" => self.state.boot_ready = value == "ready" || value == "1",
            "SAMPLE" => {}
            _ => return Err("invalid event".to_string()),
        }
        self.state.event_count = self.state.event_count.saturating_add(1);
        self.state.last_event = event.to_string();
        self.state.last_event_value = clean_field(value);
        self.state.last_event_unix = now;
        self.refresh_and_persist(event == "SAMPLE")
            .map_err(|error| format!("state persistence failed: {error}"))
    }

    fn refresh_and_persist(&mut self, sample_tick: bool) -> std::io::Result<()> {
        // Fast-path transition events: GAME_START/GAME_END/PROFILE_CHANGE only
        // update the durable event journal. Do not scan thermal zones, read PSI,
        // or fsync the learning/policy snapshots for every lifecycle event.
        self.write_event_state()?;
        if !sample_tick {
            return Ok(());
        }

        let observation = collect_observation(&self.state, true);
        let decision = self.ai.observe(&observation);
        self.ai.save(&self.state_dir.join("ai-next.learning"))?;
        self.write_policy_state(&observation, &decision)?;
        self.write_telemetry(&observation, &decision)
    }

    fn write_event_state(&self) -> std::io::Result<()> {
        let content = format!(
            "EVENT_COUNT={}\nLAST_EVENT={}\nLAST_VALUE={}\nLAST_EVENT_UNIX={}\nACTIVE_GAME={}\nACTIVE_GAME_UNIX={}\nTHERMAL_GUARD={}\nTHERMAL_GUARD_UNIX={}\nBOOT_ID={}\nNETWORK_STATE={}\nBOOT_READY={}\nSELECTED_PROFILE={}\n",
            self.state.event_count, clean_field(&self.state.last_event), clean_field(&self.state.last_event_value),
            self.state.last_event_unix, clean_field(&self.state.active_game), self.state.active_game_unix,
            self.state.thermal_guard, self.state.thermal_guard_unix, clean_field(&self.boot_id),
            clean_field(&self.state.network_state), if self.state.boot_ready { 1 } else { 0 }, self.state.selected_profile,
        );
        atomic_write(&self.state_dir.join("event.state"), content.as_bytes())
    }

    fn write_policy_state(
        &self,
        observation: &Observation,
        decision: &Decision,
    ) -> std::io::Result<()> {
        let battery_low = observation
            .battery_percent
            .map(|v| v < 20.0)
            .unwrap_or(true);
        let battery_heat = observation
            .battery_temp_c
            .map(|v| v >= 45.0)
            .unwrap_or(true);
        let cpu_heat = observation.cpu_temp_c.map(|v| v >= 75.0).unwrap_or(false);
        let soc_heat = observation.soc_temp_c.map(|v| v >= 75.0).unwrap_or(false);
        let content = format!(
            "BATTERY_LOW={}\nBATTERY_HEAT={}\nCPU_HEAT={}\nSOC_HEAT={}\nAI_RISK_SCORE={}\nAI_SAFETY_VETO={}\nAI_SAFETY_VETO_REASON={}\nAI_CONFIDENCE={}\nAI_WORKLOAD={}\n",
            bool_num(battery_low), bool_num(battery_heat), bool_num(cpu_heat), bool_num(soc_heat),
            decision.risk_score, bool_num(decision.safety_veto != "none"), clean_field(&decision.safety_veto),
            decision.confidence, decision.workload,
        );
        atomic_write(&self.state_dir.join("policy.state"), content.as_bytes())
    }

    fn write_telemetry(
        &self,
        observation: &Observation,
        decision: &Decision,
    ) -> std::io::Result<()> {
        let now = now_unix();
        // All sensor values below come from the single collection pass. Re-reading
        // /proc and /sys while serializing telemetry used to double the I/O cost.
        let mem_total = observation.mem_total_kb.unwrap_or(0);
        let mem_available = observation.mem_available_kb.unwrap_or(0);
        let uid = fs::metadata(&self.state_dir).map(|m| m.uid()).unwrap_or(0);
        let fields = vec![
            ("CORE_VERSION", VERSION.to_string()),
            ("CORE_RUNTIME", "event_driven_cached_snapshot".to_string()),
            ("CORE_MODE", "shadow".to_string()),
            ("CORE_STATUS", "running".to_string()),
            (
                "CORE_REFRESH_POLICY",
                "sample_only_transition_events_are_io_light".to_string(),
            ),
            ("CORE_PID", std::process::id().to_string()),
            ("CORE_UID", uid.to_string()),
            ("CORE_HEARTBEAT_UNIX", now.to_string()),
            (
                "CORE_UPTIME_SEC",
                now.saturating_sub(self.started_unix).max(0).to_string(),
            ),
            ("CPU_USAGE_PERCENT", "unknown".to_string()),
            ("MEM_TOTAL_KB", mem_total.to_string()),
            ("MEM_AVAILABLE_KB", mem_available.to_string()),
            (
                "BATTERY_LEVEL",
                observation
                    .battery_level
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            (
                "BATTERY_TEMP_TENTHS",
                observation
                    .battery_temp_tenths
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            (
                "THERMAL_CPU_TENTHS",
                observation
                    .cpu_temp_tenths
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            (
                "THERMAL_SOC_TENTHS",
                observation
                    .soc_temp_tenths
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            ("THERMAL_CPU_SENSOR", observation.cpu_sensor_name.clone()),
            ("THERMAL_SOC_SENSOR", observation.soc_sensor_name.clone()),
            (
                "THERMAL_CPU_SENSOR_COUNT",
                observation.cpu_sensor_count.to_string(),
            ),
            (
                "THERMAL_SOC_SENSOR_COUNT",
                observation.soc_sensor_count.to_string(),
            ),
            (
                "LOAD_AVG",
                observation
                    .load_per_cpu
                    .map(|v| format!("{:.2}", v))
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            ("ANDROID_UPTIME", observation.uptime_seconds.clone()),
            ("CORE_EVENT_COUNT", self.state.event_count.to_string()),
            ("CORE_LAST_EVENT", self.state.last_event.clone()),
            ("CORE_LAST_EVENT_VALUE", self.state.last_event_value.clone()),
            (
                "CORE_LAST_EVENT_UNIX",
                self.state.last_event_unix.to_string(),
            ),
            (
                "CORE_GAME_ACTIVE",
                if self.state.active_game == "none" {
                    "0".to_string()
                } else {
                    "1".to_string()
                },
            ),
            ("CORE_NETWORK_STATE", self.state.network_state.clone()),
            (
                "CORE_BOOT_READY",
                bool_num(self.state.boot_ready).to_string(),
            ),
            (
                "CORE_GUARD_ACTIVE",
                bool_num(decision.safety_veto != "none").to_string(),
            ),
            (
                "CORE_POLICY_ENGINE",
                "hanni_ai_multisignal_expert_v3".to_string(),
            ),
            ("CORE_AI_STATE", decision.state.clone()),
            ("CORE_AI_READINESS", decision.readiness.clone()),
            (
                "CORE_AI_RECOVERY_SAFE_SAMPLES",
                decision.recovery_safe_samples.to_string(),
            ),
            ("CORE_AI_LEARNING", ai::LEARNING_NAME.to_string()),
            ("CORE_AI_OBSERVATIONS", decision.observations.to_string()),
            (
                "CORE_AI_VALID_OBSERVATIONS",
                decision.valid_observations.to_string(),
            ),
            (
                "CORE_AI_DATA_COVERAGE_PERCENT",
                decision.coverage_percent.to_string(),
            ),
            ("CORE_AI_CONFIDENCE", decision.confidence.to_string()),
            ("CORE_AI_RISK_SCORE", decision.risk_score.to_string()),
            ("CORE_AI_SAFETY_VETO", decision.safety_veto.clone()),
            ("CORE_AI_WORKLOAD", decision.workload.clone()),
            (
                "CORE_AI_MEMORY_PRESSURE_PERCENT",
                decision.memory_pressure_percent.to_string(),
            ),
            (
                "CORE_AI_MEMORY_PRESSURE_EWMA",
                format!("{:.2}", decision.memory_pressure_ewma),
            ),
            (
                "CORE_AI_WORKLOAD_SCORE",
                decision.workload_score.to_string(),
            ),
            (
                "CORE_AI_CPU_PRESSURE_EWMA",
                format!("{:.2}", decision.cpu_pressure_ewma),
            ),
            (
                "CORE_AI_IO_PRESSURE_EWMA",
                format!("{:.2}", decision.io_pressure_ewma),
            ),
            (
                "CORE_AI_BATTERY_TEMP_EWMA_TENTHS",
                decision
                    .battery_temp_ewma_tenths
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            (
                "CORE_AI_CPU_TEMP_EWMA_TENTHS",
                decision
                    .cpu_temp_ewma_tenths
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            (
                "CORE_AI_SOC_TEMP_EWMA_TENTHS",
                decision
                    .soc_temp_ewma_tenths
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            (
                "CORE_AI_BATTERY_DRAIN_TENTHS_PER_HOUR",
                decision
                    .battery_drain_tenths_per_hour
                    .map(|v| v.to_string())
                    .unwrap_or_else(|| "unknown".to_string()),
            ),
            ("CORE_AI_TREND", decision.trend.clone()),
            (
                "CORE_RECOMMENDED_PROFILE",
                decision.recommended_profile.clone(),
            ),
            ("CORE_DECISION_REASON", decision.reason.clone()),
            (
                "CORE_POLICY_LIMITATION",
                "local_multisignal_online_advisor_not_device_control_or_llm".to_string(),
            ),
        ];
        let mut body = String::new();
        for (key, value) in fields {
            body.push_str(key);
            body.push('=');
            body.push_str(&clean_field(&value));
            body.push('\n');
        }
        atomic_write(&self.state_dir.join("telemetry.kv"), body.as_bytes())
    }
}

fn collect_observation(state: &RuntimeState, sample_tick: bool) -> Observation {
    let (battery_percent, battery_temp_c) = read_battery_observation();
    let (
        cpu_temp_c,
        cpu_sensor_name,
        cpu_sensor_count,
        soc_temp_c,
        soc_sensor_name,
        soc_sensor_count,
    ) = read_thermal_observation();
    let (mem_total_kb, mem_available_kb) = read_meminfo_pair();
    let memory_headroom_percent = match (mem_total_kb, mem_available_kb) {
        (Some(total), Some(available)) if total > 0 => {
            Some((available as f64 * 100.0 / total as f64).clamp(0.0, 100.0))
        }
        _ => None,
    };
    let cpu_count = std::thread::available_parallelism()
        .map(|v| v.get() as f64)
        .unwrap_or(1.0)
        .max(1.0);
    let load_per_cpu = read_loadavg().map(|v| (v / cpu_count).clamp(0.0, 100.0));
    let memory_psi_full_avg10 = read_psi_avg10("/proc/pressure/memory", "full");
    let io_psi_full_avg10 = read_psi_avg10("/proc/pressure/io", "full");
    let cpu_psi_some_avg10 = read_psi_avg10("/proc/pressure/cpu", "some");
    let uptime_seconds = read_trimmed(Path::new("/proc/uptime"))
        .and_then(|v| v.split_whitespace().next().map(str::to_string))
        .unwrap_or_else(|| "unknown".to_string());
    Observation {
        battery_percent,
        battery_temp_c,
        cpu_temp_c,
        soc_temp_c,
        load_per_cpu,
        memory_headroom_percent,
        memory_psi_full_avg10,
        io_psi_full_avg10,
        cpu_psi_some_avg10,
        game_active: state.active_game != "none",
        thermal_guard_active: state.thermal_guard == "hot",
        sample_tick,
        now_unix: now_unix(),
        mem_total_kb,
        mem_available_kb,
        battery_level: battery_percent.map(|v| v.round() as i64),
        battery_temp_tenths: battery_temp_c.map(|v| (v * 10.0).round() as i64),
        cpu_temp_tenths: cpu_temp_c.map(|v| (v * 10.0).round() as i64),
        soc_temp_tenths: soc_temp_c.map(|v| (v * 10.0).round() as i64),
        cpu_sensor_name,
        soc_sensor_name,
        cpu_sensor_count,
        soc_sensor_count,
        uptime_seconds,
    }
}

fn read_battery_observation() -> (Option<f64>, Option<f64>) {
    let base = Path::new("/sys/class/power_supply/battery");
    let capacity = read_i64(&base.join("capacity"))
        .filter(|v| (0..=100).contains(v))
        .map(|v| v as f64);
    let temp = read_i64(&base.join("temp"))
        .filter(|v| (-500..=1500).contains(v))
        .map(|v| v as f64 / 10.0);
    (capacity, temp)
}

fn read_thermal_observation() -> (Option<f64>, String, usize, Option<f64>, String, usize) {
    let mut cpu: Option<(f64, String)> = None;
    let mut soc: Option<(f64, String)> = None;
    let mut cpu_count = 0;
    let mut soc_count = 0;
    let zones = match fs::read_dir("/sys/class/thermal") {
        Ok(entries) => entries,
        Err(_) => {
            return (
                None,
                "unknown".to_string(),
                0,
                None,
                "unknown".to_string(),
                0,
            )
        }
    };
    for entry in zones.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.starts_with("thermal_zone") {
            continue;
        }
        let kind = read_trimmed(&entry.path().join("type")).unwrap_or_default();
        let temp_milli = match read_i64(&entry.path().join("temp")) {
            Some(v) if (-20_000..=150_000).contains(&v) => v,
            _ => continue,
        };
        let temp_c = temp_milli as f64 / 1000.0;
        let kind_lower = kind.to_ascii_lowercase();
        if kind_lower.contains("cpu")
            || kind_lower.contains("mtktscpu")
            || kind_lower.contains("cluster")
        {
            cpu_count += 1;
            if cpu.as_ref().map(|(old, _)| temp_c > *old).unwrap_or(true) {
                cpu = Some((temp_c, kind));
            }
        } else if kind_lower.contains("soc")
            || kind_lower.contains("mtktsap")
            || kind_lower == "ap"
            || kind_lower.contains("application")
        {
            soc_count += 1;
            if soc.as_ref().map(|(old, _)| temp_c > *old).unwrap_or(true) {
                soc = Some((temp_c, kind));
            }
        }
    }
    let cpu_value = cpu.as_ref().map(|(v, _)| *v);
    let soc_value = soc.as_ref().map(|(v, _)| *v);
    (
        cpu_value,
        cpu.map(|(_, kind)| clean_field(&kind))
            .unwrap_or_else(|| "unknown".to_string()),
        cpu_count,
        soc_value,
        soc.map(|(_, kind)| clean_field(&kind))
            .unwrap_or_else(|| "unknown".to_string()),
        soc_count,
    )
}

fn read_meminfo_pair() -> (Option<i64>, Option<i64>) {
    let content = match fs::read_to_string("/proc/meminfo") {
        Ok(value) => value,
        Err(_) => return (None, None),
    };
    let mut total = None;
    let mut available = None;
    for line in content.lines() {
        if let Some(rest) = line.strip_prefix("MemTotal:") {
            total = rest
                .split_whitespace()
                .next()
                .and_then(|v| v.parse::<i64>().ok())
                .filter(|v| *v > 0);
        } else if let Some(rest) = line.strip_prefix("MemAvailable:") {
            available = rest
                .split_whitespace()
                .next()
                .and_then(|v| v.parse::<i64>().ok())
                .filter(|v| *v >= 0);
        }
        if total.is_some() && available.is_some() {
            break;
        }
    }
    (total, available)
}

fn read_loadavg() -> Option<f64> {
    let text = fs::read_to_string("/proc/loadavg").ok()?;
    text.split_whitespace()
        .next()?
        .parse::<f64>()
        .ok()
        .filter(|v| v.is_finite() && *v >= 0.0)
}

fn read_psi_avg10(path: &str, category: &str) -> Option<f64> {
    let content = fs::read_to_string(path).ok()?;
    for line in content.lines() {
        let mut parts = line.split_whitespace();
        if parts.next()? != category {
            continue;
        }
        for item in parts {
            if let Some(value) = item.strip_prefix("avg10=") {
                return value
                    .parse::<f64>()
                    .ok()
                    .filter(|v| v.is_finite() && *v >= 0.0);
            }
        }
    }
    None
}

fn read_i64(path: &Path) -> Option<i64> {
    read_trimmed(path)?.parse::<i64>().ok()
}

fn read_trimmed(path: &Path) -> Option<String> {
    fs::read_to_string(path)
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn read_kv(path: &Path) -> BTreeMap<String, String> {
    let empty = BTreeMap::new();
    let metadata = match fs::symlink_metadata(path) {
        Ok(v) => v,
        Err(_) => return empty,
    };
    if metadata.file_type().is_symlink() || !metadata.is_file() || metadata.len() > 65_536 {
        return empty;
    }
    let content = match fs::read_to_string(path) {
        Ok(v) => v,
        Err(_) => return empty,
    };
    parse_kv(&content)
}

fn parse_kv(content: &str) -> BTreeMap<String, String> {
    let mut values = BTreeMap::new();
    for line in content.lines() {
        if let Some((key, value)) = line.split_once('=') {
            if !key.is_empty()
                && key.len() <= 80
                && key
                    .bytes()
                    .all(|b| b.is_ascii_uppercase() || b.is_ascii_digit() || b == b'_')
            {
                values.insert(key.to_string(), value.to_string());
            }
        }
    }
    values
}

fn parse_i64(value: Option<&String>) -> i64 {
    value.and_then(|v| v.parse::<i64>().ok()).unwrap_or(0)
}
fn parse_u64(value: Option<&String>) -> u64 {
    value.and_then(|v| v.parse::<u64>().ok()).unwrap_or(0)
}
fn same_boot_id(saved: &str, current: &str) -> bool {
    !current.is_empty() && current != "unknown" && saved == current
}

fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|v| v.as_secs() as i64)
        .unwrap_or(0)
}
fn bool_num(value: bool) -> u8 {
    if value {
        1
    } else {
        0
    }
}

fn valid_event_name(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 48
        && value.bytes().all(|b| b.is_ascii_uppercase() || b == b'_')
}

fn valid_package_or_token(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= MAX_EVENT_VALUE
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'.' || b == b'_' || b == b'-')
}

fn clean_field(value: &str) -> String {
    value
        .chars()
        .map(|c| {
            if c == '\n' || c == '\r' || c == '\t' || c == '\0' || c == '=' {
                ' '
            } else {
                c
            }
        })
        .take(320)
        .collect::<String>()
}

fn atomic_write(path: &Path, content: &[u8]) -> std::io::Result<()> {
    let parent = path.parent().unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent)?;
    let name = path.file_name().and_then(|v| v.to_str()).unwrap_or("state");
    let temp = parent.join(format!("{name}.tmp.{}", std::process::id()));
    let mut file = File::create(&temp)?;
    file.write_all(content)?;
    file.sync_all()?;
    fs::set_permissions(&temp, fs::Permissions::from_mode(0o600))?;
    fs::rename(temp, path)
}

fn client_request(state_dir: &Path, request: &str) -> Result<(), String> {
    if !matches!(request, "PING" | "STATUS" | "SHUTDOWN") {
        return Err("invalid request".to_string());
    }
    let response = send_to_core(state_dir, request)?;
    print!("{response}");
    if !response.ends_with('\n') {
        println!();
    }
    if response.starts_with("ERROR") {
        return Err(response.trim().to_string());
    }
    if request == "PING" && response.trim() != format!("PONG {VERSION}") {
        return Err("unexpected Core PING response".to_string());
    }
    Ok(())
}

fn client_event(state_dir: &Path, event: &str, value: &str) -> Result<(), String> {
    if !valid_event_name(event) || !valid_package_or_token(value) && !value.is_empty() {
        return Err("invalid event name or value".to_string());
    }
    let request = format!("EVENT\t{event}\t{value}");
    let response = send_to_core(state_dir, &request)?;
    if response.trim() != "EVENT OK" {
        return Err(response.trim().to_string());
    }
    Ok(())
}

fn send_to_core(state_dir: &Path, request: &str) -> Result<String, String> {
    let socket = state_dir.join(SOCKET_NAME);
    let mut stream =
        UnixStream::connect(&socket).map_err(|e| format!("cannot connect to Core socket: {e}"))?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs(3)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(3)));
    stream
        .write_all(request.as_bytes())
        .map_err(|e| format!("cannot send request: {e}"))?;
    stream
        .write_all(b"\n")
        .map_err(|e| format!("cannot finish request: {e}"))?;
    stream
        .shutdown(std::net::Shutdown::Write)
        .map_err(|e| format!("cannot close request stream: {e}"))?;
    let mut response = String::new();
    stream
        .take(MAX_REQUEST_BYTES as u64)
        .read_to_string(&mut response)
        .map_err(|e| format!("cannot read Core response: {e}"))?;
    Ok(response)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unknown_boot_identity_never_reuses_transient_event_context() {
        assert!(!same_boot_id("unknown", "unknown"));
        assert!(!same_boot_id("boot-a", "unknown"));
        assert!(!same_boot_id("", ""));
        assert!(same_boot_id("boot-a", "boot-a"));
    }

    #[test]
    fn reads_legacy_shared_event_state_with_additive_unknown_keys() {
        // Fixture mirrors the legacy Core event.state key/value contract.
        // CoreNext ignores additive keys that it does not consume.
        let legacy_state = "EVENT_COUNT=12\nLAST_EVENT=GAME_START\nLAST_VALUE=com.example.game\nLAST_EVENT_UNIX=1800000000\nACTIVE_GAME=com.example.game\nACTIVE_GAME_UNIX=1800000000\nTHERMAL_GUARD=normal\nTHERMAL_GUARD_UNIX=1800000000\nBOOT_ID=boot-fixture\nNETWORK_STATE=wifi-wlan0\nBOOT_READY=1\nLEGACY_EXTENSION=kept\n";
        let parsed = parse_kv(legacy_state);
        assert_eq!(parse_u64(parsed.get("EVENT_COUNT")), 12);
        assert_eq!(
            parsed.get("LAST_EVENT").map(String::as_str),
            Some("GAME_START")
        );
        assert_eq!(
            parsed.get("ACTIVE_GAME").map(String::as_str),
            Some("com.example.game")
        );
        assert_eq!(
            parsed.get("BOOT_ID").map(String::as_str),
            Some("boot-fixture")
        );
        assert_eq!(
            parsed.get("LEGACY_EXTENSION").map(String::as_str),
            Some("kept")
        );
    }

    #[test]
    fn active_socket_is_never_removed() {
        let path = std::env::temp_dir().join(format!("hcx-active-{}.sock", std::process::id()));
        let _ = fs::remove_file(&path);
        let listener = UnixListener::bind(&path).unwrap();
        let result = prepare_socket_path(&path);
        assert!(result.is_err());
        assert!(fs::symlink_metadata(&path).unwrap().file_type().is_socket());
        drop(listener);
        let _ = fs::remove_file(&path);
    }

    #[test]
    fn confirmed_refused_socket_is_removed_as_stale() {
        let path = std::env::temp_dir().join(format!("hcx-stale-{}.sock", std::process::id()));
        let _ = fs::remove_file(&path);
        let listener = UnixListener::bind(&path).unwrap();
        drop(listener); // leaves the pathname but no listening endpoint
        let result = prepare_socket_path(&path);
        assert!(result.is_ok(), "{result:?}");
        assert!(!path.exists());
    }

    #[test]
    fn non_socket_path_is_never_removed() {
        let path = std::env::temp_dir().join(format!("hcx-foreign-{}.sock", std::process::id()));
        let _ = fs::remove_file(&path);
        fs::write(&path, b"foreign-file").unwrap();
        assert!(prepare_socket_path(&path).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"foreign-file");
        let _ = fs::remove_file(&path);
    }

    #[test]
    fn socket_cleanup_does_not_unlink_a_replacement_inode() {
        let path = std::env::temp_dir().join(format!("hcx-replaced-{}.sock", std::process::id()));
        let old_path =
            std::env::temp_dir().join(format!("hcx-replaced-old-{}.sock", std::process::id()));
        let _ = fs::remove_file(&path);
        let _ = fs::remove_file(&old_path);
        let old_listener = UnixListener::bind(&path).unwrap();
        let cleanup = SocketCleanup::new(&path).unwrap();
        fs::rename(&path, &old_path).unwrap();
        let replacement_listener = UnixListener::bind(&path).unwrap();
        drop(cleanup);
        assert!(fs::symlink_metadata(&path).unwrap().file_type().is_socket());
        drop(old_listener);
        drop(replacement_listener);
        let _ = fs::remove_file(&path);
        let _ = fs::remove_file(&old_path);
    }

    #[test]
    fn parses_supervisor_argv_shape() {
        let args = vec![
            "--mode".to_string(),
            "shadow".to_string(),
            "--state-dir".to_string(),
            "/data/adb/hannibomb/core".to_string(),
        ];
        let parsed = parse_args(&args).unwrap();
        assert_eq!(parsed.get("command").map(String::as_str), Some("mode"));
        assert_eq!(parsed.get("mode").map(String::as_str), Some("shadow"));
    }

    #[test]
    fn rejects_ambiguous_commands_and_unknown_flags() {
        assert!(parse_args(&[
            "--mode".into(),
            "shadow".into(),
            "--request".into(),
            "PING".into(),
            "--state-dir".into(),
            "/tmp".into()
        ])
        .is_err());
        assert!(parse_args(&["--wat".into(), "x".into()]).is_err());
    }

    #[test]
    fn rejects_unexpected_arguments_for_each_command() {
        assert!(parse_args(&[
            "--mode".into(),
            "shadow".into(),
            "--value".into(),
            "x".into(),
            "--state-dir".into(),
            "/tmp".into()
        ])
        .is_err());
        assert!(parse_args(&[
            "--request".into(),
            "PING".into(),
            "--event".into(),
            "GAME_START".into(),
            "--state-dir".into(),
            "/tmp".into()
        ])
        .is_err());
        assert!(parse_args(&[
            "--event".into(),
            "GAME_START".into(),
            "--value".into(),
            "x".into(),
            "--mode".into(),
            "shadow".into(),
            "--state-dir".into(),
            "/tmp".into()
        ])
        .is_err());
        assert!(parse_args(&[
            "--request".into(),
            "PING".into(),
            "--request".into(),
            "STATUS".into(),
            "--state-dir".into(),
            "/tmp".into()
        ])
        .is_err());
    }

    #[test]
    fn validates_event_boundaries() {
        assert!(valid_event_name("GAME_START"));
        assert!(!valid_event_name("game-start"));
        assert!(valid_package_or_token("com.example.game"));
        assert!(!valid_package_or_token("com.example.game\nSHUTDOWN"));
    }
}
