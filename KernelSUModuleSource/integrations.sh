#!/system/bin/sh
# HanniBomb integrations: capability-gated LMK/VM, HanniTouch controller audit,
# legacy refresh-journal migration and charging-journal recovery helpers. Source from common.sh.
# This file intentionally does not import vendor scripts or blindly write
# undocumented touchscreen/charging nodes.

HMC_STATE=${HMC_STATE:-$DATA_DIR/memory_controller.state}
HMC_WHITELIST=${HMC_WHITELIST:-$DATA_DIR/memory_whitelist}
HMC_PID_STATE=${HMC_PID_STATE:-$DATA_DIR/memory_whitelist_applied.tsv}
HMC_APPLY_REPORT=${HMC_APPLY_REPORT:-$DATA_DIR/memory_controller_apply.status}

_hmc_apply_counters_reset() {
  _HMC_APPLY_ATTEMPTS=0
  _HMC_APPLY_SUCCESSES=0
  _HMC_APPLY_FAILURES=0
  _HMC_APPLY_SKIPPED=0
  _HMC_APPLY_CANCELLED=0
}

# Record every optional, capability-gated write. A failed optional control does
# not abort unrelated memory controls, but it can never be reported as Applied.
_hmc_apply_soft_continue() {
  _hmc_label=$1; shift
  _HMC_APPLY_ATTEMPTS=$((_HMC_APPLY_ATTEMPTS + 1))
  _hmc_skipped_before=${_HMC_APPLY_SKIPPED:-0}
  if "$@"; then
    if [ "${_HMC_APPLY_SKIPPED:-0}" -gt "$_hmc_skipped_before" ]; then return 0; fi
    _HMC_APPLY_SUCCESSES=$((_HMC_APPLY_SUCCESSES + 1))
    return 0
  else
    _hmc_rc=$?
  fi
  if [ "$_hmc_rc" -eq 2 ]; then
    _HMC_APPLY_CANCELLED=$((_HMC_APPLY_CANCELLED + 1))
    log "HanniMemory: $_hmc_label cancelled (rc=2); recovery journal retained"
    return 2
  fi
  _HMC_APPLY_FAILURES=$((_HMC_APPLY_FAILURES + 1))
  log "HanniMemory: $_hmc_label not applied (rc=$_hmc_rc); other independent memory controls will continue"
  return 0
}

_hmc_apply_skip() {
  _HMC_APPLY_SKIPPED=$((_HMC_APPLY_SKIPPED + 1))
  log "HanniMemory: optional control skipped: $*"
  return 0
}

_hmc_apply_report_write() {
  _hmc_status=$1 _hmc_stamp=$(date +%s 2>/dev/null)
  case "$_hmc_stamp" in ''|*[!0-9]*) _hmc_stamp=0 ;; esac
  mkdir -p "$DATA_DIR" 2>/dev/null || return 1
  _hmc_tmp="$HMC_APPLY_REPORT.tmp.$$"
  {
    printf 'STATUS=%s\n' "$_hmc_status"
    printf 'ATTEMPTS=%s\nSUCCESSES=%s\nFAILURES=%s\nSKIPPED=%s\nCANCELLED=%s\nTIMESTAMP=%s\n' \
      "${_HMC_APPLY_ATTEMPTS:-0}" "${_HMC_APPLY_SUCCESSES:-0}" "${_HMC_APPLY_FAILURES:-0}" \
      "${_HMC_APPLY_SKIPPED:-0}" "${_HMC_APPLY_CANCELLED:-0}" "$_hmc_stamp"
  } > "$_hmc_tmp" || { rm -f "$_hmc_tmp"; return 1; }
  chmod 600 "$_hmc_tmp" 2>/dev/null || :
  mv -f "$_hmc_tmp" "$HMC_APPLY_REPORT"
}

_hmc_apply_report_finish() {
  _hmc_status=$1 _hmc_rc=$2
  _hmc_apply_report_write "$_hmc_status" || log 'HanniMemory: unable to persist apply diagnostics'
  echo "MEMORY_CONTROLLER_APPLY_STATUS=$_hmc_status"
  echo "MEMORY_CONTROLLER_APPLY_ATTEMPTS=${_HMC_APPLY_ATTEMPTS:-0}"
  echo "MEMORY_CONTROLLER_APPLY_SUCCESSES=${_HMC_APPLY_SUCCESSES:-0}"
  echo "MEMORY_CONTROLLER_APPLY_FAILURES=${_HMC_APPLY_FAILURES:-0}"
  echo "MEMORY_CONTROLLER_APPLY_SKIPPED=${_HMC_APPLY_SKIPPED:-0}"
  echo "MEMORY_CONTROLLER_APPLY_CANCELLED=${_HMC_APPLY_CANCELLED:-0}"
  return "$_hmc_rc"
}
HBC_STATE=${HBC_STATE:-$DATA_DIR/bypass_charge.state}

