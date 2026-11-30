# Build HanniBomb Manager 1.2.3 and paired KernelSU module

This bundle has two synchronized Android artifacts: the Manager APK and the
KernelSU module ZIP.

## Permanent version contract
- Visible Manager and module release version: **1.2.3 (permanent)**.
- Android Manager `versionCode=122`: internal monotonic install/update counter.
- KernelSU `versionCode=211`: Module API contract, not a release number.
- Keep API 211 unchanged unless the Manager/RootBridge contract is migrated
  together. The visible release version remains 1.2.3 regardless of internal
  build-code increments.

## Prerequisites
- JDK 17 at `$PREFIX/lib/jvm/java-17-openjdk`.
- Android SDK Platform 35 at `$HOME/android-sdk`; on Termux the release script prefers the ARM64 `$PREFIX/bin/aapt2` override when available.
- Gradle 8.9 or 8.10.x (AGP 8.7.3); Gradle 9.x is rejected by this Android plugin.
- Python 3 and Termux storage permission.

## Signed release build
The release keystore for this project is kept locally at:

```sh
$HOME/.keys/hannibomb/hannibomb-release.jks
```

This is the keystore created for the current API211 release workflow. The corresponding `AndroidProject/keystore.properties` file must already exist,
contain non-empty `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`
values, and point to the existing keystore. Keep it private with mode `600`.
`tools/validate_release_signing.py` rejects placeholders and missing keystores
before the release builder invokes Gradle; it never prints secret values.
The source update archive deliberately excludes that file and every keystore. Do
not copy the example over an existing private configuration, and do not generate
a new key for an update. Losing or replacing the private key means the APK can no
longer update an installation signed by the old key.

Build with:

```sh
chmod 600 AndroidProject/keystore.properties
python3 tools/validate_manager_module_sync.py
python3 tools/validate_release_signing.py AndroidProject
python3 tools/update_source_manifest.py --check
for t in tools/test_*.sh; do sh "$t"; done
sh tools/build-termux-release.sh
```

For a development-only debug APK, run `sh tools/build-termux-debug.sh`. The
debug package uses `com.hannibomb.manager.debug`; release uses
`com.hannibomb.manager`. A release APK signed with a different key cannot
update an app already installed under the same package name with another key.

To use a larger Gradle heap on a phone with sufficient memory:

```sh
GRADLE_HEAP=2048m sh tools/build-termux-debug.sh
```

Expected output in `Download/`:
- `HanniBomb-Manager-1.2.3-release.apk` (signed release; standalone backup).
- `HanniBomb-1.2.3-Integrated-KernelSU-Module.zip` (the same signed APK embedded with the KernelSU module).

The release script verifies the APK signature with `apksigner` before copying
artifacts. A release package (`com.hannibomb.manager`) is distinct from the
`.debug` package (`com.hannibomb.manager.debug`); install/update accordingly.
Run the manual acceptance plan in `DEVICE_VALIDATION_PLAN.md` before calling
the release Redmi 13C-verified.

Flash only the integrated module ZIP in the KernelSU Manager. Its `customize.sh`
installer hook attempts `pm install -r --user 0` for the embedded normal user APK;
`service.sh` retries after `sys.boot_completed=1` if PackageManager was not ready.
The release packager verifies the APK with `apksigner` and checks compiled
package/version metadata before embedding. The installer checks SHA-256 in the
module and again after staging, uses fixed production package identity/paths,
never uses `-d`, and never uninstalls the old package on signature conflict. An
existing APK with a different signing key is preserved with all data. On later
boots, PackageManager reinstall is skipped when the installed `base.apk` is
byte-identical to the bundled APK. Grant Superuser to `com.hannibomb.manager`
when KernelSU prompts after first use.

## Updating the permanent release line
Do not change `versionName` or `module.prop version` from `1.2.3`. For a new
Manager build, increase Android `versionCode` monotonically. Change module API
`versionCode` only when Manager, RootBridge and module API are migrated and
validated together. Regenerate `SOURCE_MANIFEST.json` using
`python3 tools/update_source_manifest.py` after editing tracked source files.

