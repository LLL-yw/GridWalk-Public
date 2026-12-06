import json
import unittest

from wec_race_points import add_driver_points


class WecRacePointsTests(unittest.TestCase):
    def test_preserves_different_scores_for_drivers_in_the_same_car(self):
        event = {'id': 'wec:2025:08_BAHRAIN INTERNATIONAL CIRCUIT', 'date': '2025-11-08',
                 'status': 'completed', 'classification': [
                     {'number': '009', 'drivers': ['Marco SØRENSEN', 'Roman DE ANGELIS', 'Unknown driver']},
                     {'number': '9', 'drivers': ['Marco SØRENSEN']},
                 ]}
        data = json.loads(add_driver_points(json.dumps({'events': [event]}).encode()))['events'][0]
        self.assertEqual(data['classification'][0]['driverPoints'], [
            {'name': 'Marco SØRENSEN', 'points': 9}, {'name': 'Roman DE ANGELIS', 'points': 0},
        ])
        self.assertNotIn('driverPoints', data['classification'][1])
        self.assertEqual(data['pointsSource'], 'https://www.fiawec.com/en/season/2025')
