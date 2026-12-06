import copy
import json
import unittest
from unittest.mock import patch

import manufacturer_cache as cache


class ManufacturerCacheTests(unittest.TestCase):
    def setUp(self):
        self.old = {'series': 'wec', 'label': '2026', 'source': cache.SOURCES['wec'], 'events': [], 'standings': []}
        event = {'status': 'completed', 'id': 'wec:2026:R1', 'date': '2026-04-20', 'round': 1,
                 'classification': [{'position': 1, 'number': '8', 'drivers': ['A', 'B'], 'result': 'Classified',
                                     'team': 'Toyota', 'className': 'HYPERCAR', 'laps': 200, 'gap': '6:01'}]}
        self.old['events'].append(event)
        self.current = copy.deepcopy(self.old)
        event.update(wecHyperpoleOrder=['8'], wecPointsFactor=1,
                     manufacturerPoints=[{'name': 'Toyota', 'group': 'HYPERCAR', 'points': 26}])
        event['classification'][0]['wecSeasonEntry'] = True
        self.board = {'table': 'manufacturers', 'className': 'HYPERCAR', 'source': 'fia',
                      'throughEventId': event['id'], 'rows': [{'name': 'Toyota', 'points': 26, 'position': 1}]}
        self.old['standings'].append(self.board)
        self.archive = {'wec:2026': {'board': self.board, 'events': {event['id']: {
            'finish': cache.finish(event), 'facts': cache.facts_from(event, 'wec'), 'round': 1, 'date': event['date']}}}}

    def check_paths(self, expected_points, expected_marker):
        raw = json.dumps(self.current).encode()
        with patch.object(cache, 'catalog', return_value=self.archive):
            restored = [cache.add_archive(raw, 'wec', '2026'),
                        cache.preserve_results(raw, json.dumps(self.old), 'wec', '2026')]
        for body in restored:
            doc = json.loads(body)
            self.assertEqual(doc['events'][0].get('manufacturerPoints'), expected_points)
            self.assertEqual(next((t.get('throughEventId') for t in doc['standings']
                                   if t['table'] == 'manufacturers'), None), expected_marker)
        return json.loads(restored[0])

    def test_missing_fields_and_missing_or_identical_standings(self):
        event = self.old['events'][0]
        for with_table in (False, True):
            if with_table:
                self.current['standings'] = [{k: v for k, v in self.board.items() if k != 'throughEventId'}]
            doc = self.check_paths(event['manufacturerPoints'], event['id'])
            self.assertEqual(doc['events'][0]['wecHyperpoleOrder'], ['8'])
            self.assertTrue(doc['events'][0]['classification'][0]['wecSeasonEntry'])

    def test_revised_finish_or_withdrawn_eligibility_does_not_restore_superseded_evidence(self):
        row = self.current['events'][0]['classification'][0]
        row['laps'] -= 1
        self.check_paths(None, None)
        row['laps'] += 1
        row['wecSeasonEntry'] = False
        self.check_paths(None, None)

    def test_explicit_scores_and_new_championship_total_take_precedence(self):
        event = self.current['events'][0]
        event['manufacturerPoints'] = []
        self.check_paths([], None)
        del event['manufacturerPoints']
        self.current['standings'] = [dict(self.board, throughEventId='new-id', rows=[{'name': 'Toyota', 'points': 24}])]
        self.check_paths(self.old['events'][0]['manufacturerPoints'], 'new-id')

    def test_catalog_tracks_indy_eligibility_and_official_season_total_independently(self):
        data = cache.catalog()['indycar:2026']
        opener = data['events']['indycar:2026:5515']['facts']
        self.assertEqual(len(data['events']), 18)
        self.assertEqual(opener['indyEnginePlaces'], [
            {'name': 'Honda', 'positions': [1, 4], 'wonRace': True},
            {'name': 'Chevrolet', 'positions': [2, 3], 'wonPole': True}])
        self.assertNotIn('manufacturerPoints', opener)
        self.assertEqual(data['board']['throughEventId'], 'indycar:2026:5519')
        self.assertEqual([r['points'] for r in data['board']['rows']], [1571, 1216])