_hb_map_kernel_path() {
  _hb_mkp=$1
  if [ -n "${HB_SYS_ROOT:-}" ] && [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    case "$_hb_mkp" in /sys/*) printf '%s%s' "$HB_SYS_ROOT" "${_hb_mkp#/sys}"; return ;; esac
  fi
  if [ -n "${HB_PROC_ROOT:-}" ] && [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ]; then
    case "$_hb_mkp" in /proc/*) printf '%s%s' "$HB_PROC_ROOT" "${_hb_mkp#/proc}"; return ;; esac
  fi
  printf '%s' "$_hb_mkp"
}

_hmc_state_get() {
  _hmc_g_type=$1 _hmc_g_key=$2
  [ -r "$HMC_STATE" ] || return 1
  awk -F '\t' -v t="$_hmc_g_type" -v k="$_hmc_g_key" '$1==t && $2==k {print $3 "\n" $4; found=1; exit} END {if(!found) exit 1}' "$HMC_STATE"
}

_hmc_state_put() {
  _hmc_p_type=$1 _hmc_p_key=$2 _hmc_p_orig=$3 _hmc_p_applied=$4
  _hmc_tmp="$HMC_STATE.tmp.$$"
  mkdir -p "$DATA_DIR" 2>/dev/null || return 1
  if [ -r "$HMC_STATE" ]; then
    awk -F '\t' -v t="$_hmc_p_type" -v k="$_hmc_p_key" -v o="$_hmc_p_orig" -v a="$_hmc_p_applied" 'BEGIN{OFS="\t"} $1==t && $2==k {if(!done){print t,k,o,a;done=1}next} {print} END{if(!done)print t,k,o,a}' "$HMC_STATE" > "$_hmc_tmp" || { rm -f "$_hmc_tmp"; return 1; }
  else
    printf '%s\t%s\t%s\t%s\n' "$_hmc_p_type" "$_hmc_p_key" "$_hmc_p_orig" "$_hmc_p_applied" > "$_hmc_tmp" || return 1
  fi
  chmod 600 "$_hmc_tmp" 2>/dev/null || :
  mv -f "$_hmc_tmp" "$HMC_STATE"
}

_hmc_apply_node() {
  hanni_module_shutdown_requested && { log "HanniMemory: node apply cancelled by module shutdown marker"; return 2; }
  _hmc_n_key=$1 _hmc_n_want=$2
  _hmc_n_path=$(_hb_map_kernel_path "$_hmc_n_key")
  [ -e "$_hmc_n_path" ] && [ -r "$_hmc_n_path" ] && [ -w "$_hmc_n_path" ] || { _hmc_apply_skip "node unavailable/unwritable: $_hmc_n_key"; return 0; }
  _hmc_n_current=$(tr -d '\r\n' < "$_hmc_n_path" 2>/dev/null)
  _hmc_n_saved=$(_hmc_state_get NODE "$_hmc_n_key" 2>/dev/null)
  _hmc_n_orig=$(printf '%s\n' "$_hmc_n_saved" | sed -n '1p')
  _hmc_n_last=$(printf '%s\n' "$_hmc_n_saved" | sed -n '2p')
  if [ -n "$_hmc_n_last" ] && [ "$_hmc_n_current" != "$_hmc_n_last" ]; then
    if [ -n "$_hmc_n_orig" ] && [ "$_hmc_n_current" = "$_hmc_n_orig" ]; then
      # Android/ROM restored the exact baseline we captured before Hanni applied
      # its value. This is a safe reacquisition, not an unknown third-party edit.
      log "HanniMemory: platform baseline restored; safely reacquiring $_hmc_n_key (baseline=$_hmc_n_orig)"
    else
      if [ "$_hmc_n_last" != "__EXTERNAL__" ]; then
        _hmc_state_put NODE "$_hmc_n_key" "$_hmc_n_orig" "__EXTERNAL__" || :
        log "HanniMemory: ownership surrendered to external writer: $_hmc_n_key (current=$_hmc_n_current, last=$_hmc_n_last)"
      fi
      return 1
    fi
  fi
  [ "$_hmc_n_current" = "$_hmc_n_want" ] && return 0
  [ -n "$_hmc_n_orig" ] || _hmc_n_orig=$_hmc_n_current
  _hmc_state_put NODE "$_hmc_n_key" "$_hmc_n_orig" "$_hmc_n_want" || return 1
  hanni_module_shutdown_requested && { log "HanniMemory: node write cancelled; recovery state retained"; return 2; }
  if ! printf '%s\n' "$_hmc_n_want" > "$_hmc_n_path" 2>/dev/null; then
    log "HanniMemory: write failed: $_hmc_n_key"
    return 1
  fi
  _hmc_n_check=$(tr -d '\r\n' < "$_hmc_n_path" 2>/dev/null)
  [ "$_hmc_n_check" = "$_hmc_n_want" ] || { log "HanniMemory: read-back mismatch at $_hmc_n_key (wanted=$_hmc_n_want got=$_hmc_n_check)"; return 1; }
  _hmc_state_put NODE "$_hmc_n_key" "$_hmc_n_orig" "$_hmc_n_want"
}

_hmc_apply_prop() {
  hanni_module_shutdown_requested && { log "HanniMemory: property apply cancelled by module shutdown marker"; return 2; }
  _hmc_p_key=$1 _hmc_p_want=$2
  command -v resetprop >/dev/null 2>&1 || { _hmc_apply_skip "resetprop unavailable for property $_hmc_p_key"; return 0; }
  _hmc_p_current=$(getprop "$_hmc_p_key" 2>/dev/null)
  _hmc_p_saved=$(_hmc_state_get PROP "$_hmc_p_key" 2>/dev/null)
  _hmc_p_orig=$(printf '%s\n' "$_hmc_p_saved" | sed -n '1p')
  _hmc_p_last=$(printf '%s\n' "$_hmc_p_saved" | sed -n '2p')
  if [ -n "$_hmc_p_last" ] && [ "$_hmc_p_current" != "$_hmc_p_last" ]; then
    _hmc_p_baseline=$_hmc_p_orig
    [ "$_hmc_p_baseline" = "__UNSET__" ] && _hmc_p_baseline=
    if [ "$_hmc_p_current" = "$_hmc_p_baseline" ]; then
      # Properties unset by default are treated as an empty baseline.
      log "HanniMemory: platform property baseline restored; safely reacquiring $_hmc_p_key"
    else
      if [ "$_hmc_p_last" != "__EXTERNAL__" ]; then
        _hmc_state_put PROP "$_hmc_p_key" "$_hmc_p_orig" "__EXTERNAL__" || :
        log "HanniMemory: property ownership surrendered to external writer: $_hmc_p_key"
      fi
      return 1
    fi
  fi
  [ "$_hmc_p_current" = "$_hmc_p_want" ] && return 0
  [ -n "$_hmc_p_orig" ] || { _hmc_p_orig=$_hmc_p_current; [ -n "$_hmc_p_orig" ] || _hmc_p_orig=__UNSET__; }
  _hmc_state_put PROP "$_hmc_p_key" "$_hmc_p_orig" "$_hmc_p_want" || return 1
  hanni_module_shutdown_requested && { log "HanniMemory: property write cancelled; recovery state retained"; return 2; }
  resetprop "$_hmc_p_key" "$_hmc_p_want" >/dev/null 2>&1 || return 1
  _hmc_p_check=$(getprop "$_hmc_p_key" 2>/dev/null)
  [ "$_hmc_p_check" = "$_hmc_p_want" ] || { log "HanniMemory: property read-back mismatch $_hmc_p_key"; return 1; }
  _hmc_state_put PROP "$_hmc_p_key" "$_hmc_p_orig" "$_hmc_p_want" || return 1
  _HMC_PROPERTIES_CHANGED=1
  return 0
}

_hmc_ram_mb() {
  _hmc_mi=$(_hb_map_kernel_path /proc/meminfo)
  awk '/^MemTotal:/ {print int($2/1024); exit}' "$_hmc_mi" 2>/dev/null
}

_hmc_ram_tier() {
  _hmc_mb=$(_hmc_ram_mb)
  case "$_hmc_mb" in ''|*[!0-9]*) echo unknown ;; *)
    if [ "$_hmc_mb" -lt 3072 ]; then echo low
    elif [ "$_hmc_mb" -lt 5120 ]; then echo mid
    else echo high; fi
  esac
}

_hmc_detect_kernel() {
  _hmc_classic=$(_hb_map_kernel_path /sys/module/lowmemorykiller/parameters/minfree)
  _hmc_psi=$(_hb_map_kernel_path /proc/pressure/memory)
  if [ -f "$_hmc_classic" ]; then echo classic_lmk
  elif [ -r "$_hmc_psi" ]; then echo psi_lmkd
  else echo legacy_lmkd; fi
}

_hmc_effective_profile() {
  case "${MEMORY_PROFILE:-auto}" in
    performance) echo performance ;;
    multitasking) echo multitasking ;;
    stability) echo stability ;;
    default) echo default ;;
    *)
      case "${SELECTED_PROFILE:-balanced}" in
        performance) echo performance ;;
        battery) echo default ;;
        # The unified Balance+ profile carries the former multitasking-aware VM preset.
        balanced) echo multitasking ;;
        *) echo stability ;;
      esac ;;
  esac
}

_hmc_apply_psi_props() {
  _hmc_mode=$1 _hmc_tier=$2
  case "$_hmc_mode:$_hmc_tier" in
    performance:low)  set -- 35 300 20 70 0 150 70 5 ;;
    performance:mid)  set -- 50 400 30 80 0 200 100 5 ;;
    performance:high) set -- 70 500 40 85 0 300 150 5 ;;
    stability:low)    set -- 55 400 100 85 1001 700 600 10 ;;
    stability:mid)    set -- 70 500 100 90 1001 900 800 10 ;;
    stability:high)   set -- 90 600 100 95 1001 1100 1000 10 ;;
    multitasking:low)  set -- 55 400 100 85 1001 700 600 10 ;;
    multitasking:mid)  set -- 70 500 100 90 1001 900 800 10 ;;
    multitasking:high) set -- 90 600 100 95 1001 1100 1000 10 ;;
    default:low)      set -- 80 600 100 90 1001 600 0 10 ;;
    default:mid)      set -- 100 700 100 95 1001 800 0 10 ;;
    default:high)     set -- 120 800 100 98 1001 1000 0 10 ;;
    *) return 1 ;;
  esac
  _hmc_partial=$1 _hmc_complete=$2 _hmc_thrashing=$3 _hmc_swap=$4 _hmc_low=$5 _hmc_medium=$6 _hmc_critical=$7 _hmc_decay=$8
  _hmc_apply_soft_continue ro.lmk.psi_partial_stall_ms _hmc_apply_prop ro.lmk.psi_partial_stall_ms "$_hmc_partial" || return 2
  _hmc_apply_soft_continue ro.lmk.psi_complete_stall_ms _hmc_apply_prop ro.lmk.psi_complete_stall_ms "$_hmc_complete" || return 2
  _hmc_apply_soft_continue ro.lmk.thrashing_limit _hmc_apply_prop ro.lmk.thrashing_limit "$_hmc_thrashing" || return 2
  _hmc_apply_soft_continue ro.lmk.swap_util_max _hmc_apply_prop ro.lmk.swap_util_max "$_hmc_swap" || return 2
  _hmc_apply_soft_continue ro.lmk.low _hmc_apply_prop ro.lmk.low "$_hmc_low" || return 2
  _hmc_apply_soft_continue ro.lmk.medium _hmc_apply_prop ro.lmk.medium "$_hmc_medium" || return 2
  _hmc_apply_soft_continue ro.lmk.critical _hmc_apply_prop ro.lmk.critical "$_hmc_critical" || return 2
  _hmc_apply_soft_continue ro.lmk.thrashing_limit_decay _hmc_apply_prop ro.lmk.thrashing_limit_decay "$_hmc_decay" || return 2
  _hmc_apply_soft_continue ro.lmk.use_psi _hmc_apply_prop ro.lmk.use_psi true || return 2
  _hmc_apply_soft_continue ro.lmk.use_minfree_levels _hmc_apply_prop ro.lmk.use_minfree_levels false || return 2
  if [ "$_hmc_mode" = performance ] || [ "$_hmc_mode" = default ]; then _hmc_kill_heaviest=true; else _hmc_kill_heaviest=false; fi
  _hmc_apply_soft_continue ro.lmk.kill_heaviest_task _hmc_apply_prop ro.lmk.kill_heaviest_task "$_hmc_kill_heaviest" || return 2
  return 0
}

_hmc_apply_legacy_props() {
  _hmc_mode=$1
  case "$_hmc_mode" in
    performance) set -- 0 200 100 true 30 ;;
    stability|multitasking) set -- 1001 900 800 false 100 ;;
    *) set -- 1001 800 0 true 100 ;;
  esac
  _hmc_apply_soft_continue ro.lmk.low _hmc_apply_prop ro.lmk.low "$1" || return 2
  _hmc_apply_soft_continue ro.lmk.medium _hmc_apply_prop ro.lmk.medium "$2" || return 2
  _hmc_apply_soft_continue ro.lmk.critical _hmc_apply_prop ro.lmk.critical "$3" || return 2
  _hmc_apply_soft_continue ro.lmk.kill_heaviest_task _hmc_apply_prop ro.lmk.kill_heaviest_task "$4" || return 2
  _hmc_apply_soft_continue ro.lmk.thrashing_limit _hmc_apply_prop ro.lmk.thrashing_limit "$5" || return 2
  _hmc_apply_soft_continue ro.lmk.use_psi _hmc_apply_prop ro.lmk.use_psi false || return 2
  _hmc_apply_soft_continue ro.lmk.use_minfree_levels _hmc_apply_prop ro.lmk.use_minfree_levels false || return 2
  return 0
}

_hmc_apply_classic_lmk() {
  _hmc_mode=$1 _hmc_tier=$2
  case "$_hmc_mode:$_hmc_tier" in
    performance:low)  _hmc_minfree=1024,2048,3072,4096,5120,7168 ;;
    stability:low)    _hmc_minfree=2048,3072,4096,6144,8192,10240 ;;
    default:low)      _hmc_minfree=3072,4096,6144,8192,10240,12288 ;;
    performance:mid)  _hmc_minfree=1024,2048,4096,6144,8192,10240 ;;
    stability:mid)    _hmc_minfree=3072,5120,8192,10240,14336,18432 ;;
    default:mid)      _hmc_minfree=4096,6144,10240,12288,16384,20480 ;;
    performance:high) _hmc_minfree=2048,4096,6144,8192,12288,16384 ;;
    stability:high)   _hmc_minfree=4096,6144,10240,14336,18432,22528 ;;
    multitasking:low) _hmc_minfree=2048,3072,4096,6144,8192,10240 ;;
    multitasking:mid) _hmc_minfree=3072,5120,8192,10240,14336,18432 ;;
    multitasking:high) _hmc_minfree=4096,6144,10240,14336,18432,22528 ;;
    default:high)     _hmc_minfree=5120,8192,12288,16384,20480,24576 ;;
    *) return 1 ;;
  esac
  _hmc_min_node=/sys/module/lowmemorykiller/parameters/minfree
  _hmc_adj_node=/sys/module/lowmemorykiller/parameters/adj
  _hmc_apply_soft_continue "$_hmc_min_node" _hmc_apply_node "$_hmc_min_node" "$_hmc_minfree" || return 2
  _hmc_apply_soft_continue "$_hmc_adj_node" _hmc_apply_node "$_hmc_adj_node" '0,1,2,4,9,15' || return 2
  return 0
}

_hmc_apply_vm() {
  _hmc_mode=$1 _hmc_ram=$2
  case "$_hmc_mode" in
    performance) _hmc_swap=60 _hmc_dirty=20 _hmc_bg=5 _hmc_vfs=200 ;;
    stability) _hmc_swap=100 _hmc_dirty=30 _hmc_bg=10 _hmc_vfs=100 ;;
    multitasking) _hmc_swap=90 _hmc_dirty=25 _hmc_bg=8 _hmc_vfs=110 ;;
    *) _hmc_swap=130 _hmc_dirty=40 _hmc_bg=15 _hmc_vfs=80 ;;
  esac
  if [ "$_hmc_ram" -lt 3072 ] 2>/dev/null; then
    _hmc_swap=$((_hmc_swap + 20)); _hmc_bg=$((_hmc_bg - 2)); [ "$_hmc_bg" -lt 2 ] && _hmc_bg=2
  fi
  _hmc_apply_soft_continue /proc/sys/vm/swappiness _hmc_apply_node /proc/sys/vm/swappiness "$_hmc_swap" || return 2
  _hmc_apply_soft_continue /proc/sys/vm/dirty_ratio _hmc_apply_node /proc/sys/vm/dirty_ratio "$_hmc_dirty" || return 2
  _hmc_apply_soft_continue /proc/sys/vm/dirty_background_ratio _hmc_apply_node /proc/sys/vm/dirty_background_ratio "$_hmc_bg" || return 2
  _hmc_apply_soft_continue /proc/sys/vm/vfs_cache_pressure _hmc_apply_node /proc/sys/vm/vfs_cache_pressure "$_hmc_vfs" || return 2
  return 0
}

_hmc_apply_zram_algorithm() {
  hanni_module_shutdown_requested && { log "HanniMemory: ZRAM apply cancelled by module shutdown marker"; return 2; }
  _hmc_mode=$1
  _hmc_comp=$(_hb_map_kernel_path /sys/block/zram0/comp_algorithm)
  _hmc_size=$(_hb_map_kernel_path /sys/block/zram0/disksize)
  [ -r "$_hmc_comp" ] && [ -w "$_hmc_comp" ] || { _hmc_apply_skip 'ZRAM compression node unavailable/unwritable'; return 0; }
  _hmc_bytes=$(cat "$_hmc_size" 2>/dev/null); case "$_hmc_bytes" in ''|*[!0-9]*) _hmc_apply_skip 'ZRAM disksize is not readable'; return 0 ;; esac
  [ "$_hmc_bytes" -eq 0 ] 2>/dev/null || { _hmc_apply_skip 'ZRAM already initialized; do not reinitialize or change live compression'; return 0; }
  case "$_hmc_mode" in performance) _hmc_want=lz4 ;; *) _hmc_want=zstd; grep -Eq '(^|[[:space:]])zstd([[:space:]]|$)' "$_hmc_comp" 2>/dev/null || _hmc_want=lz4 ;; esac
  grep -Eq "(^|[[:space:]])${_hmc_want}([[:space:]]|$)" "$_hmc_comp" 2>/dev/null || { _hmc_apply_skip "ZRAM algorithm $_hmc_want unsupported"; return 0; }
  _hmc_comp_text=$(cat "$_hmc_comp" 2>/dev/null)
  _hmc_comp_current=$(printf '%s\n' "$_hmc_comp_text" | sed -n 's/.*\[\([^]]*\)\].*/\1/p' | head -n 1)
  [ -n "$_hmc_comp_current" ] || { _hmc_apply_skip 'active ZRAM algorithm not exposed'; return 0; }
  _hmc_saved=$(_hmc_state_get ZRAM /sys/block/zram0/comp_algorithm 2>/dev/null)
  _hmc_orig=$(printf '%s\n' "$_hmc_saved" | sed -n '1p')
  _hmc_last=$(printf '%s\n' "$_hmc_saved" | sed -n '2p')
  if [ -n "$_hmc_last" ] && [ "$_hmc_comp_current" != "$_hmc_last" ]; then _hmc_apply_skip 'ZRAM ownership transferred to external writer'; return 0; fi
  [ "$_hmc_comp_current" = "$_hmc_want" ] && return 0
  [ -n "$_hmc_orig" ] || _hmc_orig=$_hmc_comp_current
  _hmc_state_put ZRAM /sys/block/zram0/comp_algorithm "$_hmc_orig" "$_hmc_want" || return 1
  hanni_module_shutdown_requested && { log "HanniMemory: ZRAM write cancelled; recovery state retained"; return 2; }
  printf '%s\n' "$_hmc_want" > "$_hmc_comp" 2>/dev/null || return 1
  _hmc_after=$(cat "$_hmc_comp" 2>/dev/null | sed -n 's/.*\[\([^]]*\)\].*/\1/p' | head -n 1)
  [ "$_hmc_after" = "$_hmc_want" ] || { log "HanniMemory: ZRAM algorithm read-back mismatch ($_hmc_after)"; return 1; }
  _hmc_state_put ZRAM /sys/block/zram0/comp_algorithm "$_hmc_orig" "$_hmc_want"
}

_hmc_maybe_reinit_lmkd() {
  [ "${_HMC_PROPERTIES_CHANGED:-0}" = 1 ] || return 0
  _HMC_PROPERTIES_CHANGED=0
  _hmc_lmkd_state=$(getprop init.svc.lmkd 2>/dev/null)
  [ "$_hmc_lmkd_state" = running ] || { log "HanniMemory: LMKD reinit skipped; service state=${_hmc_lmkd_state:-unknown}"; return 0; }
  command -v setprop >/dev/null 2>&1 || { _hmc_apply_skip 'LMKD reinit: setprop unavailable'; return 0; }
  hanni_module_shutdown_requested && return 2
  setprop lmkd.reinit 1 >/dev/null 2>&1 || { log 'HanniMemory: LMKD reinit request failed; existing service state preserved'; return 1; }
  return 0
}

hanni_memory_controller_apply() {
  hanni_module_shutdown_requested && { log "HanniMemory apply cancelled: module shutdown marker detected"; return 2; }
  load_config
  if [ "$ENABLE_MEMORY_CONTROLLER" != 1 ]; then
    hanni_memory_controller_restore
    _hmc_restore_rc=$?
    [ "$_hmc_restore_rc" -eq 0 ] || { _hmc_apply_counters_reset; _hmc_apply_report_write restore_pending || :; echo 'MEMORY_CONTROLLER_APPLY_STATUS=restore_pending'; return "$_hmc_restore_rc"; }
    _hmc_apply_counters_reset
    _hmc_apply_report_write disabled || log 'HanniMemory: unable to persist disabled status report'
    echo 'MEMORY_CONTROLLER_APPLY_STATUS=disabled'
    return 0
  fi
  if ! domain_conflict_guard memory 'HanniMemory/LMK controller'; then
    _hmc_apply_counters_reset
    _HMC_APPLY_SKIPPED=1
    _hmc_apply_report_write blocked_conflict || :
    echo 'MEMORY_CONTROLLER_APPLY_STATUS=blocked_conflict'
    echo 'MEMORY_CONTROLLER_APPLY_ATTEMPTS=0'
    echo 'MEMORY_CONTROLLER_APPLY_SUCCESSES=0'
    echo 'MEMORY_CONTROLLER_APPLY_FAILURES=0'
    echo 'MEMORY_CONTROLLER_APPLY_SKIPPED=1'
    return 3
  fi
  _hmc_apply_counters_reset
  HANNIBOMB_FAST_SENSORS=1 select_profile
  _hmc_mode=$(_hmc_effective_profile)
  _hmc_tier=$(_hmc_ram_tier)
  _hmc_ram=$(_hmc_ram_mb); case "$_hmc_ram" in ''|*[!0-9]*) _hmc_ram=0 ;; esac
  _hmc_kernel=$(_hmc_detect_kernel)
  log "HanniMemory: apply mode=$_hmc_mode kernel=$_hmc_kernel RAM=${_hmc_ram}MB tier=$_hmc_tier"
  _HMC_PROPERTIES_CHANGED=0
  _hmc_domain_rc=0
  case "$_hmc_kernel" in
    psi_lmkd) if _hmc_apply_psi_props "$_hmc_mode" "$_hmc_tier"; then :; else _hmc_domain_rc=$?; fi ;;
    legacy_lmkd) if _hmc_apply_legacy_props "$_hmc_mode"; then :; else _hmc_domain_rc=$?; fi ;;
    classic_lmk) if _hmc_apply_classic_lmk "$_hmc_mode" "$_hmc_tier"; then :; else _hmc_domain_rc=$?; fi ;;
    *) _hmc_apply_skip "unrecognized memory engine $_hmc_kernel" ;;
  esac
  if [ "$_hmc_domain_rc" -eq 2 ]; then _hmc_apply_report_finish cancelled 2; return $?; fi
  if [ "$_hmc_domain_rc" -ne 0 ]; then
    _HMC_APPLY_ATTEMPTS=$((_HMC_APPLY_ATTEMPTS + 1))
    _HMC_APPLY_FAILURES=$((_HMC_APPLY_FAILURES + 1))
    log "HanniMemory: memory engine profile mapping/application failed (rc=$_hmc_domain_rc)"
  fi
  _hmc_apply_soft_continue 'LMKD reinitialization' _hmc_maybe_reinit_lmkd || return 2
  if _hmc_apply_vm "$_hmc_mode" "$_hmc_ram"; then :; else
    _hmc_vm_rc=$?
    if [ "$_hmc_vm_rc" -eq 2 ]; then _hmc_apply_report_finish cancelled 2; return $?; fi
    _HMC_APPLY_ATTEMPTS=$((_HMC_APPLY_ATTEMPTS + 1))
    _HMC_APPLY_FAILURES=$((_HMC_APPLY_FAILURES + 1))
    log "HanniMemory: VM profile application failed (rc=$_hmc_vm_rc)"
  fi
  _hmc_apply_soft_continue 'ZRAM algorithm' _hmc_apply_zram_algorithm "$_hmc_mode" || return 2
  if [ "$ENABLE_MEMORY_WHITELIST" = 1 ]; then
    _hmc_apply_soft_continue 'application whitelist' hanni_memory_whitelist_tick || return 2
  fi
  if [ "${_HMC_APPLY_CANCELLED:-0}" -gt 0 ]; then _hmc_apply_report_finish cancelled 2; return $?; fi
  if [ "${_HMC_APPLY_FAILURES:-0}" -gt 0 ]; then
    if [ "${_HMC_APPLY_SUCCESSES:-0}" -gt 0 ]; then _hmc_apply_report_finish partial 1; else _hmc_apply_report_finish failed 1; fi
    return $?
  fi
  if [ "${_HMC_APPLY_SUCCESSES:-0}" -gt 0 ]; then
    if [ "${_HMC_APPLY_SKIPPED:-0}" -gt 0 ]; then _hmc_apply_report_finish applied_with_skips 0; return $?; fi
    _hmc_apply_report_finish applied 0; return $?
  fi
  _hmc_apply_report_finish unsupported 1
}

