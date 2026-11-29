# Build HanniBomb with GitHub Actions

This source bundle includes `.github/workflows/ci.yml`.

## What the workflow does

- Every push and pull request: validates the Manager/module API contract, checks `SOURCE_MANIFEST.json`, runs every `tools/test_*.sh` regression script, builds a debug Manager APK, and uploads it as a workflow artifact.
- Manual signed release: can additionally build the signed Manager APK and the integrated KernelSU module ZIP. The release job runs only when the workflow is started manually and `build_release` is checked.

The visible version remains **1.2.3**, the Manager Android `versionCode` remains **122**, and the KernelSU Module API remains **211**. The package step includes the ARM64 Core binaries already present in `KernelSUModuleSource/bin`; it validates their ELF architecture and does not cross-compile or replace them.

## One-time GitHub setup for signed release builds

In the repository, open **Settings → Secrets and variables → Actions** and create these four repository secrets:

| Secret | Value |
|---|---|
| `HB_KEYSTORE_BASE64` | The complete release keystore file encoded as one Base64 string |
| `HB_STORE_PASSWORD` | Keystore password |
| `HB_KEY_ALIAS` | Release key alias |
| `HB_KEY_PASSWORD` | Release key password |

On Termux, encode the existing private keystore (do not upload the `.jks` file to the repository):

```sh
base64 "$HOME/path/to/hannibomb-release.jks" | tr -d '\n'
```

Copy the resulting single-line value into `HB_KEYSTORE_BASE64`. Put the other three values into their matching secrets. Never paste these secrets into source files, commit history, issues, or chat.

## Run a signed build

1. Push the extracted source contents to a GitHub repository, preserving the root-level `.github/`, `AndroidProject/`, `KernelSUModuleSource/`, and `tools/` directories.
2. Open the repository's **Actions** tab and select **HanniBomb CI**.
3. Choose **Run workflow**, enable **Build signed release APK and integrated KernelSU ZIP**, and run it.
4. When the run succeeds, open its summary and download the `HanniBomb-1.2.3-API211-release-*` artifact. It contains the signed Manager APK, integrated KernelSU module ZIP, and SHA-256 checksums.

The workflow creates `AndroidProject/keystore.properties` and the temporary keystore only on the GitHub runner. The signing files are not included in uploaded artifacts. A failed signing preflight stops the release build before Gradle runs.

## Important boundary

The CI workflow validates the source and builds the Android Manager. The integrated module ZIP is assembled from `KernelSUModuleSource/` and the signed Manager APK. CI does not install or execute the module on a phone; device-specific boot, root, Game Auto, governor, notification, and recovery behavior still require on-device validation.
