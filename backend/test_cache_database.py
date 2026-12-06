from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from pathlib import Path
import shutil
import sqlite3
import tempfile
import threading
import unittest
from unittest.mock import patch

import backup
import cache_database as storage


class DatabaseTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def test_concurrent_cold_start_and_read_while_writer_holds_lock(self):
        start = threading.Barrier(4)

        def insert(number):
            start.wait(timeout=5)
            with storage.database(self.root) as db:
                db.execute('INSERT INTO state VALUES (?,?)', (str(number), number))

        with ThreadPoolExecutor(max_workers=4) as pool:
            list(pool.map(insert, range(4)))
        with storage.database(self.root) as writer:
            writer.execute('BEGIN IMMEDIATE')
            with patch.object(storage, 'initialize_schema', side_effect=AssertionError('repeated schema setup')):
                with storage.database(self.root) as db:
                    rows = db.execute("SELECT value FROM state WHERE key GLOB '[0-9]' ORDER BY value").fetchall()
                    self.assertEqual(rows, [(0,), (1,), (2,), (3,)])

    def test_interrupted_upgrade_rolls_back_and_retries(self):
        path = self.root / 'cache.sqlite3'
        with closing(sqlite3.connect(path)) as db, db:
            db.execute('CREATE TABLE state (key TEXT PRIMARY KEY, value REAL NOT NULL)')
            db.execute("INSERT INTO state VALUES ('next_fetch',42)")
        with patch.object(storage.season_response, 'setup', side_effect=ValueError('interrupted')):
            with self.assertRaisesRegex(ValueError, 'interrupted'), storage.database(self.root):
                pass
        with closing(sqlite3.connect(path)) as db:
            self.assertEqual(db.execute('PRAGMA user_version').fetchone(), (0,))
            self.assertEqual(db.execute('SELECT * FROM state').fetchall(), [('next_fetch', 42)])
            self.assertIsNone(db.execute("SELECT name FROM sqlite_master WHERE name='cache'").fetchone())
        with storage.database(self.root) as db:
            self.assertEqual(db.execute('PRAGMA user_version').fetchone(), (storage.SCHEMA_VERSION,))
            self.assertEqual(db.execute("SELECT value FROM state WHERE key='next_fetch'").fetchone(), (42,))

    def test_busy_legacy_reader_defers_wal_activation_until_next_start(self):
        connect = sqlite3.connect
        with storage.database(self.root) as reader:
            reader.execute('BEGIN')
            reader.execute('SELECT COUNT(*) FROM state').fetchone()
            with patch.object(storage.sqlite3, 'connect', side_effect=lambda path, timeout: connect(path, timeout=0)):
                with self.assertLogs('gridwalk', level='WARNING'):
                    storage.prepare_database(self.root)
            self.assertEqual(reader.execute('PRAGMA journal_mode').fetchone(), ('delete',))
        storage.prepare_database(self.root)
        with storage.database(self.root) as db:
            self.assertEqual(db.execute('PRAGMA journal_mode').fetchone(), ('wal',))

    def test_backup_restores_latest_wal_commit_while_reader_holds_previous_snapshot(self):
        storage.prepare_database(self.root)
        with storage.database(self.root) as db:
            self.assertEqual(db.execute('PRAGMA journal_mode').fetchone(), ('wal',))
            db.execute("INSERT INTO cache VALUES ('race',?,1,1)", (b'old',))
        with storage.database(self.root) as reader:
            reader.execute('BEGIN')
            self.assertEqual(reader.execute('SELECT body FROM cache').fetchone(), (b'old',))
            with storage.database(self.root) as writer:
                writer.execute('PRAGMA busy_timeout=0')
                writer.execute("UPDATE cache SET body=? WHERE key='race'", (b'new',))
            self.assertEqual(reader.execute('SELECT body FROM cache').fetchone(), (b'old',))
            backup.backup(self.root)
        snapshot, = (self.root / 'backups').glob('*.sqlite3')
        restored = self.root / 'restore'
        restored.mkdir()
        shutil.copyfile(snapshot, restored / 'cache.sqlite3')
        with storage.database(restored) as db:
            self.assertEqual(db.execute('PRAGMA journal_mode').fetchone(), ('delete',))
            self.assertEqual(db.execute('PRAGMA integrity_check').fetchall(), [('ok',)])
            self.assertEqual(db.execute('SELECT body FROM cache').fetchone(), (b'new',))
        storage.prepare_database(restored)
        with storage.database(restored) as db:
            self.assertEqual(db.execute('PRAGMA journal_mode').fetchone(), ('wal',))
