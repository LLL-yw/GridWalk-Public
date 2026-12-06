import json
import os
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch

import season_response as response


class SeasonResponseTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.execute('CREATE TABLE cache(key TEXT PRIMARY KEY, body BLOB, fetched REAL, accessed REAL)')
        response.setup(self.db)
        self.key = '/series/indycar/2012'
        self.event = {'id': 'indycar:2012:3431', 'classification': []}
        self.raw = json.dumps({'events': [self.event]}).encode()
        self.db.execute('INSERT INTO cache VALUES (?,?,5,5)', (self.key, self.raw))
        self.db.commit()

    def read_indy(self):
        return response.read(self.db, self.key, 'indycar', '2012')

    def test_legacy_rows_materialize_once_and_preserve_raw(self):
        with patch.object(response, 'compose', wraps=response.compose) as compose:
            first = self.read_indy()
            self.assertEqual(self.read_indy(), first)
            self.assertEqual(compose.call_count, 1)
        self.assertEqual(first[1], 5)
        self.assertEqual(json.loads(first[0])['events'][0]['date'], '2012-05-27')
        self.assertEqual(self.db.execute('SELECT body FROM cache').fetchone()[0], self.raw)
        self.db.execute('UPDATE cache SET accessed=6')
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM season_response').fetchone()[0], 1)
        self.db.execute('UPDATE cache SET body=?', (b'{"events":[]}',))
        self.assertEqual(json.loads(self.read_indy()[0])['events'], [])
        self.db.execute('DELETE FROM cache')
        self.assertIsNone(self.read_indy())
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM season_response').fetchone()[0], 0)

    def test_same_timestamp_republish_during_lazy_fill_preserves_new_body(self):
        prepare = response.prepare
        def replace_then_compose(raw, series, season):
            self.db.execute('INSERT OR REPLACE INTO cache VALUES (?,?,5,5)', (self.key, b'{"events":[]}'))
            return prepare(raw, series, season)
        with patch.object(response, 'prepare', side_effect=replace_then_compose):
            self.read_indy()
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM season_response').fetchone()[0], 0)
        self.assertEqual(json.loads(self.read_indy()[0])['events'], [])

    def test_standings_catalog_and_official_setting_invalidate_existing_response(self):
        key = '/series/wec/2026'
        raw = b'{"events":[],"standings":[]}'
        self.db.execute('INSERT INTO cache VALUES (?,?,8,8)', (key, raw))
        def standings():
            return json.loads(response.read(self.db, key, 'wec', '2026')[0])['standings']
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            for filename in response.DATA_FILES['wec']:
                (base / filename).write_text('{}', encoding='utf-8')
            with patch.object(response, 'BASE', base), \
                    patch.object(response.season_rankings, '__file__', str(base / 'season_rankings.py')), \
                    patch.dict('os.environ', GRIDWALK_OFFICIAL_SOURCES='wec'), patch.dict(response._catalog_revisions, clear=True):
                self.addCleanup(response.season_rankings.standings_archive.cache_clear)
                self.assertEqual(standings(), [])
                table = {'table': 'drivers', 'rows': [{'name': 'Driver A', 'position': 1}]}
                (base / response.season_rankings.ARCHIVE_NAME).write_text(json.dumps({'wec:2026': [table]}), encoding='utf-8')
                self.assertEqual(standings(), [table])
                with patch.dict('os.environ', GRIDWALK_OFFICIAL_SOURCES='none'):
                    self.assertEqual(standings(), [])
                self.assertEqual(standings(), [table])

    @unittest.skipUnless(os.name == 'posix', 'Collector uses POSIX advisory locks')
    def test_collector_publishes_prepared_and_raw_rows_atomically(self):
        import cache_service as service
        body = json.dumps({'series': 'indycar', 'label': '2012', 'events': [self.event], 'standings': []}).encode()
        with tempfile.TemporaryDirectory() as folder, patch.object(service, 'ROOT', Path(folder)), \
                patch.object(service, 'fetch_series', return_value=body):
            raw, stamp = service.refresh(self.key)
            self.assertEqual((raw, stamp), service.read(self.key))
            with service.database() as db, patch.object(response, 'compose', side_effect=AssertionError('Repeated composition')):
                prepared, fetched = response.read(db, self.key, 'indycar', '2012')
                self.assertEqual(fetched, stamp)
                self.assertEqual(json.loads(prepared)['events'][0]['date'], '2012-05-27')


if __name__ == '__main__':
    unittest.main()
