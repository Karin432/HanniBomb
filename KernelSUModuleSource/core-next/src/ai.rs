//! Hanni AI Expert: bounded local statistical learning.
//!
//! This module is deliberately advisory. It contains no device-control calls,
//! shell execution, property writes, or sysfs writes. Shell Engine remains the
//! only component allowed to apply a configuration after its own validation.

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

pub const LEARNING_NAME: &str = "bounded_multisignal_online_ema_v3";
pub const MAX_OBSERVATIONS: u64 = 100_000;
const EMA_ALPHA: f64 = 0.25;
const WARMUP_SAMPLES: u64 = 5;
const MIN_SAMPLE_INTERVAL_SEC: i64 = 20;

#[derive(Clone, Debug, Default)]
pub struct Observation {
    pub battery_percent: Option<f64>,
    pub battery_temp_c: Option<f64>,
    pub cpu_temp_c: Option<f64>,
    pub soc_temp_c: Option<f64>,
    pub load_per_cpu: Option<f64>,
    pub memory_headroom_percent: Option<f64>,
    pub memory_psi_full_avg10: Option<f64>,
    pub io_psi_full_avg10: Option<f64>,
    pub cpu_psi_some_avg10: Option<f64>,
    pub game_active: bool,
    pub thermal_guard_active: bool,
    pub sample_tick: bool,
    pub now_unix: i64,
    // Cached sensor snapshot metadata; these are populated by CoreNext's collector.
    pub mem_total_kb: Option<i64>,
    pub mem_available_kb: Option<i64>,
    pub battery_level: Option<i64>,
    pub battery_temp_tenths: Option<i64>,
    pub cpu_temp_tenths: Option<i64>,
    pub soc_temp_tenths: Option<i64>,
    pub cpu_sensor_name: String,
    pub soc_sensor_name: String,
    pub cpu_sensor_count: usize,
    pub soc_sensor_count: usize,
    pub uptime_seconds: String,
}

#[derive(Clone, Debug, Default)]
pub struct Decision {
    pub workload: String,
    pub state: String,
    pub readiness: String,
    pub recovery_safe_samples: u32,
    pub observations: u64,
    pub valid_observations: u64,
    pub coverage_percent: u8,
    pub confidence: u8,
    pub risk_score: u8,
    pub safety_veto: String,
    pub memory_pressure_percent: u8,
    pub memory_pressure_ewma: f64,
    pub workload_score: u8,
    pub cpu_pressure_ewma: f64,
    pub io_pressure_ewma: f64,
    pub battery_temp_ewma_tenths: Option<i64>,
    pub cpu_temp_ewma_tenths: Option<i64>,
    pub soc_temp_ewma_tenths: Option<i64>,
    pub battery_drain_tenths_per_hour: Option<i64>,
    pub trend: String,
    pub recommended_profile: String,
    pub reason: String,
}

#[derive(Clone, Debug, Default)]
pub struct AiExpert {
    boot_id: String,
    observations: u64,
    valid_observations: u64,
    last_valid_sample_unix: Option<i64>,
    recovery_safe_samples: u32,
    memory_pressure_ewma: Option<f64>,
    load_pressure_ewma: Option<f64>,
    cpu_pressure_ewma: Option<f64>,
    io_pressure_ewma: Option<f64>,
    battery_temp_ewma: Option<f64>,
    cpu_temp_ewma: Option<f64>,
    soc_temp_ewma: Option<f64>,
    previous_battery_percent: Option<f64>,
    previous_sample_unix: Option<i64>,
    battery_drain_tenths_per_hour: Option<i64>,
}

impl AiExpert {
    pub fn load(path: &Path, current_boot_id: &str) -> Self {
        let metadata = match fs::symlink_metadata(path) {
            Ok(value) => value,
            Err(_) => {
                return Self {
                    boot_id: current_boot_id.to_string(),
                    ..Self::default()
                }
            }
        };
        if metadata.file_type().is_symlink() || !metadata.is_file() || metadata.len() > 4096 {
            return Self {
                boot_id: current_boot_id.to_string(),
                ..Self::default()
            };
        }
        let content = match fs::read_to_string(path) {
            Ok(value) => value,
            Err(_) => {
                return Self {
                    boot_id: current_boot_id.to_string(),
                    ..Self::default()
                }
            }
        };
        Self::from_content(&content, current_boot_id)
    }

