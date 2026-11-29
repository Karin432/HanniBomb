#!/system/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 - "$ROOT" <<'PY'
from pathlib import Path
import re, sys
root=Path(sys.argv[1])
gradle=(root/'AndroidProject/app/build.gradle').read_text()
prop=(root/'KernelSUModuleSource/module.prop').read_text()
contract=(root/'AndroidProject/app/src/main/java/com/hannibomb/manager/HanniModuleContract.java').read_text()
manager_code=int(re.search(r'versionCode\s+(\d+)', gradle).group(1))
version=re.search(r"versionName\s+'([^']+)'", gradle).group(1)
module_code=int(re.search(r'^versionCode=(\d+)$', prop, re.M).group(1))
module_version=re.search(r'^version=(.+)$', prop, re.M).group(1).strip()
assert version == module_version == '1.2.3'
assert manager_code == 122 and module_code == 211
for file in ('README.md','BUILD_IN_TERMUX.md','DEVICE_VALIDATION_PLAN.md','VALIDATION_REPORT.md','FINAL_RELEASE_VALIDATION_1.2.3.md'):
    text=(root/file).read_text()
    assert f'versionCode={manager_code}' in text, f'{file}: Manager versionCode is stale'
    assert f'versionCode={module_code}' in text, f'{file}: Module API is stale'
    assert '1.2.3' in text, f'{file}: display version is missing'
assert 'MODULE_API_CURRENT = 211' in contract
assert 'TEST FIXTURE ONLY' in (root/'tools/test_package_contract.sh').read_text()
print('PASS: authoritative release documents match Manager 122 / Module API 211 / display 1.2.3; package fixture clearly disclaims real signing')
PY
