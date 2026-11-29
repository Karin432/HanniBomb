#!/system/bin/sh
# Standalone Build163 read-only GPU/DDR/thermal capability inventory.
# Safe to run from an extracted candidate ZIP; it does not install the module.
umask 077
MODDIR=${0%/*}
export MODDIR HANNIBOMB_MODDIR="$MODDIR"
if [ "$(id -u 2>/dev/null)" != 0 ]; then
  echo 'ERROR=Run this diagnostic with su/root.' >&2
  exit 1
fi
# Use a dedicated temporary data directory; never read/write the installed
# HanniBomb persistent config or module directory.
DATA_DIR=/data/local/tmp/hannibomb-build163-audit
export HANNIBOMB_DATA_DIR="$DATA_DIR"
if ! mkdir -p "$DATA_DIR" 2>/dev/null || ! chmod 700 "$DATA_DIR" 2>/dev/null; then
  echo 'ERROR=Could not create private temporary audit directory.' >&2
  exit 1
fi
if [ ! -f "$DATA_DIR/config.conf" ]; then
  cp "$MODDIR/config.conf" "$DATA_DIR/config.conf" 2>/dev/null || {
    echo 'ERROR=Could not seed temporary diagnostic config.' >&2
    exit 1
  }
  chmod 600 "$DATA_DIR/config.conf" 2>/dev/null || exit 1
fi
. "$MODDIR/common.sh" || exit 1
load_config
echo 'HANNI_GAMING_AUDIT_LAUNCHER=standalone_extracted_candidate'
echo 'HANNI_GAMING_AUDIT_INSTALLATION=not_installed'
echo 'HANNI_GAMING_AUDIT_DATA_SCOPE=/data/local/tmp/hannibomb-build163-audit'
hanni_gaming_capability_audit
