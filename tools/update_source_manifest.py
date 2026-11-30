#!/usr/bin/env python3
"""Regenerate/check the SHA-256 inventory for the synchronized HanniBomb source."""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "SOURCE_MANIFEST.json"
EXCLUDED_DIRS = {".git", ".gradle", "build", "target", "__pycache__"}
EXCLUDED_NAMES = {"SOURCE_MANIFEST.json", ".DS_Store", "local.properties", "keystore.properties"}


def tracked_files() -> list[Path]:
    out: list[Path] = []
    for path in ROOT.rglob("*"):
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT)
        if any(part in EXCLUDED_DIRS for part in rel.parts):
            continue
        if path.name in EXCLUDED_NAMES or path.suffix in {".pyc", ".class", ".apk"}:
            continue
        out.append(path)
    return sorted(out, key=lambda p: p.relative_to(ROOT).as_posix())


def build_manifest() -> dict:
    gradle = (ROOT / "AndroidProject/app/build.gradle").read_text()
    prop = (ROOT / "KernelSUModuleSource/module.prop").read_text()
    import re
    version_name = re.search(r"versionName ['\"]([^'\"]+)", gradle)
    manager_code = re.search(r"versionCode\s+(\d+)", gradle)
    module_code = re.search(r"^versionCode=(\d+)$", prop, re.M)
    if not (version_name and manager_code and module_code):
        raise SystemExit("ERROR: cannot derive version metadata for source manifest")
    files = []
    for path in tracked_files():
        data = path.read_bytes()
        files.append({
            "path": path.relative_to(ROOT).as_posix(),
            "size_bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })
    return {
        "name": "HanniBomb Integrated Manager + KernelSU Source",
        "display_version": version_name.group(1),
        "manager_version_code": int(manager_code.group(1)),
        "module_api_version_code": int(module_code.group(1)),
        "file_count": len(files),
        "files": files,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="verify without writing")
    args = parser.parse_args()
    expected = build_manifest()
    encoded = json.dumps(expected, indent=2, ensure_ascii=False) + "\n"
    if args.check:
        if not MANIFEST.is_file():
            raise SystemExit("FAIL: SOURCE_MANIFEST.json is missing")
        actual = MANIFEST.read_text()
        if actual != encoded:
            old = json.loads(actual)
            new = expected
            old_map = {x["path"]: x for x in old.get("files", [])}
            new_map = {x["path"]: x for x in new["files"]}
            added = sorted(new_map.keys() - old_map.keys())
            removed = sorted(old_map.keys() - new_map.keys())
            changed = sorted(k for k in old_map.keys() & new_map.keys() if old_map[k] != new_map[k])
            print(f"FAIL: source manifest differs (added={len(added)}, removed={len(removed)}, changed={len(changed)})")
            for label, values in (("added", added), ("removed", removed), ("changed", changed)):
                for value in values[:20]: print(f"  {label}: {value}")
            return 1
        print(f"PASS: source manifest ({expected['file_count']} files, SHA-256 verified)")
        return 0
    MANIFEST.write_text(encoded)
    print(f"UPDATED: {MANIFEST} ({expected['file_count']} files)")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
