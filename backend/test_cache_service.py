import io
import json
from pathlib import Path
import tempfile
import time
import unittest
from unittest.mock import patch
from urllib.error import HTTPError, URLError
from urllib.request import Request

import cache_service as service
import upstream


PATH = '/ergast/f1/2026/races.json'
QUERY = 'limit=100&offset=0'


def race_body(total=1, season='2026'):
    return json.dumps({'MRData': {'series': 'f1', 'offset': '0', 'limit': '100', 'total': str(total),
        'RaceTable': {'season': season, 'Races': [{'season': season, 'round': '1'}] if total else []}}}).encode()


class CacheTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = patch.object(service, 'ROOT', Path(self.temp.name))
        self.root.start()

    def tearDown(self):
        self.root.stop()
        self.temp.cleanup()

    def test_refresh_decodes_each_new_f1_body_once(self):
        path = '/ergast/f1/2026/1/results.json'
        payload = json.loads(race_body())
        payload['MRData']['RaceTable']['Races'][0].update({
            'date': '2026-03-08', 'raceName': 'Test GP', 'Circuit': {'circuitId': 'test'},
            'Results': [{'position': '1', 'Driver': {'driverId': 'one', 'givenName': 'A', 'familyName': 'B'},
                         'Constructor': {'name': 'Test Team'}}],
        })
        body = json.dumps(payload).encode()
        with patch.object(service, 'fetch', return_value=body), patch.object(json, 'loads', wraps=json.loads) as decode:
            self.assertEqual(service.refresh(path, QUERY)[0], body)
        self.assertEqual(sum(call.args[0] == body for call in decode.call_args_list), 1)
        with service.database() as db:
            self.assertEqual(db.execute('SELECT body FROM f1_archive WHERE year=2026 AND round=1').fetchone(), (body,))

    def test_background_timeout_retries_once_and_stores_recovered_data(self):
        for error in (TimeoutError('read'), URLError(TimeoutError('handshake'))):
            with service.database() as db:
                db.execute('DELETE FROM state')
            with self.subTest(error=error), patch.object(
                    service, 'fetch', side_effect=[error, race_body()]) as fetch, patch.object(service.time, 'sleep'):
                body, _ = service.refresh(PATH, QUERY, force=True, background=True)
                self.assertEqual(body, race_body())
                self.assertEqual([c.kwargs['timeout'] for c in fetch.call_args_list], [15, 15])

    def test_background_throttle_does_not_retry_and_foreground_keeps_deadline(self):
        url = service.route(PATH, QUERY)[1]
        with patch.object(service, 'fetch', side_effect=HTTPError(url, 429, 'limited', {}, None)) as fetch:
            with self.assertRaises(HTTPError):
                service.fetch_for_refresh(url, True)
            fetch.assert_called_once_with(url, timeout=15)
        with patch.object(service, 'fetch', side_effect=TimeoutError()) as fetch:
            with self.assertRaises(TimeoutError):
                service.fetch_for_refresh(url, False)
            fetch.assert_called_once_with(url, timeout=8)

    def test_warm_prioritizes_pending_and_isolates_failing_hosts(self):
        path = '/ergast/f1/2026/21/results.json'
        with service.database() as db:
            db.execute('INSERT INTO pending VALUES (?,?)', (path + '?' + QUERY, 1))
        with patch.object(service, 'refresh', side_effect=service.UpstreamFailure()) as refresh, patch.object(service.time, 'sleep'):
            service.warm()
        paths = [call.args[0] for call in refresh.call_args_list]
        self.assertEqual(paths[0], path)
        self.assertEqual(sum(p.startswith('/ergast/') for p in paths), 1)
        self.assertTrue(any('/f2/' in p for p in paths))
        self.assertTrue(any('/f3/' in p for p in paths))

    def test_redirects_cannot_escape_upstream_origin_or_downgrade_tls(self):
        handler = upstream.SameOriginRedirect()
        request = Request('https://api.jolpi.ca/ergast/f1/2026/races.json')
        for destination in ['http://api.jolpi.ca/data', 'https://127.0.0.1/data', 'https://api.jolpi.ca:444/data']:
            with self.assertRaises(ValueError):
                handler.redirect_request(request, None, 302, 'Found', {}, destination)

    def test_official_dns_preserves_tls_host_and_uses_returned_ttl(self):
        upstream.DNS_CACHE.clear()
        result = type('Result', (), {'stdout': 'cdn.example. 30 IN A 1.1.1.1\ncdn.example. 30 IN A 127.0.0.1\n'})()
        with patch.object(upstream.subprocess, 'run', return_value=result) as lookup, \
             patch.object(upstream.http.client.HTTPSConnection, 'connect'):
            first = upstream.OfficialHTTPSConnection('www.fiaformula2.com', timeout=8)
            first.connect()
            second = upstream.OfficialHTTPSConnection('www.fiaformula2.com', timeout=8)
            second.connect()
            self.assertEqual(first.host, 'www.fiaformula2.com')
            self.assertEqual(lookup.call_count, 1)
            self.assertEqual(upstream.DNS_CACHE[first.host][0], ['1.1.1.1'])
        upstream.DNS_CACHE.clear()

    def request(self, path=PATH, query=QUERY, method='GET'):
        result = {}
        def start(status, headers):
            result.update(status=status, headers=dict(headers))
        result['body'] = b''.join(service.application({'PATH_INFO': path, 'QUERY_STRING': query, 'REQUEST_METHOD': method}, start))
        return result

    def test_imported_history_is_served_alongside_cached_series_routes(self):
        folder = Path(self.temp.name) / 'history'
        folder.mkdir()
        body = b'{"season":"2026"}'
        (folder / 'f1-2026.json').write_bytes(body)
        self.assertEqual(json.loads(self.request('/history/f1/seasons.json', '')['body']), ['2026'])
        self.assertEqual(self.request('/history/f1/2026.json', '')['body'], body)
        self.assertEqual(self.request('/history/f2/2025.json', '')['status'], '404 Not Found')
        self.assertEqual(self.request('/history/f1/2026.json', 'url=test')['status'], '400 Bad Request')
        self.assertEqual(service.route('/series/wec/2019-2020', '')[3], ('series', 'wec', '2019-2020'))

    def seed(self, body=None, age=0):
        key = service.route(PATH, QUERY)[0]
        with service.database() as db:
            db.execute('INSERT INTO cache VALUES (?,?,?,?)', (key, body or race_body(), time.time()-age, time.time()))
        return key

    def test_series_miss_queues_once_without_contacting_upstream(self):
        path = '/series/fe/2025-2026'
        with patch.object(service, 'fetch_series') as fetch:
            for alias in (path, '/series/fe/season-12'):
                self.assertEqual(self.request(alias, '')['status'], '503 Service Unavailable')
            fetch.assert_not_called()
        with service.database() as db:
            self.assertEqual(db.execute('SELECT key FROM pending').fetchall(), [('/series/fe/season-12',)])

    def test_fe_upgrade_keeps_verified_history_and_rejects_old_cross_season_fallback(self):
        with service.database() as db:
            db.execute('PRAGMA user_version=0')
            db.execute("DELETE FROM state WHERE key='migration:fe-season-number'")
            for label, source in [('2025-2026', 'https://results.formulae.fia.com/results'),
                                  ('2026-2027', 'https://query.wikidata.org/sparql')]:
                body = json.dumps({'series':'fe', 'label':label, 'source':source, 'season':int(label[-4:]),
                                   'events':[], 'standings':[]}).encode()
                db.execute('INSERT INTO cache VALUES (?,?,1,1)', ('/series/fe/' + label, body))
        for alias in ('2025-2026', 'season-12'):
            result = self.request('/series/fe/' + alias, '')
            self.assertEqual(json.loads(result['body'])['seasonNumber'], 12)
            self.assertEqual(result['headers']['X-GridWalk-Fetched-At'], '1')
        for alias in ('2026-2027', 'season-13'):
            response = self.request('/series/fe/' + alias, '')
            self.assertEqual(response['status'], '200 OK')
            calendar = json.loads(response['body'])
            self.assertEqual((calendar['seasonNumber'], calendar['coverage']), (13, 'published-calendar'))
            self.assertEqual(len(calendar['events']), 21)
            self.assertTrue(all(e['date'].startswith('2027-') and not e['classification'] for e in calendar['events']))

    def test_published_calendars_yield_to_collected_results(self):
        for series, count in [('wec', 9), ('indycar', 17), ('f2', 14), ('f3', 10)]:
            path = f'/series/{series}/2027'
            response = self.request(path, '')
            self.assertEqual(response['status'], '200 OK')
            self.assertEqual(len(json.loads(response['body'])['events']), count)
            self.assertIsNone(service.read(path))
        published = json.loads(self.request('/series/indycar/2027', '')['body'])
        published['coverage'] = 'official-results'
        with service.database() as db:
            db.execute('INSERT INTO cache VALUES (?,?,1,1)', ('/series/indycar/2027', json.dumps(published).encode()))
        self.assertEqual(json.loads(self.request('/series/indycar/2027', '')['body'])['coverage'], 'official-results')

    def test_final_junior_tables_are_available_without_upstream(self):
        with patch.object(service, 'fetch') as upstream_fetch:
            for series, drivers, teams in [('f2', 27, 11), ('f3', 37, 10)]:
                for kind, size in [('drivers', drivers), ('teams', teams)]:
                    response = self.request(f'/junior/{series}/2025/{kind}', '')
                    self.assertEqual(response['status'], '200 OK')
                    archive = json.loads(response['body'])
                    self.assertEqual((archive['kind'], len(archive['rows'])), (kind, size))
            upstream_fetch.assert_not_called()

    def test_winner_only_fallback_preserves_stored_classification(self):
        path = '/series/indycar/2026'
        meeting = {'series': 'indycar', 'label': '2026', 'events': [
            {'id': 'race', 'classification': [{'position': 1}, {'position': 2}]}], 'standings': []}
        body = json.dumps(meeting).encode()
        with service.database() as db:
            db.execute('INSERT INTO cache VALUES (?,?,0,0)', (path, body))
        meeting['events'][0]['classification'].pop()
        with patch.object(service, 'fetch_series', return_value=json.dumps(meeting).encode()):
            with self.assertRaises(service.Unavailable):
                service.refresh(path)
        self.assertEqual(self.request(path, '')['body'], body)

    def test_two_remaining_finishers_cannot_replace_a_full_field(self):
        rows = [{'position':i, 'drivers':[f'Driver {i}']} for i in range(1,21)]
        old = {'series':'wec','label':'2026','events':[{'id':'le-mans','classification':rows}],'standings':[]}
        new = {**old,'events':[{'id':'le-mans','classification':rows[:2]}]}
        with self.assertRaisesRegex(ValueError, 'classification shrank'):
            service.validate_meeting(json.dumps(new).encode(),'wec','2026',(json.dumps(old).encode(),1))

    def test_junior_refresh_keeps_public_ids_and_full_results_across_sources(self):
        series, year = 'f2', '2026'
        path = '/series/f2/2026'
        wiki = 'https://en.wikipedia.org/wiki/2026_FIA_Formula_2_Championship'
        rows = [{'position': i, 'drivers': [name]} for i, name in enumerate(
            ['Adams', 'Brown', 'Chen', 'Davis', 'Evans', 'Flores', 'Gomez', 'Hill', 'Ito', 'Jones'], 1)]
        def event(code, session, source, scores):
            return {'id': f'f2:2026:{code}:{session}', 'round': 3, 'name': 'Montreal',
                    'sessions': [{'id': session}], 'status': 'completed', 'source': source,
                    'classification': scores}
        previous = {'series': series, 'label': year, 'standings': [], 'article': wiki,
                    'events': [event('wiki:MTL', session, wiki, rows) for session in ('sprint-race', 'feature-race')]}
        incoming = {'series': series, 'label': year, 'standings': [], 'attribution': 'data: FIA', 'events': [
            event('montreal', 'sprint-race', 'https://www.fia.com/sprint', rows[:-1]),
            event('montreal', 'feature-race', 'https://www.fia.com/feature', rows),
            {**event('monaco', 'feature-race', 'https://www.fia.com/next', rows), 'round': 4}]}
        with service.database() as db:
            db.execute('INSERT INTO cache VALUES (?,?,0,0)', (path, json.dumps(previous).encode()))
        with patch.object(service, 'fetch_series', return_value=json.dumps(incoming).encode()):
            body, _ = service.refresh(path, force=True, background=True)
        result = json.loads(body)
        self.assertEqual(result['events'][0], previous['events'][0])
        self.assertEqual(result['events'][1], {**incoming['events'][1], 'id': previous['events'][1]['id']})
        self.assertEqual(result['events'][2], incoming['events'][2])
        self.assertEqual(result['article'], wiki)
        self.assertIn('CC BY-SA 4.0', result['attribution'])
        # The same meeting may have already adopted an FIA ID on an earlier refresh.
        prior = dict(previous, events=[{**previous['events'][0], 'id': incoming['events'][0]['id']}])
        before = json.dumps(prior).encode()
        raw = json.dumps({**incoming, 'events': incoming['events'][:1]}).encode()
        kept = service.preserve_junior_aliases(raw, before, series, year)
        self.assertEqual(json.loads(kept)['events'], prior['events'])
        service.validate_meeting(kept, series, year, (before, 0))
        for change in ({'round': 4}, {'source': wiki}, {'status': 'cancelled'},
                       {'sessions': [{'id': 'feature-race'}]}, {'classification': rows[:3]}):
            raw = json.dumps({**incoming, 'events': [{**incoming['events'][0], **change}]}).encode()
            self.assertEqual(service.preserve_junior_aliases(raw, before, series, year), raw)
        # Cross-round aliases, ambiguous sessions and severely incomplete tables still fail validation.
        for events in ([{**incoming['events'][0], 'round': 4}], [incoming['events'][0],
                       {**incoming['events'][0], 'id': 'f2:2026:montreal:sprint-race-alt'}],
                       [{**incoming['events'][0], 'classification': rows[:5]}]):
            raw = json.dumps({**incoming, 'events': events}).encode()
            before = json.dumps({**previous, 'events': previous['events'][:1]}).encode()
            self.assertEqual(service.preserve_junior_aliases(raw, before, series, year), raw)
            with self.assertRaisesRegex(ValueError, 'classification missing'):
                service.validate_meeting(raw, series, year, (before, 0))

    def test_canonical_query_and_fixed_origin(self):
        a = service.route(PATH, QUERY)
        b = service.route(PATH, 'offset=00&limit=0100')
        self.assertEqual(a, b)
        self.assertEqual(a[1], 'https://api.jolpi.ca' + a[0])

    def test_reject_arbitrary_urls_paths_and_query_keys(self):
        for path, query in [('/https://example.com', ''), ('/ergast/f1/2026/../races.json', ''),
                (PATH, 'url=http://169.254.169.254'), (PATH, 'limit=1&limit=100'),
                (PATH, 'offset=-1'), (PATH, 'limit=101'), (PATH, 'offset=2001'),
                ('/junior/f2/2026/drivers', 'url=x'), ('/ergast/f1/2026/99/results.json', '')]:
            with self.subTest(path=path, query=query), self.assertRaises(ValueError):
                service.route(path, query)

    def test_cache_miss_then_hit_no_second_network_request(self):
        with patch.object(service, 'fetch', return_value=race_body()) as fetch:
            first, second = self.request(), self.request()
        self.assertEqual(first['status'], '200 OK')
        self.assertEqual(second['body'], first['body'])
        self.assertEqual(fetch.call_count, 1)
        self.assertEqual(second['headers']['X-GridWalk-Cache'], 'fresh')

    def test_stale_returns_persisted_body_without_blocking_on_network(self):
        self.seed(age=8*86400)
        with patch.object(service, 'fetch', side_effect=AssertionError('No network on stale read')):
            response = self.request()
        self.assertEqual(response['status'], '200 OK')
        self.assertEqual(response['headers']['X-GridWalk-Cache'], 'stale')
        self.assertGreaterEqual(int(response['headers']['X-GridWalk-Age']), service.TTL)

    def test_timer_refreshes_before_clients_consider_cache_stale(self):
        from cache_policy import ROUTINE
        with patch.object(service.time, 'time', return_value=1796138000), patch.object(service, 'fetch', return_value=race_body()) as fetch:
            self.seed(age=ROUTINE.refresh+1)
            self.assertEqual(self.request()['headers']['X-GridWalk-Cache'], 'fresh')
            fetch.assert_not_called()
            _, stamp = service.refresh(PATH, QUERY, background=True)
            fetch.assert_called_once()
            self.assertEqual(stamp,time.time())

    def test_invalid_upstream_does_not_replace_last_good_body(self):
        for bad in [b'<html>error</html>', b'{}', race_body(season='2025'), race_body(total=0), b'x'*(service.MAX_BODY+1)]:
            with self.subTest(body=bad[:20]):
                with service.database() as db:
                    db.execute('DELETE FROM cache')
                    db.execute('DELETE FROM state')
                key = self.seed(age=8*86400)
                with patch.object(service, 'fetch', return_value=bad), self.assertRaises(service.Unavailable):
                    service.refresh(PATH, QUERY)
                self.assertEqual(service.read(key)[0], race_body())

    def test_upstream_failure_on_cold_cache_is_503(self):
        with patch.object(service, 'fetch', side_effect=TimeoutError()):
            response = self.request()
        self.assertEqual(response['status'], '503 Service Unavailable')
        self.assertEqual(response['headers']['Retry-After'], '5')
        with service.database() as db:
            self.assertEqual(db.execute('SELECT key FROM pending').fetchone()[0], service.route(PATH, QUERY)[0])

    def test_successful_background_fetch_removes_pending_work(self):
        with patch.object(service, 'fetch', side_effect=TimeoutError()):
            self.request()
        with service.database() as db:
            db.execute('DELETE FROM state')
        with patch.object(service, 'fetch', return_value=race_body()):
            service.refresh(PATH, QUERY, background=True)
        with service.database() as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM pending').fetchone()[0], 0)

    def test_f1_cooldown_does_not_block_junior_source(self):
        with service.database() as db:
            db.execute('INSERT INTO state VALUES (?,?)', ('next_fetch:api.jolpi.ca', time.time()+100))
        with patch.object(service, 'fetch', side_effect=TimeoutError()) as fetch:
            with self.assertRaises(service.Unavailable):
                service.refresh('/junior/f2/2026/drivers')
            self.assertEqual(fetch.call_count, 1)

    def test_junior_validation_checks_source_and_completeness(self):
        rows = [{'driverReference': f'd{i}', 'championshipPoints': 30-i, 'points': [[1, 2]]} for i in range(20)]
        def html(items):
            payload = '"c":["","en","standings","2026","drivers"]\n"standings":' + json.dumps(items)
            return ('<html>/f2/<script>self.__next_f.push(' + json.dumps([1, payload]) + ')</script></html>').encode()
        self.assertEqual(service.junior_table(html(rows), '/junior/f2/2026/drivers'), 1)
        old_path = '/junior/f2/2025/drivers'
        with patch.object(service, 'fetch', side_effect=[b'<html>old empty table</html>', html(rows)]) as fetch:
            with self.assertRaises(service.Unavailable) as rejected:
                service.refresh(old_path)
            self.assertNotIsInstance(rejected.exception, service.UpstreamFailure)
            with service.database() as db:
                db.execute("UPDATE state SET value=0 WHERE key='next_fetch:www.fiaformula2.com'")
            self.assertEqual(service.refresh('/junior/f2/2026/drivers')[0], html(rows))
            with self.assertRaises(service.Unavailable):
                service.refresh(old_path)
            self.assertEqual(fetch.call_count, 2)
        with self.assertRaises(ValueError):
            service.junior_table(html(rows), '/junior/f3/2026/drivers')
        with self.assertRaises(ValueError):
            service.junior_table(html(rows[:-1]), '/junior/f2/2026/drivers')
        replacement = [dict(row, points=[[None, None], [0, 0]] if i == 0 else [[1, 2], [None, None]] if i == 1
                            else [[1, 2], [0, 0]]) for i, row in enumerate(rows)]
        self.assertEqual(service.junior_table(html(replacement), '/junior/f2/2026/drivers'), 2)
        rows[-1]['points'] = [[1, None]]
        with self.assertRaises(ValueError):
            service.junior_table(html(rows), '/junior/f2/2026/drivers')

    def test_rate_limit_cooldown_is_shared_and_prevents_retry(self):
        error = HTTPError('https://api.jolpi.ca', 429, 'limited', {'Retry-After': '120'}, io.BytesIO())
        with patch.object(service, 'fetch', side_effect=error) as fetch:
            self.assertEqual(self.request()['status'], '503 Service Unavailable')
            self.assertEqual(self.request()['status'], '503 Service Unavailable')
            self.assertEqual(fetch.call_count, 1)
        with service.database() as db:
            until = db.execute("SELECT value FROM state WHERE key='next_fetch:api.jolpi.ca'").fetchone()[0]
        self.assertGreater(until, time.time()+110)

    def test_head_and_unsupported_method(self):
        self.seed()
        head = self.request(method='HEAD')
        self.assertEqual(head['body'], b'')
        self.assertEqual(int(head['headers']['Content-Length']), len(race_body()))
        self.assertEqual(self.request(method='POST')['status'], '405 Method Not Allowed')

    def test_health_queries_persistent_database(self):
        self.seed()
        response = self.request('/healthz', '')
        self.assertEqual(json.loads(response['body'])['cachedEntries'], 1)

    def test_cached_get_with_external_reader_returns_body_without_waiting_for_touch(self):
        import sqlite3
        key = self.seed()
        with service.database() as db:
            db.execute('UPDATE cache SET accessed=0 WHERE key=?', (key,))
        reader = sqlite3.connect(service.ROOT / 'cache.sqlite3')
        try:
            reader.execute('BEGIN')
            reader.execute('SELECT * FROM cache').fetchone()
            result = self.request()
            self.assertEqual(result['status'], '200 OK')
            self.assertEqual(result['body'], race_body())
        finally:
            reader.close()

    def test_weekend_dates_match_venue_even_when_round_number_or_name_differs(self):
        from meeting_dates import add_weekends, add_indy_dates
        body = json.dumps({'events': [{'id':'f3:2026:madrid:feature-race-ii', 'round':1, 'name':'Spain', 'date':''},
                                      {'id':'f3:2026:wiki:CAT:sprint-race', 'round':1, 'name':'Spain', 'date':''}]}).encode()
        events = json.loads(add_weekends(body, 'f3', '2026'))['events']
        self.assertNotEqual(events[0]['weekendEndDate'], events[1]['weekendEndDate'])
        self.assertEqual(events[0]['date'], '')
        for series, code, venue in [('f2', 'MTL', 'montreal'), ('f3', 'MON', 'monte-carlo'),
                                    ('f3', 'RBR', 'spielberg'), ('f3', 'MAD', 'madrid')]:
            raw = json.dumps({'events': [{'id': f'{series}:2026:{part}:sprint-race'} for part in (venue, 'wiki:'+code)]})
            canonical, wiki = json.loads(add_weekends(raw, series, '2026'))['events']
            self.assertEqual(wiki['weekendStartDate'], canonical['weekendStartDate'])
            self.assertEqual(wiki['weekendEndDate'], canonical['weekendEndDate'])
            self.assertNotIn('date', wiki)
        indy = json.loads(add_indy_dates(b'{"events":[{"id":"indycar:2012:3431","date":""}]}'))
        self.assertEqual(indy['events'][0]['date'], '2012-05-27')

    def test_announced_season_deltas_use_the_same_calendar_as_get_without_collected_results(self):
        for series, year in [('f2', '2027'), ('f3', '2027'), ('fe', '2026-2027'),
                             ('wec', '2027'), ('indycar', '2027')]:
            scope = f'series/{series}/{year}'
            calendar = json.loads(self.request('/' + scope, '')['body'])
            def delta(versions):
                body = json.dumps(versions).encode()
                return json.loads(service.result_changes(scope, {'CONTENT_LENGTH': str(len(body)), 'wsgi.input': io.BytesIO(body)}))
            changes = delta({})['changes']
            self.assertEqual({item['key']: item['value'] for item in changes}, service.result_updates.parts('series', calendar))
            self.assertEqual(delta({item['key']: item['version'] for item in changes})['changes'], [])

    def test_data_monitor_detects_missing_results_and_prolonged_staleness(self):
        from check_data import verify
        path = '/series/wec/2027'
        response = self.request(path, '')
        body = response['body']
        verify(path, 'calendar', response['headers'], body)
        with self.assertRaisesRegex(ValueError, 'Missing expected'):
            verify(path, 'results', response['headers'], body)
        with self.assertRaisesRegex(ValueError, 'freshness budget'):
            verify(PATH, 'f1', {'X-GridWalk-Age': str(service.TTL * 4)}, race_body())

    def test_collectors_resume_normal_polling_before_first_published_race(self):
        from collect_seasons import collection_intervals
        from datetime import datetime, timezone
        def stamp(year, month, day):
            return datetime(year, month, day, tzinfo=timezone.utc).timestamp()
        self.assertEqual(collection_intervals('fe', 2027, stamp(2027, 1, 8)), (86400, 86400))
        self.assertEqual(collection_intervals('fe', 2027, stamp(2027, 1, 9)), (3600, 3600))
        self.assertEqual(collection_intervals('fe', 2026, stamp(2027, 1, 9)), (7 * 86400, 3600))

    def test_archive_aliases_and_active_seasons_report_the_collectors_freshness_window(self):
        from datetime import datetime, timezone
        now = datetime(2026, 11, 24, tzinfo=timezone.utc).timestamp()
        historical, active = '/series/fe/season-9', '/series/f3/2026'
        with service.database() as db:
            for path in (historical, active):
                _, _, _, (_, series, label) = service.route(path, '')
                body = json.dumps({'series': series, 'label': label, 'events': [], 'standings': []}).encode()
                db.execute('INSERT INTO cache VALUES (?,?,?,?)', (path, body, now - 86400, now))
        with patch.object(service.time, 'time', return_value=now):
            for path in (historical, '/series/fe/2022-2023'):
                headers = self.request(path, '')['headers']
                self.assertEqual(headers['X-GridWalk-Cache'], 'fresh')
                self.assertEqual(int(headers['X-GridWalk-TTL']), 7 * 86400)
            headers = self.request(active, '')['headers']
            self.assertEqual(headers['X-GridWalk-Cache'], 'stale')
            self.assertEqual(int(headers['X-GridWalk-TTL']), 3600)
        with patch.object(service.time, 'time', return_value=now + 6 * 86400):
            self.assertEqual(self.request(historical, '')['headers']['X-GridWalk-Cache'], 'stale')

    def test_cross_process_lock_does_not_duplicate_fetch(self):
        service.ROOT.mkdir(exist_ok=True)
        with (service.ROOT / 'fetch-api.jolpi.ca.lock').open('a') as lock:
            service.fcntl.flock(lock, service.fcntl.LOCK_EX | service.fcntl.LOCK_NB)
            with patch.object(service, 'fetch') as fetch:
                self.assertEqual(self.request()['status'], '503 Service Unavailable')
                fetch.assert_not_called()

    def test_pagination_mismatch_is_not_cached(self):
        data = json.loads(race_body())
        data['MRData']['offset'] = '20'
        with patch.object(service, 'fetch', return_value=json.dumps(data).encode()):
            self.assertEqual(self.request()['status'], '503 Service Unavailable')
        self.assertIsNone(service.read(service.route(PATH, QUERY)[0]))

    def test_eviction_bounds_disk_cache(self):
        with patch.object(service, 'MAX_ENTRIES', 2), patch.object(service, 'fetch', return_value=race_body()):
            for limit in (100, 99, 98):
                with service.database() as db:
                    db.execute('DELETE FROM state')
                data = json.loads(race_body())
                data['MRData']['limit'] = str(limit)
                with patch.object(service, 'fetch', return_value=json.dumps(data).encode()):
                    service.refresh(PATH, f'limit={limit}&offset=0')
        with service.database() as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM cache').fetchone()[0], 2)

    def test_series_route_uses_the_public_domain_window(self):
        key, url, content_type, metadata = service.route('/series/fe/2025-2026', '')
        self.assertEqual(key, '/series/fe/season-12')
        self.assertEqual(url, 'https://query.wikidata.org/sparql')
        self.assertEqual(content_type, 'application/json')
        self.assertEqual(metadata, ('series', 'fe', '2025-2026'))
        service.route('/series/wec/2012', '')
        service.route('/series/wec/2018-2019', '')
        service.route('/series/indycar/1996', '')
        for path in ('/series/fe/2013', '/series/fe/2026', '/series/wec/2011', '/series/wec/2018', '/series/wec/2020', '/series/indycar/1995', '/series/f1/2026'):
            with self.subTest(path=path), self.assertRaises(ValueError):
                service.route(path, '')


    def test_season_window_matches_the_shared_bounds(self):
        from datetime import datetime, timezone
        import season_window
        now = datetime(2026, 11, 19, tzinfo=timezone.utc).timestamp()
        self.assertEqual(season_window.last_year(now), 2027)
        self.assertTrue(season_window.allowed('F1', 1950, now))
        self.assertTrue(season_window.allowed('F1', 2027, now))
        self.assertFalse(season_window.allowed('F1', 2028, now))
        self.assertFalse(season_window.allowed('F1', 1949, now))
        self.assertTrue(season_window.allowed('f2', 2017, now))
        self.assertFalse(season_window.allowed('f2', 2016, now))
        self.assertTrue(season_window.allowed('f3', 2019, now))
        self.assertFalse(season_window.allowed('f3', 2018, now))
        with patch.object(time, 'time', return_value=now):
            service.route('/ergast/f1/2027/races.json', '')
            service.route('/junior/f2/2017/drivers', '')
            with self.assertRaises(ValueError):
                service.route('/ergast/f1/2028/races.json', '')
            with self.assertRaises(ValueError):
                service.route('/junior/f2/2016/drivers', '')


if __name__ == '__main__':
    unittest.main()
