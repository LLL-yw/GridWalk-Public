import unittest

from indy_manufacturers import apply_engine_places, live_table, ordered_events, read_board


class EngineTests(unittest.TestCase):
    def test_official_standings_require_the_requested_season_and_a_matching_points_matrix(self):
        html = '''<h1 class="headline">2026 Standings</h1><table><tr><th>Rank</th><th>Manufacturer</th>
        <th>Wins</th><th>Poles</th><th>Points</th></tr><tr><td>1</td><td><img alt="Honda"/><p>Honda</p></td>
        <td>1</td><td>0</td><td><b>87</b></td></tr><tr><td>2</td><td>Chevrolet</td><td>0</td><td>1</td>
        <td>76</td></tr></table>'''
        self.assertEqual(read_board(html, 2025), [])
        board = read_board(html, 2026)
        events = [{'id': 'indycar:2026:5518', 'status': 'completed'}, {'id': 'indycar:2026:5515', 'status': 'completed'}]
        season = {'Events': [{'EventID': i, 'Sessions': [{'EventsSessionID': sid, 'SessionName': 'Race'}]}
                             for i, sid in ((5518, 6735), (5515, 6732))]}
        matrix = {'RaceAbbreviations': [{'EventsSessionsID': i} for i in (6732, 6735, 0)]}
        ordered = ordered_events(season, matrix, events)
        standings = live_table(board, ordered)
        self.assertEqual(standings['throughEventId'], 'indycar:2026:5515')
        self.assertEqual([r['points'] for r in standings['rows']], [87, 76])
        self.assertNotIn('throughEventId', live_table(board, []))
        self.assertEqual(ordered_events(season, matrix, events[:1]), [])

    def test_engine_matrix_accepts_independent_eligible_places_and_does_not_shift_doubleheaders(self):
        html = '''<table class="wikitable"><tr><th>Pos.</th><th>Manufacturer</th><th>STP</th><th colspan="2">MIL</th><th>Pts</th></tr>
        <tr><th>1</th><th>Honda</th><td>1</td><td>2</td><td>1</td><td>252</td></tr>
        <tr><td>4</td><td>3</td><td>2</td></tr><tr><td>87<sup>W</sup></td><td>75</td><td>90</td></tr>
        <tr><th>2</th><th>Chevrolet</th><td>2</td><td>1</td><td>8</td><td>150</td></tr>
        <tr><td>3</td><td></td><td></td></tr><tr><td>76<sup>P</sup></td><td>50</td><td>24</td></tr></table>'''
        events = [dict(status='completed') for _ in range(3)]
        cols = {'RaceAbbreviations': [dict(Track=code, EventsSessionsID=i+1) for i, code in enumerate(('STP','MIL','MIL'))]}
        apply_engine_places(html, cols, events, 'source')
        self.assertEqual(events[0]['indyEnginePlaces'][0], dict(name='Honda', positions=[1,4], wonRace=True))
        self.assertEqual(events[2]['indyEnginePlaces'][1], dict(name='Chevrolet', positions=[8]))
        apply_engine_places(html.replace('STP', 'ARL'), cols, events, 'wrong')
        self.assertEqual(events[0]['manufacturerPointsSource'], 'source')