hanni_memory_controller_tick() {
  hanni_module_shutdown_requested && return 2
  load_config
  [ "$ENABLE_MEMORY_CONTROLLER" = 1 ] || return 0
  _hmc_kernel=$(_hmc_detect_kernel)
  _hmc_mode=$(_hmc_effective_profile)
  _hmc_psi=$(_hb_map_kernel_path /proc/pressure/memory)
  [ "$_hmc_kernel" = psi_lmkd ] && [ "$_hmc_mode" != performance ] && [ -r "$_hmc_psi" ] || return 0
  _hmc_pressure=$(awk '/^some / {for(i=1;i<=NF;i++) if($i ~ /^avg10=/){sub(/^avg10=/,"",$i); print $i; exit}}' "$_hmc_psi" 2>/dev/null)
  case "$_hmc_pressure" in ''|*[!0-9.]*) return 0 ;; esac
  _hmc_base=100; [ "$_hmc_mode" = default ] && _hmc_base=130
  _hmc_swap=$(awk -v p="$_hmc_pressure" -v b="$_hmc_base" 'BEGIN{if(p<5)v=b+20;else if(p<25)v=b;else v=b-30;if(v<10)v=10;if(v>200)v=200;printf "%d",v}')
  if _hmc_apply_node /proc/sys/vm/swappiness "$_hmc_swap"; then
    log "HanniMemory: PSI avg10=$_hmc_pressure%, dynamic swappiness=$_hmc_swap"
    return 0
  else
    _hmc_tick_rc=$?
  fi
  log "HanniMemory: PSI dynamic swappiness not applied (rc=$_hmc_tick_rc)"
  return "$_hmc_tick_rc"
}

