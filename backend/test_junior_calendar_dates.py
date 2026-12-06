from datetime import date
import json
import unittest

from junior_calendar_dates import add_calendar, catalog


class JuniorCalendarDateTests(unittest.TestCase):
    def test_results_and_calendar_fallback_use_the_same_archived_races(self):
        data = catalog()['f2-2017']
        fallback = json.loads(add_calendar(None, 'f2', '2017'))
        event = {'id': 'f2:2017:wiki:BHR:feature-race', 'name': 'Bahrain', 'round': 1,
                 'status': 'completed', 'sessions': [{'id': 'race-1'}], 'classification': []}
        result = json.loads(add_calendar(json.dumps({'events': [event]}), 'f2', '2017'))
        race = result['events'][0]['raceSchedule'][0]
        self.assertEqual(race, fallback['events'][0]['raceSchedule'][0])
        self.assertEqual((race['date'], race['localTime']), ('2017-04-15', '13:10'))
        self.assertEqual(result['sessionDateSource'], data['sessionDateSource'])
        sochi = next(e for e in json.loads(add_calendar(None, 'f2', '2021'))['events'] if e['id'].endswith(':SOC'))
        self.assertEqual([(r['id'], r['localTime']) for r in sochi['raceSchedule']],
                         [('sprint-race-1', '16:45'), ('feature-race', '11:20')])

    def test_archive_covers_fourteen_seasons_and_uses_ordered_dates(self):
        sources = catalog()
        expected = {f'f2-{year}' for year in range(2017, 2025)} | {f'f3-{year}' for year in range(2019, 2025)}
        self.assertEqual(set(sources), expected)
        self.assertEqual(sum(len(source['rounds']) for source in sources.values()), 150)
        for key, season in sources.items():
            self.assertTrue(season['source'].startswith('https://www.fia.com/'))
            previous = ''
            for _, _, start, end, *_ in season['rounds']:
                self.assertEqual(date.fromisoformat(start).year, int(key[-4:]))
                self.assertGreater(start, previous)
                self.assertGreaterEqual(date.fromisoformat(end), date.fromisoformat(start))
                previous = end

    def test_matches_venue_despite_outdated_round_number_and_preserves_exact_date(self):
        events = [
            {'id': 'f2:2017:races-classification-0:race-1', 'name': 'Jerez de la Frontera · Race 1',
             'round': 5, 'date': '2017-10-07', 'classification': [{'position': 1}]},
            {'id': 'f2:2017:wiki:RBR:sprint-race', 'name': 'RBR · Sprint Race',
             'round': 5, 'date': '', 'classification': [{'position': 1}]},
        ]
        result = json.loads(add_calendar(json.dumps({'events': events}).encode(), 'f2', '2017'))
        by_id = {event['id']: event for event in result['events']}
        jerez, austria = (by_id[event['id']] for event in events)
        self.assertEqual((jerez['round'], jerez['date'], jerez['weekendStartDate']), (10, '2017-10-07', '2017-10-07'))
        self.assertEqual((austria['date'], austria['weekendStartDate']), ('', '2017-07-08'))

    def test_back_to_back_races_on_same_track_keep_their_dates(self):
        events = [
            {'id': 'f2:2020:wiki:SIL2:feature-race', 'name': 'Great Britain · Feature Race', 'round': 4,
             'classification': []},
            {'id': 'f2:2020:grand-prix-of-steiermark:race-1', 'name': 'Grand Prix of Steiermark',
             'circuit': 'Red Bull Ring', 'round': 1, 'classification': []},
        ]
        result = json.loads(add_calendar(json.dumps({'events': events}).encode(), 'f2', '2020'))
        found = {event['id']: event['weekendStartDate'] for event in result['events']}
        self.assertEqual(found[events[0]['id']], '2020-08-07')
        self.assertEqual(found[events[1]['id']], '2020-07-10')

    def test_calendar_is_available_without_a_results_cache_and_preserves_cancellation(self):
        result = json.loads(add_calendar(None, 'f3', '2023'))
        imola = next(event for event in result['events'] if event['name'] == 'Imola')
        self.assertEqual((imola['status'], imola['weekendStartDate'], imola['classification']),
                         ('cancelled', '2023-05-19', []))
        self.assertIsNone(add_calendar(None, 'f3', '2027'))

    def test_session_dates_preserve_monaco_schedule_and_sochi_cancellation(self):
        def event(venue, session, round_, status='completed'):
            return {'id': f'f2:2021:{venue}:{session}', 'name': venue, 'round': round_, 'status': status,
                    'date': '', 'sessions': [{'id': session}], 'classification': []}

        schedule = [
            event('Monaco', 'race-1', 2), event('Monaco', 'race-2', 2), event('Monaco', 'race-3', 2),
            event('Sochi', 'race-2', 6, 'cancelled'),
        ]
        result = json.loads(add_calendar(json.dumps({'events': schedule}).encode(), 'f2', '2021'))
        by_id = {entry['id']: entry for entry in result['events']}
        self.assertEqual([by_id[entry['id']]['date'] for entry in schedule],
                         ['2021-05-21', '2021-05-22', '2021-05-22', ''])
