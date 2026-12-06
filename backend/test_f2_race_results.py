import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch
import io
from datetime import datetime, timezone

import f2_race_results as results
import result_updates
import session_watch


class F2ResultTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.cache = sqlite3.connect(':memory:')
        self.addCleanup(self.cache.close)
        result_updates.setup(self.cache)
        self.watch = session_watch.database(self.root)
        self.addCleanup(self.watch.close)
        self.event = 'f2-2030-sample'
        self.url = 'https://www.fiaformula2.com/en/racing/2030/sample'
        calendar = {'round': 4, 'id': self.event, 'sourceUrl': self.url, 'sessions': [
            {'id': key, 'label': key, 'startAtUtc': '2030-05-12T10:00:00Z'}
            for key in ('sprint-race', 'feature-race')]}
        mocked = patch.object(results, 'junior_weekends', return_value={('f2','2030'):('',{'sample':calendar})})
        mocked.start()
        self.addCleanup(mocked.stop)
        self.live = [dict(position=1, name='Test One', number='8', laps='12'),
                     dict(position=2, name='TEST TWO', gap='+2.3'),dict(position=3,name='Test Three')]
        self.official = dict(position='1', drivers='Test Two', number='9', team='Team B', laps='12', group='',
                             time='30:04.000', gap='', racePoints=25, status='OK')
        self.body = json.dumps({'events':[dict(id='event-reference',calendarSource=self.url,
                               source='https://en.wikipedia.org/wiki/season',sessions=[{'id':'feature-race'}],
                               classification=[{'drivers':['Test Two'],'grid':'3'}])]}).encode()

    def bulletin(self, session='feature-race', series='f2', event='2030-4', clock=1000):
        with self.watch:
            update=dict(series=series,eventId=event,sessionId=session,eventName='Sample',sessionName=session,
                        kind='race',state='final',at=clock,source=results.TIMING,classification=self.live)
            session_watch.record(self.watch,series,update,clock)

    def put(self, key, rows, source, **fields):
        sheet = dict(sessionKey=key,label=key,source=source,rows=rows,**fields)
        return result_updates.import_practice(self.cache,'f2','2030',{self.event:[sheet]})

    def read(self):
        return results.read_sheets(self.cache,self.root,'2030')

    def test_normal_sync_replaces_live_order_details_and_label_and_keeps_official_corrections(self):
        self.put('entries',[self.official], 'https://www.fia.com/entry-list.pdf')
        self.bulletin()
        first=self.read()
        sheet=first[self.event][-1]
        self.assertEqual(sheet['label'],'feature-race · 暂定成绩')
        self.assertEqual((sheet['rows'][1]['number'],sheet['rows'][1]['team'],sheet['rows'][1]['gap']),
                         ('9','Team B','+2.3'))
        self.assertNotIn('racePoints',sheet['rows'][1])
        self.assertNotIn('round',sheet)
        initial=result_updates.changes(first,{})[0]
        known={self.event:initial['version']}
        self.assertEqual(result_updates.changes(self.read(),known),[])
        interim=json.loads(results.season_view(self.body,first,'2030'))['events'][0]
        self.assertIn('暂定成绩',interim['classification'][0]['result'])
        self.put('feature-race',[self.official],self.url,classificationStatus='final')
        final=self.read()
        self.assertEqual(len(result_updates.changes(final,known)),1)
        self.assertEqual([s['sessionKey'] for s in final[self.event]].count('feature-race'),1)
        enriched=json.loads(results.season_view(self.body,final,'2030'))['events'][0]
        winner=enriched['classification'][0]
        self.assertEqual((winner['drivers'],winner['number'],winner['team'],winner['time'],winner['points'],winner['grid']),
                         (['Test Two'],'9','Team B','30:04.000',25,'3'))
        self.assertNotIn('暂定成绩',winner['result'])
        self.assertEqual(enriched['id'],'event-reference')
        self.assertEqual(self.put('feature-race',[self.official],self.url,classificationStatus='provisional'),0)
        corrected=dict(self.official,racePoints=18)
        self.assertEqual(self.put('feature-race',[corrected],self.url,classificationStatus='final'),1)
        self.assertEqual(self.read()[self.event][-1]['rows'][0]['racePoints'],18)

    def test_sprint_is_independent_and_unknown_rounds_and_other_series_are_ignored(self):
        self.bulletin(session='sprint-race')
        self.bulletin(series='f3')
        self.bulletin(event='2030-5')
        self.assertEqual([s['sessionKey'] for s in self.read()[self.event]],['sprint-race'])
        self.assertEqual(self.cache.execute('select count(*) from practice_results').fetchone()[0],0)
        self.assertEqual(results.season_view(self.body,self.read(),'2030'),self.body)

    def test_later_timing_revision_wins_and_never_replaces_a_fia_classification(self):
        self.bulletin()
        self.live[1]['gap']='+4.6'
        self.bulletin(clock=1020)
        self.assertEqual(self.read()[self.event][0]['rows'][1]['gap'],'+4.6')
        fia=self.body.replace(b'https://en.wikipedia.org/wiki/season',b'https://www.fia.com/results')
        self.assertEqual(results.season_view(fia,self.read(),'2030'),fia)

    def test_phone_delta_endpoint_moves_from_pending_to_provisional_to_official(self):
        import cache_service as service
        self.bulletin()
        def phone(known):
            payload=json.dumps(known).encode()
            statuses=[]
            response=service.application({'REQUEST_METHOD':'POST','PATH_INFO':'/updates/practice/f2/2030',
                                          'CONTENT_LENGTH':str(len(payload)), 'wsgi.input':io.BytesIO(payload)},
                                         lambda status,headers:statuses.append(status))
            self.assertEqual(statuses,['200 OK'])
            return json.loads(response[0])['changes']
        with patch.object(service,'ROOT',self.root):
            first,=phone({})
            self.assertEqual(first['value'][0]['classificationStatus'],'provisional')
            known={self.event:first['version']}
            self.assertEqual(phone(known),[])
            with service.database() as db:
                result_updates.import_practice(db,'f2','2030',{self.event:[dict(sessionKey='feature-race',
                    label='Feature Race',source=self.url,rows=[self.official],classificationStatus='final')]})
            revised,=phone(known)
            self.assertEqual(revised['value'][0]['rows'][0]['racePoints'],25)
            self.assertNotEqual(revised['version'],first['version'])

    def test_f3_delta_reads_only_f3_bulletins_and_preserves_lap_and_retirement(self):
        import cache_service as service
        event = 'f3-2030-test'
        url = 'https://www.fiaformula3.com/en/racing/2030/test'
        race = dict(round=4, id=event, sourceUrl=url, sessions=[
            dict(id='feature-race', label='主赛', startAtUtc='2030-05-12T10:00:00Z')])
        source = results.timing_source('f3')
        with self.watch:
            session_watch.record(self.watch, 'f3', dict(series='f3', eventId='2030-4', sessionId='feature-race',
                eventName='Test', sessionName='主赛', kind='race', state='final', at=1000, source=source,
                classification=[dict(position=1,name='One',laps='20'),dict(position=2,name='Two',gap='+0.726',laps='20'),
                                dict(position=3,name='Three',gap='1 LAP',laps='19'),dict(position=4,name='Four',status='DNF')]), 1000)
        with patch.object(results, 'junior_weekends', return_value={('f3','2030'):('',{'test':race})}), patch.object(service,'ROOT',self.root):
            out = service.application(dict(REQUEST_METHOD='POST', PATH_INFO='/updates/practice/f3/2030',
                CONTENT_LENGTH='2', **{'wsgi.input':io.BytesIO(b'{}')}), lambda *args:None)
        table = json.loads(out[0])['changes'][0]['value'][0]
        self.assertEqual(table['source'],source)
        self.assertEqual([row['gap'] for row in table['rows']],['','+0.726','1 LAP',''])
        self.assertEqual(table['rows'][-1]['status'],'DNF')

    def test_timing_gap_comes_from_leader_gap_and_not_interval_or_last_lap(self):
        from watch_formula import junior_event
        at='2030-05-12T11:00:00Z'
        rows={str(i):dict(position={'Value':str(i)},driver={'FullName':f'Driver {i}','RacingNumber':str(i)},
                          gap={'Value':'+3.2'},interval={'Value':'+1.1'},last={'Value':'1:40.0'},laps={'Value':'18'})
              for i in range(1,4)}
        event=junior_event('f2',{'racedetailsfeed':[at,dict(Season='Formula 2 2030',Round='Round 4',
            Race='Sample',Session='Feature Race')],'sessionfeed':[at,{'Value':'Finalised'}],
            'data':[at,{'Series':'F2','DataWithheld':0},rows]})
        self.assertEqual(event['classification'][1],dict(position=2,name='Driver 2',number='2',gap='+3.2',laps='18'))

    def test_new_f3_weekend_serves_one_final_race_on_both_phone_endpoints_without_a_season_archive(self):
        import cache_service as service
        year = str(datetime.now(timezone.utc).year + 1)
        url = f'https://www.fiaformula3.com/en/racing/{year}/test'
        event = f'f3-{year}-test'
        key = f'f3:{year}:test:feature-race'
        race = dict(id=event, name='Test', round=1, startDate=year+'-05-01', endDate=year+'-05-03',
                    sourceUrl=url, sessions=[dict(id='feature-race',label='Feature Race',startAtUtc=year+'-05-03T10:00:00Z')])
        final_url = f'https://www.fia.com/system/files/decision-document/{year}_test_event_-_f3_race_2_feature_-_final_classification.pdf'
        sheet = dict(sessionKey='feature-race', label='Feature Race', source=final_url, round=1,
                     classificationStatus='final', rows=[self.official,dict(self.official,position='2', drivers='Runner',gap='0.726'),
                     dict(self.official,position='3',drivers='Lapped',laps='11',gap='1 LAP'),
                     dict(self.official,position='NC',drivers='Retired',laps='2',gap='',status='DNF')])
        def phone(path, known=None):
            codes = []
            data = json.dumps(known or {}).encode()
            response = service.application(dict(REQUEST_METHOD='GET' if known is None else 'POST', PATH_INFO=path,
                CONTENT_LENGTH=str(len(data)), **{'wsgi.input':io.BytesIO(data)}), lambda code, headers:codes.append(code))
            self.assertEqual(codes,['200 OK'])
            return json.loads(response[0])
        with (patch.object(service,'ROOT',self.root), patch.object(results,'junior_weekends',return_value={}),
              patch.object(service.junior_discovery,'read',return_value={'test':race}),
              patch.object(service,'published_calendar',return_value=None),patch.object(service,'add_calendar',return_value=None)):
            path = '/series/f3/'+year
            initial = phone('/updates'+path,{})['changes']
            self.assertFalse(any(change['key'] == key for change in initial))
            known = {change['key']:change['version'] for change in initial}
            with service.database() as db:
                self.assertEqual(result_updates.import_practice(db,'f3',year,{event:[sheet]}),1)
            full = phone(path)
            race_event, = [item for item in full['events'] if item.get('classification')]
            self.assertEqual((race_event['id'],race_event['source'],race_event['classificationStatus']), (key,final_url,'final'))
            rows = race_event['classification']
            self.assertEqual([(r['position'],r['gap'],r['result']) for r in rows[1:]],
                             [(2,'0.726','OK'),(3,'1 LAP','OK'),(0,'','DNF')])
            changes = phone('/updates'+path,known)['changes']
            value, = [change['value'] for change in changes if change['key'] == key]
            self.assertEqual(value,race_event)
            known.update({change['key']:change['version'] for change in changes})
            self.assertEqual(phone('/updates'+path,known)['changes'],[])