_hmc_apply_whitelist_pid() {
  hanni_module_shutdown_requested && return 2
  _hmc_pid=$1 _hmc_pkg=$2
  _hmc_adj="/proc/$_hmc_pid/oom_score_adj"
  [ -r "$_hmc_adj" ] && [ -w "$_hmc_adj" ] || return 1
  _hmc_uid=$(awk '$1=="Uid:" {print $2; exit}' "/proc/$_hmc_pid/status" 2>/dev/null)
  case "$_hmc_uid" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_hmc_uid" -ge 10000 ] 2>/dev/null || return 1
  _hmc_cmd=$(tr '\000' ' ' < "/proc/$_hmc_pid/cmdline" 2>/dev/null)
  case "$_hmc_cmd" in "$_hmc_pkg"|"$_hmc_pkg":*|"$_hmc_pkg"\ *) ;; *) return 1 ;; esac
  _hmc_current=$(cat "$_hmc_adj" 2>/dev/null); case "$_hmc_current" in -?[0-9]*) ;; *) return 1 ;; esac
  _hmc_saved=$(awk -F '\t' -v p="$_hmc_pid" '$1==p {print $2 "\n" $3 "\n" $4 "\n" $5; exit}' "$HMC_PID_STATE" 2>/dev/null)
  _hmc_saved_pkg=$(printf '%s\n' "$_hmc_saved" | sed -n '1p')
  _hmc_saved_uid=$(printf '%s\n' "$_hmc_saved" | sed -n '2p')
  _hmc_orig=$(printf '%s\n' "$_hmc_saved" | sed -n '3p')
  _hmc_last=$(printf '%s\n' "$_hmc_saved" | sed -n '4p')
  if [ -n "$_hmc_last" ] && { [ "$_hmc_current" != "$_hmc_last" ] || [ "$_hmc_saved_pkg" != "$_hmc_pkg" ] || [ "$_hmc_saved_uid" != "$_hmc_uid" ]; }; then return 1; fi
  [ "$_hmc_current" = -1000 ] && return 0
  [ -n "$_hmc_orig" ] || _hmc_orig=$_hmc_current
  [ -f "$HMC_PID_STATE" ] || : > "$HMC_PID_STATE"
  _hmc_tmp="$HMC_PID_STATE.tmp.$$"
  awk -F '\t' -v p="$_hmc_pid" -v pkg="$_hmc_pkg" -v uid="$_hmc_uid" -v o="$_hmc_orig" 'BEGIN{OFS="\t"} $1!=p {print} END{print p,pkg,uid,o,-1000}' "$HMC_PID_STATE" 2>/dev/null > "$_hmc_tmp"
  printf '%s\n' -1000 > "$_hmc_adj" 2>/dev/null || { rm -f "$_hmc_tmp"; return 1; }
  [ "$(cat "$_hmc_adj" 2>/dev/null)" = -1000 ] || { rm -f "$_hmc_tmp"; return 1; }
  chmod 600 "$_hmc_tmp" 2>/dev/null || :; mv -f "$_hmc_tmp" "$HMC_PID_STATE"
  log "HanniMemory whitelist: pinned $_hmc_pkg uid=$_hmc_uid pid=$_hmc_pid"
  return 0
}

hanni_memory_whitelist_tick() {
  hanni_module_shutdown_requested && return 2
  load_config
  [ "$ENABLE_MEMORY_WHITELIST" = 1 ] && [ -r "$HMC_WHITELIST" ] || return 0
  command -v pgrep >/dev/null 2>&1 || { log 'HanniMemory whitelist: pgrep unavailable'; return 1; }
  _hmc_tick_failed=0
  while IFS= read -r _hmc_pkg || [ -n "$_hmc_pkg" ]; do
    case "$_hmc_pkg" in ''|\#*) continue ;; *[!A-Za-z0-9._]*) continue ;; esac
    printf '%s' "$_hmc_pkg" | grep -Eq '^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$' || continue
    pm path "$_hmc_pkg" >/dev/null 2>&1 || continue
    for _hmc_pid in $(pgrep -f "^${_hmc_pkg}(:|$)" 2>/dev/null); do
      case "$_hmc_pid" in ''|*[!0-9]*) continue ;; esac
      if _hmc_apply_whitelist_pid "$_hmc_pid" "$_hmc_pkg"; then :; else
        _hmc_tick_rc=$?
        [ "$_hmc_tick_rc" -ne 2 ] || return 2
        _hmc_tick_failed=1
      fi
    done
  done < "$HMC_WHITELIST"
  [ "$_hmc_tick_failed" = 0 ] || return 1
  return 0
}

