import json
import sqlite3
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

import cache_database
from cache_policy import LIVE
import cache_service
import session_cadence as cadence
import session_watch
import collect_seasons


class SessionCadenceTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.db = sqlite3.connect(self.root/'cache.sqlite3')
        self.addCleanup(self.db.close)
        cache_database.initialize_schema(self.db)
        self.now = datetime(2030,6,5,10,tzinfo=timezone.utc).timestamp()
        self.start = '2030-06-05T10:00:00Z'

    def put(self, key, obj):
        with self.db:
            self.db.execute('INSERT OR REPLACE INTO cache VALUES (?,?,?,?)',
                            (key,json.dumps(obj),self.now,self.now))

    def test_each_regional_series_switches_at_exact_start_and_verified_publication(self):
        for series in ('f2','f3','fe','wec','indycar'):
            with self.subTest(series=series):
                key = '/series/fe/season-16' if series=='fe' else f'/series/{series}/2030'
                event = dict(id=series+':2030:1',name='Venue',date=self.start[:10],round=1,status='scheduled',
                             raceSchedule=[dict(id='race',startAtUtc=self.start)],
                             sessions=[dict(id='race',status='completed')],classification=[])
                doc = dict(series=series,season=2030,events=[event])
                self.put(key,doc)
                def check(now):
                    return cadence.regional_slots(self.db,self.root,series,2030,now)
                self.assertEqual(cadence.next_delay(check(self.now-10),self.now-10,900,30),10)
                self.assertFalse(cadence.open_sessions(check(self.now-1),self.now-1))
                self.assertTrue(cadence.open_sessions(check(self.now),self.now))
                event.update(status='completed',classificationStatus='provisional',classification=[{'position':1}])
                self.put(key,doc)
                self.assertTrue(cadence.open_sessions(check(self.now),self.now))
                event['classificationStatus']='final'
                self.put(key,doc)
                self.assertFalse(cadence.open_sessions(check(self.now),self.now))
                event.update(classification=[],status='cancelled')
                self.put(key,doc)
                self.assertFalse(cadence.open_sessions(check(self.now),self.now))

    def test_f1_schedule_and_live_archive_are_read_from_production_tables(self):
        race=dict(round='1',date='2030-06-05',time='10:00:00Z',
                  FirstPractice=dict(date='2030-06-05',time='07:00:00Z'))
        self.put('/ergast/f1/2030/races.json?limit=100&offset=0',
                 {'MRData':{'RaceTable':{'Races':[race]}}})
        with self.db:
            self.db.execute('INSERT INTO practice_results VALUES (?,?,?)',
                            ('practice/f1/2030','f1:2030:1',json.dumps([dict(label='练习赛 1',
                             source='https://www.formula1.com/practice/1',rows=[dict(position='1',laps='20',time='1:22.410')])])))
        with patch.object(cache_service,'ROOT',self.root):
            path='/ergast/f1/2030/1/results.json'
            meta=('2030','1','results')
            self.assertNotEqual(cache_service.collection_policy(path,meta,self.now-1), LIVE)
            self.assertEqual(cache_service.collection_policy(path,meta,self.now), LIVE)
            with self.db:
                self.db.execute('INSERT INTO f1_archive VALUES (?,?,?,?,?,?,?)',
                                (2030,1,'results',json.dumps({'MRData':{'RaceTable':{'Races':[{'Results':[
                                 {'position':'1','laps':'18','Time':{'time':'30:05.220'}}]}]}}}),self.now,'https://www.formula1.com/results',1))
            self.assertNotEqual(cache_service.collection_policy(path,meta,self.now+61),LIVE)

    def test_fe_pdf_ends_fast_collection_before_the_csv_without_closing_the_other_round(self):
        watcher=session_watch.database(self.root)
        self.addCleanup(watcher.close)
        key='/series/fe/season-16'
        def still_waiting(number):
            self.put(key,{'series':'fe','season':2030,'events':[{
                'id':'fe:2029-2030:'+str(number),'round':number,'date':self.start[:10],'status':'scheduled',
                'raceSchedule':[{'id':'race','startAtUtc':self.start}], 'classification':[]}]})
            slots=cadence.regional_slots(self.db,self.root,'fe',2030,self.now)
            return cadence.open_sessions(slots,self.now)
        for ordinal, year in [(3,'2030'),(7,'2029-2030')]:
            with self.subTest(year=year):
                identity='fe:'+year+':'+str(ordinal)
                self.assertTrue(still_waiting(ordinal))
                with watcher:
                    self.assertTrue(session_watch.record(watcher,'fe',dict(series='fe',eventId=identity,eventName='Venue',sessionId='e-prix',
                        sessionName='正赛',kind='race',state='final',at=self.now,source='https://timing.example/final.pdf',
                        classification=[dict(position=1,id='5',name='Winner')]),self.now))
                self.assertFalse(still_waiting(ordinal))
                self.assertTrue(still_waiting(ordinal+1))

    def test_junior_delayed_start_restarts_fast_and_only_verified_final_stops_it(self):
        event = dict(id='f2-2030-yas',round=14,sourceUrl='https://www.fiaformula2.com/en/racing/2030/yas',
                     sessions=[dict(id='practice',startAtUtc=self.start)])
        sheet=dict(label='Practice',sessionKey='practice',source=event['sourceUrl'],rows=[dict(position='1',time='1:23.500')])
        with patch('session_cadence.junior_weekends',return_value={('f2','2030'):('',{'yas':event})}):
            def active(signal=None):
                signals={'2030-14/practice':dict(phase=signal,at=self.now)} if signal else {}
                slots=cadence.regional_slots(self.db,self.root,'f2',2030,self.now+60,signals=signals)
                return cadence.open_sessions(slots,self.now+60)
            self.assertFalse(active('delayed'))
            self.assertFalse(active('cancelled'))
            self.assertTrue(active('started'))
            for status in (None,'provisional','final'):
                self.db.execute('INSERT OR REPLACE INTO practice_results VALUES (?,?,?)',('practice/f2/2030',event['id'],
                                json.dumps([dict(sheet,classificationStatus=status)])))
                self.assertEqual(active(),status!='final')

    def test_f1_archive_without_measured_results_cannot_close_a_future_or_active_session(self):
        race=dict(round='1',date=self.start[:10],time='10:00:00Z')
        self.put('/ergast/f1/2030/races.json?limit=100&offset=0',{'MRData':{'RaceTable':{'Races':[race]}}})
        def store(rows, fetched):
            data=json.dumps({'MRData':{'RaceTable':{'Races':[dict(Results=rows)]}}})
            self.db.execute('INSERT OR REPLACE INTO f1_archive VALUES (?,?,?,?,?,?,?)',
                            (2030,1,'results',data,fetched,'https://www.formula1.com/results',len(rows)))
        rows=[dict(position='1',laps='0',Time={})]
        store(rows,self.now)
        self.assertEqual(cadence.f1_slots(self.db,2030,self.now),[(self.now,False)])
        rows[0].update(laps='57',Time={'time':'1:25:45.108'})
        store(rows,self.now-10000)
        self.assertEqual(cadence.f1_slots(self.db,2030,self.now),[(self.now,False)])
        store(rows,self.now+3600)
        self.assertEqual(cadence.f1_slots(self.db,2030,self.now-1),[(self.now,False)])
        self.assertEqual(cadence.f1_slots(self.db,2030,self.now+3600),[(self.now,True)])

    def test_offseason_does_not_schedule_old_championships_unless_requested(self):
        with patch.object(collect_seasons,'database',return_value=self.db),patch.object(collect_seasons.time,'time',return_value=self.now), \
                patch.object(collect_seasons,'collection_intervals',return_value=(900,30)),patch.object(collect_seasons,'refresh') as fetch:
            collect_seasons.collect('f3')
            self.assertEqual([c.args[0] for c in fetch.call_args_list],['/series/f3/2030'])
            fetch.reset_mock()
            self.db.execute('INSERT INTO pending(key,requested) VALUES (?,?)',('/series/f3/2020',self.now))
            collect_seasons.collect('f3')
            self.assertIn('/series/f3/2020',[c.args[0] for c in fetch.call_args_list])
            self.assertNotIn('/series/f3/2019',[c.args[0] for c in fetch.call_args_list])

    def test_official_practice_status_and_independent_start_deadline(self):
        event='wec:2030:venue'
        sheet=dict(label='Free Practice 1',source='https://files.alkamelcloud.com/result.csv',rows=[{}])
        doc=dict(series='wec',season=2030,events=[dict(id=event,date=self.start[:10],raceSchedule=[
            dict(id='practice1',startAtUtc=self.start),dict(id='race',startAtUtc='2030-06-05T10:02:00Z')])])
        self.put('/series/wec/2030',doc)
        def slots():
            return cadence.regional_slots(self.db,self.root,'wec',2030,self.now)
        for state,delay in [('provisional',30),('final',120)]:
            with self.db:
                self.db.execute('INSERT OR REPLACE INTO practice_results VALUES (?,?,?)',
                                ('practice/wec/2030',event,json.dumps([dict(sheet,classificationStatus=state)])))
            self.assertEqual(cadence.next_delay(slots(),self.now,900,30),delay)
        watcher=session_watch.database(self.root)
        self.addCleanup(watcher.close)
        session_watch.poll(watcher,'wec',self.now,lambda s,n,st:[],schedule=slots())
        self.assertEqual(watcher.execute('SELECT next_poll FROM checkpoints').fetchone()[0],self.now+120)

    def test_verified_timetable_can_start_collection_before_upstream_adds_the_event(self):
        folder=self.root/'session-clocks'
        folder.mkdir()
        (folder/'wec-2030.json').write_text(json.dumps([dict(name='Spa',venue='Spa',day='2030-06-05',
                                               source='https://fiawec.com/timetable',sessions={'race':self.start})]))
        slots=cadence.regional_slots(self.db,self.root,'wec',2030,self.now)
        self.assertTrue(cadence.open_sessions(slots,self.now))
        self.assertFalse(cadence.open_sessions(slots,self.now+cadence.FAST_WINDOW))
        self.assertFalse(cadence.open_sessions(slots,self.now-1))

    def test_junior_official_clock_wins_over_third_party_start_for_same_round(self):
        folder=self.root/'session-clocks'
        folder.mkdir()
        (folder/'f2-2030.json').write_text(json.dumps([dict(name='Yas',venue='Yas',round=14,day='2030-06-05',
                      source='third-party',sessions={'practice':'2030-06-05T08:00:00Z'})]))
        event=dict(id='f2-2030-yas',round=14,sourceUrl='https://www.fiaformula2.com/en/racing/2030/yas',
                   sessions=[dict(id='practice',startAtUtc=self.start)])
        with patch('session_cadence.junior_weekends',return_value={('f2','2030'):('',{'yas':event})}):
            slots=cadence.regional_slots(self.db,self.root,'f2',2030,self.now-7200)
            self.assertEqual(slots,[(self.now,False)])
            event['sessions'].append(dict(id='qualifying',startAtUtc=self.start))
            slots=cadence.regional_slots(self.db,self.root,'f2',2030,self.now-7200)
            self.assertNotIn((self.now,False),slots)