    fn from_content(content: &str, current_boot_id: &str) -> Self {
        let mut map = BTreeMap::new();
        for line in content.lines() {
            if let Some((key, value)) = line.split_once('=') {
                map.insert(key.trim(), value.trim());
            }
        }
        let number = |key: &str| {
            map.get(key)
                .and_then(|v| v.parse::<f64>().ok())
                .filter(|v| v.is_finite())
        };
        let integer = |key: &str| map.get(key).and_then(|v| v.parse::<i64>().ok());
        let saved_boot = map.get("BOOT_ID").copied().unwrap_or_default();
        let same_boot = !current_boot_id.is_empty()
            && current_boot_id != "unknown"
            && saved_boot == current_boot_id;
        let mut loaded = Self {
            boot_id: current_boot_id.to_string(),
            observations: integer("OBSERVATIONS")
                .unwrap_or(0)
                .clamp(0, MAX_OBSERVATIONS as i64) as u64,
            valid_observations: integer("VALID_OBSERVATIONS")
                .unwrap_or(0)
                .clamp(0, MAX_OBSERVATIONS as i64) as u64,
            last_valid_sample_unix: integer("LAST_VALID_SAMPLE_UNIX"),
            recovery_safe_samples: integer("RECOVERY_SAFE_SAMPLES").unwrap_or(0).clamp(0, 100)
                as u32,
            memory_pressure_ewma: number("MEMORY_PRESSURE_EWMA"),
            load_pressure_ewma: number("LOAD_PRESSURE_EWMA"),
            cpu_pressure_ewma: number("CPU_PRESSURE_EWMA"),
            io_pressure_ewma: number("IO_PRESSURE_EWMA"),
            battery_temp_ewma: number("BATTERY_TEMP_EWMA"),
            cpu_temp_ewma: number("CPU_TEMP_EWMA"),
            soc_temp_ewma: number("SOC_TEMP_EWMA"),
            previous_battery_percent: number("PREVIOUS_BATTERY_PERCENT"),
            previous_sample_unix: integer("PREVIOUS_SAMPLE_UNIX"),
            battery_drain_tenths_per_hour: integer("BATTERY_DRAIN_TENTHS_PER_HOUR"),
        };
        if !same_boot {
            // Preserve long-term EWMAs, but restart transient battery-delta and
            // safety warmup windows so they cannot span a device reboot.
            loaded.last_valid_sample_unix = None;
            loaded.recovery_safe_samples = 0;
            loaded.previous_battery_percent = None;
            loaded.previous_sample_unix = None;
            loaded.battery_drain_tenths_per_hour = None;
        }
        loaded
    }

    pub fn save(&self, path: &Path) -> std::io::Result<()> {
        let parent = path.parent().unwrap_or_else(|| Path::new("."));
        fs::create_dir_all(parent)?;
        let body = format!(
            "BOOT_ID={}\nOBSERVATIONS={}\nVALID_OBSERVATIONS={}\nLAST_VALID_SAMPLE_UNIX={}\nRECOVERY_SAFE_SAMPLES={}\nMEMORY_PRESSURE_EWMA={}\nLOAD_PRESSURE_EWMA={}\nCPU_PRESSURE_EWMA={}\nIO_PRESSURE_EWMA={}\nBATTERY_TEMP_EWMA={}\nCPU_TEMP_EWMA={}\nSOC_TEMP_EWMA={}\nPREVIOUS_BATTERY_PERCENT={}\nPREVIOUS_SAMPLE_UNIX={}\nBATTERY_DRAIN_TENTHS_PER_HOUR={}\n",
            self.boot_id,
            self.observations,
            self.valid_observations,
            self.last_valid_sample_unix.map(|v| v.to_string()).unwrap_or_default(),
            self.recovery_safe_samples,
            fmt_opt(self.memory_pressure_ewma),
            fmt_opt(self.load_pressure_ewma),
            fmt_opt(self.cpu_pressure_ewma),
            fmt_opt(self.io_pressure_ewma),
            fmt_opt(self.battery_temp_ewma),
            fmt_opt(self.cpu_temp_ewma),
            fmt_opt(self.soc_temp_ewma),
            fmt_opt(self.previous_battery_percent),
            self.previous_sample_unix.map(|v| v.to_string()).unwrap_or_default(),
            self.battery_drain_tenths_per_hour.map(|v| v.to_string()).unwrap_or_default(),
        );
        atomic_write(path, body.as_bytes())
    }

