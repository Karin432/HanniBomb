#!/system/bin/sh
# HanniBomb Build165 hardware capability discovery. Strictly read-only on device.
# Output: /data/local/tmp/hannibomb-build165-capability.txt
umask 077
case "$0" in */*) MODDIR=${0%/*} ;; *) MODDIR=${HANNIBOMB_MODDIR:-${MODDIR:-.}} ;; esac
export MODDIR HANNIBOMB_MODDIR="$MODDIR"
if [ "$(id -u 2>/dev/null)" != 0 ]; then
  echo 'ERROR=Run with su/root: su -c sh /data/adb/modules/hannibomb/hardware-capability.sh' >&2
  exit 1
fi
DATA_DIR=/data/local/tmp/hannibomb-build165-audit
export HANNIBOMB_DATA_DIR="$DATA_DIR"
if ! mkdir -p "$DATA_DIR" 2>/dev/null || ! chmod 700 "$DATA_DIR" 2>/dev/null; then
  echo 'ERROR=Could not create isolated diagnostic directory.' >&2
  exit 1
fi
if [ ! -f "$DATA_DIR/config.conf" ]; then
  cp "$MODDIR/config.conf" "$DATA_DIR/config.conf" 2>/dev/null || { echo 'ERROR=Could not seed isolated diagnostic config.' >&2; exit 1; }
  chmod 600 "$DATA_DIR/config.conf" 2>/dev/null || exit 1
fi
. "$MODDIR/common.sh" || exit 1
load_config
REPORT=/data/local/tmp/hannibomb-build165-capability.txt
TMP="$REPORT.tmp.$$"
{
  echo 'HANNIBOMB_CAPABILITY_REPORT=Build165'
  echo 'HANNIBOMB_CAPABILITY_SCOPE=read_only_discovery'
  echo 'HANNIBOMB_DEVICE_SETTINGS_CHANGED=0'
  echo 'HANNIBOMB_INSTALLED_CONFIG_CHANGED=0'
  echo 'HANNIBOMB_VENDOR_COMMAND_NODES_OPENED=0'
  hanni_gaming_capability_audit
  echo '--- ANDROID GAME / FPSGO ---'
  hanni_go_status
  kamigo_status
  echo '--- NATIVE FRAME PACING ---'
  hanni_frame_pacing_audit
} > "$TMP" 2>&1 || { rm -f "$TMP"; echo 'ERROR=Capability report collection failed.'; exit 1; }
chmod 600 "$TMP" 2>/dev/null || { rm -f "$TMP"; exit 1; }
mv -f "$TMP" "$REPORT" 2>/dev/null || { rm -f "$TMP"; exit 1; }
cat "$REPORT"
echo "HANNIBOMB_CAPABILITY_REPORT_PATH=$REPORT"
