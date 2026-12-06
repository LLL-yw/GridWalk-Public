"""Regression tests for the published timing fields used by the F1/F2/F3 listener."""
import json
import unittest
from unittest.mock import patch

import watch_formula as w


class FormulaWatchTests(unittest.TestCase):
    def setUp(self):
        self.status_at = '2026-09-26T08:08:56.789'
        self.snapshot = {
            'racedetailsfeed': ['2026-09-26T06:52:08', dict(Season='Formula 2 2026', Round='Round 12',
                                                             Race='Baku', Session='Feature Race 2')],
            'sessionfeed': [self.status_at, {'Value': 'Finalised'}],
            'data': ['2026-09-26T08:06:00', {'Series': 'F2', 'DataWithheld': 0}, {
                str(i): dict(position={'Value': str(i)}, driver={'FullName': f'Driver {i}'}) for i in [2, 3, 1]}]}

    def test_junior_published_positions_and_actual_start(self):
        e = w.junior_event('f2', self.snapshot)
        self.assertEqual(e['classification'][0]['name'], 'Driver 1')
        self.assertEqual(e['kind'], 'race')
        for value in ('Finished', 'Aborted', 'Inactive'):
            self.snapshot['sessionfeed'][1]['Value'] = value
            self.assertIsNone(w.junior_event('f2', self.snapshot))
        self.snapshot['sessionfeed'][1]['Value'] = 'Started'
        started = w.junior_event('f2', self.snapshot)
        self.assertEqual(started['at'], w.utc(self.status_at))
        self.assertEqual(started['sessionId'], e['sessionId'])

    def test_partial_or_old_feed_cannot_publish_a_result(self):
        self.snapshot['data'][1]['DataWithheld'] = 1
        self.assertIsNone(w.junior_event('f2', self.snapshot))
        self.snapshot['data'][1]['DataWithheld'] = 0
        self.snapshot['data'][0] = '2026-09-25T08:06:00'
        self.assertIsNone(w.junior_event('f2', self.snapshot))

    def test_end_signals_trigger_only_the_correct_round_without_declaring_a_classification(self):
        state={}
        now=w.utc(self.status_at)
        self.snapshot['sessionfeed'][1]['Value']='Finished'
        with patch.object(w,'collect_documents',return_value=[]),patch.object(w,'junior_snapshot',return_value=self.snapshot):
            self.assertEqual(w.collect('f2',now,state),[])
            signal=state['formulaSignals']['2026-12/feature-race-2']
            self.assertEqual((signal['phase'],signal['at']),('finished',now))
            signal['published']=True
            self.assertEqual(w.collect('f2',now+30,state),[])
            self.assertTrue(state['formulaSignals']['2026-12/feature-race-2']['published'])
            self.assertFalse(w.collect('f3',now,{}))

    def test_f1_doc_from_the_next_round_cannot_close_this_weekend(self):
        now=w.utc('2026-12-06T14:00:00Z')
        state={'weekends':[dict(season='2026',round='22',date='2026-11-29',raceName='Qatar Grand Prix'),
                           dict(season='2026',round='23',date='2026-12-06',raceName='Abu Dhabi Grand Prix')]}
        event=dict(eventId='2026-abu_dhabi',sessionId='race',source=w.FIA+'/system/files/decision-document/final.pdf',at=now)
        self.assertTrue(w.f1_document_signal(event,state,now))
        self.assertEqual(list(state['formulaSignals']),['2026-23/results'])
        self.assertFalse(w.f1_document_signal(dict(event,eventId='2026-qatar'),state,now))

    def test_junior_qualifying_uses_final_combined_document(self):
        self.snapshot['racedetailsfeed'][1]['Session'] = 'Qualifying Group A'
        self.assertIsNone(w.junior_event('f2', self.snapshot))
        sample = '<a href="/system/files/decision-document/2026_baku_event_-_f2_qualifying_2_-_final_classification.pdf"><span class="date-display-single">26.09.26 12:57</span></a>'
        now = w.docs_clock('26.09.26 12:58')
        self.assertEqual(len(list(w.junior_qualifying_docs('f2', sample, now))), 1)
        self.assertFalse(list(w.junior_qualifying_docs('f2', sample.replace('_2_-_', '_a_-_'), now)))

    def test_start_messages_are_timestamped_not_scheduled(self):
        def page(message):
            return '<script>' + json.dumps({'liveBlogUpdate': [
                dict(datePublished=self.status_at+'Z', headline=message)]}) + '</script>'
        base = dict(sessionId='race', phase='race')
        stamp = w.utc(self.status_at)
        self.assertFalse(list(w.f1_starts(page('VIA AL GIRO DI FORMAZIONE'), base, stamp)))
        self.assertTrue(list(w.f1_starts(page('Scattato il GP di Las Vegas!'), base, stamp)))
        self.assertFalse(list(w.f1_starts(page('Scattato il GP di Las Vegas!'), base, stamp+3600)))
        base['sessionId'] = 'q'
        event, = w.f1_starts(page('VIA AL Q2 DI LAS VEGAS'), base, stamp)
        self.assertEqual(event['sessionId'], 'q2')

    def test_board_and_live_are_independent(self):
        with patch.object(w, 'collect_documents', return_value=[{'comment': 'already confirmed'}]), \
                patch.object(w, 'junior_snapshot', side_effect=TimeoutError('upstream')):
            self.assertEqual(w.collect('f3', w.utc(self.status_at), {}), [{'comment': 'already confirmed'}])

    def test_board_rejects_provisional_changes(self):
        page = '<a href="/system/files/decision-document/2026_las_vegas_grand_prix_-_final_race_classification.pdf"><span class="date-display-single">22.11.26 09:25</span></a>'
        ts = w.docs_clock('22.11.26 09:26')
        self.assertEqual(next(w.f1_board(page, ts))['sessionId'], 'race')
        self.assertFalse(list(w.f1_board(page.replace('_final_', '_provisional_'), ts)))
        self.assertFalse(list(w.f1_board(page, ts+72*3600)))
