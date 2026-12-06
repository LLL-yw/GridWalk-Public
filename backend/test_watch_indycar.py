"""Replays public INDYCAR payload shapes without a network connection."""
import copy
from unittest import TestCase
from unittest.mock import patch

import watch_indycar as indy


class IndyWatchTests(TestCase):
    def setUp(self):
        self.now = indy.timestamp('2026-06-20T14:05:00-05:00')
        self.session = {'sessionid': '6880', 'sessionlabel': 'Qualifying - Round 2', 'sessiontype': 'Q',
                        'status': 'ACTIVE', 'startdatetime': '2026-06-20 19:00:00',
                        'enddatetime': '2026-06-20 19:30:00', 'resultsofficial': '0'}
        self.activity = {'trackactivity': {'event': {'eventid': '5530', 'eventname': 'Road America',
                                                       'sessions': {'session': self.session}}}}
        self.hb = {'EventID': 5530, 'EventSessionID': '6880',
                   'flagCounts': {'green': ['2026-06-20T14:04:45-05:00']}}
        self.detail = {'SessionName': 'Qualifying - Round 2', 'records': [
            {'EventsSessionsID': 6880, 'DriverName': 'David Malukas', 'PositionFinish': 1},
            {'EventsSessionsID': 6880, 'DriverName': 'Alex Palou', 'PositionFinish': 2}]}
        self.sources = {indy.ACTIVITY: self.activity, indy.TIMING: {'timing_results': {'heartbeat': self.hb}},
                        indy.DETAIL + '6880': self.detail}
        self.read = self.enterContext(patch.object(indy, 'read_json', side_effect=self.sources.__getitem__))
        self.enterContext(patch.object(indy, 'official_enabled', return_value=True))

    def test_first_green_only_and_official_transition(self):
        state = {}
        start, = indy.collect('indycar', self.now, state)
        self.assertEqual((start['state'], start['at']), ('started', self.now - 15))
        self.hb['flagCounts']['green'].append('2026-06-20T14:09:50-05:00')
        self.assertEqual(indy.collect('indycar', self.now + 300, state), [])
        self.session['resultsofficial'] = '1'
        final, = indy.collect('indycar', self.now + 330, state)
        self.assertEqual(final['state'], 'final')
        self.assertEqual(final['classification'][0], {'position': 1, 'name': 'David Malukas'})
        self.assertEqual(indy.collect('indycar', self.now + 690, state), [])
        self.detail['records'][0]['DriverName'] = 'New winner'
        correction, = indy.collect('indycar', self.now + 1000, state)
        self.assertEqual(correction['classification'][0]['name'], 'New winner')

    def test_stale_or_scheduled_only_never_starts(self):
        for heartbeat in ({'flagCounts': {'green': []}}, {'EventID': 12}, {'EventSessionID': 32}):
            with self.subTest(heartbeat=heartbeat):
                data = copy.deepcopy(self.hb)
                data.update(heartbeat)
                self.sources[indy.TIMING] = {'timing_results': {'heartbeat': data}}
                self.assertEqual(indy.collect('indycar', self.now, {}), [])
        self.session['resultsofficial'] = '1'
        self.assertEqual(indy.collect('indycar', self.now, {}), [])
        self.assertNotIn(indy.DETAIL + '6880', [call.args[0] for call in self.read.call_args_list])

    def test_retry_pending_detail_and_quiet_off_weekend(self):
        state = {}
        indy.collect('indycar', self.now, state)
        self.session['resultsofficial'] = '1'
        self.detail['records'][0]['EventsSessionsID'] = 1
        self.assertEqual(indy.collect('indycar', self.now + 90, state), [])
        self.detail['records'][0]['EventsSessionsID'] = 6880
        final, = indy.collect('indycar', self.now + 750, state)
        self.assertEqual(final['at'], self.now + 90)
        self.read.reset_mock()
        self.assertEqual(indy.collect('indycar', self.now + 5*86400, state), [])
        self.assertEqual(self.read.call_count, 1)
        self.assertEqual(state['sessions'], {})
        self.assertGreater(state['pollAfter'], self.now + 5*86400 + 600)
