#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 - "$ROOT" <<'PYTEST'
from pathlib import Path
import sys
root=Path(sys.argv[1])
main=(root/'KernelSUModuleSource/core-next/src/main.rs').read_text()
ai=(root/'KernelSUModuleSource/core-next/src/ai.rs').read_text()
sup=(root/'KernelSUModuleSource/core-supervisor.sh').read_text()
manager=(root/'AndroidProject/app/src/main/assets/appui/index.html').read_text()
module_ui=(root/'KernelSUModuleSource/companion/appui/index.html').read_text()
cargo=(root/'KernelSUModuleSource/core-next/Cargo.toml').read_text()
lock=(root/'KernelSUModuleSource/core-next/Cargo.lock').read_text()
ci=(root/'.github/workflows/ci.yml').read_text()
packager=(root/'tools/package_kernelsu_module.py').read_text()
builder=(root/'tools/build-core-next-ci.sh').read_text()
termux_release=(root/'tools/build-termux-release.sh').read_text()
manifest_tool=(root/'tools/update_source_manifest.py').read_text()
assert 'hanni-core/0.5.0-next' in main
assert 'version = "0.5.0"' in cargo and 'name = "hanni-core-next"\nversion = "0.5.0"' in lock
assert 'bounded_multisignal_online_ema_v3' in ai
assert 'CORE_AI_WORKLOAD_SCORE' in main and 'CORE_AI_CPU_PRESSURE_EWMA' in main
assert 'CORE_AI_IO_PRESSURE_EWMA' in main
fast=main[main.index('fn refresh_and_persist'):main.index('    fn write_event_state')]
assert 'if !sample_tick' in fast and 'return Ok(())' in fast
assert 'collect_observation(&self.state, true)' in fast
assert 'read_meminfo_pair()' in main
assert 'Sensor sampling is deliberately paused while a game owns the foreground' in sup
assert 'if [ "$CORE_SELECTED" = next ] && ! core_game_context_active' in sup
assert 'const STATUS_AUTO_REFRESH_MS=15000;' in manager
assert 'blur(3px) saturate(118%)' in manager
assert 'HANNI_CORE_AI_WORKLOAD_SCORE' in manager and 'HANNI_CORE_AI_IO_PRESSURE_EWMA' in manager
assert manager == module_ui
assert manager.rfind('Hanni UI responsiveness profile') > manager.rfind('</style>') - 1800
assert 'tools/build-core-next-ci.sh' in ci and 'ndk;27.2.12479018' in ci
assert 'bash "$ROOT/KernelSUModuleSource/build-core-next-termux.sh"' in termux_release
assert termux_release.index('build-core-next-termux.sh') < termux_release.index('update_source_manifest.py" --check')
assert 'cargo build --locked' in builder and 'aarch64-linux-android' in builder
assert '"target"' in manifest_tool and '**/target/' in (root/'.gitignore').read_text()
assert 'hanni-core/0.5.0-next' in packager and 'stale or mismatched CoreNext binary' in packager
print('PASS: CoreNext v0.5 cached-event path, multi-signal telemetry, game sampling pause, and lightweight Manager UI contracts')
PYTEST
