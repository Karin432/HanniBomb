#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/hb-profile-merge-$$
mkdir -p "$TMP/module" "$TMP/data"
cp "$ROOT/KernelSUModuleSource/"*.sh "$TMP/module/"
cp "$ROOT/KernelSUModuleSource/config.conf" "$TMP/module/config.conf"
: > "$TMP/data/ai_battery_guard.latch"
: > "$TMP/data/ai_thermal_guard.latch"
cleanup() {
  wait || :
  rm -rf "$TMP"
}
trap cleanup EXIT HUP INT TERM
export HANNIBOMB_TEST_MODE=1 HANNIBOMB_MODDIR="$TMP/module" HANNIBOMB_DATA_DIR="$TMP/data"
. "$ROOT/KernelSUModuleSource/common.sh"
CONFIG="$TMP/module/config.conf"

# Upgrade migration: when the active old profile was Multitasking, retain its governor.
printf 'MODE=manual\nPROFILE=multitasking\nGOVERNOR_BALANCED=schedutil\nGOVERNOR_MULTITASKING=ondemand\nMEMORY_PROFILE=auto\n' > "$CONFIG"
load_config
[ "$PROFILE" = balanced ] || { echo "FAIL: legacy Multitasking profile was not normalized: $PROFILE"; exit 1; }
[ "$GOVERNOR_BALANCED" = schedutil ] || { echo 'FAIL: load_config did not read explicit Balance governor'; exit 1; }
hanni_profile_unification_migrate_v1 || { echo 'FAIL: one-time Balance+ migration failed'; exit 1; }
load_config
select_profile
[ "$PROFILE" = balanced ] && [ "$SELECTED_PROFILE" = balanced ] || { echo 'FAIL: old Multitasking selection did not migrate to Balance+'; exit 1; }
[ "$GOVERNOR_BALANCED" = ondemand ] || { echo "FAIL: active legacy Multitasking governor was not preserved: $GOVERNOR_BALANCED"; exit 1; }
[ -f "$TMP/data/profile_unification_v1.applied" ] || { echo 'FAIL: migration marker missing'; exit 1; }
echo 'PASS: one-time migration preserves the active legacy Multitasking profile and governor as Balance+'

# When Balance was selected, its explicit governor wins over the legacy value.
printf 'MODE=manual\nPROFILE=balanced\nGOVERNOR_BALANCED=conservative\nGOVERNOR_MULTITASKING=ondemand\n' > "$CONFIG"
rm -f "$TMP/data/profile_unification_v1.applied"
hanni_profile_unification_migrate_v1 || { echo 'FAIL: Balance-selected migration failed'; exit 1; }
load_config
[ "$GOVERNOR_BALANCED" = conservative ] || { echo 'FAIL: explicit active Balance governor was overwritten'; exit 1; }
echo 'PASS: explicit Balance governor wins when Balance was the active legacy profile'

# The one-time marker must not overwrite changes made after migration.
set_config GOVERNOR_BALANCED schedutil || { echo 'FAIL: post-migration Balance+ change rejected'; exit 1; }
hanni_profile_unification_migrate_v1 || { echo 'FAIL: idempotent migration call failed'; exit 1; }
load_config
[ "$GOVERNOR_BALANCED" = schedutil ] || { echo 'FAIL: migration re-applied an old governor after its marker was set'; exit 1; }
echo 'PASS: migration marker prevents later profile/governor preferences from being overwritten'

# Both configuration APIs accept the old alias but persist only the canonical profile.
set_config PROFILE multitasking || { echo 'FAIL: legacy profile setter alias rejected'; exit 1; }
[ "$(awk -F= '$1=="PROFILE" {print $2}' "$CONFIG")" = balanced ] || { echo 'FAIL: setter did not canonicalize legacy profile'; exit 1; }
set_config_pair MODE manual PROFILE multitasking || { echo 'FAIL: atomic legacy profile alias rejected'; exit 1; }
load_config
[ "$MODE" = manual ] && [ "$PROFILE" = balanced ] || { echo 'FAIL: atomic profile setter did not canonicalize Balance+'; exit 1; }

after=$(grep -c '^PROFILE=multitasking$' "$CONFIG" || true)
[ "$after" = 0 ] || { echo 'FAIL: legacy profile persisted after API update'; exit 1; }
echo 'PASS: set_config and set_config_pair normalize legacy profile aliases to Balance+'

# The old governor key is an API alias for the shared Balance+ governor.
printf 'MODE=manual\nPROFILE=balanced\nGOVERNOR_BALANCED=schedutil\n' > "$CONFIG"
set_config GOVERNOR_MULTITASKING ondemand || { echo 'FAIL: legacy governor setter alias rejected'; exit 1; }
load_config
[ "$GOVERNOR_BALANCED" = ondemand ] || { echo 'FAIL: legacy governor setter did not update Balance+'; exit 1; }
[ "$(awk -F= '$1=="GOVERNOR_BALANCED" {print $2}' "$CONFIG")" = ondemand ] || { echo 'FAIL: shared Balance+ governor not persisted'; exit 1; }
echo 'PASS: legacy governor setter routes to the shared Balance+ baseline'

# HanniMemory's independent optional VM/LMKD profile must remain supported.
set_config MEMORY_PROFILE multitasking || { echo 'FAIL: HanniMemory Multitasking preset was removed'; exit 1; }
load_config
[ "$MEMORY_PROFILE" = multitasking ] || { echo 'FAIL: HanniMemory Multitasking preset no longer loads'; exit 1; }
. "$ROOT/KernelSUModuleSource/integrations.sh"
SELECTED_PROFILE=balanced MEMORY_PROFILE=auto
[ "$(_hmc_effective_profile)" = multitasking ] || { echo 'FAIL: Balance+ auto mapping to optional HanniMemory profile missing'; exit 1; }
echo 'PASS: optional HanniMemory Multitasking preset remains independently available'

# Manager and WebUI expose one CPU profile only; legacy words are aliases.
UI="$ROOT/KernelSUModuleSource/companion/appui/index.html"
grep -q 'data-profile="balanced">Balance+' "$UI" || { echo 'FAIL: Balance+ button missing'; exit 1; }
! grep -q 'data-profile="multitasking"' "$UI" || { echo 'FAIL: second Multitasking CPU profile button remains'; exit 1; }
! grep -q 'manualMultitaskingGovernor' "$UI" || { echo 'FAIL: separate Multitasking governor picker remains'; exit 1; }
! grep -q 'data-hanni-ai="profile:multitasking"' "$UI" || { echo 'FAIL: duplicate Hanni AI profile action remains'; exit 1; }
grep -q "multitasking|multitugas" "$UI" || { echo 'FAIL: natural-language legacy term no longer aliases Balance+'; exit 1; }
grep -q 'case "\$cfg_value" in multitasking) cfg_value=balanced' "$ROOT/KernelSUModuleSource/common.sh" || { echo 'FAIL: config writer does not normalize the legacy alias'; exit 1; }
grep -q 'HANNI_PROFILE_GOVERNOR_MULTITASKING=\$GOVERNOR_BALANCED' "$ROOT/KernelSUModuleSource/manager-api.sh" || { echo 'FAIL: legacy Manager status field is not mapped to Balance+'; exit 1; }
echo 'PASS: WebUI, Hanni AI, Manager API and config expose the single Balance+ profile'
