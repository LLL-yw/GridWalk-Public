import unittest

from qualifying_brief import bulletin


class QualifyingBriefTests(unittest.TestCase):
    def setUp(self):
        self.rows = [{'id': f'd{i}', 'position': i} for i in range(1, 10)]
        self.update = {'phase': 'Q1', 'state': 'final', 'season': 2026, 'round': 3, 'expectedEliminations': 3,
                       'leader': self.driver(2), 'eliminated': [self.driver(i) for i in (9, 8, 1)]}
        self.race = {'season': '2026', 'round': '3', 'Qualifying': {'date': '2026-03-21', 'time': '12:00:00Z'}}
        self.round = '2'

    @staticmethod
    def driver(i):
        return {'id': f'd{i}', 'name': f'车手{i}'}

    def fetch(self, path):
        if path == '2026/races.json':
            return {'RaceTable': {'Races': [self.race]}}
        self.assertEqual(path, '2026/2/driverstandings.json')
        return {'StandingsTable': {'StandingsLists': [{'season': '2026', 'round': self.round,
                'DriverStandings': [{'position': str(r['position']), 'Driver': {'driverId': r['id']}}
                                    for r in self.rows]}]}}

    def test_only_confirmed_eliminations_in_top_eight_lead(self):
        for phase in ('Q1', 'Q2'):
            self.update['phase'] = phase
            result = bulletin(self.update, self.fetch)
            self.assertEqual(result['upsetDriverIds'], ['d1', 'd8'])
            self.assertIn('车手1、车手8', result['title'])
            self.assertNotIn('积分榜', result['title'] + result['body'])
            self.assertNotIn('车手9', result['title'])
            self.assertIn('车手2本节第一', result['body'])
            self.assertIn('车手9、车手8、车手1', result['body'])

    def test_team_headline_uses_current_event_team_ids(self):
        for d in self.update['eliminated'][1:]:
            d.update(teamId='team-a', teamName='甲队')
        result = bulletin(self.update, self.fetch)
        self.assertIn('甲队', result['title'])
        self.assertIn('车手9、车手8、车手1', result['body'])
        self.update['eliminated'][-1]['teamId'] = 'team-b'
        self.assertNotIn('甲队', bulletin(self.update, self.fetch)['title'])

    def test_unconfirmed_or_incomplete_updates_are_silent(self):
        for changes in ({'state': 'clock_expired'}, {'state': 'provisional'}, {'state': 'live'},
                        {'expectedEliminations': None}, {'expectedEliminations': 4}, {'leader': None},
                        {'leader': {'id': 'd2', 'name': ''}}, {'eliminated': []},
                        {'eliminated': [self.driver(i) for i in (1, 1, 8)]},
                        {'eliminated': [self.driver(i) for i in (1, 2, 8)]}):
            with self.subTest(changes=changes):
                self.assertIsNone(bulletin(dict(self.update, **changes), self.fail))

    def test_q3_leader_and_confirmed_grid_pole_are_distinct(self):
        self.update.update(phase='Q3', gridPole=self.driver(1))
        result = bulletin(self.update, self.fail)
        self.assertIn('车手2', result['title'])
        self.assertNotIn('杆位', result['title'])
        self.assertEqual(result['body'], '正赛杆位：车手1。')
        self.update.pop('gridPole')
        self.assertEqual(bulletin(self.update, self.fail)['body'], '')

    def test_normal_brief_varies_by_weekend_and_is_stable_on_retry(self):
        self.update.update(eliminated=[self.driver(9)], expectedEliminations=1, standingsAtQualifyingStart={})
        titles = set()
        for weekend in range(1, 5):
            self.update['round'] = weekend
            result = bulletin(self.update, self.fail)
            self.assertEqual(result, bulletin(self.update, self.fail))
            self.assertIn('车手2', result['title'])
            self.assertIn('车手9', result['body'])
            titles.add(result['title'])
        self.assertEqual(len(titles), 4)

    def test_standings_must_apply_before_qualifying(self):
        self.round = '3'
        self.assertFalse(bulletin(self.update, self.fetch)['upsetDriverIds'])
        self.round = '2'
        self.race['Sprint'] = {'date': '2026-03-21', 'time': '07:00:00Z'}
        self.assertFalse(bulletin(self.update, self.fetch)['upsetDriverIds'])
        start = '2026-03-21T12:00:00Z'
        self.update.update(qualifyingStart=start, standingsAtQualifyingStart={
            'asOf': start, 'season': 2026, 'round': 3, 'drivers': self.rows})
        self.assertEqual(bulletin(self.update, self.fail)['upsetDriverIds'], ['d1', 'd8'])
        self.update['standingsAtQualifyingStart']['asOf'] = '2026-03-21T12:30:00Z'
        self.assertFalse(bulletin(self.update, self.fail)['upsetDriverIds'])

    def test_no_table_or_partial_table_still_renders_the_normal_brief(self):
        self.rows.pop(0)
        self.assertFalse(bulletin(self.update, self.fetch)['upsetDriverIds'])
        def unavailable(path):
            raise TimeoutError()
        self.assertIn('车手9、车手8、车手1', bulletin(self.update, unavailable)['body'])
        self.update['round'] = 1
        self.assertFalse(bulletin(self.update, self.fail)['upsetDriverIds'])


