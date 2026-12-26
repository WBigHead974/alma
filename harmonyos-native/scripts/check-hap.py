"""Verify the rebuilt unsigned debug package before reporting a successful build."""
import hashlib
import json
from pathlib import Path
import sys
import zipfile

root = Path(__file__).resolve().parents[1]
source = json.loads((root / 'AppScope/app.json5').read_text(encoding='utf8'))['app']
hap = Path(sys.argv[1])
if not hap.name.endswith('-unsigned.hap'):
    raise SystemExit('Expected an unsigned HAP output')
with zipfile.ZipFile(hap) as archive:
    if archive.testzip() is not None or not archive.read('ets/modules.abc'):
        raise SystemExit('Corrupt HAP or missing Ark bytecode')
    metadata = json.loads(archive.read('module.json'))
    app = metadata['app']
    for key in ('bundleName', 'versionName', 'versionCode'):
        if app[key] != source[key]:
            raise SystemExit(f'Packaged {key} differs from AppScope')
    if not app['debug'] or metadata['module']['name'] != 'entry':
        raise SystemExit('Unexpected variant or module')
    print(f"{app['bundleName']} {app['versionName']} ({app['versionCode']}), SDK {app['compileSdkVersion']}")
print(hashlib.sha256(hap.read_bytes()).hexdigest(), hap)
