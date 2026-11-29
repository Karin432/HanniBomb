#!/usr/bin/env python3
"""Fail-closed validation for the private Android release signing configuration."""
from pathlib import Path
import sys


def fail(message: str) -> int:
    print(f"ERROR: {message}", file=sys.stderr)
    return 2


def main() -> int:
    app_dir = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else (Path(__file__).resolve().parents[1] / "AndroidProject")
    props = app_dir / "keystore.properties"
    if not props.is_file():
        return fail("AndroidProject/keystore.properties is missing; release signing is required.")
    values: dict[str, str] = {}
    try:
        for raw in props.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if not line or line.startswith(("#", "!")):
                continue
            if "=" in line:
                key, value = line.split("=", 1)
            elif ":" in line:
                key, value = line.split(":", 1)
            else:
                continue
            values[key.strip()] = value.strip()
    except OSError:
        return fail("keystore.properties could not be read.")

    required = ("storeFile", "storePassword", "keyAlias", "keyPassword")
    for key in required:
        value = values.get(key, "")
        if not value:
            return fail(f"release signing property '{key}' is empty or missing.")
        upper = value.upper()
        if any(marker in upper for marker in ("REPLACE_ME", "YOUR_", "CHANGE_ME", "EXAMPLE")):
            return fail(f"release signing property '{key}' still contains a placeholder.")

    store = Path(values["storeFile"]).expanduser()
    if not store.is_absolute():
        # app/build.gradle's file(...) resolves relative to the app module directory.
        gradle_module_dir = app_dir / "app" if (app_dir / "app").is_dir() else app_dir
        store = gradle_module_dir / store
    try:
        store = store.resolve(strict=True)
    except OSError:
        return fail("the keystore path configured in keystore.properties does not exist.")
    if not store.is_file() or store.stat().st_size <= 0:
        return fail("the configured keystore is not a non-empty regular file.")
    print("PASS: release signing properties and keystore file are present (secret values hidden).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
