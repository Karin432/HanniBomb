#!/usr/bin/env python3
"""Build an integrated, signed-Manager + KernelSU module ZIP."""
from __future__ import annotations
import argparse
import hashlib
import re
import stat
import struct
import subprocess
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / "KernelSUModuleSource"
APP_ID = "com.hannibomb.manager"
APP_VERSION = "1.2.3"
APP_VERSION_CODE = 122

RUNTIME_FILES = [
    "module.prop", "customize.sh", "action.sh", "common.sh", "config.conf",
    "post-fs-data.sh", "service.sh", "uninstall.sh", "watcher.sh", "runtime-supervisor.sh",
    "manager-api.sh", "integrations.sh", "hardware-capability.sh",
    "gaming-audit.sh", "fpsgo-runner.sh", "core-supervisor.sh",
    "README.md", "THIRD_PARTY_NOTICES.md", "companion/root_bridge.sh",
    "companion/manager_notification_bridge.sh", "companion/install_manager.sh",
]
RUNTIME_DIRS = ["bin", "licenses", "companion/appui"]
OPTIONAL_FILES = ["recommendations/GALE_DAILY_BALANCED.conf"]


def _u16(data: bytes, off: int) -> int:
    return struct.unpack_from("<H", data, off)[0]


def _u32(data: bytes, off: int) -> int:
    return struct.unpack_from("<I", data, off)[0]


def _length8(data: bytes, off: int) -> tuple[int, int]:
    first = data[off]
    if first & 0x80:
        return ((first & 0x7F) << 8) | data[off + 1], off + 2
    return first, off + 1


def _length16(data: bytes, off: int) -> tuple[int, int]:
    first = _u16(data, off)
    if first & 0x8000:
        return ((first & 0x7FFF) << 16) | _u16(data, off + 2), off + 4
    return first, off + 2


def parse_binary_manifest(data: bytes) -> dict[str, str | int]:
    """Read package, versionCode and versionName from compiled AndroidManifest.xml."""
    if len(data) < 8 or _u16(data, 0) != 0x0003:
        raise ValueError("AndroidManifest.xml is not binary Android XML")
    xml_size = _u32(data, 4)
    if xml_size > len(data) or xml_size < 8:
        raise ValueError("invalid binary XML root size")
    strings: list[str] = []
    pos = _u16(data, 2)
    while pos + 8 <= xml_size:
        chunk_type = _u16(data, pos)
        header_size = _u16(data, pos + 2)
        chunk_size = _u32(data, pos + 4)
        if header_size < 8 or chunk_size < header_size or pos + chunk_size > xml_size:
            raise ValueError("invalid binary XML chunk bounds")
        if chunk_type == 0x0001:  # RES_STRING_POOL_TYPE
            if header_size < 28:
                raise ValueError("invalid string-pool header")
            count = _u32(data, pos + 8)
            flags = _u32(data, pos + 16)
            strings_start = _u32(data, pos + 20)
            if count > 100_000 or header_size + count * 4 > chunk_size:
                raise ValueError("invalid string-pool count")
            for i in range(count):
                off = pos + header_size + i * 4
                str_pos = pos + strings_start + _u32(data, off)
                if str_pos >= pos + chunk_size:
                    raise ValueError("string-pool offset out of bounds")
                if flags & 0x100:  # UTF-8 string pool
                    _utf16_len, str_pos = _length8(data, str_pos)
                    byte_len, str_pos = _length8(data, str_pos)
                    raw = data[str_pos:str_pos + byte_len]
                    if len(raw) != byte_len:
                        raise ValueError("truncated UTF-8 string")
                    strings.append(raw.decode("utf-8"))
                else:  # UTF-16 string pool
                    char_len, str_pos = _length16(data, str_pos)
                    raw = data[str_pos:str_pos + char_len * 2]
                    if len(raw) != char_len * 2:
                        raise ValueError("truncated UTF-16 string")
                    strings.append(raw.decode("utf-16le"))
        pos += chunk_size

    def string_at(index: int) -> str | None:
        if index == 0xFFFFFFFF:
            return None
        if index < 0 or index >= len(strings):
            raise ValueError("binary XML string index out of range")
        return strings[index]

    result: dict[str, str | int] = {}
    pos = _u16(data, 2)
    while pos + 16 <= xml_size:
        chunk_type = _u16(data, pos)
        header_size = _u16(data, pos + 2)
        chunk_size = _u32(data, pos + 4)
        if header_size < 8 or chunk_size < header_size or pos + chunk_size > xml_size:
            raise ValueError("invalid binary XML chunk while reading elements")
        if chunk_type == 0x0102:  # RES_XML_START_ELEMENT_TYPE
            if header_size < 16 or chunk_size < header_size + 20:
                raise ValueError("invalid start-element chunk")
            ext = pos + header_size
            element_name = string_at(_u32(data, ext + 4))
            if element_name == "manifest":
                attr_start = _u16(data, ext + 8)
                attr_size = _u16(data, ext + 10)
                attr_count = _u16(data, ext + 12)
                if attr_size < 20 or attr_count > 256:
                    raise ValueError("invalid manifest attribute table")
                attr_pos = ext + attr_start
                for _ in range(attr_count):
                    if attr_pos + 20 > pos + chunk_size:
                        raise ValueError("truncated manifest attribute")
                    name = string_at(_u32(data, attr_pos + 4))
                    raw_index = _u32(data, attr_pos + 8)
                    value_size = _u16(data, attr_pos + 12)
                    value_type = data[attr_pos + 15]
                    value_data = _u32(data, attr_pos + 16)
                    raw_value = string_at(raw_index)
                    if raw_value is not None:
                        value: str | int = raw_value
                    elif value_type == 0x03:
                        value = string_at(value_data) or ""
                    elif value_type in (0x10, 0x11):
                        value = value_data
                    else:
                        raise ValueError(f"unsupported typed manifest value for {name}: {value_type}")
                    if name in ("package", "versionCode", "versionName"):
                        result[name] = value
                    attr_pos += attr_size
                break
        pos += chunk_size
    for name in ("package", "versionCode", "versionName"):
        if name not in result:
            raise ValueError(f"compiled APK manifest is missing {name}")
    if not isinstance(result["versionCode"], int):
        try:
            result["versionCode"] = int(str(result["versionCode"]), 0)
        except ValueError as exc:
            raise ValueError("manifest versionCode is not an integer") from exc
    return result


