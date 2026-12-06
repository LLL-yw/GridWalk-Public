import json
import sqlite3
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import current
import f2_race_results
import junior_race_pdf
import result_updates


class JuniorRevisionsTest(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        result_updates.setup(self.db)
        self.db.execute('CREATE TABLE state(key TEXT PRIMARY KEY, value REAL)')
        self.event = dict(id='f2-2026-lusail', round=13, startDate='2026-11-27', endDate='2026-11-29',
                          sourceUrl='https://www.fiaformula2.com/en/racing/2026/lusail',timeZone='Asia/Qatar',
                          sessions=[dict(id='sprint-race', label='Sprint', startAtUtc='2026-11-28T15:00:00Z'),
                                    dict(id='practice',label='Practice',startAtUtc='2026-11-27T11:00:00Z')])
        self.prefix='/system/files/decision-document/2026_lusail_event_-_f2_'

    def sheet(self, doc, count, name='race_1_sprint_-_final_classification.pdf', published=100):
        rows = [dict(position=str(i),number=str(i),drivers='Driver '+str(i), team='Team A',
                     group='',time='45:01.000',laps='20',gap='1.234' if i>1 else '') for i in range(1,count+1)]
        return dict(source='https://www.fia.com'+self.prefix+name,classificationStatus='final',
                    fiaDocument=doc,fiaPublishedAt=published,sessionKey='sprint-race',round=13,label='Sprint',rows=rows)

    def save(self, sheet):
        with self.db:
            return result_updates.import_practice(self.db,'f2','2026',{self.event['id']:[sheet]})

    def current(self):
        return current.stored_sheets(self.db,'f2',2026,self.event['id'])['sprint-race']

    def test_shrinking_fia_amendment_changes_one_session_retains_original_and_ignores_out_of_order(self):
        base = self.sheet(38,22)
        base['rows'][1]['driverId']='driver-2'
        initial = dict(base,source=self.event['sourceUrl'],distance={'scheduledLaps':23})
        del initial['fiaDocument'],initial['fiaPublishedAt']
        self.assertEqual(self.save(initial),1)
        self.assertEqual(self.save(base),1)
        sibling=dict(initial,sessionKey='practice')
        self.assertEqual(self.save(sibling),1)
        new=self.sheet(42,20,'race_1_sprint_-_amended_final_classification_v2.pdf')
        new['rows'][0]['drivers'],new['rows'][1]['drivers']='Driver 2','Driver 1'
        new['rows'][0]['number'],new['rows'][1]['number']='2','1'
        self.assertEqual(self.save(new),1)
        active=self.current()
        self.assertEqual((len(active['rows']),active['rows'][0]['driverId'],active['fiaDocument']),(20,'driver-2',42))
        self.assertEqual(active['distance'],{'scheduledLaps':23,'completedLaps':20})
        for older in [new,base,initial,dict(initial,classificationStatus='provisional'),self.sheet(43,5)]:
            self.assertEqual(self.save(older),0)
        self.assertEqual(self.current(),active)
        self.assertEqual(current.stored_sheets(self.db,'f2',2026,self.event['id'])['practice'],sibling)
        archived=[json.loads(body) for (body,) in self.db.execute('SELECT body FROM junior_official_history')]
        self.assertEqual([(len(t['rows']),t.get('fiaDocument')) for t in archived],[(22,None),(22,38)])
        corrected=self.sheet(42,20,'race_1_sprint_-_amended_final_classification_v2.pdf',published=101)
        self.assertEqual(self.save(corrected),1)
        self.assertEqual(self.save(new),0)

    def test_incomplete_or_unversioned_website_session_cannot_close_the_window(self):
        base=[dict(racingNumber=i,displayPosition=str(i),driverFirstName='Driver',driverLastName=str(i),
                   displayTeamName='Team', classifiedTime='1:30.210',lapsCompleted=10) for i in range(1,23)]
        def scrape(rows):
            data=dict(session='Practice',shortName='Practice',state='completed',isAvailable=True,sessionType='Practice',
                      startTime='2026-11-27T10:00:00Z',value='f2/practice?meeting=2&session=1',results=rows)
            packet=json.dumps(data,separators=(',',':'))
            html='<script>self.__next_f.push('+json.dumps([1,packet])+')</script>'
            with patch.object(current,'get',return_value=html):
                [sheet]=current.official_junior_sheets('f2',2026,self.event)
            return sheet['classificationStatus']
        self.assertEqual(scrape(base),'provisional')
        self.assertEqual(scrape([dict(r,version='Final') for r in base[:2]]),'provisional')
        self.assertEqual(scrape([dict(r,version='Final') for r in base]),'final')
        self.assertEqual(scrape([dict(r,version='Final' if i else 'Provisional') for i,r in enumerate(base)]),'provisional')

    def test_ordinary_final_replay_and_document_from_different_track_cannot_revert(self):
        base=self.sheet(5,22)
        del base['fiaDocument'],base['fiaPublishedAt']
        base['source']=self.event['sourceUrl']
        self.assertEqual(self.save(base),1)
        updated=dict(base,rows=[dict(r,team='Renamed team') for r in base['rows']])
        self.assertEqual(self.save(updated),1)
        self.assertEqual(self.save(base),0)
        wrong=self.sheet(71,22)
        wrong['source']=wrong['source'].replace('_lusail_', '_yas_marina_')
        self.assertEqual(self.save(wrong),0)
        self.assertEqual(self.current(),updated)

    def test_current_round_replay_uses_board_index_without_downloading_old_pdfs(self):
        first='race_1_sprint_-_final_classification.pdf'
        latest='race_1_sprint_-_amended_final_classification_v2.pdf'
        def link(doc,file):
            return f'<a href="{self.prefix}{file}">Doc {doc} - Sprint<span class="date-display-single">28.11.26 19:00</span></a>'
        page=current.BeautifulSoup(link(42,latest)+link(38,first)+link(42,latest)+
                                   link(62,'race_2_feature_-_provisional_classification.pdf'),'html.parser')
        board=page,self.prefix
        lines=['Title F2 Race 1 (Sprint) - amended final classification','Document 42','\f',
               ' NO DRIVER  NAT TEAM                      LAPS TIME       GAP      INT     KM/H FASTEST ON PTS']
        for i in range(1,21):
            lines.append(f' {i}  {i} Driver {chr(64+i)}   Team A    20   45:01.000   1.234  0.123   199')
        lines.extend(['OVERALL FASTEST LAP','Timekeeper:'])
        with patch.object(current,'get',return_value=b'%PDF-replay') as get, \
                patch.object(current.subprocess,'run',return_value=SimpleNamespace(stdout='\n'.join(lines).encode())):
            [sheet]=current.junior_documents('f2',self.event,board,{})
            get.assert_called_once_with('https://www.fia.com'+self.prefix+latest)
            self.assertEqual(len(sheet['rows']),20)
            self.assertEqual(list(current.junior_documents('f2',self.event,board,{'sprint-race':sheet})),[])
            self.assertEqual(get.call_count,1)

    def test_targeted_first_result_only_visits_requested_round_and_session(self):
        sheet=self.sheet(38,22)
        def read(series,year,events,previous,targeted):
            self.assertTrue(targeted)
            self.assertEqual(list(events),[self.event['id']])
            self.assertEqual([s['id'] for s in events[self.event['id']]['sessions']],['sprint-race'])
            yield self.event['id'],sheet
        with patch('meeting_dates.junior_weekends',return_value={('f2','2026'):(None,{'lusail':self.event})}), \
                patch.object(current,'read_sheets',side_effect=read) as collector:
            self.assertFalse(current.collect_event('f2',2026,'2026-14','sprint-race',self.db))
            self.assertTrue(current.collect_event('f2',2026,'2026-13','sprint-race',self.db))
            self.assertTrue(current.collect_event('f2',2026,self.event['id'],'sprint-race',self.db))
            self.assertEqual(collector.call_count,1)

    def test_series_view_promotes_newer_fia_pdf_even_after_an_official_overlay(self):
        base=self.sheet(38,22)
        event=dict(id='f2:2026:lusail:sprint-race',round=13,source=base['source'],fiaDocument=38,fiaPublishedAt=100,
                   classificationStatus='final',calendarSource=self.event['sourceUrl'],classification=[{'position':1}],
                   status='completed',sessions=[dict(id='sprint-race',label='Sprint')])
        amended=self.sheet(42,20,'race_1_sprint_-_amended_final_classification_v2.pdf')
        doc=json.dumps({'events':[event]}).encode()
        with patch.object(f2_race_results,'weekend_rounds',return_value=[self.event]):
            updated=f2_race_results.season_view(doc,{self.event['id']:[amended]},'2026')
            [value]=json.loads(updated)['events']
            self.assertEqual((value['id'],value['fiaDocument'],len(value['classification'])),(event['id'],42,20))
            self.assertEqual(f2_race_results.season_view(updated,{self.event['id']:[base]},'2026'),updated)

    def test_sparse_recheck_deadlines_and_split_session_identities(self):
        anchor=10000
        self.assertEqual([current.next_revision_check(anchor,anchor+d)-anchor for d in [0,3600,6*3600,86400]],
                         [3600,6*3600,86400,8*86400])
        self.assertEqual(junior_race_pdf.session_document('qualifying_-_group_b_-_final_classification.pdf')[0],'qualifying-b')
        self.assertEqual(junior_race_pdf.session_document('race_3_feature_2_final_classification.pdf')[0],'feature-race-2')
        self.assertIsNone(junior_race_pdf.session_document('qualifying_-_provisional_classification.pdf'))
        self.assertIsNone(junior_race_pdf.session_document('race_2_feature_-_final_starting_grid.pdf'))

    def test_completed_weekend_only_rechecks_due_board_and_retries_an_outage(self):
        event=dict(self.event,sessions=[self.event['sessions'][0]])
        self.save(self.sheet(38,22))
        key=event['id']
        with self.db:
            self.db.executemany('INSERT OR REPLACE INTO state VALUES (?,?)',[
                ('practice-fia-final:'+key,100),('practice-fia-reviewed:'+key,100),('practice-check:'+key,100)])
        calls=[]
        def review(series,year,events,stored,checked):
            calls.append(current.time.time())
            if len(calls)>1:
                checked.add(key)
            return []
        with patch.object(current,'finished',return_value={key:event}),patch.object(current,'read_sheets',side_effect=review):
            for t in [3699,3700,4100,4601,21599,21700,86500,86600]:
                with patch.object(current.time,'time',return_value=t):
                    current.collect('f2',2026,self.db)
        self.assertEqual(calls,[3700,4601,21700,86500])
