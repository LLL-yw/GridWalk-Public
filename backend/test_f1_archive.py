import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import cache_service as svc
import f1_archive
from collect_f1 import ResultsPage, classification


class ArchiveTests(unittest.TestCase):
    def test_substitute_keeps_current_team_and_original_driver_statistics(self):
        import collect_f1
        driver=dict(givenName='Test',familyName='Driver',driverId='driver_a')
        old=dict(number='6',Driver=driver,Constructor=dict(name='Haas',constructorId='haas'),grid='3')
        new=dict(number='6',Driver=driver.copy(),Constructor=dict(name='Aston Martin',constructorId='aston_martin'))
        collect_f1.preserve_driver_details([new],[old])
        self.assertEqual((new['Constructor']['name'],new['Constructor']['constructorId'],new['grid']),('Aston Martin','aston_martin','3'))
        new['Constructor']=dict(name='HAAS',constructorId='changed_spelling')
        collect_f1.preserve_driver_details([new],[old])
        self.assertEqual(new['Constructor']['constructorId'],'haas')

    def test_targeted_collection_rejects_pre_session_rows_and_provisional_tables(self):
        import collect_f1
        from datetime import datetime,timezone,timedelta
        now=datetime.now(timezone.utc)
        day=now.date().isoformat()
        year=now.year
        prefix=f'/en/results/{year}/races/1302/abu-dhabi'
        race=prefix+'/race-result'
        index=ResultsPage(f'<tbody><tr><td><a href="{race}">Abu Dhabi</a></td><td>{now:%d %b}</td></tr></tbody>')
        weekend=ResultsPage(f'<a href="{prefix}/practice/1">FP1</a><a href="{prefix}/practice/2">FP2</a>')
        html='<tbody><tr><td>1</td><td>12</td><td><b>Test</b><b>Driver</b><b>TST</b></td><td>Team</td><td>1:23.456</td><td>17</td></tr></tbody>'
        calendar={'MRData':{'offset':'0','total':'1','RaceTable':{'Races':[dict(round='1',season=str(year),date=day,time='13:00:00Z',
                  raceName='Abu Dhabi Grand Prix',Circuit={'circuitId':'yas'},FirstPractice={'date':day,'time':'10:00:00Z'},
                  SecondPractice={'date':day,'time':'12:00:00Z'})]}}}
        stamp=datetime.fromisoformat(day+'T09:00:00+00:00').timestamp()
        sources={f'/en/results/{year}/races':index,race:weekend,prefix+'/practice/1':ResultsPage(html)}
        with (tempfile.TemporaryDirectory() as root,patch.object(svc,'ROOT',Path(root)),patch.object(collect_f1,'fetch',side_effect=sources.__getitem__) as fetch,
              patch.object(collect_f1.time,'time',return_value=stamp) as clock):
            with svc.database() as db:
                db.execute('INSERT INTO cache VALUES (?,?,?,?)',(f'/ergast/f1/{year}/races.json?limit=100&offset=0',json.dumps(calendar),stamp,stamp))
            self.assertFalse(collect_f1.collect_event(year,1,'practice1'))
            self.assertNotIn(prefix+'/practice/1',[call.args[0] for call in fetch.call_args_list])
            clock.return_value=stamp+7200
            for text in (html.replace('1:23.456','').replace('<td>17','<td>0'),'<h1>Provisional classification</h1>'+html):
                sources[prefix+'/practice/1']=ResultsPage(text)
                self.assertFalse(collect_f1.collect_event(year,1,'practice1'))
            sources[prefix+'/practice/1']=ResultsPage(html)
            self.assertTrue(collect_f1.collect_event(year,1,'practice1'))
            fetch.reset_mock()
            self.assertTrue(collect_f1.collect_event(year,1,'practice1'))
            self.assertFalse(fetch.called)
            calendar['MRData']['RaceTable']['Races'][0]['FirstPractice']={'date':(now.date()+timedelta(days=1)).isoformat()}
            with svc.database() as db:
                db.execute('UPDATE cache SET body=?,fetched=? WHERE key=?',(json.dumps(calendar),stamp+7200,
                           f'/ergast/f1/{year}/races.json?limit=100&offset=0'))
            collect_f1.collect(year)
            self.assertNotIn(prefix+'/practice/1',[call.args[0] for call in fetch.call_args_list])

    def test_race_result_precedes_points_column_and_revised_position_invalidates_old_points(self):
        cells = '<td>1</td><td>7</td><td><b>First</b><b>Driver</b><b>FDR</b></td><td>Team</td><td>57</td><td>1:24:10</td>'
        for last in ('', '<td></td>', '<td>—</td>', '<td>0</td>'):
            table = ResultsPage('<tbody><tr>' + cells + last + '</tr></tbody>')
            [row] = classification(table, 'results', {})
            self.assertEqual(row['position'], '1')
            self.assertEqual(row.get('points'), '0' if last == '<td>0</td>' else None)
        earlier = [{'id':'a', 'name':'First Driver', 'position':'1', 'points':25, 'grid':'3'}]
        revised = [{'id':'a', 'name':'First Driver', 'position':'4'}]
        [merged] = f1_archive.merge_archive_rows(earlier, revised)
        self.assertNotIn('points', merged)
        self.assertEqual(merged['grid'], '3')

    def test_practice_two_is_published_when_qualifying_and_practice_one_fail(self):
        import datetime as dt
        import collect_f1
        today = dt.datetime.now(dt.timezone.utc).date()
        year = today.year
        base = f'/en/results/{year}/races/1001/qatar'
        race = base+'/race-result'
        index = ResultsPage(f'<tbody><tr><td><a href="{race}">Qatar</a></td><td>{today:%d %b}</td></tr></tbody>')
        weekend = ResultsPage(''.join(f'<a href="{base}/{p}"></a>' for p in ('qualifying','practice/1','practice/2')))
        practice = ResultsPage('<tbody><tr><td>1</td><td>12</td><td><b>Kimi</b><b>Antonelli</b><b>ANT</b></td>'
                               '<td>Mercedes</td><td>1:23.217</td><td>31</td></tr></tbody>')
        def fetch(path):
            if path.endswith('/races'): return index
            if path == race: return weekend
            if path.endswith('/practice/2'): return practice
            raise OSError('session temporarily unavailable')
        with tempfile.TemporaryDirectory() as root, patch.object(svc,'ROOT',Path(root)), patch.object(collect_f1,'fetch',fetch):
            collect_f1.collect(year)
            with svc.database() as db:
                [sheet] = json.loads(db.execute('SELECT body FROM practice_results').fetchone()[0])
                self.assertTrue(sheet['source'].endswith('/practice/2'))
                self.assertEqual(sheet['rows'][0]['drivers'], 'Kimi Antonelli')

    def test_first_practice_creates_only_its_real_round_before_race_or_qualifying(self):
        from result_updates import import_practice
        with tempfile.TemporaryDirectory() as root, patch.object(svc, 'ROOT', Path(root)):
            with svc.database() as db:
                db.execute('CREATE TABLE f1_schedules(year INTEGER PRIMARY KEY, body BLOB, fetched REAL)')
                races = [dict(season='2026',round='22',date='2026-11-29',raceName='Qatar Grand Prix'),
                         dict(season='2026',round='23',date='2026-12-06',raceName='Abu Dhabi Grand Prix')]
                db.execute('INSERT INTO f1_schedules VALUES(?,?,?)',(2026,json.dumps({'MRData':{'RaceTable':{'Races':races}}}),1))
                row = dict(position='1', number='12',drivers='Kimi Antonelli',team='Mercedes',group='',
                           time='1:23.217',laps='28',gap='')
                import_practice(db,'f1','2026',{'f1:2026:22':[
                    dict(label='练习赛 1',source='https://www.formula1.com/en/results/2026/races/1301/qatar/practice/1',rows=[row])]})
            data = json.loads(svc.history('/history/f1/2026.json'))
            self.assertEqual([r['number'] for r in data['rounds']], [22])
            self.assertIn('2026', json.loads(svc.history('/history/f1/seasons.json')))
            self.assertEqual(f1_archive.series_meeting(data)['events'][0]['id'], 'f1-2026-22-free-practice-1')
            race = data['rounds'][0]
            self.assertEqual((race['name'],race['date'],race['standings']), ('Qatar Grand Prix','2026-11-29',[]))
            self.assertEqual([s['id'] for s in race['sessions']], ['free-practice-1'])
            self.assertEqual(race['sessions'][0]['rows'][0]['time'], '1:23.217')

    def test_sprint_qualifying_is_independent_of_regular_qualifying(self):
        html = ('<tbody><tr><td>1</td><td>1</td><td><b>Lando</b><b>Norris</b><b>NOR</b></td>'
                '<td>McLaren</td><td>1:28.723</td><td>1:29.366</td><td>1:27.869</td><td>15</td></tr></tbody>')
        rows = classification(ResultsPage(html), 'sprint-qualifying', {})
        event = dict(season='2026', round='4', date='2026-05-03', raceName='Miami Grand Prix',
                     Circuit={'circuitId':'miami'}, SprintQualifyingResults=rows)
        body = json.dumps({'MRData':{'offset':'0', 'total':'1', 'RaceTable':{'Races':[event]}}}).encode()
        with tempfile.TemporaryDirectory() as root, patch.object(svc, 'ROOT', Path(root)):
            with svc.database() as db:
                path = '/ergast/f1/2026/4/sprint-qualifying.json'
                self.assertTrue(f1_archive.store(db, path, body, 1, 'https://www.formula1.com/en/results'))
                race = f1_archive.season(db, '2026', None)['rounds'][0]
                self.assertEqual([s['id'] for s in race['sessions']], ['sprint-qualifying'])
                self.assertEqual(race['sessions'][0]['rows'][0]['q3'], '1:27.869')
                self.assertEqual(race['sessions'][0]['rows'][0]['laps'], 15)
                self.assertEqual(race['standings'], [])

    def test_revised_classification_keeps_archive_driver_id_and_annotations(self):
        archive = [{'id':'george-russell','name':'George Russell','sharedCar':False,'q1':'1:22.000'}]
        revised = [{'id':'russell','name':'GEORGE RUSSELL','q1':'1:21.000'}]
        self.assertEqual(f1_archive.merge_archive_rows(archive,revised)[0],
                         {**archive[0], 'name':'GEORGE RUSSELL', 'q1':'1:21.000'})
        other = {**archive[0], 'id':'second'}
        self.assertEqual(f1_archive.merge_archive_rows([*archive, other],revised),revised)

    def test_name_fallback_cannot_assign_one_archive_id_to_two_drivers(self):
        archive = [{'id': 'original-id', 'name': 'Alex Smith'}]
        revised = [{'id': 'new-a', 'name': 'Alex Smith'}, {'id': 'new-b', 'name': 'ALEX SMITH'}]
        self.assertEqual(f1_archive.merge_archive_rows(archive, revised), revised)
        exact = {'id': 'original-id', 'name': 'Alex Jones'}
        for rows in ([revised[0], exact], [exact, revised[0]]):
            self.assertEqual(f1_archive.merge_archive_rows(archive, rows), rows)

    def test_durable_after_eviction_in_results_and_history(self):
        path = '/ergast/f1/2026/21/qualifying.json'
        rows = [{'position': str(i), 'Driver': {'driverId': str(i), 'givenName': 'A', 'familyName': str(i)},
                 'Constructor': {'name': 'Team'}, 'Q1': '1:23.456'} for i in (1, 2)]
        event = {'season': '2026', 'round': '21', 'date': '2026-11-22', 'raceName': 'Vegas', 'Circuit': {'circuitId':'vegas'}, 'QualifyingResults': rows}
        data = {'series': 'f1', 'limit': '100', 'total': '2', 'offset': '0', 'RaceTable': {'Races': [event]}}
        body = json.dumps({'MRData': data}).encode()
        with tempfile.TemporaryDirectory() as root, patch.object(svc, 'ROOT', Path(root)):
            with svc.database() as db:
                db.execute('INSERT INTO cache VALUES(?,?,?,?)', (path, body, 1, 1))
                self.assertTrue(f1_archive.store(db, path, body, 1, 'https://www.formula1.com'))
                db.execute('DELETE FROM cache')
                rows.pop()
                self.assertFalse(f1_archive.store(db, path, json.dumps({'MRData': data}).encode(), 2, 'test'))
                data['total'] = '1'
                self.assertFalse(f1_archive.store(db, path, json.dumps({'MRData': data}).encode(), 2, 'test'))
            with patch.object(svc, 'fetch', side_effect=AssertionError('unexpected network')):
                response = svc.application({'REQUEST_METHOD': 'GET', 'PATH_INFO': path, 'QUERY_STRING': 'limit=1&offset=1'},
                                           lambda status, headers: self.assertEqual(status, '200 OK'))
            m = json.loads(response[0])['MRData']
            self.assertEqual(m['RaceTable']['Races'][0]['QualifyingResults'][0]['position'], '2')
            season = json.loads(svc.history('/history/f1/2026.json'))
            self.assertEqual(len(season['rounds'][0]['sessions'][0]['rows']), 2)
            self.assertEqual(json.loads(svc.history('/history/f1/seasons.json')), ['2026'])
            history_dir = Path(root)/'history'
            history_dir.mkdir()
            practice = {'id':'free-practice-1','title':'练习赛 1','rows':[{'id':'1','position':'1'}]}
            season['rounds'][0]['sessions'].append(practice)
            (history_dir/'f1-2026.json').write_text(json.dumps(season))
            data['total']='2'
            corrected = json.loads(body)
            corrected['MRData']['RaceTable']['Races'][0]['QualifyingResults'][0]['Q1']='1:22.222'
            with svc.database() as db:
                self.assertTrue(f1_archive.store(db,path,json.dumps(corrected).encode(),3,'https://www.formula1.com'))
                self.assertFalse(f1_archive.store(db,path,json.dumps(corrected).encode(),4,'https://www.formula1.com'))
            revised_season = json.loads(svc.history('/history/f1/2026.json'))
            self.assertEqual(revised_season['source'].split(' / ').count('Formula 1'), 1)
            amended = revised_season['rounds'][0]['sessions']
            self.assertEqual(next(s for s in amended if s['id']=='qualifying')['rows'][0]['q1'],'1:22.222')
            self.assertIn(practice,amended)

            response = svc.application({'REQUEST_METHOD':'GET','PATH_INFO':'/series/f1/2026'},
                                       lambda status, headers: self.assertEqual(status, '200 OK'))
            event = json.loads(response[0])['events'][0]
            self.assertEqual(event['id'], 'f1-2026-21-qualifying')
            self.assertEqual(event['classification'][0]['q1'], '1:22.222')
            self.assertEqual(event['classification'][0]['drivers'], ['A 1'])
            self.assertEqual(event['date'], '')

    def test_empty_official_result_is_not_a_classification(self):
        self.assertEqual(classification(ResultsPage('<table><tbody><tr><td>Error No results available</td></tr></tbody></table>'),
                                        'results', {}), [])