hanni_memory_whitelist_save() {
  _hmc_csv=${1:-}
  case "$_hmc_csv" in *[!A-Za-z0-9_.,]*) echo 'ERROR=Invalid whitelist characters'; return 2 ;; esac
  _hmc_tmp="$HMC_WHITELIST.tmp.$$"
  : > "$_hmc_tmp" || return 1
  if [ -n "$_hmc_csv" ]; then
    _hmc_oldifs=$IFS; IFS=,
    for _hmc_pkg in $_hmc_csv; do
      printf '%s' "$_hmc_pkg" | grep -Eq '^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$' || { IFS=$_hmc_oldifs; rm -f "$_hmc_tmp"; echo 'ERROR=Invalid package ID'; return 2; }
      pm path "$_hmc_pkg" >/dev/null 2>&1 || { IFS=$_hmc_oldifs; rm -f "$_hmc_tmp"; echo "ERROR=Package not installed: $_hmc_pkg"; return 1; }
      printf '%s\n' "$_hmc_pkg" >> "$_hmc_tmp"
    done
    IFS=$_hmc_oldifs
  fi
  sort -u "$_hmc_tmp" -o "$_hmc_tmp" 2>/dev/null || :
  chmod 600 "$_hmc_tmp" 2>/dev/null || :
  mv -f "$_hmc_tmp" "$HMC_WHITELIST" || return 1
  echo 'MEMORY_WHITELIST_SAVED=1'
  echo "MEMORY_WHITELIST_COUNT=$(wc -l < "$HMC_WHITELIST" 2>/dev/null | tr -d ' ')"
  if hanni_memory_whitelist_tick; then
    echo 'MEMORY_WHITELIST_APPLY_STATUS=applied'
  else
    _hmc_save_rc=$?
    if [ "$_hmc_save_rc" -eq 2 ]; then echo 'MEMORY_WHITELIST_APPLY_STATUS=cancelled'; else echo 'MEMORY_WHITELIST_APPLY_STATUS=partial'; fi
    return "$_hmc_save_rc"
  fi
}

hanni_memory_whitelist_restore() {
  [ -r "$HMC_PID_STATE" ] || return 0
  _hmc_restore_failed=0
  _hmc_tmp="$HMC_PID_STATE.tmp.$$"; : > "$_hmc_tmp" || return 1
  _hmc_tab=$(printf '\t')
  while IFS="$_hmc_tab" read -r _hmc_pid _hmc_pkg _hmc_uid _hmc_orig _hmc_last; do
    case "$_hmc_pid:$_hmc_uid" in *[!0-9:]*) continue ;; esac
    _hmc_adj="/proc/$_hmc_pid/oom_score_adj"
    # A vanished process or PID reused by another uid/package is not ours to touch.
    [ -r "$_hmc_adj" ] && [ -w "$_hmc_adj" ] || continue
    _hmc_live_uid=$(awk '$1=="Uid:" {print $2; exit}' "/proc/$_hmc_pid/status" 2>/dev/null)
    _hmc_live_cmd=$(tr '\000' ' ' < "/proc/$_hmc_pid/cmdline" 2>/dev/null)
    [ "$_hmc_live_uid" = "$_hmc_uid" ] || continue
    case "$_hmc_live_cmd" in "$_hmc_pkg"|"$_hmc_pkg":*|"$_hmc_pkg"\ *) ;; *) continue ;; esac
    _hmc_current=$(cat "$_hmc_adj" 2>/dev/null)
    if [ "$_hmc_current" = "$_hmc_last" ]; then
      if printf '%s\n' "$_hmc_orig" > "$_hmc_adj" 2>/dev/null; then
        _hmc_check=$(cat "$_hmc_adj" 2>/dev/null)
        if [ "$_hmc_check" != "$_hmc_orig" ]; then
          _hmc_restore_failed=1
          printf '%s\t%s\t%s\t%s\t%s\n' "$_hmc_pid" "$_hmc_pkg" "$_hmc_uid" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"
        fi
      else
        _hmc_restore_failed=1
        printf '%s\t%s\t%s\t%s\t%s\n' "$_hmc_pid" "$_hmc_pkg" "$_hmc_uid" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"
      fi
    else
      # A different live value belongs to Android/OEM/another module; leave it untouched.
      log "HanniMemory whitelist restore: external value preserved for pid=$_hmc_pid"
    fi
  done < "$HMC_PID_STATE"
  if [ -s "$_hmc_tmp" ]; then
    mv -f "$_hmc_tmp" "$HMC_PID_STATE" || return 1
  else
    rm -f "$_hmc_tmp" "$HMC_PID_STATE"
  fi
  [ "$_hmc_restore_failed" = 0 ] || { log 'HanniMemory whitelist restore remains pending'; return 1; }
  return 0
}

hanni_memory_whitelist_status() {
  _hmc_count=0
  if [ -r "$HMC_WHITELIST" ]; then
    _hmc_count=$(grep -cve '^[[:space:]]*$' "$HMC_WHITELIST" 2>/dev/null || echo 0)
  fi
  case "$_hmc_count" in ''|*[!0-9]*) _hmc_count=0 ;; esac

  _hmc_applied_count=0
  if [ -r "$HMC_PID_STATE" ]; then
    _hmc_applied_count=$(wc -l < "$HMC_PID_STATE" 2>/dev/null | tr -d ' ')
  fi
  case "$_hmc_applied_count" in ''|*[!0-9]*) _hmc_applied_count=0 ;; esac

  _hmc_packages=
  if [ -r "$HMC_WHITELIST" ]; then
    _hmc_packages=$(tr '\n' ',' < "$HMC_WHITELIST" 2>/dev/null | sed 's/,$//')
  fi
  echo "ENABLE_MEMORY_WHITELIST=$ENABLE_MEMORY_WHITELIST"
  echo "MEMORY_WHITELIST_COUNT=$_hmc_count"
  echo "MEMORY_WHITELIST_APPLIED_COUNT=$_hmc_applied_count"
  echo "MEMORY_WHITELIST_PACKAGES=$_hmc_packages"
}

