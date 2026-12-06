import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import cache_service as svc
import result_updates as updates
from collect_f1 import practice_sheet, ResultsPage


class ResultChangesTest(unittest.TestCase):
    def test_only_explicit_historical_revisions_replace_a_previously_seen_result(self):
        import verified_archive as archive
        with tempfile.TemporaryDirectory() as folder, patch.object(svc,'ROOT',Path(folder)):
            scope, key = 'series/f2/2019', 'f2:2019:feature'
            source = 'https://www.fia.com/results'
            event = dict(id=key, date='2019-12-01', status='completed', classification=[dict(position=1, drivers=['B'])])
            with svc.database() as db:
                revision = archive.revise(db,'create',scope,key,source,'',event)

            def fetch(known, supports_review):
                body = json.dumps(known).encode()
                return json.loads(svc.result_changes(scope, {'HTTP_X_GRIDWALK_ARCHIVE':'confirmed',
                    'HTTP_X_GRIDWALK_REVIEWED':supports_review,'CONTENT_LENGTH':str(len(body)),
                    'wsgi.input':io.BytesIO(body)}))['changes']

            legacy, = fetch({}, '')
            self.assertNotIn('reviewed', legacy)
            replacement, = fetch({key:legacy['version']}, '1')
            self.assertTrue(replacement['reviewed'])
            self.assertEqual(replacement['value'], event)
            self.assertNotEqual(replacement['version'], legacy['version'])
            self.assertEqual(fetch({key:replacement['version']}, '1'), [])
            with svc.database() as db:
                cleared = dict(event, classification=[])
                revision = archive.revise(db,'update',scope,key,source,revision,cleared)
            self.assertEqual(fetch({key:replacement['version']},'1')[0]['value'], cleared)
            with svc.database() as db:
                archive.revise(db,'delete',scope,key,source,revision)
            deletion, = fetch({}, '1')
            self.assertTrue(deletion['deleted'] and deletion['reviewed'])
            self.assertEqual(fetch({key:deletion['version']}, '1'), [])
            self.assertEqual(fetch({}, ''), [])

    def test_automatically_collected_scope_survives_new_year_and_respects_reviewed_changes(self):
        from datetime import datetime
        import verified_archive as archive
        with tempfile.TemporaryDirectory() as folder, patch.object(svc,'ROOT',Path(folder)):
            scope, event = 'practice/f3/2030','f3-2030-venue'
            row = dict(position='1',number='7',drivers='A',team='T',group='',time='1:30',laps='11',gap='')
            sheet = dict(sessionKey='practice',label='Practice',source='https://www.fia.com/results',rows=[row])
            def fetch(versions):
                body = json.dumps(versions).encode()
                return json.loads(svc.result_changes(scope, {'HTTP_X_GRIDWALK_ARCHIVE':'confirmed',
                    'CONTENT_LENGTH':str(len(body)),'wsgi.input':io.BytesIO(body)}))['changes']
            with patch.object(archive,'datetime',wraps=datetime) as clock:
                clock.now.return_value = datetime(2030,12,30)
                with svc.database() as db:
                    updates.import_practice(db,'f3','2030',{event:[sheet]})
                    archive.track_live(db,scope)
                clock.now.return_value = datetime(2031,1,1)
                first, = fetch({})
                self.assertEqual(first['value'], [sheet])
                self.assertEqual(fetch({event:first['version']}), [])
                with svc.database() as db:
                    archive.revise(db,'delete',scope,event,sheet['source'],'')
                self.assertTrue(fetch({event:first['version']})[0]['deleted'])
                with svc.database() as db:
                    archive.track_live(db,'practice/f2/2029')
                    self.assertFalse(archive.tracked(db,'practice/f2/2029'))

    def test_health_check_detects_an_imported_weekend_missing_from_app_updates(self):
        from check_data import check_published_practice
        import sqlite3
        db = sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        updates.setup(db)
        sheet = dict(source='https://www.formula1.com/en/results/2026/races/1301/qatar/practice/1',rows=[{}])
        db.execute('INSERT INTO practice_results VALUES(?,?,?)', ('practice/f1/2026','f1:2026:22',json.dumps([sheet])))
        with self.assertRaisesRegex(ValueError,'f1:2026:22 free-practice-1'):
            check_published_practice(2026,db,lambda scope:[])
        def deliver(scope):
            self.assertEqual(scope,'history/f1/2026')
            return [dict(key='22',value={'sessions':[dict(id='free-practice-1',rows=[{}])]})]
        self.assertEqual(check_published_practice(2026,db,deliver), 1)

    def test_junior_fallback_fills_missing_sessions_but_preserves_official_corrections(self):
        import sqlite3
        db = sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        updates.setup(db)
        row = dict(position='1',number='2',drivers='A',team='T',group='',laps='2',time='1:23',gap='')
        def save(key, source, time):
            sheet = dict(sessionKey=key,label=key,source=source,rows=[dict(row,time=time)])
            return updates.import_practice(db,'f2','2026',{'f2-2026-qatar':[sheet]})
        official = 'https://www.fiaformula2.com/en/racing/2026/qatar'
        fallback = 'https://f1pedia.com/en/f2/2026/13'
        self.assertEqual(save('practice', official, '1:23'), 1)
        self.assertEqual(save('practice', fallback, '1:24'), 0)
        self.assertEqual(save('qualifying', fallback, '1:22'), 1)
        self.assertEqual(save('qualifying', official, '1:21'), 1)
        self.assertEqual(save('practice', official, '1:22'), 1)

    def test_split_qualifying_groups_share_a_weekend_source(self):
        import sqlite3
        db = sqlite3.connect(':memory:')
        updates.setup(db)
        row = dict(position='1', number='1', drivers='A', team='T', group='', laps='3', time='1:10.0', gap='')
        tables = [dict(label=label, sessionKey=label, source='https://example.org/weekend', rows=[row])
                  for label in ('practice', 'qualifying-a', 'qualifying-b')]
        event = {'f2-2026-monaco': tables}
        self.assertEqual(updates.import_practice(db, 'f2', '2026', event), 1)
        self.assertEqual(updates.import_practice(db, 'f2', '2026', event), 0)
        self.assertEqual(len(json.loads(db.execute('select body from practice_results').fetchone()[0])), 3)
        db.close()

    def test_confirmed_archives_and_incomplete_import(self):
        import sqlite3
        import verified_archive as archive
        db = sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        updates.setup(db)
        archive.setup(db)
        scope, event = 'practice/f3/2020','f3-2020-monza'
        url = 'https://www.fia.com/results'
        row = dict(position='1',number='7',drivers='A',team='T',group='',time='1:30',laps='11',gap='')
        sheet = dict(sessionKey='practice',label='Practice',source=url,rows=[row])
        with db:
            revision = archive.revise(db,'create',scope,event,url,'',[sheet])
        values, removed = archive.published(db,scope)
        self.assertEqual(updates.changes(values,{event:revision},removed),[])
        with db:
            archive.revise(db,'delete',scope,event,url,revision)
        values, removed = archive.published(db,scope)
        self.assertTrue(updates.changes(values,{event:revision},removed)[0]['deleted'])
        self.assertEqual(updates.import_practice(db,'f3','2020',{event:[sheet]}),1)
        sheet['rows'] = [dict(row,time='')]
        self.assertEqual(updates.import_practice(db,'f3','2020',{event:[sheet]}),0)
        self.assertEqual(db.execute('select reason from incomplete_sheets').fetchone()[0],'missing-classification-fields')

    def test_event_diff_and_standings_are_independent(self):
        event = {'id':'sample', 'classification':[{'driver':'A'}]}
        base = {'events':[event], 'standings':[]}
        known = {c['key']:c['version'] for c in updates.changes(updates.parts('series',base),{})}
        self.assertEqual(updates.changes(updates.parts('series',base),known),[])
        event['classification'][0]['driver']='B'
        self.assertEqual([c['key'] for c in updates.changes(updates.parts('series',base),known)],['sample'])
        base['events'].append({'id':'new','classification':[]})
        self.assertEqual({c['key'] for c in updates.changes(updates.parts('series',base),known)}, {'sample','new','@'})

    def test_practice_sync_read_only_and_import_idempotent(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(svc,'ROOT',Path(folder)):
            event='f2-2026-melbourne'
            row=dict(position='1',number='1',drivers='A',team='T',group='',laps='3',time='1:10.0',gap='')
            sheet=dict(label='Practice',date='',source='https://example.org/results',rows=[row])
            def load(known):
                data=json.dumps(known).encode()
                statuses=[]
                out=svc.application({'REQUEST_METHOD':'POST','PATH_INFO':'/updates/practice/f2/2026',
                                    'CONTENT_LENGTH':str(len(data)),'wsgi.input':io.BytesIO(data)},
                                    lambda status,_:statuses.append(status))
                self.assertEqual(statuses,['200 OK'])
                return json.loads(out[0])['changes']
            self.assertEqual(load({}),[])
            with svc.database() as db:
                for n in (1,0):
                    self.assertEqual(updates.import_practice(db,'f2','2026',{event:[sheet]}),n)
            [first]=load({})
            self.assertEqual(load({event:first['version']}),[])
            row['time']='1:09.9'
            with svc.database() as db:
                self.assertEqual(updates.import_practice(db,'f2','2026',{event:[sheet]}),1)
            self.assertEqual(load({event:first['version']})[0]['value'][0]['rows'][0]['time'],'1:09.9')

    def test_practice_official_gap_is_not_a_lap_time(self):
        html='<tbody><tr><td>2</td><td>23</td><td><b>Alex</b><b>Albon</b><b>ALB</b></td><td>Williams</td><td>+0.166s</td><td>23</td></tr></tbody>'
        row=practice_sheet(ResultsPage(html),1,'https://www.formula1.com/practice/1')['rows'][0]
        self.assertEqual((row['drivers'],row['time'],row['gap'],row['laps']),('Alex Albon','','+0.166s','23'))
