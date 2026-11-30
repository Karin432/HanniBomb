#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hanni-integrated-package.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"
python3 - "$TMP/bin/hanni-core-next" <<'PYBIN'
from pathlib import Path
import struct, sys
p = Path(sys.argv[1])
b = bytearray(256)
b[:4] = b"\x7fELF"
b[4:7] = bytes((2, 1, 1))
struct.pack_into("<H", b, 16, 3)
struct.pack_into("<H", b, 18, 183)
struct.pack_into("<I", b, 20, 1)
marker = b"hanni-core/0.5.0-next"
b[64:64 + len(marker)] = marker
p.write_bytes(b)
p.chmod(0o755)
PYBIN
cat > "$TMP/bin/apksigner" <<'STUB'
#!/bin/sh
# TEST FIXTURE ONLY: this stub accepts the command and does not verify APK signatures.
[ "$1" = verify ] || exit 2
exit 0
STUB
chmod 0755 "$TMP/bin/apksigner"
python3 - "$TMP/bin/hanni-core-next-stale" <<'PYSTALE'
from pathlib import Path
import struct, sys
p = Path(sys.argv[1])
b = bytearray(256)
b[:4] = b"\x7fELF"; b[4:7] = bytes((2, 1, 1))
struct.pack_into("<H", b, 16, 3); struct.pack_into("<H", b, 18, 183); struct.pack_into("<I", b, 20, 1)
marker = b"hanni-core/0.4.0-next"
b[64:64 + len(marker)] = marker
p.write_bytes(b); p.chmod(0o755)
PYSTALE
python3 - "$ROOT" "$TMP" <<'PY'
from pathlib import Path
import os, struct, sys, zipfile
root, tmp = map(Path, sys.argv[1:])

def enc_len8(n):
    return bytes([n]) if n < 0x80 else bytes([(n >> 8) | 0x80, n & 0xff])

def string_pool(strings):
    encoded=[]
    for value in strings:
        raw=value.encode('utf-8')
        encoded.append(enc_len8(len(value)) + enc_len8(len(raw)) + raw + b'\0')
    count=len(strings)
    header_size=28
    strings_start=header_size+4*count
    offsets=[]
    body=b''
    for item in encoded:
        offsets.append(len(body))
        body += item
    while (strings_start+len(body)) % 4:
        body += b'\0'
    size=strings_start+len(body)
    head=struct.pack('<HHIIIIII',0x0001,header_size,size,count,0,0x100,strings_start,0)
    return head + b''.join(struct.pack('<I',v) for v in offsets) + body

names=['manifest','package','com.hannibomb.manager','versionCode','versionName','1.2.3']
pool=string_pool(names)
attrs=[]
def attr(name_idx, raw_idx, typ, value):
    return struct.pack('<IIIHBBI',0xffffffff,name_idx,raw_idx,8,0,typ,value)
attrs.append(attr(1,2,3,2))
attrs.append(attr(3,0xffffffff,0x10,122))
attrs.append(attr(4,5,3,5))
node_size=16+20+sum(map(len,attrs))
node=struct.pack('<HHIII',0x0102,16,node_size,1,0xffffffff)
ext=struct.pack('<IIHHHHHH',0xffffffff,0,20,20,len(attrs),0,0,0)
node += ext + b''.join(attrs)
xml_size=8+len(pool)+len(node)
xml=struct.pack('<HHI',0x0003,8,xml_size)+pool+node
apk=tmp/'release-test.apk'
with zipfile.ZipFile(apk,'w',zipfile.ZIP_DEFLATED) as z:
    z.writestr('AndroidManifest.xml',xml)
    z.writestr('assets/test.bin',os.urandom(4096))
print(apk)
PY
APK="$TMP/release-test.apk"
python3 "$ROOT/tools/package_kernelsu_module.py" --output "$TMP/module.zip" --apk "$APK" --apksigner "$TMP/bin/apksigner" --core-next "$TMP/bin/hanni-core-next"
if python3 "$ROOT/tools/package_kernelsu_module.py" --output "$TMP/stale-module.zip" --apk "$APK" --apksigner "$TMP/bin/apksigner" --core-next "$TMP/bin/hanni-core-next-stale" >"$TMP/stale-package.log" 2>&1; then
    echo "FAIL: stale CoreNext binary was accepted by the packager" >&2
    exit 1
fi
grep -q 'stale or mismatched CoreNext binary' "$TMP/stale-package.log" || { cat "$TMP/stale-package.log" >&2; exit 1; }
echo "PASS: packager rejects stale CoreNext 0.4 binary"
python3 - "$TMP/module.zip" "$APK" <<'PY'
import hashlib, stat, struct, sys, zipfile
path, apk=sys.argv[1:]
with zipfile.ZipFile(path) as z:
    assert z.testzip() is None, 'ZIP CRC failed'
    names=set(z.namelist())
    required={'module.prop','customize.sh','service.sh','post-fs-data.sh','common.sh','watcher.sh','runtime-supervisor.sh',
              'manager-api.sh','companion/root_bridge.sh','companion/manager_notification_bridge.sh',
              'companion/install_manager.sh','companion/appui/index.html',
              'companion/HanniBombManager.apk','companion/HanniBombManager.apk.sha256',
              'bin/hanni-core','bin/hanni-core-next'}
    assert required <= names, f'missing members: {sorted(required-names)}'
    data=open(apk,'rb').read()
    assert z.read('companion/HanniBombManager.apk') == data, 'embedded APK differs'
    digest=hashlib.sha256(data).hexdigest()
    assert z.read('companion/HanniBombManager.apk.sha256').decode().split()[0] == digest
    for name in [n for n in names if n.endswith('.sh') or n.startswith('bin/')]:
        mode=(z.getinfo(name).external_attr >> 16) & 0xffff
        assert stat.S_ISREG(mode) and mode & stat.S_IXUSR, f'{name} lost executable permission'
    assert stat.S_IMODE((z.getinfo('companion/HanniBombManager.apk').external_attr >> 16) & 0xffff) == 0o644
    for name in ('bin/hanni-core','bin/hanni-core-next'):
        b=z.read(name)
        assert b[:4] == b'\x7fELF' and b[4] == 2 and b[5] == 1
        assert struct.unpack_from('<H',b,18)[0] == 183, f'{name} is not AArch64'
    assert b'hanni-core/0.5.0-next' in z.read('bin/hanni-core-next'), 'stale CoreNext binary was packaged'
    for item in z.infolist():
        mode=(item.external_attr >> 16) & 0xffff
        assert not (stat.S_IMODE(mode) & (stat.S_IWGRP | stat.S_IWOTH)), f'world-writable member: {item.filename}'
    assert not any(n.startswith('native-source/') for n in names), 'obsolete Java mirror should not be packaged'
print('PASS: integrated-module packaging embeds the test APK fixture with matching SHA-256, correct permissions, valid CRC and ARM64 binaries; cryptographic signing is not tested here')
PY
