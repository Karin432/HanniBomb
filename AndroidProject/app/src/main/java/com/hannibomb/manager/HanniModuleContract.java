package com.hannibomb.manager;

/**
 * Single source of truth for the Manager <-> KernelSU module contract.
 * Keep these values aligned with KernelSUModuleSource/module.prop and
 * KernelSUModuleSource/companion/root_bridge.sh.
 */
public final class HanniModuleContract {
    public static final String MODULE_ID = "hannibomb";
    public static final int MODULE_API_MIN = 180;
    public static final int MODULE_API_MAX = 211;
    public static final int MODULE_API_CURRENT = 211;
    public static final String MODULE_DIR = "/data/adb/modules/" + MODULE_ID;
    public static final String ROOT_BRIDGE = MODULE_DIR + "/companion/root_bridge.sh";
    public static final String MODULE_UPDATE_DIR = "/data/adb/modules_update/" + MODULE_ID;
    public static final String ROOT_BRIDGE_UPDATE = MODULE_UPDATE_DIR + "/companion/root_bridge.sh";
    public static final String DATA_DIR = "/data/adb/" + MODULE_ID;
    public static final String PERSISTENT_NOTIFICATION_BRIDGE = DATA_DIR + "/manager_notification_bridge.sh";

    private HanniModuleContract() { }

    public static boolean isSupportedModuleApi(int versionCode) {
        return versionCode >= MODULE_API_MIN && versionCode <= MODULE_API_MAX;
    }
}
