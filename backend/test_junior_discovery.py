from datetime import datetime, timezone
import json
import sqlite3
import unittest
from unittest.mock import patch

import junior_discovery as discovery


class JuniorDiscoveryTests(unittest.TestCase):
    def calendar(self, second=True):
        rounds = [(1,'venue','30 Mar - 01 Apr'),(2,'final','15 - 17 Apr')]
        return '<h1>CALENDAR FORMULA 3 2030</h1>'+''.join(
            f'<div>ROUND {n} <a href="/en/racing/2030/{v}">{v}</a> {dates}</div>'
            for n,v,dates in rounds[:2 if second else 1])

    def detail(self, url, utc='2030-03-30T10:00:00.000Z'):
        event={'@type':'SportsEvent','@id':url,'startDate':'2030-03-30','endDate':'2030-04-01',
               'subEvent':[{'startDate':utc}]}
        packet={'session':'Practice 0','shortName':'Practice','startTime':'2030-03-30T11:00:00',
                'gmtOffset':'+01:00','timezone':'Europe/Paris'}
        return (f'<script type="application/ld+json">{json.dumps(event)}</script>'
                +'<script>self.__next_f.push('+json.dumps([1,json.dumps(packet,separators=(',',':'))])+')</script>')

    def test_source_round_and_cross_checked_clocks_survive_partial_updates(self):
        db=sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.execute('CREATE TABLE state(key TEXT PRIMARY KEY,value REAL)')
        root=discovery.calendar_url('f3',2030)
        now=datetime(2030,3,28,tzinfo=timezone.utc).timestamp()
        pages={root:self.calendar(),root+'/venue':self.detail(root+'/venue')}
        fetch=lambda url: pages.get(url,'')
        first=discovery.refresh(db,'f3',2030,fetch,now)
        self.assertEqual(len(first),2)
        self.assertEqual(first['f3-2030-venue']['sessions'][0]['label'],'练习赛')
        self.assertEqual(first['f3-2030-venue']['endDate'],'2030-04-01')
        with patch.object(discovery,'parse_calendar',side_effect=AssertionError):
            discovery.refresh(db,'f3',2030,fetch,now+100)
        pages[root]=self.calendar(False)
        pages[root+'/venue']=self.detail(root+'/venue','2030-03-30T15:00:00.000Z')
        later=discovery.refresh(db,'f3',2030,fetch,now+86401)
        self.assertEqual(later,first)
        body=discovery.attach(None,'f3',2030,later)
        view=json.loads(discovery.attach(body,'f3',2030,later))
        self.assertEqual(len(view['events']),2)
        self.assertEqual(view['events'][0]['raceSchedule'][0]['timeSource'],root+'/venue')
        with self.assertRaises(ValueError):
            discovery.parse_calendar(self.calendar(),'f3',2031)

    def test_next_season_discovery_retries_once_a_day_even_before_the_autumn(self):
        db=sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.execute('CREATE TABLE state(key TEXT PRIMARY KEY,value REAL)')
        now=datetime(2030,5,1,tzinfo=timezone.utc).timestamp()
        calls=[]
        def empty(url):
            calls.append(url)
            return '<h1>Calendar unavailable</h1>'
        for stamp in (now, now+21601, now+86401):
            discovery.refresh(db,'f3',2031,empty,stamp)
        self.assertEqual(calls,[discovery.calendar_url('f3',2031)]*2)