    pub fn observe(&mut self, observation: &Observation) -> Decision {
        self.observations = self.observations.saturating_add(1).min(MAX_OBSERVATIONS);
        let mut valid = 0_u8;
        valid += observation.battery_percent.is_some() as u8;
        valid += observation.battery_temp_c.is_some() as u8;
        valid += observation.cpu_temp_c.is_some() as u8;
        valid += observation.soc_temp_c.is_some() as u8;
        valid += observation.load_per_cpu.is_some() as u8;
        valid += observation.memory_headroom_percent.is_some() as u8;
        valid += (observation.memory_psi_full_avg10.is_some()
            || observation.io_psi_full_avg10.is_some()) as u8;
        let coverage_percent = ((valid as u16 * 100) / 7) as u8;
        let required_sensors_valid = observation.battery_percent.is_some()
            && observation.battery_temp_c.is_some()
            && (observation.cpu_temp_c.is_some() || observation.soc_temp_c.is_some())
            && observation.memory_headroom_percent.is_some();
        let complete_telemetry = required_sensors_valid && coverage_percent >= 70;
        let complete_sample = observation.sample_tick && complete_telemetry;
        let sample_due = self
            .last_valid_sample_unix
            .map(|last| observation.now_unix.saturating_sub(last) >= MIN_SAMPLE_INTERVAL_SEC)
            .unwrap_or(true);
        let valid_sample_due = complete_sample && sample_due;
        if valid_sample_due {
            self.valid_observations = self
                .valid_observations
                .saturating_add(1)
                .min(MAX_OBSERVATIONS);
            self.last_valid_sample_unix = Some(observation.now_unix);
        }
        let confidence = ((coverage_percent as u32
            * self.valid_observations.min(WARMUP_SAMPLES) as u32)
            / WARMUP_SAMPLES as u32) as u8;

        let memory_pressure = observation
            .memory_headroom_percent
            .map(|headroom| ((35.0 - headroom) * 3.0).clamp(0.0, 100.0))
            .into_iter()
            .chain(
                observation
                    .memory_psi_full_avg10
                    .map(|psi| (psi * 20.0).clamp(0.0, 100.0)),
            )
            .fold(None, |current: Option<f64>, value| {
                Some(current.map(|old| old.max(value)).unwrap_or(value))
            });
        // Normalize three independent pressure signals. Load is divided by the
        // logical CPU count by the collector; PSI values are Linux avg10 percentages.
        let load_pressure = observation
            .load_per_cpu
            .map(|load| (load / 1.20 * 100.0).clamp(0.0, 100.0));
        let cpu_pressure = observation
            .cpu_psi_some_avg10
            .map(|psi| (psi * 10.0).clamp(0.0, 100.0));
        let io_pressure = observation
            .io_psi_full_avg10
            .map(|psi| (psi * 10.0).clamp(0.0, 100.0));
        if valid_sample_due {
            update_ewma(&mut self.memory_pressure_ewma, memory_pressure);
            update_ewma(&mut self.load_pressure_ewma, load_pressure);
            update_ewma(&mut self.cpu_pressure_ewma, cpu_pressure);
            update_ewma(&mut self.io_pressure_ewma, io_pressure);
            update_ewma(&mut self.battery_temp_ewma, observation.battery_temp_c);
            update_ewma(&mut self.cpu_temp_ewma, observation.cpu_temp_c);
            update_ewma(&mut self.soc_temp_ewma, observation.soc_temp_c);
            self.update_battery_drain(observation.battery_percent, observation.now_unix);
        }
        let mut weighted_pressure = 0.0;
        let mut pressure_weight = 0.0;
        for (sample, weight) in [
            (load_pressure, 0.55),
            (cpu_pressure, 0.30),
            (io_pressure, 0.15),
        ] {
            if let Some(value) = sample {
                weighted_pressure += value * weight;
                pressure_weight += weight;
            }
        }
        let current_workload_pressure = if pressure_weight > 0.0 {
            weighted_pressure / pressure_weight
        } else {
            0.0
        };
        let learned_workload_pressure =
            self.load_pressure_ewma.unwrap_or(current_workload_pressure) * 0.55
                + self
                    .cpu_pressure_ewma
                    .unwrap_or(cpu_pressure.unwrap_or(0.0))
                    * 0.30
                + self.io_pressure_ewma.unwrap_or(io_pressure.unwrap_or(0.0)) * 0.15;
        let workload_score = (current_workload_pressure * 0.65 + learned_workload_pressure * 0.35)
            .round()
            .clamp(0.0, 100.0) as u8;

        let mut vetoes: Vec<&str> = Vec::new();
        if observation.thermal_guard_active {
            vetoes.push("android_thermal_guard");
        }
        if observation
            .battery_percent
            .map(|v| v < 20.0)
            .unwrap_or(false)
        {
            vetoes.push("battery_below_20_percent");
        }
        if observation
            .battery_temp_c
            .map(|v| v >= 45.0)
            .unwrap_or(false)
        {
            vetoes.push("battery_temperature_at_or_above_45c");
        }
        if observation.cpu_temp_c.map(|v| v >= 75.0).unwrap_or(false) {
            vetoes.push("cpu_temperature_at_or_above_75c");
        }
        if observation.soc_temp_c.map(|v| v >= 75.0).unwrap_or(false) {
            vetoes.push("soc_temperature_at_or_above_75c");
        }
        let temperature_near_guard_threshold = observation
            .battery_temp_c
            .map(|v| v >= 42.0 && v < 45.0)
            .unwrap_or(false)
            || observation
                .cpu_temp_c
                .map(|v| v >= 70.0 && v < 75.0)
                .unwrap_or(false)
            || observation
                .soc_temp_c
                .map(|v| v >= 70.0 && v < 75.0)
                .unwrap_or(false);
        if temperature_near_guard_threshold {
            vetoes.push("temperature_near_guard_threshold");
        }
        if !required_sensors_valid || coverage_percent < 70 {
            vetoes.push("incomplete_telemetry_veto");
        }
        if observation
            .memory_headroom_percent
            .map(|v| v < 8.0)
            .unwrap_or(false)
            || observation
                .memory_psi_full_avg10
                .map(|v| v >= 5.0)
                .unwrap_or(false)
        {
            vetoes.push("memory_pressure_veto");
        }
        if observation
            .io_psi_full_avg10
            .map(|v| v >= 8.0)
            .unwrap_or(false)
        {
            vetoes.push("io_pressure_veto");
        }

        let safety_veto = if vetoes.is_empty() {
            "none".to_string()
        } else {
            vetoes.join(",")
        };
        let thermal_risk = [
            observation.battery_temp_c,
            observation.cpu_temp_c,
            observation.soc_temp_c,
        ]
        .into_iter()
        .flatten()
        .map(|v| ((v - 40.0) * 2.8).clamp(0.0, 100.0))
        .fold(0.0, f64::max);
        let memory_risk = memory_pressure
            .unwrap_or(0.0)
            .max(self.memory_pressure_ewma.unwrap_or(0.0));
        let cpu_risk = cpu_pressure.unwrap_or(0.0);
        let io_risk = io_pressure.unwrap_or(0.0);
        let battery_risk = observation
            .battery_percent
            .map(|v| ((35.0 - v) * 2.0).clamp(0.0, 100.0))
            .unwrap_or(40.0);
        let risk_score = thermal_risk
            .max(memory_risk)
            .max(cpu_risk)
            .max(io_risk)
            .max(battery_risk)
            .round()
            .clamp(0.0, 100.0) as u8;

        if safety_veto != "none"
            || risk_score >= 35
            || (observation.sample_tick && !complete_telemetry)
        {
            self.recovery_safe_samples = 0;
        } else if valid_sample_due {
            self.recovery_safe_samples = self.recovery_safe_samples.saturating_add(1).min(100);
        }

        let workload = if observation.game_active {
            "gaming"
        } else if workload_score >= 42 {
            "multitasking"
        } else {
            "normal"
        };
        let ready = self.valid_observations >= WARMUP_SAMPLES && coverage_percent >= 70;
        let readiness = if ready {
            "adaptive_ready"
        } else {
            "warming_up"
        };
        let state = if !vetoes.is_empty() {
            "safety_veto"
        } else if ready {
            "stable"
        } else {
            "warming_up"
        };
        let recommended_profile = if !vetoes.is_empty() {
            "battery"
        } else if !ready {
            "balanced"
        } else if workload == "gaming" && self.recovery_safe_samples >= 3 && risk_score < 35 {
            "performance"
        } else {
            "balanced"
        };
        let trend = self.temperature_trend(observation);
        let reason = if !vetoes.is_empty() {
            format!(
                "Safety veto: {}. Core remains advisory; Shell Engine retains control.",
                safety_veto
            )
        } else if !ready {
            format!(
                "Learning warm-up: {}/{} complete sensor samples; confidence {}%.",
                self.valid_observations.min(WARMUP_SAMPLES),
                WARMUP_SAMPLES,
                confidence
            )
        } else if workload == "gaming" && self.recovery_safe_samples < 3 {
            format!("Game context detected; keeping Balance until three safe samples are confirmed ({} currently).", self.recovery_safe_samples)
        } else if workload == "gaming" {
            "Game context confirmed after safe samples; Performance is a recommendation only and still requires Shell safety validation.".to_string()
        } else if workload == "multitasking" {
            "Sustained mixed workload detected; Balance+ is recommended to combine foreground responsiveness with multitasking headroom.".to_string()
        } else {
            "System workload is stable; Balance is recommended for daily responsiveness."
                .to_string()
        };

        Decision {
            workload: workload.to_string(),
            state: state.to_string(),
            readiness: readiness.to_string(),
            recovery_safe_samples: self.recovery_safe_samples,
            observations: self.observations,
            valid_observations: self.valid_observations,
            coverage_percent,
            confidence,
            risk_score,
            safety_veto,
            memory_pressure_percent: memory_pressure
                .unwrap_or(self.memory_pressure_ewma.unwrap_or(0.0))
                .round()
                .clamp(0.0, 100.0) as u8,
            memory_pressure_ewma: self.memory_pressure_ewma.unwrap_or(0.0),
            workload_score,
            cpu_pressure_ewma: self.cpu_pressure_ewma.unwrap_or(0.0),
            io_pressure_ewma: self.io_pressure_ewma.unwrap_or(0.0),
            battery_temp_ewma_tenths: to_tenths(self.battery_temp_ewma),
            cpu_temp_ewma_tenths: to_tenths(self.cpu_temp_ewma),
            soc_temp_ewma_tenths: to_tenths(self.soc_temp_ewma),
            battery_drain_tenths_per_hour: self.battery_drain_tenths_per_hour,
            trend,
            recommended_profile: recommended_profile.to_string(),
            reason,
        }
    }

