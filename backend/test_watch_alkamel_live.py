import unittest
from unittest.mock import patch

import watch_alkamel_live as watch


class LiveTimingTests(unittest.TestCase):
    def check(self, now, state, start, running=True, finished=False, key='id', name='Free Practice 1'):
        def fetch(series):
            return [(key, dict(name=name, eventShortName='Monza'),
                     dict(startTime=start, isSessionRunning=running, isFinished=finished))]
        with patch.object(watch, 'official_enabled', return_value=True):
            return watch.collect('wec', now, state, fetch)

    def test_actual_start_and_stale_clock(self):
        now = 1_800_000_000
        event, = self.check(now, {}, now - 15)
        self.assertEqual(event['timingTitle'], 'Free Practice 1')
        self.assertEqual((event['state'], event['at'], event['kind']), ('started', now - 15, 'practice'))
        self.assertEqual(self.check(now, {}, now - 601), [])
        self.assertEqual(self.check(now, {}, now, finished=True), [])
        self.assertEqual(self.check(now, {}, now, name='Driver parade'), [])

    def test_relative_clock_needs_recent_prestart_same_session(self):
        state = {}
        self.assertEqual(self.check(1000000, state, 15000), [])
        self.assertEqual(self.check(1000030, state, 0, running=False), [])
        event, = self.check(1000060, state, 15060)
        self.assertEqual(event['at'], 1000060)
        self.assertEqual(self.check(1000090, state, 15060), [])
        self.assertEqual(self.check(1000100, state, 0, running=False), [])
        self.assertEqual(self.check(1000140, state, 15140, key='another'), [])
