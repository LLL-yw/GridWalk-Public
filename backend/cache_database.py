"""SQLite initialization shared by the API, collectors and online backup."""
from contextlib import closing, contextmanager
import json
import logging
import os
from pathlib import Path
import sqlite3

import f1_archive
import season_response
import result_updates
from series_wikipedia import lookup

DATA_ROOT = Path(os.environ.get('GRIDWALK_DATA', './data'))
SCHEMA_VERSION = 3


def migrate_fe_seasons(db):
    marker = 'migration:fe-season-number'
    if db.execute('SELECT 1 FROM state WHERE key=?', (marker,)).fetchone():
        return
    if not db.execute('INSERT OR IGNORE INTO state VALUES (?,1)', (marker,)).rowcount:
        return
    # Old FIA timing bodies came from the matching season directory. Other sources
    # could mix neighbouring seasons and must be collected again under the new key.
    prefix = '/series/fe/'
    for key, body, fetched, accessed in db.execute("SELECT * FROM cache WHERE key GLOB '/series/fe/[0-9]*'"):
        season = lookup('fe', key[len(prefix):])
        if not season:
            continue
        try:
            meeting = json.loads(body)
        except (ValueError, UnicodeError):
            continue
        if (not isinstance(meeting, dict) or meeting.get('series') != 'fe' or meeting.get('label') != season['label']
                or meeting.get('source') != 'https://results.formulae.fia.com/results'
                or meeting.get('season') != int(season['label'][-4:])):
            continue
        meeting['seasonNumber'] = season['number']
        db.execute('INSERT OR IGNORE INTO cache VALUES (?,?,?,?)',
                   (prefix + season['key'], json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode(),
                    fetched, accessed))
    for key, requested in db.execute("SELECT * FROM pending WHERE key GLOB '/series/fe/[0-9]*'").fetchall():
        season = lookup('fe', key[len(prefix):])
        if season:
            db.execute('INSERT OR IGNORE INTO pending VALUES (?,?)', (prefix + season['key'], requested))
            db.execute('DELETE FROM pending WHERE key=?', (key,))


def initialize_schema(db):
    # Serialize upgrades across API workers and timer jobs. Recheck after acquiring
    # the write lock because another process may already have completed the upgrade.
    db.execute('BEGIN IMMEDIATE')
    if db.execute('PRAGMA user_version').fetchone()[0] < SCHEMA_VERSION:
        db.execute('CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY, body BLOB NOT NULL, fetched REAL NOT NULL, accessed REAL NOT NULL)')
        db.execute('CREATE TABLE IF NOT EXISTS state (key TEXT PRIMARY KEY, value REAL NOT NULL)')
        db.execute('CREATE TABLE IF NOT EXISTS pending (key TEXT PRIMARY KEY, requested REAL NOT NULL)')
        f1_archive.setup(db)
        migrate_fe_seasons(db)
        season_response.setup(db)
        result_updates.setup(db)
        import verified_archive
        verified_archive.setup(db)
        db.execute(f'PRAGMA user_version={SCHEMA_VERSION}')
    db.commit()


@contextmanager
def database(root):
    if not root.is_dir():
        root.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(root / 'cache.sqlite3', timeout=5)) as db:
        if db.execute('PRAGMA user_version').fetchone()[0] < SCHEMA_VERSION:
            initialize_schema(db)
        with db:
            yield db


def prepare_database(root):
    # Switch journal modes before Gunicorn accepts requests. If another reader
    # holds the legacy database open, keep serving and retry on the next startup.
    with database(root) as db:
        try:
            mode = db.execute('PRAGMA journal_mode=WAL').fetchone()[0]
        except sqlite3.OperationalError as error:
            if (error.sqlite_errorcode & 255) not in (sqlite3.SQLITE_BUSY, sqlite3.SQLITE_LOCKED):
                raise
            logging.getLogger('gridwalk').warning('WAL activation deferred: %s', error)
        else:
            if mode != 'wal':
                logging.getLogger('gridwalk').warning('SQLite retained journal mode %s', mode)


if __name__ == '__main__':
    prepare_database(DATA_ROOT)
