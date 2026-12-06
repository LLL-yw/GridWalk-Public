import json
from pathlib import Path
import unittest

import series_meetings as meetings


NOW = 1795046400  # 2026-11-19 00:00:00Z
FIXTURE = json.loads((Path(__file__).parent / 'fixtures' / 'wikidata-series-sample.json').read_text())


class SeriesMeetingTests(unittest.TestCase):
    def test_window_matches_calendar_year_plus_one(self):
        self.assertTrue(meetings.allowed('fe', '2014-2015', NOW))
        self.assertTrue(meetings.allowed('fe', '2026-2027', NOW))
        self.assertFalse(meetings.allowed('fe', '2013-2014', NOW))
        self.assertFalse(meetings.allowed('fe', '2027-2028', NOW))
        self.assertFalse(meetings.allowed('fe', '2026', NOW))
        self.assertTrue(meetings.allowed('indycar', 1996, NOW))
        self.assertFalse(meetings.allowed('indycar', 1995, NOW))
        self.assertTrue(meetings.allowed('wec', 2012, NOW))
        self.assertTrue(meetings.allowed('wec', '2018-2019', NOW))
        self.assertTrue(meetings.allowed('wec', '2019-2020', NOW))
        self.assertFalse(meetings.allowed('wec', 2018, NOW))
        self.assertFalse(meetings.allowed('wec', 2020, NOW))
        self.assertFalse(meetings.allowed('wec', 2011, NOW))

    def test_normalizer_groups_crews_and_classes_and_marks_future_races(self):
        meeting = meetings.normalize(FIXTURE, 'wec', 2024, NOW)
        self.assertEqual(meeting['license'], 'CC0')
        self.assertEqual(len(meeting['events']), 3)
        endurance = meeting['events'][1]
        self.assertEqual(endurance['id'], 'wec:2024:Q200')
        self.assertEqual(endurance['status'], 'completed')
        self.assertEqual(endurance['round'], 2)
        classes = {row['className']: row['drivers'] for row in endurance['classification']}
        self.assertEqual(classes['Hypercar'], ['Crew One', 'Crew Two'])
        self.assertEqual(classes['LMGT3'], ['GT Crew'])
        self.assertEqual(meeting['events'][2]['status'], 'scheduled')
        self.assertEqual(meeting['events'][2]['classification'], [])
        self.assertIn('Wikidata', meeting['gap'])

    def test_duplicate_identity_is_not_the_round_number(self):
        meeting = meetings.normalize(FIXTURE, 'fe', '2024-2025', NOW)
        self.assertEqual(meeting['events'][0]['id'], 'fe:2024-2025:Q100')
        self.assertEqual(meeting['label'], '2024-2025')
        self.assertEqual(meeting['season'], 2025)
        self.assertNotEqual(meeting['events'][0]['id'], 'fe:2024-2025:1')

    def test_fe_fallback_requires_membership_in_the_exact_season(self):
        for number, label in ((9, '2022-2023'), (10, '2023-2024'), (13, '2026-2027')):
            key = f'season-{number}'
            season = meetings.lookup('fe', key, NOW)
            self.assertEqual(season['label'], label)
            self.assertEqual(season['number'], number)
            query = meetings.query('fe', key)
            self.assertEqual(query, meetings.query('fe', label))
            self.assertIn(f'schema:name "{season["title"]}"@en ; schema:about ?season', query)
            self.assertIn('?race wdt:P361 ?season', query)
            self.assertNotIn('YEAR(?date)', query)


if __name__ == '__main__':
    unittest.main()
