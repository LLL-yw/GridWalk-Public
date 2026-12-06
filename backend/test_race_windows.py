import json
import unittest
from datetime import datetime, timezone
from unittest.mock import patch

from cache_policy import (AFTER_SEASON, ARCHIVE, BETWEEN_ROUNDS, LIVE, PRESEASON, UNANNOUNCED,
                          route_policy, weekend_policy)


class RaceWindowTests(unittest.TestCase):
    def test_session_clocks_and_official_f1_index_bound_age_and_preserve_partial_sources(self):
        from datetime import date
        from collect_f1 import index_interval
        from session_clocks import clock_interval, merge_catalog
        by_day=['2030-05-12','2030-08-01']
        times=[{'sessions':{'race':day+'T12:00:00Z'}} for day in by_day]
        for day,index,clocks in [('2030-05-11',3600,3600),('2030-05-17',3600,3600),
                                 ('2030-06-10',21600,21600),('2030-09-01',86400,86400)]:
            self.assertEqual(index_interval(date.fromisoformat(day),by_day),index)
            self.assertEqual(clock_interval(times,date.fromisoformat(day),2030),clocks)
        base=[dict(name='Race',day='2030-01-01',source='a',sessions={'race':'x','practice':'y'})]
        revised=dict(name='Race',day='2030-01-01',source='b',sessions={'race':'z'})
        self.assertEqual(merge_catalog(base,[revised])[0]['sources'],{'race':'b','practice':'a'})
        mixed=dict(name='Race',day='2030-01-01',source='b',sessions={'warm-up':'w'},sources={'warm-up':'website'})
        self.assertEqual(merge_catalog(base,[mixed])[0]['sources'],{'race':'b','practice':'a','warm-up':'website'})

    def test_wec_split_qualifying_test_days_and_repeat_visits(self):
        from session_clocks import from_wec
        def folder(round_id, group, slot):
            return dict(url=f'wec/results/07_2017/{round_id}_LE MANS/{group}/{slot}/sheet.PDF')
        doc={'folders':[
            folder('02','02_FIA WEC','201706151300_Qualifying LMGTE Pro & LMGTE Am'),
            folder('02','02_FIA WEC','201706151330_Qualifying LMP1 - LMP2'),
            folder('02','02_FIA WEC','201706151331_Qualifying'),
            folder('02','02_FIA WEC','201706171500_Race'),
            folder('09','02_FIA WEC - TEST DAY','201806031000_Free Practice 1 Test Day'),
            folder('09','02_FIA WEC','201806161500_Race')]}
        a,b=from_wec(doc,'official')
        self.assertEqual(a['day'],'2017-06-17')
        self.assertEqual(a['sessions'],{'qualifying-lmgte-pro-lmgte-am':'2017-06-15T11:00:00Z',
                                        'qualifying-lmp1-lmp2':'2017-06-15T11:30:00Z','race':'2017-06-17T13:00:00Z'})
        self.assertEqual(b['sessions']['practice1-test-day'],'2018-06-03T08:00:00Z')

    def test_wec_folder_keeps_original_local_day_and_attaches_partial_weekends(self):
        from session_clocks import attach, from_wec, merge_catalog
        folder='03_LE MANS'
        paths=['14_FIA WEC ( 80 ED. DES 24 HEURES DU MANS)/201206140030_Qualifying Practice Session 1',
               'FIA WEC (82 Edition des 24 Heures du Mans)/201206142200_Qualifying Practice Session 2',
               '14_FIA WEC/201206142230_Qualifying Practice',
               '13_24 HEURES DU MANS.TEST DAY/201206030900_Test Practice 1',
               '00_TEST DAY/472_TEST DAY/201206031400_Free Practice 2 Test Day',
               '14_FIA WEC/201206151000_Free Practice 3 - HYPERCAR',
               '14_FIA WEC/201206151200_Free Practice 3 - LMGT3',
               '14_FIA WEC/201206151300_Qualifying after Hyperpole',
               '14_FIA WEC/201206991200_Race']
        items=from_wec({'folders':[{'url':f'wec/results/02_2012/{folder}/{p}/sheet.PDF'} for p in paths]},'official')
        self.assertEqual([r['eventFolder'] for r in items],[folder])
        event={'id':'wec:2012:'+folder,'name':'Le Mans','date':'2012-06-16'}
        attach({'events':[event]},items,'wec')
        by_id={r['id']:r for r in event['raceSchedule']}
        self.assertEqual(set(by_id),{'qualifying-practice-session-1','qualifying-practice-session-2',
                                    'test-practice-1','practice2-test-day','practice3-hypercar','practice3-lmgt3'})
        self.assertEqual(by_id['qualifying-practice-session-1']['startAtUtc'],'2012-06-13T22:30:00Z')
        self.assertEqual(by_id['qualifying-practice-session-1']['date'],'2012-06-14')
        other=dict(items[0],eventFolder='09_LE MANS')
        self.assertEqual(len(merge_catalog(items,[other])),2)

    def test_wec_cross_year_catalog_retains_source_and_venue_date_from_announced_supplement(self):
        from session_clocks import wec_timing
        docs={'gallery':{'seasons':[{'name':'2018-2019','manifestUrl':'wec/season.json'}]},
              'https://files/wec/season.json':{'folders':[
                  {'url':'wec/results/08_2018-2019/01_FUJI SPEEDWAY/01_FIA WEC/201810141100_Race/r.pdf'}]}}
        advance=[dict(name='Fuji',day='2018-10-14',source='website',sessions={'warm-up':'2018-10-13T23:30:00Z'})]
        def settings(url,data): return json.dumps({'galleriesUrl':'gallery'})
        with patch('session_clocks.read', side_effect=docs.__getitem__):
            event,=wec_timing(2019,advance,'settings','https://files',settings)
        self.assertEqual(event['sources'],{'warm-up':'website'})
        self.assertEqual(event['localDates'],{'race':'2018-10-14','warm-up':'2018-10-14'})

    def stamp(self, day):
        return datetime.fromisoformat(day).replace(tzinfo=timezone.utc).timestamp()

    def policy(self, day, events, series='wec'):
        body = json.dumps({'series': series, 'season': 2030, 'events': events})
        with patch('cache_policy.calendars', return_value={}):
            return weekend_policy(series, 2030, self.stamp(day), body)

    def test_schedule_drives_the_live_weekend_correction_gap_and_closed_season(self):
        one = {'weekendStartDate':'2030-04-12','date':'2030-04-14','status':'completed'}
        two = {'weekendStartDate':'2030-07-05','date':'2030-07-07','status':'scheduled'}
        for day,expected in [('2030-04-01',PRESEASON),('2030-04-06',UNANNOUNCED),('2030-04-12',UNANNOUNCED),
                             ('2030-04-16',UNANNOUNCED),('2030-04-22',UNANNOUNCED),('2030-05-17',BETWEEN_ROUNDS)]:
            self.assertEqual(self.policy(day,[one,two]),expected,day)
        self.assertEqual(self.policy('2030-08-01',[one,dict(two,status='completed')]),AFTER_SEASON)
        self.assertEqual(self.policy('2030-08-01',[one,two]),BETWEEN_ROUNDS)
        self.assertEqual(self.policy('2031-01-11',[one,two]),ARCHIVE)

    def test_unknown_clocks_and_indianapolis_date_only_use_low_cadence(self):
        last = {'date':'2030-12-31','status':'completed'}
        self.assertEqual(self.policy('2031-01-01',[last]),UNANNOUNCED)
        self.assertEqual(self.policy('2031-01-10',[last]),UNANNOUNCED)
        self.assertEqual(self.policy('2031-01-18',[last]),ARCHIVE)
        self.assertEqual(self.policy('2030-05-09',[{'status':'scheduled','date':''}]),UNANNOUNCED)
        indy = {'name':'Indianapolis 500','status':'scheduled','date':'2030-05-26'}
        self.assertEqual(self.policy('2030-05-09',[indy],'indycar'),UNANNOUNCED)
        self.assertEqual(self.policy('2030-05-09',[dict(indy,status='cancelled')],'indycar'),UNANNOUNCED)

    def test_revised_dates_and_day_rollover_invalidate_the_small_policy_cache(self):
        meta=('series','wec','2030')
        def record(day,revision):
            return json.dumps({'series':'wec','season':2030,'events':[{'date':day,'status':'scheduled'}]}), revision
        with patch('cache_policy.calendars', return_value={}):
            self.assertEqual(route_policy(meta,self.stamp('2030-06-01'),record('2030-08-03',1)),PRESEASON)
            self.assertEqual(route_policy(meta,self.stamp('2030-06-01'),record('2030-06-04',2)),UNANNOUNCED)
            self.assertEqual(route_policy(meta,self.stamp('2030-06-12'),record('2030-06-04',2)),UNANNOUNCED)