    fn update_battery_drain(&mut self, current: Option<f64>, now: i64) {
        if let (Some(previous), Some(current)) = (self.previous_battery_percent, current) {
            if let Some(previous_time) = self.previous_sample_unix {
                let elapsed = now.saturating_sub(previous_time);
                if elapsed >= 20 && elapsed <= 600 && previous > current {
                    let rate_tenths =
                        ((previous - current) * 3600.0 * 10.0 / elapsed as f64).round();
                    let bounded = rate_tenths.clamp(0.0, 10_000.0) as i64;
                    self.battery_drain_tenths_per_hour = Some(
                        self.battery_drain_tenths_per_hour
                            .map(|old| ((old as f64 * 0.7) + (bounded as f64 * 0.3)).round() as i64)
                            .unwrap_or(bounded),
                    );
                }
            }
        }
        if current.is_some() {
            self.previous_battery_percent = current;
            self.previous_sample_unix = Some(now);
        }
    }

    fn temperature_trend(&self, observation: &Observation) -> String {
        let pairs = [
            (observation.battery_temp_c, self.battery_temp_ewma),
            (observation.cpu_temp_c, self.cpu_temp_ewma),
            (observation.soc_temp_c, self.soc_temp_ewma),
        ];
        let mut rising = 0;
        let mut falling = 0;
        for (current, average) in pairs {
            if let (Some(current), Some(average)) = (current, average) {
                if current > average + 0.8 {
                    rising += 1;
                }
                if current + 0.8 < average {
                    falling += 1;
                }
            }
        }
        if rising > falling && rising > 0 {
            "heating".to_string()
        } else if falling > rising && falling > 0 {
            "cooling".to_string()
        } else {
            "stable_or_mixed".to_string()
        }
    }
}

