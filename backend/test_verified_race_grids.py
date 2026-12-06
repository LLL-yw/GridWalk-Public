import json
import unittest

from verified_race_grids import add_verified_grids, catalog


class VerifiedRaceGridTests(unittest.TestCase):
    def test_preserves_leading_zeroes_and_existing_grid(self):
        rows = [{'number': '7', 'grid': '99'}, {'number': '007'}, {'number': '51'}, {'number': '999'}]
        event_id = 'wec:2025:02_IMOLA'
        grid = catalog()[event_id]
        event = {'id': event_id, 'date': grid['date'], 'status': 'completed', 'classification': rows}
        result = json.loads(add_verified_grids(json.dumps({'events': [event]}).encode()))['events'][0]
        self.assertEqual([row.get('grid') for row in result['classification']], ['99', '16', '1', None])
        self.assertEqual(result['gridSource'], grid['source'])

    def test_event_must_be_completed_on_the_archived_date(self):
        event_id = 'fe:2025-2026:15'
        date = catalog()[event_id]['date']
        for status, current_date in [('scheduled', date), ('completed', '2020-01-01')]:
            event = {'id': event_id, 'date': current_date, 'status': status, 'classification': [{'number': '48'}]}
            body = json.dumps({'events': [event]}).encode()
            self.assertEqual(add_verified_grids(body), body)

    def test_preserves_pit_lane_start_as_a_separate_value(self):
        event = {'id': 'fe:2019-2020:6', 'date': '2020-08-05', 'status': 'completed',
                 'classification': [{'number': '22'}]}
        result = json.loads(add_verified_grids(json.dumps({'events': [event]}).encode()))['events'][0]
        self.assertEqual(result['classification'][0]['grid'], 'PL')
