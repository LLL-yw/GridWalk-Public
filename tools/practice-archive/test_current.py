"""A session can be published while the weekend is still in progress."""
import json
import sqlite3
import unittest
from unittest.mock import patch

import requests
import collect
import current
import watch_indycar


class LiveSheetsTest(unittest.TestCase):
    def test_final_race_checks_each_classified_gap_before_skipping_fia_bulletin(self):
        rows = [dict(position='1',gap=''),dict(position='2',gap='+1.1'),
                dict(position='3',gap=''),dict(position='4',status='DNF',gap='')]
        sheet = dict(classificationStatus='final',rows=rows)
        self.assertFalse(current.has_final_race_gaps(sheet))
        rows[2]['gap']='1 LAP'
        self.assertTrue(current.has_final_race_gaps(sheet))
        self.assertFalse(current.has_final_race_gaps(dict(sheet,classificationStatus='provisional')))

    def test_completed_race_classification_with_partial_points_and_no_winner_time(self):
        event = dict(id='f2-2026-lusail',sourceUrl='https://www.fiaformula2.com/en/racing/2026/lusail',
                     startDate='2026-11-27',endDate='2026-11-29',round=13,sessions=[dict(id='sprint-race',label='冲刺赛')])
        rows = [dict(displayPosition=str(i),racingNumber=str(i),driverFirstName='Driver',driverLastName=str(i),
                     version='Provisional',lapsCompleted=15) for i in (1,2,3)]
        rows[1]['racePoints'] = 7
        rows[2]['racePoints'] = 0
        sprint = dict(session='Race',shortName='Sprint Race',state='completed',isAvailable=True,sessionType='Race',
                      startTime='2026-11-28T12:00:00Z',value='f2/race?meeting=42&session=1',results=rows)
        data = json.dumps(dict(sessions=[sprint],scheduledLapCount=57),separators=(',',':'))
        html = '<script>self.__next_f.push(' + json.dumps([1,data]) + ')</script>'
        visa = '/system/files/decision-document/2026_lusail_event_-_visa_-_f2_lusail_2026.pdf'
        board = (current.BeautifulSoup('<a href="'+visa+'"></a>', 'html.parser'), '')
        with patch.object(current,'get',side_effect=[html, b'%PDF-fixture']), patch.object(current.subprocess,'run') as pdf:
            pdf.return_value.stdout = b'Number of laps for the Races    Sprint Race = Twenty-three (23) laps or 45 mins + 1 lap\nFeature Race = 32 laps'
            [sheet] = current.official_junior_sheets('f2',2026,event,board)
        self.assertEqual([r.get('racePoints') for r in sheet['rows']], [None,7,0])
        self.assertEqual(sheet['distance'], dict(scheduledLaps=23,completedLaps=15))
        self.assertTrue(sheet['distanceSource'].endswith(visa))

    def test_qualifying_survives_practice_api_outage(self):
        url = 'https://www.fiaformula2.com/en/racing/2026/qatar'
        event = dict(id='f2-2026-qatar',sourceUrl=url,startDate='2026-11-27',endDate='2026-11-29',
                     sessions=[dict(id=k,label=k) for k in ('practice','qualifying')])
        api = {'baseUrl':'https://api.formula1.com','endpoint':{'results':'/v2/core-fom-results'},'key':{'public':'fixture'}}
        packets = [dict(api=api)]
        for index, kind in enumerate(('Practice','Qualifying'), 1):
            packets.append(dict(session=kind,shortName=kind,state='completed',isAvailable=True,sessionType=kind,
                                sessionNumber=index,startTime='2026-11-27T12:00:00Z',
                                value=f'f2/{kind.lower()}?meeting=42&session={index}'))
        packets[-1]['results'] = [dict(displayPosition='1',racingNumber='7',driverFirstName='A',driverLastName='B',
                                       classifiedTime='1:35.818',lapsCompleted=0)]
        data = json.dumps(packets,separators=(',',':'))
        html = '<script>self.__next_f.push(' + json.dumps([1,data]) + ')</script>'
        with patch.object(current,'get',return_value=html), patch.object(requests,'get',side_effect=requests.Timeout()):
            [sheet] = current.official_junior_sheets('f2',2026,event)
        self.assertEqual((sheet['sessionKey'],sheet['rows'][0]['laps']), ('qualifying','0'))

    def test_entry_list_and_only_final_feature_grid_award_pole(self):
        prefix = '/system/files/decision-document/2026_lusail_event_-_f2_'
        files = ['lusail_entry_list.pdf', 'race_1_sprint_-_final_starting_grid.pdf',
                 'race_2_feature_-_provisional_grid.pdf', 'race_2_feature_-_final_starting_grid.pdf']
        board = (current.BeautifulSoup(''.join('<a href="' + prefix + name + '"></a>' for name in files),
                                       'html.parser'), prefix)
        event = dict(round=13, startDate='2026-11-27', sessions=[dict(id='feature-race'), dict(id='sprint-race')])
        names = ['Ugo Ugochukwu'] + ['Driver ' + str(n) for n in range(1, 10)]
        entry = '\n'.join(f'{n + 21}  {name}   USA   Van Amersfoort Racing' for n, name in enumerate(names))
        with patch.object(current, 'get', return_value=b'%PDF-fixture') as fetch, patch.object(current.subprocess, 'run') as pdf:
            pdf.return_value.stdout = entry.encode()
            entrants = current.junior_entry_sheet('f2', 2026, event, board)
            self.assertEqual(entrants['rows'][0]['drivers'], names[0])
            pdf.return_value.stdout = b'Cover\f1    21   Ugo UGOCHUKWU'
            [pole] = current.junior_poles('f2', event, board, entrants)
            self.assertEqual((pole['sessionKey'], pole['rows'][0]['polePoints']), ('feature-race-pole', 2))
            self.assertEqual(fetch.call_count, 2)
            self.assertTrue(pole['source'].endswith(files[-1]))

    def test_fia_staggered_provisional_grid_uses_only_first_car(self):
        text = 'cover\f              22 Ugo UGOCHUKWU             1:35.818\n         1       Van Amersfoort Racing             9 Gabriele MINI'
        rows = [dict(number='22', drivers='Ugo Ugochukwu'), dict(number='9', drivers='Gabriele Mini')]
        self.assertEqual(current.pole_grid_entry(text, rows), rows[0])
        self.assertIsNone(current.pole_grid_entry(text, rows[1:]))

    def test_wec_can_publish_before_first_race_with_two_real_event_keys(self):
        db = sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.execute('CREATE TABLE cache(key TEXT, body BLOB)')
        self.assertFalse(current.finished('wec',2027,db,'2027-03-24'))
        events = current.finished('wec',2027,db,'2027-03-25')
        [announced] = events
        def file(slug, day, series='FIA WEC'):
            return {'url': f'/wec/results/{slug}/01_{series}/{day}1000_Hyperpole HYPERCAR/Classification_Final.csv'}
        manifest = [file('01_QATAR','20270325'),file('01_QATAR','20270325','Support'),
                    file('01_QATAR','20270310'),file('02_QATAR','20270325')]
        with patch.object(collect,'read',side_effect=[{'galleriesUrl':'seasons'},{'seasons':[{'name':'2027','manifestUrl':'files'}]},manifest]):
            jobs = list(collect.wec_jobs(events))
        self.assertEqual([j[0] for j in jobs], ['wec:2027:01_QATAR',announced])
        self.assertEqual(jobs[0][1:],jobs[1][1:])
        self.assertEqual(jobs[0][2], '2027-03-25')

    def test_indy_early_sheet_requires_unique_race_date_and_official_status(self):
        projected = [dict(id='indycar:2027:calendar:St Pete',endDate='2027-03-07')]
        activity = {'trackactivity':{'event':{'eventid':'91','sessions':{'session':
                    {'sessiontype':'R','startdatetime':'2027-03-07T14:00:00-05:00'}}}}}
        descriptor = dict(eventId='91',kind='practice',sessionName='Practice 1')
        active = {'113':(descriptor,True),'114':(descriptor,False)}
        with patch.object(watch_indycar,'read_json',return_value=activity), patch.object(watch_indycar,'nearby',return_value=active):
            jobs = list(current.early_indy_sessions(projected))
            self.assertEqual([j[0] for j in jobs], [projected[0]['id'],'indycar:2027:91'])
            self.assertTrue(all(j[-1].endswith('=113') for j in jobs))
            self.assertFalse(list(current.early_indy_sessions(projected * 2)))

    def test_fe_matches_official_round_before_race_and_rejects_conflicting_race_date(self):
        event = dict(id='fe:2026-2027:calendar:Monaco',round=8,name='摩纳哥',date='2027-05-02')
        def index(url):
            if url.endswith('results/index.json'):
                items = [dict(id='season',title='Season 13 - 2026-27')]
            elif url.endswith('season/index.json'):
                items = [dict(id='sat',title='R07 Monaco'),dict(id='sun',title='R08 Monaco')]
            elif url.endswith('sun/index.json'):
                items = [dict(id='series',title='ABB FIA Formula E World Championship')]
            elif url.endswith('series/index.json'):
                items = [dict(id='dir/202705021100_Duels Merge',title='Duels Merge',extention='catalog'), *race]
            else:
                items = [dict(id='dir/Classification_Final.csv')]
            return {'items':items}
        race = []
        with patch.object(collect,'read',side_effect=index):
            [job] = collect.fe_event(event)
            self.assertEqual(job[:3], (event['id'],'Duels Merge','2027-05-02'))
            race.append(dict(id='dir/202705011400_Race',title='Race',extention='catalog'))
            with self.assertRaisesRegex(ValueError,'no official round'):
                collect.fe_event(event)


if __name__ == '__main__':
    unittest.main()