hanni_memory_controller_restore() {
  _hmc_restore_pending=0
  if [ ! -r "$HMC_STATE" ]; then
    hanni_memory_whitelist_restore || _hmc_restore_pending=1
    if [ "$_hmc_restore_pending" = 1 ]; then echo 'MEMORY_CONTROLLER_RESTORE=pending_whitelist'; return 1; fi
    echo 'MEMORY_CONTROLLER_RESTORE=already_clean'; return 0
  fi
  _hmc_tmp="$HMC_STATE.restore.$$"; : > "$_hmc_tmp" || return 1
  _hmc_tab=$(printf '\t')
  while IFS="$_hmc_tab" read -r _hmc_type _hmc_key _hmc_orig _hmc_last; do
    [ -n "$_hmc_type" ] || continue
    if [ "$_hmc_type" = NODE ]; then
      _hmc_path=$(_hb_map_kernel_path "$_hmc_key")
      [ -r "$_hmc_path" ] && [ -w "$_hmc_path" ] || { _hmc_restore_pending=1; printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"; continue; }
      _hmc_now=$(tr -d '\r\n' < "$_hmc_path" 2>/dev/null)
      if [ "$_hmc_now" = "$_hmc_last" ]; then
        if printf '%s\n' "$_hmc_orig" > "$_hmc_path" 2>/dev/null; then
          _hmc_check=$(tr -d '\r\n' < "$_hmc_path" 2>/dev/null)
          [ "$_hmc_check" = "$_hmc_orig" ] || { _hmc_restore_pending=1; log "HanniMemory restore: NODE read-back mismatch for $_hmc_key"; printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"; }
        else
          _hmc_restore_pending=1
          log "HanniMemory restore: NODE write failed for $_hmc_key"
          printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"
        fi
      else
        log "HanniMemory restore: external value preserved for $_hmc_key"
      fi
    elif [ "$_hmc_type" = ZRAM ]; then
      _hmc_path=$(_hb_map_kernel_path "$_hmc_key")
      _hmc_size=$(_hb_map_kernel_path /sys/block/zram0/disksize)
      _hmc_bytes=$(cat "$_hmc_size" 2>/dev/null)
      _hmc_now=$(cat "$_hmc_path" 2>/dev/null | sed -n 's/.*\[\([^]]*\)\].*/\1/p' | head -n 1)
      if [ "$_hmc_bytes" = 0 ] && [ "$_hmc_now" = "$_hmc_last" ] && [ -w "$_hmc_path" ]; then
        if printf '%s\n' "$_hmc_orig" > "$_hmc_path" 2>/dev/null; then
          _hmc_check=$(cat "$_hmc_path" 2>/dev/null | sed -n 's/.*\[\([^]]*\)\].*/\1/p' | head -n 1)
          [ "$_hmc_check" = "$_hmc_orig" ] || { _hmc_restore_pending=1; log "HanniMemory restore: ZRAM read-back mismatch ($_hmc_check)"; printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"; }
        else
          _hmc_restore_pending=1
          log "HanniMemory restore: ZRAM write failed for $_hmc_key"
          printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"
        fi
      elif [ "$_hmc_bytes" != 0 ] || [ "$_hmc_now" = "$_hmc_last" ]; then
        _hmc_restore_pending=1
        log "HanniMemory restore: ZRAM remains pending until it is uninitialized and Hanni-owned"
        printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"
      else
        log "HanniMemory restore: external ZRAM algorithm preserved for $_hmc_key"
      fi
    elif [ "$_hmc_type" = PROP ]; then
      _hmc_now=$(getprop "$_hmc_key" 2>/dev/null)
      if [ "$_hmc_now" = "$_hmc_last" ]; then
        if ! command -v resetprop >/dev/null 2>&1; then
          _hmc_restore_pending=1
          log "HanniMemory restore: resetprop unavailable; retained $_hmc_key journal"
          printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"
          continue
        fi
        if [ "$_hmc_orig" = __UNSET__ ]; then
          resetprop -d "$_hmc_key" >/dev/null 2>&1 || { _hmc_restore_pending=1; log "HanniMemory restore: property delete failed for $_hmc_key"; printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"; continue; }
          _hmc_check=$(getprop "$_hmc_key" 2>/dev/null)
          [ -z "$_hmc_check" ] || { _hmc_restore_pending=1; log "HanniMemory restore: property delete read-back mismatch for $_hmc_key"; printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"; }
        else
          resetprop "$_hmc_key" "$_hmc_orig" >/dev/null 2>&1 || { _hmc_restore_pending=1; log "HanniMemory restore: property write failed for $_hmc_key"; printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"; continue; }
          _hmc_check=$(getprop "$_hmc_key" 2>/dev/null)
          [ "$_hmc_check" = "$_hmc_orig" ] || { _hmc_restore_pending=1; log "HanniMemory restore: property read-back mismatch for $_hmc_key"; printf '%s\t%s\t%s\t%s\n' "$_hmc_type" "$_hmc_key" "$_hmc_orig" "$_hmc_last" >> "$_hmc_tmp"; }
        fi
      else
        log "HanniMemory restore: external property preserved for $_hmc_key"
      fi
    fi
  done < "$HMC_STATE"
  if [ -s "$_hmc_tmp" ]; then
    mv -f "$_hmc_tmp" "$HMC_STATE" || return 1
    _hmc_restore_pending=1
    echo 'MEMORY_CONTROLLER_RESTORE=pending_external_or_unavailable'
  else
    rm -f "$_hmc_tmp" "$HMC_STATE"
    echo 'MEMORY_CONTROLLER_RESTORE=restored'
  fi
  hanni_memory_whitelist_restore || _hmc_restore_pending=1
  if [ "$_hmc_restore_pending" = 1 ]; then return 1; fi
  return 0
}
hanni_memory_controller_status() {
  load_config
  _hmc_kernel=$(_hmc_detect_kernel); _hmc_mode=$(_hmc_effective_profile); _hmc_tier=$(_hmc_ram_tier)
  _hmc_swappiness=$(_hb_map_kernel_path /proc/sys/vm/swappiness)
  _hmc_sw=$(cat "$_hmc_swappiness" 2>/dev/null); [ -n "$_hmc_sw" ] || _hmc_sw=unknown
  _hmc_min=$(_hb_map_kernel_path /sys/module/lowmemorykiller/parameters/minfree)
  _hmc_min_val=$(cat "$_hmc_min" 2>/dev/null | tr '\n' ','); [ -n "$_hmc_min_val" ] || _hmc_min_val=not_exposed
  echo "ENABLE_MEMORY_CONTROLLER=$ENABLE_MEMORY_CONTROLLER"
  echo "MEMORY_PROFILE=$MEMORY_PROFILE"
  echo "MEMORY_CONTROLLER_KERNEL=$_hmc_kernel"
  echo "MEMORY_CONTROLLER_PROFILE=$_hmc_mode"
  echo "MEMORY_CONTROLLER_RAM_TIER=$_hmc_tier"
  echo "MEMORY_CONTROLLER_SWAPPINESS=$_hmc_sw"
  echo "MEMORY_CONTROLLER_CLASSIC_MINFREE=$_hmc_min_val"
  _hmc_journal_records=0
  if [ -s "$HMC_STATE" ]; then _hmc_journal_records=$(wc -l < "$HMC_STATE" 2>/dev/null | tr -d ' '); fi
  case "$_hmc_journal_records" in ''|*[!0-9]*) _hmc_journal_records=0 ;; esac
  _hmc_runtime_state=disabled
  if [ "$ENABLE_MEMORY_CONTROLLER" = 1 ]; then
    if [ "$_hmc_journal_records" -gt 0 ]; then _hmc_runtime_state=active_or_partially_applied
    else _hmc_runtime_state=enabled_no_verified_write_yet; fi
  elif [ "$_hmc_journal_records" -gt 0 ]; then
    _hmc_runtime_state=restore_pending
  fi
  echo "MEMORY_CONTROLLER_STATUS=$_hmc_runtime_state"
  if [ -r "$HMC_APPLY_REPORT" ]; then
    while IFS='=' read -r _hmc_status_key _hmc_status_value; do
      case "$_hmc_status_key" in STATUS) echo "MEMORY_CONTROLLER_LAST_APPLY_STATUS=$_hmc_status_value" ;; ATTEMPTS|SUCCESSES|FAILURES|SKIPPED|CANCELLED|TIMESTAMP) echo "MEMORY_CONTROLLER_LAST_APPLY_${_hmc_status_key}=$_hmc_status_value" ;; esac
    done < "$HMC_APPLY_REPORT"
  else
    echo 'MEMORY_CONTROLLER_LAST_APPLY_STATUS=not_run'
  fi
  echo "MEMORY_CONTROLLER_JOURNAL_PRESENT=$([ -s "$HMC_STATE" ] && echo 1 || echo 0)"
  echo "MEMORY_CONTROLLER_JOURNAL_RECORDS=$_hmc_journal_records"
  hanni_memory_whitelist_status
}

_hbc_read() {
  _hbc_node=$(_hb_map_kernel_path /sys/devices/platform/charger/bypass_charger)
  [ -r "$_hbc_node" ] || return 1
  _hbc_val=$(tr -d '\r\n' < "$_hbc_node" 2>/dev/null)
  case "$_hbc_val" in 0|1) printf '%s' "$_hbc_val" ;; *) return 1 ;; esac
}

hanni_bypass_charge_restore() {
  [ -r "$HBC_STATE" ] || { echo 'BYPASS_CHARGE_RESTORE=already_clean'; return 0; }
  domain_conflict_guard charging 'bypass charge restore' || { echo 'BYPASS_CHARGE_RESTORE=conflict_pending'; return 1; }
  _hbc_original=$(sed -n 's/^ORIGINAL=//p' "$HBC_STATE" | head -n 1)
  _hbc_last=$(sed -n 's/^APPLIED=//p' "$HBC_STATE" | head -n 1)
  _hbc_current=$(_hbc_read 2>/dev/null)
  if [ -n "$_hbc_current" ] && [ "$_hbc_current" = "$_hbc_last" ]; then
    _hbc_node=$(_hb_map_kernel_path /sys/devices/platform/charger/bypass_charger)
    printf '%s\n' "$_hbc_original" > "$_hbc_node" 2>/dev/null || { echo 'BYPASS_CHARGE_RESTORE=write_failed'; return 1; }
    [ "$(_hbc_read 2>/dev/null)" = "$_hbc_original" ] || { echo 'BYPASS_CHARGE_RESTORE=readback_failed'; return 1; }
    rm -f "$HBC_STATE"
    echo 'BYPASS_CHARGE_RESTORE=restored'
  else
    echo 'BYPASS_CHARGE_RESTORE=external_value_preserved'
    return 1
  fi
}


# Compare Android peak_refresh_rate numerically. Settings providers may return
# 90, 90.0 or 90.00 for the same configured refresh mode.
# Build194 retires the imported TouchEnhancer refresh-unlock behavior.
# Keep only a one-time, compare-and-restore migration for a value recorded by
# earlier HanniBomb builds. Never raise peak_refresh_rate here.
LEGACY_TOUCH_REFRESH_STATE=${LEGACY_TOUCH_REFRESH_STATE:-$DATA_DIR/touch_enhancer_refresh.state}

_legacy_touch_rate_valid() {
  _ltr_value=${1:-}
  printf '%s\n' "$_ltr_value" | grep -Eq '^[0-9]+([.][0-9]+)?$' || return 1
  awk -v n="$_ltr_value" 'BEGIN { exit (n >= 1 && n <= 1000) ? 0 : 1 }' 2>/dev/null
}

_legacy_touch_rate_equal() {
  _ltr_a=${1:-} _ltr_b=${2:-}
  _legacy_touch_rate_valid "$_ltr_a" && _legacy_touch_rate_valid "$_ltr_b" || return 1
  awk -v a="$_ltr_a" -v b="$_ltr_b" 'BEGIN { d=a-b; if(d<0)d=-d; exit (d < 0.005) ? 0 : 1 }' 2>/dev/null
}

hanni_legacy_touch_refresh_restore() {
  [ -r "$LEGACY_TOUCH_REFRESH_STATE" ] || { echo 'LEGACY_TOUCH_REFRESH=not_present'; return 0; }
  domain_conflict_guard display 'legacy TouchEnhancer migration restore' || {
    echo 'LEGACY_TOUCH_REFRESH=conflict_pending'
    return 1
  }
  _ltr_original=$(sed -n 's/^ORIGINAL=//p' "$LEGACY_TOUCH_REFRESH_STATE" 2>/dev/null | head -n 1)
  _ltr_applied=$(sed -n 's/^APPLIED=//p' "$LEGACY_TOUCH_REFRESH_STATE" 2>/dev/null | head -n 1)
  _ltr_current=$(settings get system peak_refresh_rate 2>/dev/null)
  _legacy_touch_rate_valid "$_ltr_original" && _legacy_touch_rate_valid "$_ltr_applied" || {
    echo 'LEGACY_TOUCH_REFRESH=invalid_journal_preserved'
    return 1
  }
  if _legacy_touch_rate_equal "$_ltr_current" "$_ltr_original"; then
    rm -f "$LEGACY_TOUCH_REFRESH_STATE"
    echo 'LEGACY_TOUCH_REFRESH=already_original'
    return 0
  fi
  if ! _legacy_touch_rate_equal "$_ltr_current" "$_ltr_applied"; then
    # A user/OEM/other module changed the value after TouchEnhancer. Do not
    # overwrite that state; retire the stale migration hint only.
    rm -f "$LEGACY_TOUCH_REFRESH_STATE"
    echo 'LEGACY_TOUCH_REFRESH=external_value_preserved'
    return 0
  fi
  settings put system peak_refresh_rate "$_ltr_original" >/dev/null 2>&1 || {
    echo 'LEGACY_TOUCH_REFRESH=write_failed_journal_retained'
    return 1
  }
  _ltr_readback=$(settings get system peak_refresh_rate 2>/dev/null)
  _legacy_touch_rate_equal "$_ltr_readback" "$_ltr_original" || {
    echo 'LEGACY_TOUCH_REFRESH=readback_failed_journal_retained'
    return 1
  }
  rm -f "$LEGACY_TOUCH_REFRESH_STATE"
  echo 'LEGACY_TOUCH_REFRESH=restored'
  log "Build194: retired legacy TouchEnhancer peak refresh value restored to $_ltr_original Hz"
  return 0
}

# Build197 Legacy Refresh Unlock: optional Android display preference only.
# Uses explicit display modes from dumpsys + public Settings keys. It never writes
# touchscreen sampling, IRQ, controller registers, or debug.sf properties.
HANNI_DISPLAY_REFRESH_STATE=${HANNI_DISPLAY_REFRESH_STATE:-$DATA_DIR/hanni_display_refresh.state}

hanni_display_refresh_read_supported_max() {
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_DISPLAY_DUMP_FILE:-}" ] && [ -r "$HB_DISPLAY_DUMP_FILE" ]; then
    _hdr_dump=$(cat "$HB_DISPLAY_DUMP_FILE" 2>/dev/null)
  else
    _hdr_dump=$(dumpsys display 2>/dev/null)
  fi
  printf '%s\n' "$_hdr_dump" | grep -E 'DisplayMode|supportedModes|SupportedModes|supportedDisplayModes|mSupportedModes|availableModes|refreshRate|refresh_rate' | \
    grep -oE '(fps|refreshRate|refresh_rate)[=:][[:space:]]*[0-9]+([.][0-9]+)?' | \
    sed -E 's/.*[=:][[:space:]]*//' | awk 'BEGIN{m=0} $1+0>=50 && $1+0<=240 && $1+0>m {m=$1+0} END {if(m>0) printf "%d\n", int(m+0.5); else print "unknown"}'
}

