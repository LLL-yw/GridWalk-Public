"""Index the exact JSON shipped in the HAP. Run after updating an offline archive."""
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'backend'))
from result_updates import changes, encoded, parts

raw = ROOT/'entry/src/main/resources/rawfile'
manifest = {}
for folder, prefix, kind in [('offline','series-','series'),('racing-history','','history'),('practice-archive','','practice')]:
    for file in sorted((raw/folder).glob(prefix+'*.json')):
        series, label = file.stem.removeprefix(prefix).split('-',1)
        scope = '/'.join([kind,series,label])
        items = parts(kind,json.loads(file.read_bytes()))
        manifest[scope] = {key:hashlib.sha256(encoded(value)).hexdigest() for key,value in items.items()}
output = raw/'result-versions.json'
data = encoded(manifest)+b'\n'
if '--check' in sys.argv:
    if output.read_bytes()!=data:
        sys.exit('result-versions.json differs from the packaged results')
elif not output.exists() or output.read_bytes()!=data:
    output.write_bytes(data)
print(len(manifest),'archive versions')
