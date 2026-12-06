import json
import subprocess
import unittest
from unittest.mock import patch

import series_junior


class JuniorResultsTests(unittest.TestCase):
    def test_fia_publishes_order_before_points_column(self):
        names = ['Pos','Nr','Driver','Team','Laps','Gap first']
        html = '<tr>' + ''.join(f'<td>{name}</td>' for name in names) + '</tr>'
        html += '<tr><td>1</td><td>22</td><td><div class="name">Driver</div></td><td>Team</td><td>23</td><td></td></tr>'
        [row] = series_junior.classifications(html, 1)
        self.assertEqual((row['position'],row['laps'],row['points']), (1,23,None))

    def test_historical_pole_and_fastest_lap_suffixes_preserve_finish_order(self):
        fields = '<tr><td>Pos</td><td>Nr</td><td>Driver</td><td>Team</td><td>Laps</td><td>Gap first</td></tr>'
        for pos, number, gap in [('1P', '8',''), ('2F','9','2.529')]:
            fields += f'<tr><td>{pos}</td><td>{number}</td><td><div class="name">Driver {number}</div></td><td>Team</td><td>22</td><td>{gap}</td></tr>'
        rows = series_junior.classifications(fields,2)
        self.assertEqual([(r['position'],r['gap']) for r in rows],[(1,''),(2,'2.529')])

    def test_gap_evidence_requires_the_same_driver_position_and_date(self):
        record = dict(date='2020-08-02', source='https://example.org/report', rows=[
            dict(driver='Example Driver',position=2,gap='+3.172',laps=20)])
        event = dict(date='',classification=[dict(drivers=['Example Driver'],position=2),
                                              dict(drivers=['Another Driver'],position=2)])
        self.assertTrue(series_junior.fill_historical_gaps(event,record))
        self.assertEqual(event['classification'][0]['gap'],'+3.172')
        self.assertNotIn('gap',event['classification'][1])
        self.assertFalse(series_junior.fill_historical_gaps(event,record))
        self.assertFalse(series_junior.fill_historical_gaps(dict(event,date='2020-08-01'),record))

    def test_official_pdf_separates_gap_interval_laps_and_classified_retirements(self):
        from junior_race_pdf import classification
        text = """Feature Race Final Classification after 20 Laps
 NO DRIVER  NAT TEAM                      LAPS TIME       GAP      INT     KM/H FASTEST ON PTS
 1  8 Alpha ONE   Team A                    20  30:15.123                    170
 2  3 Beta TWO    Team B                    20  30:16.426  1.303    1.303    171
 3  5 Cara THREE  Team C                    20  30:19.123  4.000    2.697    168
 4  9 David FOUR  Team D                    19  30:18.500  1 LAP    1 LAP    163
 5  7 Evie FIVE   Team E                    18  29:20.000  DNF               161
 DISQUALIFIED
    6 Farah SIX   Team F
 OVERALL FASTEST LAP"""
        rows = classification(text,6)
        self.assertEqual([r['gap'] for r in rows],['30:15.123','1.303','4.000','1 LAP','',''])
        self.assertEqual([(r['position'],r['result']) for r in rows[-2:]],[(5,'DNF'),(0,'DQ')])
        with self.assertRaises(ValueError):
            classification(text.replace('Final Classification','Provisional Classification'),6)

    def test_verified_silverstone_alias_merges_into_the_shipped_session_and_one_delta(self):
        current = 'f3:2026:silverstone:feature-race'
        old = 'f3:2026:wiki:SIL:feature-race'
        base = dict(status='completed',date='',classification=[],sessions=[{'id':'feature-race'}])
        body = json.dumps({'events':[dict(base,id=old,source='https://en.wikipedia.org/sample'),
                                     dict(base,id=current,scheduledLaps=21)]}).encode()
        normalized = series_junior.add_verified_classifications(body)
        rows = json.loads(normalized)['events']
        self.assertEqual([e['id'] for e in rows],[current])
        self.assertEqual((rows[0]['scheduledLaps'],rows[0]['classification'][1]['gap']),(21,'0.908'))
        selected = series_junior.reviewed_race_events(normalized)
        self.assertEqual(series_junior.replaced_aliases(selected),{old})
        self.assertEqual(series_junior.replaced_aliases({}),set())

    def test_2019_barcelona_preserves_display_names_and_unclassified_fia_order(self):
        record = series_junior.historical_gaps()['f3:2019:wiki:CAT:race-2']
        names = ['Jake Hughes', 'Fabio Scherer', 'Yifei Ye', 'Raoul Hyman', 'Simo Laaksonen', 'Artem Petrov']
        event = dict(date=record['date'], classification=[dict(position=0,drivers=[name]) for name in names])
        self.assertTrue(series_junior.fill_historical_gaps(event, record))
        entries = event['classification']
        self.assertEqual([entry['number'] for entry in entries], ['11','5','22','9','15','8'])
        self.assertEqual((entries[2]['drivers'],entries[2]['gap'],entries[2]['laps']), (['Yifei Ye'],'DNF',0))
        self.assertFalse(series_junior.fill_historical_gaps(event, record))

    def test_historical_details_keep_race_identity_and_pit_lane_start(self):
        race_id = 'f3:2024:wiki:MNZ:sprint-race'
        event = {'id': race_id, 'status': 'completed', 'date': '2024-08-31', 'classification': []}
        body = json.dumps({'events': [event]}).encode()
        entry = json.loads(series_junior.add_verified_classifications(body))['events'][0]
        self.assertEqual(entry['id'], race_id)
        self.assertEqual(len(entry['classification']), 30)
        rows = {row['number']: row for row in entry['classification']}
        self.assertEqual((rows['7']['laps'], rows['7']['points'], rows['8']['grid']), (17, 10, 'PL'))
        self.assertEqual(sum(row['points'] is not None for row in rows.values()), 10)
        self.assertIn('Final%20Classification.pdf', entry['source'])
        event['date'] = '2024-09-01'
        body = json.dumps({'events': [event]}).encode()
        self.assertEqual(series_junior.add_verified_classifications(body), body)

    def test_monaco_grid_keeps_pit_lane_and_an_imola_cancellation(self):
        monaco = {'id': 'f3:2023:grand-prix-de-monaco:feature-race', 'status': 'completed',
                  'date': '2023-05-28', 'classification': []}
        imola = {'id': 'f3:2023:calendar:IMO', 'status': 'cancelled', 'date': '', 'classification': []}
        body = json.dumps({'events': [monaco, imola]}).encode()
        race, cancelled = json.loads(series_junior.add_verified_classifications(body))['events']
        rows = race['classification']
        self.assertEqual({row['number'] for row in rows if row['grid'] == 'PL'}, {'29', '30', '31'})
        self.assertEqual(sum(row['points'] is not None for row in rows), 10)
        self.assertEqual(cancelled, imola)

    def test_published_document_is_included_when_the_html_archive_is_unavailable(self):
        missing = subprocess.CalledProcessError(22, ['curl'])
        with patch.object(series_junior, 'page', side_effect=missing), patch.object(series_junior.time, 'sleep'):
            events = series_junior.fetch('f2', '2024')['events']
        by_id = {event['id']: event for event in events}
        self.assertEqual(len(events), 28)
        self.assertEqual(len(by_id), 28)
        self.assertTrue(all(len(event['classification']) == 22 for event in events))
        monza = by_id['f2:2024:monza:sprint-race']
        self.assertEqual((monza['round'], monza['date']), (11, '2024-08-31'))
        self.assertEqual([row['points'] for row in monza['classification'] if row['position'] == 8], [0.5, 0.5])
        baku = {row['number']: row for row in by_id['f2:2024:wiki:BAK:feature-race']['classification']}
        self.assertEqual((baku['22']['laps'], baku['22']['points'], baku['22']['grid']), (17, 19, '1'))
        self.assertEqual((baku['9']['result'], baku['9']['laps']), ('DSQ', None))
        self.assertEqual((baku['21']['result'], baku['21']['laps']), ('DNF', 0))
        abu_dhabi = {row['number']: row for row in by_id['f2:2024:wiki:YAS:feature-race']['classification']}
        self.assertEqual(abu_dhabi['17']['grid'], 'PL')
        self.assertEqual((abu_dhabi['4']['result'], abu_dhabi['4']['grid']), ('DNS', ''))

    def test_three_races_keep_distinct_ids_and_unclassified_rows(self):
        base = '/events/fia-formula-3-championship/season-2026/'
        paths = [base + 'madrid/' + session + '-classification'
                 for session in ('sprint-race', 'feature-race-i', 'feature-race-ii')]
        html = '<h1>Madrid</h1>' + ''.join(f'<a href="{path}">Race</a>' for path in reversed(paths))
        html += '<a href="https://elsewhere.example/results">Other link</a>'
        html += '<tr>' + ''.join(f'<td>{label}</td>' for label in
                                 ('Pos', 'Nr', 'Driver', 'Points', 'Team', 'Gap first', 'Laps')) + '</tr>'
        for number in range(1, 31):
            pos, gap = (number, '+5') if number < 30 else (999, 'DNF')
            html += (f'<tr><td>{pos}</td><td>{number}</td>'
                     f'<td><div class="name">Driver {number}</div><div>ITA</div></td>'
                     f'<td>0</td><td>Team</td><td>{gap}</td><td>10</td></tr>')
        pages = {path: html for path in paths}
        pages[base + 'fia-formula-3'] = f'<a href="{paths[-1]}">Madrid</a>'
        with (patch.object(series_junior, 'page', side_effect=pages.__getitem__),
              patch.object(series_junior, 'verified_results', return_value={}),
              patch.object(series_junior.time, 'sleep')):
            events = series_junior.fetch('f3', '2026')['events']
        self.assertEqual([event['sessions'][0]['id'] for event in events],
                         ['sprint-race', 'feature-race-i', 'feature-race-ii'])
        self.assertEqual(len({event['id'] for event in events}), 3)
        self.assertEqual(events[0]['classification'][0]['drivers'], ['Driver 1'])
        self.assertEqual(events[0]['classification'][-1]['position'], 0)
        self.assertEqual(events[0]['classification'][-1]['result'], 'DNF')


if __name__ == '__main__':
    unittest.main()
