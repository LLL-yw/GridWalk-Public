from datetime import datetime, timezone
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import session_watch as watcher


class WatchTests(unittest.TestCase):
    def test_same_provider_instant_cannot_replay_an_old_notification_after_restart(self):
        event=dict(self.base,series='f1',state='final',source='https://www.fia.com/system/files/decision-document/2030_test_grand_prix_-_final_race_classification.pdf')
        revised=[dict(position=1,name='乙'),dict(position=2,name='甲')]
        with self.db:
            self.assertTrue(watcher.record(self.db,'f1',dict(event,classification=self.rows),1000))
            self.assertTrue(watcher.record(self.db,'f1',dict(event,classification=revised),1000))
        restart=watcher.database(Path(self.temp.name))
        self.addCleanup(restart.close)
        with restart:
            self.assertFalse(watcher.record(restart,'f1',dict(event,classification=self.rows),1008))
            self.assertEqual(restart.execute('SELECT count(*) FROM bulletins').fetchone()[0],2)
            self.assertTrue(watcher.record(restart,'f1',dict(event,at=910,classification=self.rows),1010))
            version2=event['source'].replace('.pdf','_v2.pdf')
            self.assertTrue(watcher.record(restart,'f1',dict(event,source=version2,at=910,classification=revised),1015))
            self.assertFalse(watcher.record(restart,'f1',dict(event,at=920,classification=self.rows),1020))
            self.assertEqual(restart.execute('SELECT count(*) FROM bulletins').fetchone()[0],4)

    def test_same_podium_replay_does_not_reverse_the_lower_classification(self):
        a=[dict(position=i,name=str(i)) for i in range(1,5)]
        b=a[:3]+[dict(position=4,name='Corrected driver')]
        event=dict(self.base,state='final')
        with self.db:
            self.assertTrue(watcher.record(self.db,'fe',dict(event,classification=a),1000))
            self.assertFalse(watcher.record(self.db,'fe',dict(event,classification=b),1000))
            self.assertFalse(watcher.record(self.db,'fe',dict(event,classification=a),1002))
            rows=self.db.execute('SELECT classification FROM bulletins').fetchall()
            self.assertEqual(len(rows),1)
            self.assertIn('Corrected driver',rows[0]['classification'])

    def test_new_session_probe_runs_one_venue_and_excludes_overlapping_workers(self):
        import time
        from types import SimpleNamespace
        root=Path(self.temp.name)
        stamp=time.time()
        identity='2030-14/qualifying'
        signal=dict(phase='finished')
        def launch(args,**options):
            self.assertEqual(args[2:],['f2','--year','2030','--event','2030-14','--session','qualifying'])
            self.assertEqual(options['env']['GRIDWALK_PRACTICE_CACHE'],str(root/'practice-sources'))
            self.assertFalse(watcher.collect_formula_result(root,'f2',identity,signal,stamp+40))
            return SimpleNamespace(returncode=0)
        with patch.object(watcher.subprocess,'run',side_effect=launch) as runner:
            self.assertTrue(watcher.collect_formula_result(root,'f2',identity,signal,stamp))
            self.assertFalse(watcher.collect_formula_result(root,'f2',identity,signal,stamp+1))
            self.assertEqual(runner.call_count,1)

    def test_finish_retries_only_that_session_and_stops_when_its_official_table_arrives(self):
        attempts=[]
        def signal(series,now,state):
            state.setdefault('formulaSignals',{}).setdefault('2030-14/feature-race',dict(phase='finished',at=1000,next=1000))
            state['pollAfter']=now+30
            return []
        def fetch(series,key,signal,now):
            attempts.append((series,key,now))
            return len(attempts)==2
        def current(signals):
            return [(1000,signals['2030-14/feature-race'].get('published',False))]
        args=dict(source=signal,schedule=[(1000,False)],followup=fetch,read_schedule=current)
        watcher.poll(self.db,'f2',1000,**args)
        self.assertEqual(self.db.execute('SELECT next_poll FROM checkpoints').fetchone()[0],1030)
        watcher.poll(self.db,'f2',1010,**args)
        watcher.poll(self.db,'f2',1030,**args)
        self.assertEqual(attempts,[('f2','2030-14/feature-race',1000),('f2','2030-14/feature-race',1030)])
        self.assertEqual(self.db.execute('SELECT next_poll FROM checkpoints').fetchone()[0],1930)
        self.assertEqual(self.db.execute('SELECT count(*) FROM bulletins').fetchone()[0],0)

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.db = watcher.database(Path(self.temp.name))
        self.addCleanup(self.temp.cleanup)
        self.addCleanup(self.db.close)
        self.base = dict(series='fe', eventId='e', eventName='伦敦', sessionId='fp1',
                         sessionName='第一节练习', kind='practice', at=900, source='https://official.test/timing')
        self.rows = [dict(position=1, name='甲'), dict(position=2, name='乙')]

    def test_starts_once_and_deduplicates_results_after_restart(self):
        def check(state, at=900, names=None):
            u = dict(self.base, state=state, at=at, classification=names or [])
            with self.db:
                return watcher.record(self.db, 'fe', u, 1000)
        self.assertFalse(check('scheduled'))
        self.assertFalse(check('started', at=100))
        self.assertTrue(check('started'))
        self.assertFalse(check('started'))
        self.assertFalse(check('final'))
        self.assertTrue(check('final', names=self.rows))
        self.assertFalse(check('final', names=self.rows))
        corrected = [dict(position=1, name='乙'), dict(position=2, name='甲')]
        self.assertTrue(check('final', at=950, names=corrected))
        self.assertFalse(check('final', names=self.rows))
        self.assertFalse(check('started', at=990))
        state = self.db.execute('SELECT transition,revision FROM bulletins ORDER BY seq')
        self.assertEqual([tuple(r) for r in state], [('started', 1), ('final', 1), ('final', 2)])

    def test_cursor_and_queue_commit_together(self):
        def broken(series, now, state):
            state['seen'] = 1
            yield dict(self.base, state='started')
            raise OSError('upstream timeout')
        with self.assertRaises(OSError):
            watcher.poll(self.db, 'fe', 1000, broken)
        self.assertEqual(self.db.execute('SELECT count(*) FROM bulletins').fetchone()[0], 0)
        self.assertEqual(self.db.execute('SELECT state FROM checkpoints').fetchone()[0], '{}')
        self.assertEqual(watcher.poll(self.db, 'fe', 1001, self.fail), 0)
        def recovered(series, now, state):
            state['seen'] = 1
            return [dict(self.base, state='started')]
        self.assertEqual(watcher.poll(self.db, 'fe', 1031, recovered), 1)
        self.assertEqual(watcher.poll(self.db, 'fe', 1090, recovered), 0)

    def test_classification_separates_endurance_classes(self):
        rows = [dict(position=1, name='8号', className='Hypercar'),
                dict(position=1, name='78号', className='LMGT3')]
        self.assertEqual(watcher.result_summary('wec', rows), 'Hypercar 第一：8号。LMGT3 第一：78号。')
        self.assertIsNone(watcher.result_summary('f2', rows))


class UnscheduledTimingTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.db = watcher.database(Path(folder.name))
        self.addCleanup(self.db.close)
        self.at = datetime(2026, 7, 25, 13, tzinfo=timezone.utc).timestamp()
        self.start = dict(series='fe', eventId='London R12', eventName='London R12',
                          sessionId='opaque-live-id', sessionName='Qualifying Group A',
                          timingTitle='Qualifying Group A', kind='qualifying', state='started',
                          at=self.at, source='https://livetiming.alkamelsystems.com/fiaformulae')
        self.url = ('https://d112sbqg9gqc2x.cloudfront.net/formula-e/files/results/12_Season/'
                    '12_R12%20London/02_Round%2012/202607251400_Qualifying%20Group%20A/'
                    '01_Classification_Qualifying%20Group%20A.PDF')
        self.final = dict(self.start, eventId='fe:2026:12', sessionId='qualifying-group-a',
                          state='final', at=self.at + 600, source=self.url,
                          classification=[dict(position=1, name='Driver')])

    def save(self, item):
        with self.db:
            self.assertTrue(watcher.record(self.db, item['series'], item, item['at']))

    def test_live_start_stays_fast_until_the_same_official_timing_sheet_arrives(self):
        for checkpoint in ('fe/live', 'fe'):
            watcher.poll(self.db, 'fe', self.at, lambda *args:
                         [self.start] if checkpoint.endswith('/live') else [], checkpoint, [])
        self.assertEqual(self.db.execute('SELECT DISTINCT next_poll FROM checkpoints').fetchall()[0][0], self.at+30)
        watcher.poll(self.db, 'fe', self.final['at'], lambda *args: [self.final], 'fe', [])
        watcher.poll(self.db, 'fe', self.final['at'], lambda *args: [], 'fe/live', [])
        self.assertEqual([r[0] for r in self.db.execute('SELECT next_poll FROM checkpoints')], [self.final['at']+900]*2)

    def test_another_round_day_venue_group_or_untrusted_file_cannot_close_a_session(self):
        self.save(self.start)
        changes = (
            ('13_R13%20London', '202607251400_Qualifying%20Group%20A', 'fe:2026:13'),
            ('12_R12%20Berlin', '202607251400_Qualifying%20Group%20A', 'fe:2026:12'),
            ('12_R12%20London', '202607241400_Qualifying%20Group%20A', 'fe:2026:12'),
            ('12_R12%20London', '202607251400_Qualifying%20Group%20B', 'fe:2026:12'),
            ('12_R12%20London', '202607251600_Qualifying%20Group%20A', 'fe:2026:12'))
        for i, (meeting, session, event) in enumerate(changes):
            url = self.url.replace('12_R12%20London', meeting).replace('202607251400_Qualifying%20Group%20A', session)
            self.save(dict(self.final, eventId=event, sessionId=str(i), source=url))
        self.save(dict(self.final, sessionId='external', source=self.url.replace('d112sbqg9gqc2x.cloudfront.net','example.org')))
        self.assertTrue(watcher.awaiting_unscheduled_result(self.db, 'fe', self.final['at']))
        self.assertFalse(watcher.awaiting_unscheduled_result(self.db, 'fe', self.at+watcher.RESULT_AGE+1))

    def test_one_report_cannot_close_two_overlapping_live_session_ids(self):
        self.save(self.start)
        self.save(dict(self.start, sessionId='another-live-id', at=self.at+240))
        self.save(self.final)
        self.assertTrue(watcher.awaiting_unscheduled_result(self.db, 'fe', self.final['at']))

    def test_endurance_final_uses_session_folder_start_even_when_published_next_day(self):
        at = datetime(2026, 6, 13, 14, tzinfo=timezone.utc).timestamp()
        self.save(dict(self.start, series='wec', kind='race', eventId='24 Hours of Le Mans',
                       eventName='24 Hours of Le Mans', timingTitle='Race', sessionName='正赛',
                       at=at, source='https://livetiming.alkamelsystems.com/fiawec'))
        self.save(dict(self.final, series='wec', kind='race', eventId='wec:2026:3', sessionId='race:hypercar',
                       at=at+25*3600, source='https://files.alkamelcloud.com/wec/results/15_2026/'
                       '03_LE%20MANS/29_FIA%20WEC/202606131600_Race/Hour%2024/01_ClassificationByCategory_Race.PDF'))
        self.assertFalse(watcher.awaiting_unscheduled_result(self.db, 'wec', at+25*3600))

    def test_legacy_numbered_practice_can_match_without_guessing_an_unnumbered_group(self):
        start = dict(self.start, timingTitle='', kind='practice', sessionName='练习赛 1')
        self.save(start)
        report = dict(self.final, kind='practice', source=self.url.replace('Qualifying%20Group%20A','Free%20Practice%201'))
        self.save(report)
        self.assertFalse(watcher.awaiting_unscheduled_result(self.db, 'fe', self.final['at']))
        self.save(dict(start, sessionId='old-group', sessionName='练习赛'))
        self.assertTrue(watcher.awaiting_unscheduled_result(self.db, 'fe', self.final['at']))