def inspect_apk(apk: Path, apksigner: str) -> None:
    if not apk.is_file() or apk.is_symlink() or apk.stat().st_size < 1024:
        raise SystemExit("ERROR: release APK is missing, symlinked or implausibly small")
    try:
        with zipfile.ZipFile(apk) as zf:
            bad = zf.testzip()
            if bad:
                raise ValueError(f"APK CRC failure at {bad}")
            manifest = parse_binary_manifest(zf.read("AndroidManifest.xml"))
    except (OSError, KeyError, zipfile.BadZipFile, ValueError, IndexError, struct.error, UnicodeDecodeError) as exc:
        raise SystemExit(f"ERROR: cannot validate compiled APK manifest: {exc}") from exc
    if manifest["package"] != APP_ID:
        raise SystemExit(f"ERROR: APK package must be {APP_ID}, found {manifest['package']}")
    if manifest["versionCode"] != APP_VERSION_CODE:
        raise SystemExit(f"ERROR: APK versionCode must be {APP_VERSION_CODE}, found {manifest['versionCode']}")
    if manifest["versionName"] != APP_VERSION:
        raise SystemExit(f"ERROR: APK versionName must be {APP_VERSION}, found {manifest['versionName']}")
    try:
        verified = subprocess.run([apksigner, "verify", "--verbose", str(apk)],
                                  check=False, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, text=True)
    except OSError as exc:
        raise SystemExit(f"ERROR: cannot execute apksigner: {exc}") from exc
    if verified.returncode != 0:
        raise SystemExit("ERROR: APK signature verification failed:\n" + verified.stdout[-4000:])


def require_arm64_elf(path: Path) -> None:
    data = path.read_bytes()
    if len(data) < 64 or data[:4] != b"\x7fELF":
        raise SystemExit(f"ERROR: {path.relative_to(MODULE)} is not a valid ELF binary")
    if data[4] != 2 or data[5] != 1:
        raise SystemExit(f"ERROR: {path.relative_to(MODULE)} must be ELF64 little-endian")
    machine = struct.unpack_from("<H", data, 18)[0]
    if machine != 183:
        raise SystemExit(f"ERROR: {path.relative_to(MODULE)} has ELF machine {machine}; expected AArch64 (183)")
    elf_type = struct.unpack_from("<H", data, 16)[0]
    if elf_type not in (2, 3):
        raise SystemExit(f"ERROR: {path.relative_to(MODULE)} has unsupported ELF type {elf_type}")