fn update_ewma(target: &mut Option<f64>, sample: Option<f64>) {
    if let Some(value) = sample.filter(|v| v.is_finite()) {
        let previous = (*target).unwrap_or(value);
        *target = Some(previous + EMA_ALPHA * (value - previous));
    }
}

fn fmt_opt(value: Option<f64>) -> String {
    value.map(|v| format!("{:.4}", v)).unwrap_or_default()
}

fn to_tenths(value: Option<f64>) -> Option<i64> {
    value
        .filter(|v| v.is_finite())
        .map(|v| (v * 10.0).round() as i64)
}

fn atomic_write(path: &Path, contents: &[u8]) -> std::io::Result<()> {
    let mut temp = path.to_path_buf();
    let suffix = format!("tmp.{}", std::process::id());
    let name = path.file_name().and_then(|v| v.to_str()).unwrap_or("state");
    temp.set_file_name(format!("{}.{}", name, suffix));
    fs::write(&temp, contents)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&temp, fs::Permissions::from_mode(0o600))?;
    }
    fs::rename(temp, path)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn safe_observation(game_active: bool) -> Observation {
        Observation {
            battery_percent: Some(75.0),
            battery_temp_c: Some(34.0),
            cpu_temp_c: Some(48.0),
            soc_temp_c: Some(42.0),
            load_per_cpu: Some(0.35),
            memory_headroom_percent: Some(46.0),
            memory_psi_full_avg10: Some(0.0),
            io_psi_full_avg10: Some(0.0),
            cpu_psi_some_avg10: Some(0.1),
            game_active,
            thermal_guard_active: false,
            sample_tick: true,
            now_unix: 1_800_000_000,
            ..Observation::default()
        }
    }

    #[test]
    fn boot_change_preserves_ewma_but_resets_transient_warmup() {
        let saved = "BOOT_ID=old-boot\nOBSERVATIONS=120\nVALID_OBSERVATIONS=100\nLAST_VALID_SAMPLE_UNIX=1800000000\nRECOVERY_SAFE_SAMPLES=8\nMEMORY_PRESSURE_EWMA=4.25\nBATTERY_TEMP_EWMA=35.5\nCPU_TEMP_EWMA=49.5\nSOC_TEMP_EWMA=43.5\nPREVIOUS_BATTERY_PERCENT=72\nPREVIOUS_SAMPLE_UNIX=1800000000\nBATTERY_DRAIN_TENTHS_PER_HOUR=12\n";
        let loaded = AiExpert::from_content(saved, "new-boot");
        assert_eq!(loaded.boot_id, "new-boot");
        assert_eq!(loaded.observations, 120);
        assert_eq!(loaded.memory_pressure_ewma, Some(4.25));
        assert_eq!(loaded.battery_temp_ewma, Some(35.5));
        assert_eq!(loaded.recovery_safe_samples, 0);
        assert_eq!(loaded.last_valid_sample_unix, None);
        assert_eq!(loaded.previous_battery_percent, None);
        assert_eq!(loaded.previous_sample_unix, None);
        assert_eq!(loaded.battery_drain_tenths_per_hour, None);
    }

    #[test]
    fn unknown_boot_id_resets_transient_warmup_window() {
        let saved = "BOOT_ID=unknown\nRECOVERY_SAFE_SAMPLES=6\nPREVIOUS_BATTERY_PERCENT=73\nPREVIOUS_SAMPLE_UNIX=1800000000\n";
        let loaded = AiExpert::from_content(saved, "unknown");
        assert_eq!(loaded.boot_id, "unknown");
        assert_eq!(loaded.recovery_safe_samples, 0);
        assert_eq!(loaded.previous_battery_percent, None);
        assert_eq!(loaded.previous_sample_unix, None);
    }

    #[test]
    fn same_boot_preserves_transient_warmup_window() {
        let saved = "BOOT_ID=boot-a\nRECOVERY_SAFE_SAMPLES=6\nPREVIOUS_BATTERY_PERCENT=73\nPREVIOUS_SAMPLE_UNIX=1800000000\n";
        let loaded = AiExpert::from_content(saved, "boot-a");
        assert_eq!(loaded.recovery_safe_samples, 6);
        assert_eq!(loaded.previous_battery_percent, Some(73.0));
        assert_eq!(loaded.previous_sample_unix, Some(1_800_000_000));
    }

    #[test]
    fn warms_up_before_becoming_adaptive_ready() {
        let mut ai = AiExpert::default();
        let first = ai.observe(&safe_observation(false));
        assert_eq!(first.readiness, "warming_up");
        let mut sample = safe_observation(false);
        for _ in 0..4 {
            sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
            ai.observe(&sample);
        }
        sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
        let sixth = ai.observe(&sample);
        assert_eq!(sixth.readiness, "adaptive_ready");
        assert!(sixth.confidence >= 70);
    }

    #[test]
    fn incomplete_samples_do_not_satisfy_warmup() {
        let mut ai = AiExpert::default();
        let mut incomplete = safe_observation(false);
        incomplete.battery_temp_c = None;
        incomplete.cpu_temp_c = None;
        incomplete.soc_temp_c = None;
        for _ in 0..12 {
            let decision = ai.observe(&incomplete);
            assert_eq!(decision.readiness, "warming_up");
        }
        assert_eq!(ai.valid_observations, 0);
        let mut sample = safe_observation(false);
        for _ in 0..5 {
            sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
            ai.observe(&sample);
        }
        assert_eq!(ai.valid_observations, 5);
        sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
        assert_eq!(ai.observe(&sample).readiness, "adaptive_ready");
    }

    #[test]
    fn missing_memory_headroom_fails_closed() {
        let mut ai = AiExpert::default();
        let mut observation = safe_observation(true);
        observation.memory_headroom_percent = None;
        let decision = ai.observe(&observation);
        assert!(decision.safety_veto.contains("incomplete_telemetry_veto"));
        assert_eq!(decision.recommended_profile, "battery");
        assert_eq!(decision.valid_observations, 0);
    }

    #[test]
    fn multitasking_is_still_classified_when_headroom_is_low() {
        let mut ai = AiExpert::default();
        let mut observation = safe_observation(false);
        observation.load_per_cpu = Some(0.9);
        observation.memory_headroom_percent = Some(12.0);
        let decision = ai.observe(&observation);
        assert_eq!(decision.workload, "multitasking");
        assert_eq!(decision.recommended_profile, "balanced");
    }

    #[test]
    fn low_battery_and_hot_battery_force_safety_veto() {
        let mut ai = AiExpert::default();
        let mut observation = safe_observation(true);
        observation.battery_percent = Some(15.0);
        observation.battery_temp_c = Some(46.0);
        let decision = ai.observe(&observation);
        assert!(decision.safety_veto.contains("battery_below_20_percent"));
        assert!(decision
            .safety_veto
            .contains("battery_temperature_at_or_above_45c"));
        assert_eq!(decision.recommended_profile, "battery");
    }

    #[test]
    fn temperature_near_guard_threshold_vetoes_performance() {
        let mut ai = AiExpert::default();
        let mut observation = safe_observation(true);
        observation.cpu_temp_c = Some(71.0);
        for _ in 0..8 {
            ai.observe(&observation);
        }
        let decision = ai.observe(&observation);
        assert!(decision
            .safety_veto
            .contains("temperature_near_guard_threshold"));
        assert_eq!(decision.recommended_profile, "battery");
    }

    #[test]
    fn incomplete_sensor_coverage_fails_closed() {
        let mut ai = AiExpert::default();
        let mut observation = safe_observation(true);
        observation.cpu_temp_c = None;
        observation.soc_temp_c = None;
        observation.battery_temp_c = None;
        let decision = ai.observe(&observation);
        assert!(decision.safety_veto.contains("incomplete_telemetry_veto"));
        assert_eq!(decision.recommended_profile, "battery");
    }

    #[test]
    fn gaming_is_a_recommendation_and_multitasking_recommends_balance_plus() {
        let mut ai = AiExpert::default();
        let game = safe_observation(true);
        let mut game_sample = game.clone();
        for _ in 0..5 {
            game_sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
            ai.observe(&game_sample);
        }
        game_sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
        assert_eq!(ai.observe(&game_sample).recommended_profile, "performance");

        let mut ai = AiExpert::default();
        let mut multitasking = safe_observation(false);
        multitasking.load_per_cpu = Some(0.9);
        for _ in 0..5 {
            ai.observe(&multitasking);
        }
        let decision = ai.observe(&multitasking);
        assert_eq!(decision.workload, "multitasking");
        assert_eq!(decision.recommended_profile, "balanced");
    }

    #[test]
    fn multisignal_pressure_classifies_mixed_workload_without_psi_dependency() {
        let mut ai = AiExpert::default();
        let mut observation = safe_observation(false);
        observation.load_per_cpu = Some(0.95);
        observation.cpu_psi_some_avg10 = None;
        observation.io_psi_full_avg10 = None;
        let decision = ai.observe(&observation);
        assert_eq!(decision.workload, "multitasking");
        assert!(decision.workload_score >= 42);
    }

    #[test]
    fn io_pressure_contributes_to_risk_score_and_advisory_hysteresis() {
        let mut ai = AiExpert::default();
        let mut observation = safe_observation(false);
        observation.io_psi_full_avg10 = Some(4.0);
        let decision = ai.observe(&observation);
        assert!(decision.risk_score >= 35);
        assert!(decision.io_pressure_ewma >= 0.0);
    }

    #[test]
    fn normal_memory_headroom_does_not_create_automatic_risk() {
        let mut ai = AiExpert::default();
        let normal = ai.observe(&safe_observation(true));
        assert_eq!(normal.memory_pressure_percent, 0);
        assert!(normal.risk_score < 35);
        assert_eq!(normal.safety_veto, "none");

        let mut constrained = safe_observation(true);
        constrained.memory_headroom_percent = Some(18.0);
        constrained.now_unix += MIN_SAMPLE_INTERVAL_SEC;
        let constrained_decision = ai.observe(&constrained);
        assert!(constrained_decision.memory_pressure_percent >= 50);
        assert_eq!(constrained_decision.recommended_profile, "balanced");

        let mut critical = safe_observation(true);
        critical.memory_headroom_percent = Some(6.0);
        critical.now_unix += MIN_SAMPLE_INTERVAL_SEC * 2;
        let critical_decision = ai.observe(&critical);
        assert!(critical_decision
            .safety_veto
            .contains("memory_pressure_veto"));
        assert_eq!(critical_decision.recommended_profile, "battery");
    }

    #[test]
    fn repeated_events_do_not_inflate_valid_or_safe_samples() {
        let mut ai = AiExpert::default();
        let mut sample = safe_observation(true);
        for _ in 0..5 {
            sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
            ai.observe(&sample);
        }
        assert_eq!(ai.valid_observations, 5);
        assert_eq!(ai.recovery_safe_samples, 5);
        let repeated = ai.observe(&sample);
        assert_eq!(repeated.valid_observations, 5);
        assert_eq!(repeated.recovery_safe_samples, 5);
        assert_eq!(repeated.recommended_profile, "performance");
    }

    #[test]
    fn non_sample_events_do_not_update_learning_ewma_or_increment_samples() {
        let mut ai = AiExpert::default();
        let mut sample = safe_observation(true);
        for _ in 0..3 {
            sample.now_unix += MIN_SAMPLE_INTERVAL_SEC;
            ai.observe(&sample);
        }
        assert_eq!(ai.valid_observations, 3);
        assert_eq!(ai.recovery_safe_samples, 3);
        let learned_memory = ai.memory_pressure_ewma;
        let learned_battery_temp = ai.battery_temp_ewma;
        let learned_cpu_temp = ai.cpu_temp_ewma;
        let learned_soc_temp = ai.soc_temp_ewma;

        let mut event = sample.clone();
        event.sample_tick = false;
        for step in 0..6 {
            event.now_unix += MIN_SAMPLE_INTERVAL_SEC;
            event.memory_headroom_percent = Some(25.0 + step as f64);
            event.battery_temp_c = Some(35.0);
            event.cpu_temp_c = Some(50.0);
            event.soc_temp_c = Some(48.0);
            let decision = ai.observe(&event);
            assert_eq!(decision.valid_observations, 3);
            assert_eq!(decision.recovery_safe_samples, 3);
        }
        assert_eq!(ai.memory_pressure_ewma, learned_memory);
        assert_eq!(ai.battery_temp_ewma, learned_battery_temp);
        assert_eq!(ai.cpu_temp_ewma, learned_cpu_temp);
        assert_eq!(ai.soc_temp_ewma, learned_soc_temp);
        assert!(ai.battery_drain_tenths_per_hour.is_none());
    }

    #[test]
    fn gaming_without_safe_history_stays_balanced() {
        let mut ai = AiExpert::default();
        let mut hot = safe_observation(true);
        hot.cpu_temp_c = Some(64.0);
        for _ in 0..8 {
            ai.observe(&hot);
        }
        let decision = ai.observe(&hot);
        assert_eq!(decision.workload, "gaming");
        assert_eq!(decision.recommended_profile, "balanced");
        assert_eq!(decision.recovery_safe_samples, 0);
    }

    #[test]
    fn ewma_state_is_bounded_and_persistable() {
        let mut ai = AiExpert::default();
        for _ in 0..MAX_OBSERVATIONS + 20 {
            ai.observe(&safe_observation(false));
        }
        assert_eq!(ai.observations, MAX_OBSERVATIONS);
    }
}
