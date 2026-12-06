import json
import unittest
from unittest.mock import patch
from urllib.parse import unquote

import series_official

from fe_race_points import add_race_points
from fe_sessions import manufacturer_championship


HEADER = ('Pos;Participant;Points;MANUFACTURER;R01 SAO_Race_Points;R01 SAO_Race_TotalExtraPoints;'
          'R02 MEX_Race_Points;R02 MEX_Race_TotalExtraPoints\n')


def events():
    return [{'id': 'r1', 'round': 1, 'status': 'completed'},
            {'id': 'r2', 'round': 2, 'status': 'completed'}]


class FormulaEManufacturerPointsTests(unittest.TestCase):
    def test_fia_file_includes_awarded_zero_and_penalties_without_claiming_future_races(self):
        data = events()
        standings = manufacturer_championship(
            data, HEADER + '1;PORSCHE;19;PORSCHE;25;-6;;\n2;LOLA;0;LOLA;;0;;\n', 'fia', 1)
        self.assertEqual([r['points'] for r in data[0]['manufacturerPoints']], [19, 0])
        self.assertNotIn('manufacturerPoints', data[1])
        self.assertEqual(standings['throughEventId'], 'r1')
        self.assertEqual(standings['rows'][0]['points'], 19)

    def test_partial_and_blank_sheets_do_not_create_false_cutoff(self):
        data = events()
        self.assertIsNone(manufacturer_championship(
            data, HEADER + '1;PORSCHE;25;PORSCHE;25;0;TBD;0\n2;LOLA;0;LOLA;;0;0;0\n', 'fia', 2))
        self.assertEqual(data[1]['manufacturerPoints'], [dict(name='LOLA', group='', points=0)])
        self.assertIsNone(manufacturer_championship(data, 'Participant;Points\nTeam;19\n', 'not makers', 2))
        self.assertIsNone(manufacturer_championship(events(), HEADER + '1;A;0;A;;0;;0\n', 'empty', 1))

    def test_applied_archive_preserves_newer_live_amendments_and_reconciles_known_appeal(self):
        rows = [dict(position=i, number=str(i), drivers=['Driver']) for i in range(1, 9)]
        rows[-1].update(number='16', drivers=['Sébastien Buemi'], gap='+7.513')
        data = {'events': [{'id':'fe:2024-2025:12', 'date':'2025-06-21', 'status':'completed',
                            'classification':rows}]}
        data = json.loads(add_race_points(json.dumps(data).encode()))
        round12 = data['events'][0]
        self.assertEqual((round12['classification'][2]['number'], round12['classification'][2]['gap']), ('16', '+2.513'))
        self.assertEqual(len(round12['manufacturerPoints']), 6)
        self.assertIn('fia.com', round12['source'])
        self.assertEqual(round12['scheduledLaps'], 38)
        round12['manufacturerPoints'][0]['points'] = 11
        revised = json.loads(add_race_points(json.dumps(data).encode()))['events'][0]
        self.assertEqual(revised['manufacturerPoints'][0]['points'], 11)
        self.assertEqual([r['position'] for r in revised['classification']], list(range(1, 9)))



    def test_new_race_before_championship_sheet_keeps_previous_official_cutoff(self):
        def get(url, **kwargs):
            path = unquote(url.removeprefix(series_official.FE_TIMING))
            if not path.endswith('/index.json'):
                if path.endswith('/Manufacturers Championship'):
                    return (HEADER + '1;PORSCHE;25;PORSCHE;25;0;;0\n').encode()
                return b'POSITION;DRIVER_FIRSTNAME;DRIVER_SECONDNAME;TEAM;LAPS\n1;Jake;Dennis;Andretti Formula E;35\n'
            parent = path.removesuffix('/index.json')
            key = parent.rsplit('/', 1)[-1]
            folders = {'results':['Season 12 - 2025-26'], 'Season 12 - 2025-26':['R01 A', 'R02 B'],
                       'R01 A':['Formula E'], 'R02 B':['Formula E'], 'Formula E':['Race', 'Final Championships'],
                       'Race':['Classification_Race'], 'Final Championships':[]}
            titles = ['Manufacturers Championship'] if key == 'Final Championships' and 'R01 A/' in parent else folders[key]
            return json.dumps({'items':[{'title': t, 'id': parent + '/' + t,
                               'extention':'csv' if t in ('Classification_Race', 'Manufacturers Championship') else 'catalog'}
                               for t in titles]}).encode()
        with patch.object(series_official, 'polite_get', side_effect=get):
            result = series_official.fetch_fe_timing('2025-2026')
        self.assertEqual(result['feManufacturerStandings']['throughEventId'], 'fe:2025-2026:1')
        self.assertEqual(result['events'][0]['manufacturerPoints'][0]['points'], 25)
        self.assertEqual(result['events'][1]['status'], 'completed')
        self.assertNotIn('manufacturerPoints', result['events'][1])
