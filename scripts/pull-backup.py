"""Pull the latest completed GridWalk backup and history to the owner's second machine."""
import argparse
from contextlib import closing
import datetime
import json
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import tarfile
import tempfile


def verify(bundle, scratch):
    database = None
    imported = set()
    with tarfile.open(bundle, 'r:gz') as archive:
        for item in archive:
            if item.isdir() and item.name == 'history':
                continue
            if not item.isfile():
                raise ValueError(f'Unexpected archive entry: {item.name}')
            if re.fullmatch(r'\d{4}-\d\d-\d\d\.sqlite3', item.name) and database is None:
                database = scratch / item.name
                with archive.extractfile(item) as source, database.open('xb') as target:
                    shutil.copyfileobj(source, target)
            elif re.fullmatch(r'history/(f1|f2|f3|fe|wec|indycar)-\d{4}(?:-\d{4})?\.json', item.name) and item.size <= 2_000_000:
                with archive.extractfile(item) as source:
                    payload = json.load(source)
                if not isinstance(payload.get('rounds'), list) or not payload['rounds']:
                    raise ValueError(f'Incomplete historical season: {item.name}')
                imported.add(item.name)
            else:
                raise ValueError(f'Unexpected archive entry: {item.name}')
    if not database or not imported:
        raise ValueError('Missing database or imported history')
    with closing(sqlite3.connect(database.as_uri() + '?mode=ro', uri=True)) as db:
        if db.execute('PRAGMA integrity_check').fetchall() != [('ok',)]:
            raise ValueError('Restored database failed integrity check')
        entries = db.execute('SELECT count(*) FROM cache').fetchone()[0]
        sessions = db.execute('SELECT count(*) FROM f1_archive').fetchone()[0]
    return database.stem, entries, sessions, len(imported)


def pull(host, folder):
    folder = folder.resolve()
    folder.mkdir(parents=True, exist_ok=True)
    # The server atomically publishes dated snapshots. The live SQLite file is never copied.
    command = """sudo -n -u gridwalk sh -ec 'cd /var/lib/gridwalk-cache/backups
set -- ????-??-??.sqlite3
for latest do :; done
test -f "$latest"
exec tar -czf - "$latest" -C /var/lib/gridwalk-cache history'"""
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        scratch = Path(temp)
        bundle = scratch / 'backup.tar.gz'
        with bundle.open('wb') as output:
            subprocess.run(['ssh', '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes',
                            '-o', 'ConnectTimeout=10', '--', host, command], stdout=output, check=True, timeout=300)
        date, entries, sessions, files = verify(bundle, scratch)
        if (datetime.date.today() - datetime.date.fromisoformat(date)).days > 1:
            raise ValueError(f'Server backup is stale: {date}')
        destination = folder / f'gridwalk-{date}.tar.gz'
        bundle.replace(destination)
    for old in sorted(folder.glob('gridwalk-????-??-??.tar.gz'))[:-7]:
        old.unlink()
    print(f'{destination} | cache entries {entries}, F1 session/standings records {sessions}, historical seasons {files}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('host', help='Existing SSH destination, e.g. admin@SERVER')
    parser.add_argument('folder', type=Path, help='Backup directory on this machine')
    args = parser.parse_args()
    pull(args.host, args.folder)
