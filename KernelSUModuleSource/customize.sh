# KernelSU module install hook; sourced by the installer after extraction.
# The companion Manager is a normal user app, not a privileged/system app.
# Failure to install the app must never abort a valid module installation.
_hb_manager_install_rc=0
if [ -n "${MODPATH:-}" ] && [ -f "$MODPATH/companion/install_manager.sh" ]; then
  _hb_manager_install_output=$(sh "$MODPATH/companion/install_manager.sh" "$MODPATH" install 2>&1) || _hb_manager_install_rc=$?
  [ -z "$_hb_manager_install_output" ] || ui_print "$_hb_manager_install_output"
  if [ "$_hb_manager_install_rc" -eq 0 ]; then
    ui_print "- HanniBomb Manager install/verification step completed"
  elif [ "$_hb_manager_install_rc" -eq 3 ]; then
    ui_print "! Manager signature conflict; existing app and data were preserved"
  else
    ui_print "! Manager install deferred; KernelSU module will retry after Android boot"
  fi
else
  ui_print "! Bundled Manager installer is missing; module files were kept intact"
fi
unset _hb_manager_install_rc _hb_manager_install_output
