import json
import unittest
from datetime import datetime, timezone
from unittest.mock import patch

import watch_alkamel as watch


class AlKamelWatchTests(unittest.TestCase):
    def test_incomplete_hourly_and_provisional_results_are_silent(self):
        stub = 'HYPERCAR\n 1 38 Cadillac Hertz Team Jota   Driver A'
        for label in ('Classification by Category (Hour 5)', 'Provisional Classification by Category'):
            self.assertFalse(watch.report_rows('wec', label + '\n' + stub))

    def test_wec_emits_distinct_class_results(self):
        text = ('Final Classification by Category\n HYPERCAR     Fastest Lap by Driver A\n'
                ' 1 38 Cadillac Hertz Team Jota    Drivers\n 2 36 Alpine Endurance Team    Drivers\n'
                ' LMGT3     Fastest Lap by Driver B\n 1 92 The Bend Manthey    Drivers\n')
        ref = dict(year=2026, round=8, title='Race', meeting='Monza', url='https://example.test/monza')
        events = watch.from_report('wec', ref, text, 1750000000)
        self.assertEqual([e['sessionId'] for e in events], ['race:hypercar','race:lmgt3'])
        self.assertEqual(events[1]['classification'][0]['name'], '92 号 The Bend Manthey')
        self.assertTrue(all(e['kind']=='race' for e in events))

    def test_fe_race_points_do_not_replace_car_number(self):
        text = ('FINAL CLASSIFICATION\n 1 (25) 77 T. BARNARD    GBR Team\n'
                ' 2 (21) 21 N. DE VRIES    NED Team\n 3 48 E. MORTARA    SUI Team')
        rows = watch.report_rows('fe',text)['']
        self.assertEqual([r['id'] for r in rows], ['77','21','48'])
        self.assertEqual(rows[0]['name'],'T. BARNARD')

    def test_recent_revision_is_idempotent_and_old_uploads_are_ignored(self):
        now=1800000000
        ref=dict(title='Free Practice 1',round=5,year=2026,meeting='London',
                 modified=now-70,url='https://example.test/fe')
        stale=dict(ref,modified=now-37*3600,url='https://example.test/old')
        state={}
        with patch.object(watch,'fe_candidates',return_value=([ref,stale],True)), patch.object(
                watch,'getpdf',return_value=('FINAL CLASSIFICATION\n1 11 Driver A   GBR Team',now)) as fetch:
            self.assertEqual(len(watch.collect('fe',now,state)),1)
            self.assertFalse(watch.collect('fe',now+3,state))
            self.assertEqual(fetch.call_count,1)
            ref['modified']+=5
            self.assertEqual(len(watch.collect('fe',now+6,state)),1)
            self.assertEqual(fetch.call_count,2)

    def test_duel_accepts_published_classification_and_both_drivers(self):
        ref=dict(year=2026,round=17,title='Qualifying Duel Final',meeting='London',url='https://example.test/final')
        text=('Round 17 - London E-Prix - Qualifying Duel Final\nCLASSIFICATION\nPOS NO DRIVER   NAT TEAM\n'
              '1 21 Nyck DE VRIES     NED Team    1:06.925\n2 48 Edoardo MORTARA   SUI Team    1:07.120')
        events=watch.from_report('fe',ref,text,1750000000)
        self.assertEqual(events[0]['classification'][0]['name'],'Nyck DE VRIES')
        self.assertFalse(watch.from_report('fe',ref,text.replace('2 48','1 48'),1750000000))

    def test_session_dates_do_not_generate_starts(self):
        self.assertTrue(watch.recent_session('/202608161505_Race/',1786880578))
        self.assertFalse(watch.recent_session('/202608161505_Race/',1796880578))
        self.assertFalse(watch.from_report('fe',dict(year=2026,round=17,title='Race',
            meeting='London',url='https://example.test/race'), 'GREEN FLAG', 1750000000))

    def test_unnumbered_fe_round_uses_official_report_number(self):
        ref = dict(year=2026, round=0, title='Free Practice 2', meeting='London', url='https://example.test/fp2')
        table = 'FINAL CLASSIFICATION\n1 11 Driver A   GBR Team'
        self.assertFalse(watch.from_report('fe', ref, table, 1750000000))
        events = watch.from_report('fe', ref, 'Round 2 - London E-Prix - Free Practice 2\n' + table, 1750000000)
        self.assertEqual(events[0]['eventId'], 'fe:2026:2')

    def test_wec_keeps_latest_hour_and_root_report(self):
        now = datetime(2026, 8, 16, 12, tzinfo=timezone.utc).timestamp()
        path = 'wec/results/2026/03_LE MANS/657_FIA WEC/202608151500_Race/'
        docs = [{'url':path + folder + '05_ClassificationByCategory_Race.pdf', 'date':'v1'}
                for folder in ('Hour 5/', 'Hour 6/', '')]
        state = {'indexYear':2026,'indexUntil':now+600,'manifest':'wec/manifests/results.json'}
        with patch.object(watch, 'polite_get', return_value=json.dumps({'folders':docs})):
            refs, active = watch.wec_candidates(now, state)
        self.assertTrue(active)
        self.assertEqual(len(refs), 2)
        self.assertTrue(any('Hour%206' in r['url'] for r in refs))
        self.assertFalse(any('Hour%205' in r['url'] for r in refs))