_hanni_refresh_setting_get() {
  _hrs_key=$1
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SETTINGS_ROOT:-}" ]; then
    _hrs_file="$HB_SETTINGS_ROOT/system/$_hrs_key"
    [ -r "$_hrs_file" ] && cat "$_hrs_file" || printf 'null\n'
  else
    settings get system "$_hrs_key" 2>/dev/null
  fi
}
_hanni_refresh_setting_put() {
  _hrs_key=$1 _hrs_value=$2
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SETTINGS_ROOT:-}" ]; then
    mkdir -p "$HB_SETTINGS_ROOT/system" || return 1
    printf '%s\n' "$_hrs_value" > "$HB_SETTINGS_ROOT/system/$_hrs_key"
  else settings put system "$_hrs_key" "$_hrs_value" >/dev/null 2>&1; fi
}
_hanni_refresh_setting_delete() {
  _hrs_key=$1
  if [ "${HANNIBOMB_TEST_MODE:-0}" = 1 ] && [ -n "${HB_SETTINGS_ROOT:-}" ]; then
    rm -f "$HB_SETTINGS_ROOT/system/$_hrs_key"
  else settings delete system "$_hrs_key" >/dev/null 2>&1; fi
}
_hanni_refresh_numeric() {
  case "${1:-}" in ''|null|*[!0-9.]* ) return 1 ;; esac
  awk -v n="$1" 'BEGIN {exit (n>=0 && n<=240) ? 0 : 1}' 2>/dev/null
}
_hanni_refresh_equal() {
  _hre_a=$1 _hre_b=$2
  _hanni_refresh_numeric "$_hre_a" && _hanni_refresh_numeric "$_hre_b" || return 1
  awk -v a="$_hre_a" -v b="$_hre_b" 'BEGIN {d=a-b; if(d<0)d=-d; exit(d<0.01)?0:1}' 2>/dev/null
}

hanni_display_refresh_status() {
  _hdr_max=$(hanni_display_refresh_read_supported_max)
  _hdr_user=$(_hanni_refresh_setting_get user_refresh_rate)
  _hdr_peak=$(_hanni_refresh_setting_get peak_refresh_rate)
  _hdr_current=$_hdr_user
  _hanni_refresh_numeric "$_hdr_current" || _hdr_current=$_hdr_peak
  _hanni_refresh_numeric "$_hdr_current" || _hdr_current=unknown
  _hdr_state=off
  if [ -r "$HANNI_DISPLAY_REFRESH_STATE" ]; then
    _hdr_state=active
    _hdr_user_applied=$(sed -n 's/^APPLIED_USER=//p' "$HANNI_DISPLAY_REFRESH_STATE" 2>/dev/null | head -n 1)
    _hdr_peak_applied=$(sed -n 's/^APPLIED_PEAK=//p' "$HANNI_DISPLAY_REFRESH_STATE" 2>/dev/null | head -n 1)
    if { [ "$_hdr_user_applied" != skip ] && [ -n "$_hdr_user_applied" ] && ! _hanni_refresh_equal "$_hdr_user" "$_hdr_user_applied"; } ||
       { [ "$_hdr_peak_applied" != skip ] && [ -n "$_hdr_peak_applied" ] && ! _hanni_refresh_equal "$_hdr_peak" "$_hdr_peak_applied"; }; then
      _hdr_state=external_change_preserved
    fi
  elif [ "$ENABLE_HANNI_REFRESH_UNLOCK" = 1 ]; then
    if [ "$_hdr_max" != unknown ] && _hanni_refresh_numeric "$_hdr_current" && awk -v c="$_hdr_current" -v m="$_hdr_max" 'BEGIN{exit(c+0>=m+0)?0:1}'; then
      _hdr_state=already_at_max
    else _hdr_state=pending_or_unsupported; fi
  fi
  printf 'REFRESH_UNLOCK_STATUS=%s\nREFRESH_UNLOCK_MAX_SUPPORTED=%s\nREFRESH_UNLOCK_CURRENT=%s\nREFRESH_UNLOCK_USER_SETTING=%s\nREFRESH_UNLOCK_PEAK_SETTING=%s\n' \
    "$_hdr_state" "$_hdr_max" "$_hdr_current" "${_hdr_user:-null}" "${_hdr_peak:-null}"
}

hanni_display_refresh_restore() {
  [ -r "$HANNI_DISPLAY_REFRESH_STATE" ] || { echo 'REFRESH_UNLOCK_RESTORE=not_present'; return 0; }
  domain_conflict_guard display 'Hanni Legacy Refresh Unlock restore' || { echo 'REFRESH_UNLOCK_RESTORE=conflict_pending'; return 1; }
  _hdr_failed=0
  for _hdr_key in user peak; do
    case "$_hdr_key" in user) _hdr_field=USER ;; peak) _hdr_field=PEAK ;; esac
    _hdr_applied=$(sed -n "s/^APPLIED_${_hdr_field}=//p" "$HANNI_DISPLAY_REFRESH_STATE" 2>/dev/null | head -n 1)
    _hdr_original=$(sed -n "s/^ORIGINAL_${_hdr_field}=//p" "$HANNI_DISPLAY_REFRESH_STATE" 2>/dev/null | head -n 1)
    [ "$_hdr_applied" = skip ] && continue
    [ -n "$_hdr_applied" ] && [ -n "$_hdr_original" ] || { _hdr_failed=1; continue; }
    _hdr_current=$(_hanni_refresh_setting_get "${_hdr_key}_refresh_rate")
    if [ "$_hdr_original" = unset ]; then
      case "$_hdr_current" in ''|null) continue ;; esac
    elif _hanni_refresh_equal "$_hdr_current" "$_hdr_original"; then continue
    fi
    if ! _hanni_refresh_equal "$_hdr_current" "$_hdr_applied"; then
      log "Hanni refresh restore preserved external ${_hdr_key}_refresh_rate=$_hdr_current"
      continue
    fi
    if [ "$_hdr_original" = unset ]; then
      _hanni_refresh_setting_delete "${_hdr_key}_refresh_rate" || { _hdr_failed=1; continue; }
      _hdr_check=$(_hanni_refresh_setting_get "${_hdr_key}_refresh_rate")
      case "$_hdr_check" in ''|null) ;; *) _hdr_failed=1 ;; esac
    else
      _hanni_refresh_setting_put "${_hdr_key}_refresh_rate" "$_hdr_original" || { _hdr_failed=1; continue; }
      _hdr_check=$(_hanni_refresh_setting_get "${_hdr_key}_refresh_rate")
      _hanni_refresh_equal "$_hdr_check" "$_hdr_original" || _hdr_failed=1
    fi
  done
  if [ "$_hdr_failed" = 1 ]; then echo 'REFRESH_UNLOCK_RESTORE=failed_journal_retained'; return 1; fi
  rm -f "$HANNI_DISPLAY_REFRESH_STATE" || return 1
  echo 'REFRESH_UNLOCK_RESTORE=restored_or_external_values_preserved'
  log 'Hanni Legacy Refresh Unlock restored owned display settings; external values preserved'
  return 0
}

