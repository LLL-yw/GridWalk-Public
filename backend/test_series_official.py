import json
import os
import fe_sessions
import unittest
from unittest.mock import patch
from urllib.parse import unquote

import series_official as official


class OfficialSourceTests(unittest.TestCase):
    def test_fe_combined_print_sheet_needs_the_full_field_and_separate_superpole_column(self):
        header='     Nr. Driver                  Nat Team                               Groups    Super Pole        Time          Gap'
        body=['Final Classification',header]
        for rank in range(1,13):
            name=f'Driver {rank}'
            line=f'{rank:2}   {rank:2} {name:24} GBR Team'
            body.append(f'{line:71}1:03.403    1:03.568      1:03.568')
        rows=fe_sessions.parse_superpole('\n'.join(body))
        self.assertEqual(len(rows),12)
        self.assertEqual((rows[0]['groupTime'],rows[0]['superPole'],rows[0]['time']),('1:03.403','1:03.568','1:03.568'))
        self.assertEqual(fe_sessions.parse_superpole('\n'.join(body[:7])),[])
        self.assertEqual(fe_sessions.parse_superpole('\n'.join(body).replace('Super Pole','Lap Time')),[])

    def test_fe_uses_the_race_days_combined_qualifying_table_when_duels_are_cancelled(self):
        first = dict(id='event/202505310925_Merge', title='Merge Qualifying', extention='catalog')
        second = dict(id='event/202506010925_Merge', title='Merge Qualifying', extention='catalog')
        files = [dict(id=second['id'] + '/90_Classification.csv', title='90_Classification', extention='csv')]
        table = (b'POSITION;NUMBER;STATUS;TIME;GROUP_A;GROUP_B;GROUP;TEAM;DRIVER_FIRSTNAME;DRIVER_SECONDNAME\n'
                 b'1;37;Classified;1:31.305;1:31.305;;A;Jaguar TCS Racing;Nick;CASSIDY\n'
                 b'2;9;Not Classified;;;;B;Example Team;Other;DRIVER\n')
        with patch.object(official, 'polite_get', return_value=table):
            result, source = official.fe_merged_qualifying([first, second], {'id':'event/202506011300_Race'},
                                                          lambda folder: files if folder == second['id'] else [], None)
        self.assertEqual((result[0]['group'], result[0]['groupTime']), ('A', '1:31.305'))
        self.assertEqual(result[1]['positionText'], 'NC')
        self.assertTrue(source.endswith('/202506010925_Merge/90_Classification.csv'))
        self.assertEqual(official.parse_merged_qualifying(table.decode().replace('2;9;', '2;37;')), [])

    def test_indy_publish_today_requires_end_confirmation_and_preserves_unscored_places(self):
        race = dict(EventID='100', EventName='Street race')
        detail = dict(SessionDate='6/2/2026', SessionType='R', records=[
            dict(DriverName='First Driver', PositionFinish=1),
            dict(DriverName='Another Driver', PositionFinish=None)])
        def read(today):
            return official.indycar_event(race, detail, 2026, 1, today, '', '正赛')
        self.assertEqual(read('2026-06-02')['status'], 'scheduled')
        self.assertEqual(read('2026-06-03')['status'], 'scheduled')
        detail['resultsOfficial'] = True
        event = read('2026-06-02')
        self.assertEqual(event['status'], 'completed')
        self.assertIsNone(event['classification'][0]['points'])
        self.assertEqual(event['classification'][1]['positionText'], '—')
        del detail['resultsOfficial']
        detail['SessionReports'] = [dict(DocumentType='Event Summary', IsActive=True)]
        self.assertEqual(read('2026-06-02')['status'], 'completed')

    def test_fe_original_distance_comes_from_the_final_grid_header(self):
        from types import SimpleNamespace
        result = SimpleNamespace(returncode=0, stdout=b'London - Race (35 laps, 72,6 km.)\nFinal Starting Grid\n')
        with patch.object(official.subprocess, 'run', return_value=result):
            self.assertEqual(official.fe_grid_laps(b'%PDF-fixture'), 35)
            result.stdout = b'London - Race (25 laps)\nFinal Classification\n'
            self.assertIsNone(official.fe_grid_laps(b'%PDF-fixture'))

    def test_fe_only_requests_recent_unscored_grids_for_the_latest_doubleheader(self):
        from datetime import date, timedelta
        today = date(2026, 8, 16)
        events = [dict(status='completed', date=(today - timedelta(days=17-n)).isoformat(), round=n,
                       classification=[dict(points=None, position=1)]) for n in range(1, 18)]
        urls = {e['round']: 'grid-' + str(e['round']) for e in events}
        with patch.object(official, 'polite_get', return_value=b'grid') as fetch, patch.object(official, 'fe_grid_laps', return_value=35):
            official.add_recent_fe_distances(events, urls, today=today)
            self.assertEqual([call.args[0] for call in fetch.call_args_list], ['grid-17', 'grid-16'])
            self.assertTrue(all(call.kwargs['timeout'] <= 4 for call in fetch.call_args_list))
            self.assertEqual(events[-1]['scheduledLaps'], 35)
            fetch.reset_mock()
            events[-1].pop('scheduledLaps')
            events[-1]['classification'][0]['roundPoints'] = 0
            events[-1]['classification'].append(dict(points=None, position=11))
            official.add_recent_fe_distances(events, urls, today=today)
            self.assertFalse(fetch.called)
            events[-1]['classification'][0].pop('roundPoints')
            official.add_recent_fe_distances(events, urls, today=today+timedelta(days=7))
            self.assertFalse(fetch.called)

    def test_indycar_fetches_the_exhibition_final_and_heats_without_scoring_points(self):
        names = ('All Star Race', 'Heat Race 2', 'Heat Race 1', 'Qualifications - Group 1')
        dropdown = [{'Year': 2024, 'Events': [{'EventID': 5456, 'EventName': '$1 Million Challenge',
            'Sessions': [{'EventsSessionID': index, 'SessionName': name} for index, name in enumerate(names, 1)]}]}]
        detail = {'SessionDate': '3/24/2024', 'records': [
            {'DriverName': 'Example Driver', 'PositionFinish': 1, 'PointsEarned': 50}]}
        requested = []

        def get(url, **kwargs):
            if 'SeasonDropDown' in url:
                return json.dumps(dropdown).encode()
            if 'YearPointSummary' in url:
                return b'{}'
            requested.append(int(url.rsplit('=', 1)[1]))
            return json.dumps(detail).encode()

        with patch.object(official, 'polite_get', side_effect=get):
            events = official.fetch_indycar(2024)['events']
        self.assertEqual(requested, [3, 2, 1])
        self.assertEqual([event['id'] for event in events],
                         ['indycar:2024:5456:heat-1', 'indycar:2024:5456:heat-2', 'indycar:2024:5456'])
        self.assertTrue(all(event['classification'][0]['points'] is None for event in events))

    def test_wec_csv_with_numbered_first_and_second_names(self):
        csv = ('POSITION;NUMBER;TEAM;CLASS;LAPS;DRIVER1_FIRSTNAME;DRIVER1_SECONDNAME;'
               'DRIVER2_FIRSTNAME;DRIVER2_SECONDNAME;DRIVER3_FIRSTNAME;DRIVER3_SECONDNAME\n'
               '1;12;Hertz Team JOTA;HYPERCAR;141;Will;STEVENS;Callum;ILOTT;;\n')
        rows = official.parse_wec_csv(csv)
        self.assertEqual(rows[0]['drivers'], ['Will STEVENS', 'Callum ILOTT'])
    def test_fia_timing_separates_double_headers_and_skips_test_events(self):
        folders = {
            'results': ['Season 11 - 2025-26', 'Season 12 - 2025-26'], 'Season 12 - 2025-26': ['R02 London', 'R01 London', 'R00 Test'],
            'R02 London': ['ABB FIA Formula E World Championship'], 'R01 London': ['ABB FIA Formula E World Championship'],
            'ABB FIA Formula E World Championship': ['Race', 'Final Championships'],
            'Race': ['R01 Classification_Race', 'R15 Classification_Race_AMENDED'],
            'Final Championships': ['_Drivers Championship']}
        csv = b'POSITION;DRIVER_FIRSTNAME;DRIVER_SECONDNAME;TEAM;LAPS\n1;Taylor;Barnard;Team;35\n'
        def get(url, **kwargs):
            path = unquote(url[len(official.FE_TIMING):])
            if path.endswith('/_Drivers Championship'):
                return (b'DRIVER_NAME;DRIVER_LASTNAME;R01 LDN_Race_Points;R01 LDN_Race_PolePoints;R02 LDN_Race_Points\n'
                        b'Taylor;BARNARD;25;3;0\n')
            if not path.endswith('/index.json'):
                return csv if path.endswith('_AMENDED') else b''
            path = path.removesuffix('/index.json')
            key = path.split('/')[-1].removeprefix('202608161505_')
            values = []
            for title in folders[key]:
                slug = '202608161505_Race' if title == 'Race' else title
                values.append({'id': path + '/' + slug, 'title': title,
                               'extention': 'csv' if 'Classification' in title or title == '_Drivers Championship' else 'catalog'})
            return json.dumps({'items': values}).encode()
        with patch.object(official, 'polite_get', side_effect=get):
            events = official.fetch_fe_timing('2025-2026')['events']
        self.assertEqual([event['round'] for event in events], [1, 2])
        self.assertEqual(events[0]['classification'][0]['drivers'], ['Taylor Barnard'])
        self.assertEqual([event['classification'][0]['points'] for event in events], [25, 0])
        self.assertEqual(events[0]['date'], '2026-08-16')

    def test_kill_switch_can_drop_one_series_or_all(self):
        previous = os.environ.get('GRIDWALK_OFFICIAL_SOURCES')
        try:
            os.environ['GRIDWALK_OFFICIAL_SOURCES'] = 'indycar,wec'
            self.assertFalse(official.official_enabled('fe'))
            self.assertTrue(official.official_enabled('wec'))
            os.environ['GRIDWALK_OFFICIAL_SOURCES'] = 'none'
            self.assertFalse(official.official_enabled('indycar'))
        finally:
            if previous is None:
                os.environ.pop('GRIDWALK_OFFICIAL_SOURCES', None)
            else:
                os.environ['GRIDWALK_OFFICIAL_SOURCES'] = previous

    def test_indycar_rows_keep_laps_gap_status_and_points(self):
        dropdown = [{'Year': '2026', 'Events': [{'EventID': 'monterey', 'EventName': 'Monterey',
            'Sessions': [{'EventsSessionID': '1', 'SessionName': 'Race'}]}]}]
        sessions = {'1': {'SessionDate': '9/6/2026', 'SessionType': 'R', 'TrackType': 'R', 'records': [
            {'PositionFinish': 1, 'CarNumber': '10', 'DriverName': 'Example One', 'TeamName': 'Example Team',
             'LapsComplete': 95, 'ElapsedTime': '1:40:00', 'PointsEarned': 50, 'PositionStart': 2, 'Status': 'Running'},
            {'PositionFinish': 2, 'CarNumber': '3', 'DriverName': 'Example Two', 'TeamName': 'Other Team',
             'LapsComplete': 95, 'Gap': '1.2', 'PointsEarned': 40, 'PositionStart': 1, 'Status': 'Running'},
        ]}}
        points = {'DriverList': [{'DriverName': 'Example One', 'OverallPosition': 1, 'TotalWins': 6,
            'Points': [{'Track': 'Total', 'Points': 631}]}]}
        meeting = official.indycar_meeting(dropdown, sessions, points, 2026, official_now())
        row = meeting['events'][0]['classification'][0]
        self.assertEqual(meeting['events'][0]['id'], 'indycar:2026:monterey')
        self.assertEqual(row['drivers'], ['Example One'])
        self.assertEqual(row['laps'], 95)
        self.assertEqual(row['points'], 50)
        self.assertEqual(row['grid'], '2')
        self.assertEqual(meeting['standings'][0]['rows'][0]['points'], 631)
        self.assertEqual(meeting['attribution'], 'data: INDYCAR')

    def test_wec_csv_keeps_the_final_hour_and_a_three_driver_crew(self):
        manifest = {'folders': [{'url': 'wec/results/14_2025/01_LOSAIL/579_FIA WEC/202502281400_Race/01_Hour 1/03_Classification_Race_Hour 1.CSV',
            'name': 'Classification_Race_Hour 1.CSV'},
            {'url': 'wec/results/14_2025/01_LOSAIL/579_FIA WEC/202502281400_Race/02_Hour 2/03_Classification_Race_Hour 2.CSV',
             'name': '03_Classification_Race_Hour 2.CSV'}]}
        chosen = official.wec_files(manifest)
        self.assertEqual(chosen, ['wec/results/14_2025/01_LOSAIL/579_FIA WEC/202502281400_Race/02_Hour 2/03_Classification_Race_Hour 2.CSV'])
        csv = 'POSITION;NUMBER;TEAM;DRIVER_1;DRIVER_2;DRIVER_3;DRIVER_4;CLASS;STATUS;LAPS;TOTAL_TIME;GAP_FIRST;DRIVER_5\n' \
              '1;83;Example Team;Alex One;Blake Two;Casey Three;;HYPERCAR;Classified;120;6:00:00;;\n' \
              '2;46;Other Team;Drew Four;Eden Five;;;LMGT3;Not Classified;40;DNF;;\n'
        meeting = official.wec_meeting(chosen, {chosen[0]: csv}, 2025)
        rows = meeting['events'][0]['classification']
        self.assertEqual(meeting['events'][0]['date'], '2025-02-28')
        self.assertEqual(rows[0]['drivers'], ['Alex One', 'Blake Two', 'Casey Three'])
        self.assertEqual(rows[0]['className'], 'HYPERCAR')
        self.assertEqual(rows[1]['className'], 'LMGT3')
        self.assertEqual(rows[1]['result'], 'Not Classified')
        self.assertEqual(meeting['attribution'], 'data: FIA WEC (Al Kamel)')

    def test_wec_picks_the_le_mans_classification_under_its_own_directory(self):
        race = 'wec/results/06_2016/03_LE MANS/126_24 Heures du Mans/201606181500_Race/'
        first_hour = race + '01_Hour 1/05_Classification_Race_Hour 1.CSV'
        final = race + '24_Hour 24/05_Classification_Race_Hour 24.CSV'
        support = race.replace('126_24 Heures du Mans', '127_Road to Le Mans') + '03_Classification_Race.CSV'
        manifest = {'folders': [{'url': path} for path in [final, support, first_hour]]}
        self.assertEqual(official.wec_files(manifest), [final])

    def test_reads_legacy_timing_csv_and_preserves_accents(self):
        for encoding in ('utf-8-sig', 'cp1252'):
            csv = 'POSITION;NUMBER;DRIVER_1\n3;33;Stéphane SARRAZIN\n'.encode(encoding)
            rows = official.parse_wec_csv(official.decode_timing_csv(csv))
            self.assertEqual(rows[0]['drivers'], ['Stéphane SARRAZIN'])

    def test_formula_e_uses_published_results_and_standings(self):
        races = [{'id': 'mexico', 'name': 'Mexico City E-Prix', 'date': '2025-01-11', 'circuitName': 'Sample Circuit',
                  'status': 'Completed', 'results': [
                      {'position': 1, 'carNumber': '1', 'driverName': 'Example Driver', 'teamName': 'Example Team',
                       'laps': 36, 'gap': '0.000', 'points': 25, 'grid': 3, 'status': 'Finished'}]}]
        drivers = [{'driverPosition': 1, 'driverFirstName': 'Example', 'driverLastName': 'Driver', 'teamName': 'Example Team', 'driverPoints': 169}]
        teams = [{'teamPosition': 1, 'teamName': 'Example Team', 'teamPoints': 288}]
        meeting = official.fe_meeting([], races, drivers, teams, 2025)
        self.assertEqual(meeting['events'][0]['classification'][0]['laps'], 36)
        self.assertEqual(meeting['standings'][0]['rows'][0]['name'], 'Example Driver')
        self.assertEqual(meeting['standings'][1]['table'], 'teams')
        self.assertEqual(meeting['attribution'], 'data: Formula E')


def official_now():
    return 1795046400


if __name__ == '__main__':
    unittest.main()
