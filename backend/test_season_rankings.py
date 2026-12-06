import json
import unittest
from unittest.mock import patch

from season_rankings import add_archived_standings, parse_fia_standings, standings_archive


class SeasonRankingsTests(unittest.TestCase):
    def test_repairs_only_the_legacy_fia_table_that_dropped_equal_rank_rows(self):
        import copy
        full = next(t for t in standings_archive()['fe:2014-2015'] if t['table'] == 'drivers')
        prior = copy.deepcopy(full)
        prior['rows'] = [r for i, r in enumerate(prior['rows']) if not i or r['position'] != full['rows'][i-1]['position']]
        self.assertEqual(len(prior['rows']), 21)
        def serve(table):
            data = json.dumps({'standings': [table]}).encode()
            return json.loads(add_archived_standings(data, 'fe', '2014-2015'))['standings'][0]
        with patch.dict('os.environ', {'GRIDWALK_OFFICIAL_SOURCES': 'fe'}):
            self.assertEqual(serve(prior), full)
            revised = copy.deepcopy(prior)
            revised['rows'][0]['points'] += 1
            self.assertEqual(serve(revised), revised)
            revised = dict(prior, source='https://example.org/new-classification')
            self.assertEqual(serve(revised), revised)

    def test_ties_retain_every_entrant_only_when_the_previous_score_agrees(self):
        rows = [('=', 'Unanchored', '26'), ('1', 'First', '26'), ('2', 'Second', '18'),
                ('=', 'Shared second', '18'), ('=', 'Also second', '18'),
                ('5', 'Fifth', '8.5'), ('=', 'Different points', '7'), ('7', 'Seventh', '1')]
        html = '<table><tr><th>FIA Formula E Championship - Drivers</th></tr><tr><th>Pos</th><th>Drivers</th><th>Pts</th></tr>'
        html += ''.join(f'<tr><td>{pos}</td><td><div class="name">{name}</div></td><td>{points}pts</td></tr>'
                        for pos, name, points in rows) + '</table>'
        parsed = parse_fia_standings(html, 'fe', '2014-2015', 'example')[0]['rows']
        self.assertEqual([(r['position'], r['name']) for r in parsed],
                         [(1, 'First'), (2, 'Second'), (2, 'Shared second'), (2, 'Also second'), (5, 'Fifth'), (7, 'Seventh')])

    def test_rejects_a_standings_page_that_returns_the_wrong_season(self):
        html = '''<table><tr><th>2025 FIA World Endurance Cup for Hypercar Teams</th></tr>
        <tr><th>Pos</th><th>Teams</th><th>Pts</th></tr>
        <tr><td>1</td><td><div class="name">Team A</div></td><td>252<sup>pts</sup></td></tr></table>'''
        self.assertEqual(parse_fia_standings(html, 'wec', '2024', 'example'), [])
        table = parse_fia_standings(html, 'wec', '2025', 'example')[0]
        self.assertEqual((table['table'], table['className'], table['rows'][0]['points']), ('teams', 'HYPERCAR', 252))

    def test_preserves_half_points_and_excludes_nationality_from_driver_names(self):
        html = '''<table><tr><th>2016 FIA World Endurance Championship - Drivers</th></tr>
        <tr><th>Pos</th><th>Drivers</th><th>Pts</th></tr>
        <tr><td>1</td><td><div class="name">Example Driver</div><div>DEU</div></td><td>.5pts</td></tr></table>'''
        rows = parse_fia_standings(html, 'wec', '2016', 'example')[0]['rows']
        self.assertEqual(rows, [{'position': 1, 'name': 'Example Driver', 'points': 0.5}])

    def test_archive_covers_finished_seasons_and_preserves_existing_tables(self):
        archive = standings_archive()
        self.assertEqual(sum(key.startswith('fe:') for key in archive), 12)
        self.assertEqual(sum(key.startswith('wec:') for key in archive), 14)
        body = b'{"events":[],"standings":[]}'
        with patch.dict('os.environ', {'GRIDWALK_OFFICIAL_SOURCES': 'fe,wec'}):
            updated = add_archived_standings(body, 'wec', '2024')
            self.assertEqual([(t['table'], t['className']) for t in json.loads(updated)['standings']],
                             [(t['table'], t['className']) for t in archive['wec:2024']])
            self.assertEqual(add_archived_standings(updated, 'wec', '2024'), updated)
        with patch.dict('os.environ', {'GRIDWALK_OFFICIAL_SOURCES': 'none'}):
            self.assertEqual(add_archived_standings(body, 'wec', '2024'), body)

    def test_cached_wec_tables_obey_the_same_scope_with_archives_disabled(self):
        archive = standings_archive()
        with patch.dict('os.environ', {'GRIDWALK_OFFICIAL_SOURCES': 'none'}):
            for key, source in archive.items():
                if not key.startswith('wec:'):
                    continue
                season = key.split(':')[1]
                body = json.dumps({'standings': source}).encode()
                shown = json.loads(add_archived_standings(body, 'wec', season))['standings']
                self.assertEqual([t for t in shown if t['table'] == 'drivers'],
                                 [t for t in source if t['table'] == 'drivers'])
                self.assertEqual([t for t in shown if t['table'] == 'teams'],
                                 [t for t in source if t['table'] == 'teams'])
                if season == '2021':
                    self.assertIn(next(t for t in source if t['table'] == 'teams' and t['className'] == 'HYPERCAR'), shown)
        body = json.dumps({'standings': [{'table': 'manufacturers', 'className': 'LMP2', 'rows': []}]}).encode()
        with patch.dict('os.environ', {'GRIDWALK_OFFICIAL_SOURCES': 'none'}):
            self.assertEqual(json.loads(add_archived_standings(body, 'wec', '2023'))['standings'], [])
        with patch.dict('os.environ', {'GRIDWALK_OFFICIAL_SOURCES': 'wec'}):
            fallback = json.loads(add_archived_standings(body, 'wec', '2023'))['standings']
            self.assertTrue(any(t['className'] == 'HYPERCAR' and t['table'] == 'manufacturers' for t in fallback))

    def test_wec_restores_missing_team_cup_but_preserves_live_corrections(self):
        live = {'table': 'teams', 'className': 'LMGT3', 'rows': [{'name': '33 TF SPORT', 'position': 2, 'points': 105}]}
        factory = next(t for t in standings_archive()['wec:2026'] if t['table'] == 'manufacturers')
        with patch.dict('os.environ', GRIDWALK_OFFICIAL_SOURCES='wec'):
            def compose(tables):
                raw = json.dumps({'standings': tables}).encode()
                return json.loads(add_archived_standings(raw, 'wec', '2026'))['standings']
            self.assertEqual(compose([factory, live]), [factory, live])
            restored = compose([factory, dict(live, rows=[])])
            self.assertEqual(len(restored), 2)
            self.assertEqual(restored[1]['rows'][0]['name'], '33 TF SPORT')