class RegionalQualifyingTests(unittest.TestCase):
    def setUp(self):
        self.event = dict(series='indycar', season=2026, round=3, phase='round2',
                          state='final', expectedEntries=2,
                          classification=[dict(id='a', name='甲', position=1),
                                          dict(id='b', name='乙', position=2, outcome='eliminated')])

    def test_requires_complete_confirmed_section(self):
        for changes in [dict(state='provisional'), dict(expectedEntries=3), dict(expectedEntries=False),
                        dict(classification=self.event['classification'][:1]*2), dict(phase='practice')]:
            with self.subTest(changes=changes):
                self.assertIsNone(bulletin(dict(self.event, **changes), self.fail))
        self.assertIn('止步本节的有乙', bulletin(self.event, self.fail)['body'])

    def test_juniors_only_report_combined_final(self):
        for series in ('f2', 'f3'):
            for phase in ('groupA', 'groupB', 'overall'):
                result = bulletin(dict(self.event, series=series, phase=phase), self.fail)
                self.assertEqual(result is not None, phase == 'overall')
                if result:
                    self.assertEqual(len(result['classification']), 2)
                    self.assertNotIn('淘汰', result['body'])
        u = dict(self.event, series='f2', phase='overall')
        del u['classification']
        u['reportText'] = 'F2 Qualifying Group A - Final Classification\n1  4 A  Team\n2  9 B  Team'
        self.assertIsNone(bulletin(u, self.fail))

    def test_wec_categories_and_fe_duels_get_distinct_keys(self):
        def result(**values):
            return bulletin(dict(self.event, **values), self.fail)
        w = dict(series='wec', phase='hyperpole1')
        self.assertIsNone(result(**w))
        self.assertNotEqual(result(**w, className='LMGT3')['sectionId'],
                            result(**w, className='Hypercar')['sectionId'])
        d = dict(series='fe', phase='quarter')
        self.assertIsNone(result(**d))
        self.assertIsNone(result(**d, heat=5))
        self.assertNotEqual(result(**d, heat=1)['sectionId'], result(**d, heat=2)['sectionId'])
        self.assertIn('乙', result(**d, heat=1)['body'])

    def test_unclassified_entry_keeps_official_status(self):
        self.event['classification'][1] = dict(id='b', name='乙', status='DSQ')
        result = bulletin(self.event, self.fail)
        self.assertEqual(result['classification'][1]['status'], 'DSQ')
        self.assertNotIn('第2', result['body'])

    def test_indy_rejects_another_session(self):
        self.event.pop('classification')
        self.event['sessionReport'] = dict(SessionName='Combined Qualifying', records=[
            dict(DriversID=10, DriverName='甲', PositionFinish=1),
            dict(DriversID=20, DriverName='乙', PositionFinish=2)])
        self.assertIsNone(bulletin(self.event, self.fail))
        self.event['sessionReport']['SessionName'] = 'Qualifying - Round 2'
        self.assertEqual(bulletin(self.event, self.fail)['classification'][0]['id'], '10')

    def test_fe_can_report_a_published_duel_without_merged_results(self):
        sheet = ('Round 17 - London E-Prix - Qualifying Duel Quarter-Final 3\n'
                 'CLASSIFICATION\nPOS NO DRIVER       NAT TEAM\n'
                 ' 1 51 Nico MÜLLER   SUI Porsche   1:07.465\n'
                 ' 2 33 Dan TICKTUM   GBR CUPRA\n'
                 '\fANALYSIS\n 1 20 Unrelated Lap   GBR Team   1:01.000\n')
        u = dict(series='fe', season=2026, round=17, phase='quarter', heat=3,
                 expectedEntries=2, state='classification', reportText=sheet)
        result = bulletin(u, self.fail)
        self.assertEqual(result['state'], 'classification')
        self.assertEqual(result['classification'][0]['name'], 'Nico MÜLLER')
        self.assertNotIn('bestLap', result['classification'][1])
        self.assertEqual(result['sectionId'], bulletin(dict(u, state='final'), self.fail)['sectionId'])
        for change in (dict(heat=2), dict(round=16), dict(state='live'), dict(phase='groupA'),
                       dict(series='indycar', phase='round2'),
                       dict(reportText=sheet.replace('CLASSIFICATION', 'PROVISIONAL CLASSIFICATION')),
                       dict(reportText=sheet.replace(' 2 33', ' 1 33')),
                       dict(reportText=sheet.replace(' 2 33', ' 2 51')),
                       dict(reportText=sheet.replace(' 2 33 Dan TICKTUM   GBR CUPRA', ''))):
            with self.subTest(change=change):
                self.assertIsNone(bulletin(dict(u, **change), self.fail))