hanni_display_refresh_apply() {
  hanni_module_shutdown_requested && { echo 'ERROR=Refresh unlock cancelled by module shutdown'; return 2; }
  # The Manager action itself is the explicit opt-in. Do not require the saved
  # preference to be ON before executing the action that turns it ON.
  if [ -r "$HANNI_DISPLAY_REFRESH_STATE" ]; then
    _hdr_state=$(hanni_display_refresh_status | sed -n 's/^REFRESH_UNLOCK_STATUS=//p')
    case "$_hdr_state" in
      active|external_change_preserved)
        set_config ENABLE_HANNI_REFRESH_UNLOCK 1 || return 1
        echo "REFRESH_UNLOCK=$_hdr_state"
        echo "REFRESH_UNLOCK_MAX_SUPPORTED=$(hanni_display_refresh_read_supported_max)"
        return 0 ;;
    esac
  fi
  domain_conflict_guard display 'Hanni Legacy Refresh Unlock apply' || { echo 'ERROR=Display control conflict detected; no refresh setting changed'; return 1; }
  _hdr_max=$(hanni_display_refresh_read_supported_max)
  case "$_hdr_max" in ''|unknown|*[!0-9]*) echo 'ERROR=No verifiable Android display mode found; no refresh setting changed'; return 1 ;; esac
  _hdr_user=$(_hanni_refresh_setting_get user_refresh_rate)
  _hdr_peak=$(_hanni_refresh_setting_get peak_refresh_rate)
  _hanni_refresh_numeric "$_hdr_user" || _hdr_user=unset
  _hanni_refresh_numeric "$_hdr_peak" || _hdr_peak=unset
  _hdr_current=0
  [ "$_hdr_user" = unset ] || _hdr_current=$(awk -v n="$_hdr_user" 'BEGIN{printf "%d",int(n+0.5)}')
  [ "$_hdr_peak" = unset ] || { _hdr_n=$(awk -v n="$_hdr_peak" 'BEGIN{printf "%d",int(n+0.5)}'); [ "$_hdr_n" -le "$_hdr_current" ] 2>/dev/null || _hdr_current=$_hdr_n; }
  if [ "$_hdr_max" -le "$_hdr_current" ] 2>/dev/null; then
    set_config ENABLE_HANNI_REFRESH_UNLOCK 1 || return 1
    echo "REFRESH_UNLOCK=already_at_max"; echo "REFRESH_UNLOCK_MAX_SUPPORTED=$_hdr_max"; return 0
  fi
  _hdr_orig_user=$_hdr_user _hdr_orig_peak=$_hdr_peak
  _hdr_apply_user=$_hdr_max _hdr_apply_peak=$_hdr_max
  _hdr_tmp="$HANNI_DISPLAY_REFRESH_STATE.tmp.$$"
  if ! { printf 'VERSION=1\nMAX_SUPPORTED=%s\nORIGINAL_USER=%s\nAPPLIED_USER=%s\nORIGINAL_PEAK=%s\nAPPLIED_PEAK=%s\n' \
      "$_hdr_max" "$_hdr_orig_user" "$_hdr_apply_user" "$_hdr_orig_peak" "$_hdr_apply_peak"; } > "$_hdr_tmp" ||
     ! chmod 600 "$_hdr_tmp" 2>/dev/null || ! mv -f "$_hdr_tmp" "$HANNI_DISPLAY_REFRESH_STATE" 2>/dev/null; then
    rm -f "$_hdr_tmp"; echo 'ERROR=Refresh recovery journal could not be committed; no setting changed'; return 1
  fi
  _hdr_failed=0
  _hanni_refresh_setting_put user_refresh_rate "$_hdr_max" || _hdr_failed=1
  _hanni_refresh_setting_put peak_refresh_rate "$_hdr_max" || _hdr_failed=1
  _hdr_read_user=$(_hanni_refresh_setting_get user_refresh_rate)
  _hdr_read_peak=$(_hanni_refresh_setting_get peak_refresh_rate)
  _hanni_refresh_equal "$_hdr_read_user" "$_hdr_max" || _hdr_failed=1
  _hanni_refresh_equal "$_hdr_read_peak" "$_hdr_max" || _hdr_failed=1
  if [ "$_hdr_failed" = 1 ]; then
    hanni_display_refresh_restore >/dev/null 2>&1 || log 'Refresh unlock rollback pending; journal retained'
    echo 'ERROR=Display setting apply/read-back failed; rollback requested'
    return 1
  fi
  set_config ENABLE_HANNI_REFRESH_UNLOCK 1 || { hanni_display_refresh_restore >/dev/null 2>&1 || :; return 1; }
  echo "REFRESH_UNLOCK=applied"; echo "REFRESH_UNLOCK_MAX_SUPPORTED=$_hdr_max"; echo 'REFRESH_UNLOCK_BACKEND=Android Settings; touch driver unchanged'
  return 0
}

hanni_display_refresh_disable() {
  hanni_display_refresh_restore || return 1
  set_config ENABLE_HANNI_REFRESH_UNLOCK 0 || return 1
  echo 'REFRESH_UNLOCK=disabled_and_restored'
  return 0
}

hanni_touch_status() {
  _ht_sdk=$(getprop ro.build.version.sdk 2>/dev/null); [ -n "$_ht_sdk" ] || _ht_sdk=unknown
  _ht_touch_sys=$(touch_sys_root 2>/dev/null)
  _ht_input_name=not_detected _ht_input_multi=0
  for _ht_input_dir in "$_ht_touch_sys"/class/input/input*; do
    [ -d "$_ht_input_dir" ] || continue
    _ht_candidate_name=$(cat "$_ht_input_dir/name" 2>/dev/null)
    [ -n "$_ht_candidate_name" ] || continue
    if touch_input_has_multitouch "$_ht_input_dir"; then
      _ht_input_name=$_ht_candidate_name
      _ht_input_multi=1
      break
    fi
  done
  echo "HANNITOUCH_SDK=$_ht_sdk"
  echo "HANNI_TOUCH_INPUT_DEVICE=$_ht_input_name"
  echo "HANNI_TOUCH_MULTITOUCH=$_ht_input_multi"
  _ht_runtime_node=$(touch_runtime_node 2>/dev/null || :)
  echo "HANNI_TOUCH_RUNTIME_PM_AVAILABLE=$([ -n "$_ht_runtime_node" ] && echo 1 || echo 0)"
  echo "HANNI_TOUCH_RUNTIME_ENABLED=${ENABLE_TOUCH_RUNTIME_ON:-0}"
  echo "HANNI_TOUCH_REFRESH_CONTROL=not_used_by_hannitouch"
  echo "LEGACY_TOUCH_REFRESH_JOURNAL=$([ -r "$LEGACY_TOUCH_REFRESH_STATE" ] && echo pending || echo clean)"
  # Touch driver game mode, sampling rate, IRQ and controller registers remain
  # read-only unless a device-specific ABI is separately validated.
  echo 'HANNI_TOUCH_DRIVER_GAME_MODE=read_only_unverified'
  echo 'HANNI_TOUCH_SAMPLING_RATE=read_only_unverified'
  echo "TOUCH_SF_VSYNC_EVENT_PHASE_OFFSET_NS=$(getprop ro.surface_flinger.vsync_event_phase_offset_ns 2>/dev/null | tr -cd '0-9-')"
  echo "TOUCH_SF_VSYNC_SF_EVENT_PHASE_OFFSET_NS=$(getprop ro.surface_flinger.vsync_sf_event_phase_offset_ns 2>/dev/null | tr -cd '0-9-')"
  echo "TOUCH_SF_PRESENT_TIME_OFFSET_NS=$(getprop ro.surface_flinger.present_time_offset_from_vsync_ns 2>/dev/null | tr -cd '0-9-')"
  echo "TOUCH_SF_SET_TOUCH_TIMER_MS=$(getprop ro.surface_flinger.set_touch_timer_ms 2>/dev/null | tr -cd '0-9-')"
}


