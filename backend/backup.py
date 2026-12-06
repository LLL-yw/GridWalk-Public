"""Consistent SQLite online backup; keep seven daily snapshots on this server."""
import datetime
import sqlite3
from contextlib import closing
from pathlib import Path
import tempfile
from cache_database import DATA_ROOT, database


def backup(root=DATA_ROOT):
    folder = root / 'backups'
    folder.mkdir(parents=True, exist_ok=True)
    destination = folder / (datetime.date.today().isoformat() + '.sqlite3')
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        snapshot = Path(temp) / 'cache.sqlite3'
        with database(root) as source, closing(sqlite3.connect(snapshot)) as target:
            source.backup(target)
            # A dated backup includes committed WAL pages and can travel as one file.
            target.execute('PRAGMA journal_mode=DELETE')
            if target.execute('PRAGMA quick_check').fetchall() != [('ok',)]:
                raise ValueError('Backup integrity check failed')
        snapshot.replace(destination)
    for old in sorted(folder.glob('????-??-??.sqlite3'))[:-7]:
        old.unlink()


if __name__ == '__main__':
    backup()
