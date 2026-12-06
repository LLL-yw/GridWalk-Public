import json
import unittest

from fe_race_points import add_race_points


class FormulaERacePointsTests(unittest.TestCase):
    def test_joins_on_both_car_number_and_driver_and_preserves_existing_points(self):
        event = {'id': 'fe:2016-2017:11', 'date': '2017-07-29', 'status': 'completed',
                 'classification': [
                     {'number': '33', 'drivers': ['Stéphane SARRAZIN'], 'points': None},
                     {'number': '33', 'drivers': ['Another Driver']},
                     {'number': '33', 'drivers': ['Stéphane SARRAZIN'], 'points': 0},
                 ]}
        data = json.loads(add_race_points(json.dumps({'events': [event]}).encode()))['events'][0]
        self.assertEqual([row.get('points') for row in data['classification']], [15, None, 0])
        self.assertIn('Drivers%20Championship.pdf', data['pointsSource'])

    def test_round_points_include_each_award_once_and_keep_official_season_totals(self):
        from fe_sessions import championship_scores
        csv = ('Participant;R01 TST_Race_Points;R01 TST_Race_PolePoints;R01 TST_Race_FastestLapPoints;'
               'R01 TST_Race_TotalExtraPoints;R01 TST_Qualifying_Points;R01 TST_Qualifying_PolePoints;'
               'R01 TST_Qualifying_TotalExtraPoints\n'
               'One;25;0;1;1;4;1;1\nTwo;NC;0;0;0;3;0;0\n')
        scores = championship_scores(csv)[1]
        self.assertEqual(scores['one'], dict(points=25, polePoints=1, fastestLapPoints=1, duelPoints=4, roundPoints=31))
        self.assertEqual(scores['two']['roundPoints'], 3)
        event = {'id': 'fe:2025-2026:1', 'date': '2025-12-06', 'status': 'completed',
                 'classification': [{'drivers': ['Pascal Wehrlein'], 'points': 12}]}
        result = json.loads(add_race_points(json.dumps({'events':[event]}).encode()))['events'][0]
        self.assertEqual(result['classification'][0]['roundPoints'], 15)
        self.assertEqual(result['qualifyingClassification'][0]['polePoints'], 3)
        self.assertEqual(result['qualifyingClassification'][0]['final'], '1:09.812')