def package_mode(path: Path, rel: str | None = None) -> int:
    rel = rel or path.relative_to(MODULE).as_posix()
    if path.is_symlink():
        raise SystemExit(f"ERROR: symlinks are not permitted in runtime package: {rel}")
    if path.suffix == ".sh" or rel.startswith("bin/"):
        return stat.S_IFREG | 0o755
    return stat.S_IFREG | 0o644


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, help="Output integrated module ZIP path")
    parser.add_argument("--apk", required=True, help="Signed release Manager APK (not debug APK)")
    parser.add_argument("--apksigner", required=True, help="Android apksigner executable")
    parser.add_argument("--core-next", help="Validated ARM64 CoreNext 0.5.0 binary (defaults to module/bin/hanni-core-next)")
    args = parser.parse_args()
    output = Path(args.output).expanduser()
    apk_input = Path(args.apk).expanduser()
    if apk_input.is_symlink():
        raise SystemExit("ERROR: release APK path must not be a symlink")
    try:
        apk = apk_input.resolve(strict=True)
    except OSError as exc:
        raise SystemExit(f"ERROR: release APK cannot be resolved: {exc}") from exc
    output.parent.mkdir(parents=True, exist_ok=True)
    inspect_apk(apk, args.apksigner)
    core_next_candidate = Path(args.core_next).expanduser() if args.core_next else (MODULE / "bin/hanni-core-next")
    if core_next_candidate.is_symlink():
        raise SystemExit("ERROR: CoreNext binary path must not be a symlink")
    try:
        core_next_input = core_next_candidate.resolve(strict=True)
    except OSError as exc:
        raise SystemExit(f"ERROR: CoreNext 0.5.0 binary is missing: {exc}") from exc
    if not core_next_input.is_file():
        raise SystemExit("ERROR: CoreNext binary must be a regular file")

    files: list[Path] = []
    missing_runtime = [rel for rel in RUNTIME_FILES if not (MODULE / rel).is_file()]
    if missing_runtime:
        raise SystemExit("ERROR: required KernelSU runtime files missing: " + ", ".join(missing_runtime))
    for rel in RUNTIME_FILES:
        files.append(MODULE / rel)
    for rel in RUNTIME_DIRS:
        directory = MODULE / rel
        if not directory.is_dir():
            raise SystemExit(f"ERROR: required KernelSU runtime directory missing: {rel}")
        members = [x for x in directory.rglob("*") if x.is_file()]
        if not members:
            raise SystemExit(f"ERROR: required KernelSU runtime directory is empty: {rel}")
        files.extend(members)
    for rel in OPTIONAL_FILES:
        optional = MODULE / rel
        if optional.is_file():
            files.append(optional)

    # Replace the checked-in CoreNext path with the freshly built binary when
    # supplied by CI/Termux. Its ZIP destination remains bin/hanni-core-next.
    bundled_next = MODULE / "bin/hanni-core-next"
    files = [path for path in files if path != bundled_next]
    files.append(core_next_input)
    files = sorted(set(files), key=lambda item: (item != core_next_input, str(item)))
    for path in files:
        if not path.is_file() or path.is_symlink():
            raise SystemExit(f"ERROR: runtime member must be a regular non-symlink file: {path}")
    require_arm64_elf(MODULE / "bin/hanni-core")
    require_arm64_elf(core_next_input)
    if b"hanni-core/0.5.0-next" not in core_next_input.read_bytes():
        raise SystemExit("ERROR: stale or mismatched CoreNext binary; expected embedded version marker hanni-core/0.5.0-next. Rebuild CoreNext before packaging.")

    app_gradle = (ROOT / "AndroidProject/app/build.gradle").read_text()
    module_prop = (MODULE / "module.prop").read_text()
    app_version = re.search(r"versionName ['\"]([^'\"]+)", app_gradle)
    app_code = re.search(r"versionCode\s+(\d+)", app_gradle)
    module_version = re.search(r"^version=(.+)$", module_prop, re.M)
    module_api = re.search(r"^versionCode=(\d+)$", module_prop, re.M)
    contract = (ROOT / "AndroidProject/app/src/main/java/com/hannibomb/manager/HanniModuleContract.java").read_text()
    if not app_version or app_version.group(1) != APP_VERSION:
        raise SystemExit(f"ERROR: Manager display version must remain {APP_VERSION}")
    if not app_code or int(app_code.group(1)) != APP_VERSION_CODE:
        raise SystemExit(f"ERROR: Manager versionCode must match {APP_VERSION_CODE}")
    if not module_version or module_version.group(1).strip() != APP_VERSION:
        raise SystemExit("ERROR: KernelSU display version must match permanent 1.2.3")
    if not module_api or module_api.group(1) != "211":
        raise SystemExit("ERROR: KernelSU module API must be 211")
    if "MODULE_API_CURRENT = 211" not in contract or "MODULE_API_MAX = 211" not in contract:
        raise SystemExit("ERROR: Java Module API contract is not synchronized to API 211")

    apk_bytes = apk.read_bytes()
    apk_hash = hashlib.sha256(apk_bytes).hexdigest()
    sidecar = f"{apk_hash}  HanniBombManager.apk\n".encode("ascii")
    archive_members: list[tuple[str, bytes, int]] = []
    for path in files:
        rel = "bin/hanni-core-next" if path == core_next_input else path.relative_to(MODULE).as_posix()
        archive_members.append((rel, path.read_bytes(), package_mode(path, rel)))
    archive_members.extend([
        ("companion/HanniBombManager.apk", apk_bytes, stat.S_IFREG | 0o644),
        ("companion/HanniBombManager.apk.sha256", sidecar, stat.S_IFREG | 0o644),
    ])
    archive_members.sort(key=lambda item: item[0])

    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for rel, payload, mode in archive_members:
            info = zipfile.ZipInfo(rel)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = mode << 16
            zf.writestr(info, payload)

    with zipfile.ZipFile(output, "r") as zf:
        names_list = zf.namelist()
        names = set(names_list)
        bad = zf.testzip()
        required = {
            "module.prop", "customize.sh", "service.sh", "post-fs-data.sh",
            "companion/root_bridge.sh", "companion/install_manager.sh",
            "companion/HanniBombManager.apk", "companion/HanniBombManager.apk.sha256",
            "companion/appui/index.html", "bin/hanni-core", "bin/hanni-core-next",
        }
        if bad:
            raise SystemExit(f"ERROR: corrupted ZIP member {bad}")
        missing = sorted(required - names)
        if missing:
            raise SystemExit("ERROR: integrated module ZIP missing: " + ", ".join(missing))
        if len(names_list) != len(names):
            raise SystemExit("ERROR: duplicate ZIP member names")
        expected_names = {rel for rel, _, _ in archive_members}
        if names != expected_names:
            raise SystemExit("ERROR: ZIP member set differs from the declared runtime package")
        if zf.read("companion/HanniBombManager.apk") != apk_bytes:
            raise SystemExit("ERROR: embedded Manager APK bytes mismatch")
        if zf.read("companion/HanniBombManager.apk.sha256") != sidecar:
            raise SystemExit("ERROR: embedded Manager APK checksum mismatch")
        for rel, payload, expected_mode in archive_members:
            info = zf.getinfo(rel)
            actual_mode = (info.external_attr >> 16) & 0xFFFF
            if actual_mode != expected_mode:
                raise SystemExit(f"ERROR: packaged permission mismatch: {rel} (got {oct(actual_mode)}, expected {oct(expected_mode)})")
            if zf.read(rel) != payload:
                raise SystemExit(f"ERROR: packaged member does not match source: {rel}")
        packaged_prop = zf.read("module.prop").decode("utf-8")
        if not re.search(r"^version=1\.2\.3$", packaged_prop, re.M) or not re.search(r"^versionCode=211$", packaged_prop, re.M):
            raise SystemExit("ERROR: packaged module version/API metadata mismatch")
    print(f"INTEGRATED MODULE ZIP SUCCESS: {output}")
    print(f"Included {len(archive_members)} runtime/legal files including the Manager APK ({len(apk_bytes)} bytes)")
    print("PASS: APK package/version metadata and apksigner command returned success; embedded APK SHA-256, ZIP CRC, exact member set and Unix permissions")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
