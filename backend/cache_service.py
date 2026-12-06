"""GridWalk cache, refresh worker, and WSGI API."""
import f1_archive
import result_updates
import verified_archive
import junior_discovery
from cache_policy import ARCHIVE, LIVE, route_policy
from session_cadence import open_sessions, slots_for
import season_response
import f2_race_results
import series_junior
import manufacturer_cache
import session_clocks
from published_data import final_tables, published_calendar
import cache_database
import fcntl
import json
import logging
from pathlib import Path
import re
import sqlite3
import time
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlencode, urlsplit
from race_wikipedia import matching_score, results_signature, same_junior_session
from season_window import allowed
from series_meetings import allowed as series_allowed, fetch as fetch_series
from series_wikipedia import lookup
from junior_calendar_dates import add_calendar
from upstream import MAX_BODY, fetch

LOG = logging.getLogger('gridwalk')
ROOT = cache_database.DATA_ROOT
TTL = LIVE.ttl
BACKGROUND_REFRESH_AGE = LIVE.refresh
MAX_ENTRIES = 256
F1 = re.compile(r'^/ergast/f1/(\d{4})/(?:([1-9]\d?)/)?(races|driverstandings|constructorstandings|results|qualifying|sprint)\.json$')
JUNIOR = re.compile(r'^/junior/(f2|f3)/(\d{4})/(drivers|teams)$')
SERIES = re.compile(r'^/series/(fe|indycar|wec|f2|f3)/(\d{4}(?:-\d{4})?|season-[1-9]\d*)$')
HISTORY = re.compile(r'/history/(f1|f2|f3|wec|fe|indycar)/(seasons|[0-9]{4}(?:-[0-9]{4})?)\.json')
MAX_HISTORY_BODY = 2_000_000


def history(path):
    match = HISTORY.fullmatch(path)
    if not match:
        raise ValueError('Unsupported history path')
    series, season = match.groups()
    folder = ROOT / 'history'
    if season == 'seasons':
        seasons = {file.stem[len(series)+1:] for file in folder.glob(f'{series}-*.json')
                   if re.fullmatch(r'[0-9]{4}(?:-[0-9]{4})?', file.stem[len(series)+1:])}
        if series == 'f1':
            with database() as db:
                seasons.update(str(r[0]) for r in db.execute(
                    "SELECT DISTINCT year FROM f1_archive WHERE kind IN ('results','sprint','qualifying','sprint-qualifying')"))
                seasons.update(scope.rsplit('/', 1)[-1] for (scope,) in db.execute(
                    "SELECT DISTINCT scope FROM practice_results WHERE scope GLOB 'practice/f1/[0-9][0-9][0-9][0-9]'"))
        return json.dumps(sorted(seasons, reverse=True)).encode()
    file = folder / f'{series}-{season}.json'
    body = file.read_bytes() if file.is_file() else None
    if body and len(body) > MAX_HISTORY_BODY:
        raise ValueError('Invalid history archive size')
    if series == 'f1':
        with database() as db:
            merged = f1_archive.season(db, season, json.loads(body) if body else None)
            merged = f1_archive.practice(db, season, merged)
        if merged:
            body = json.dumps(merged, ensure_ascii=False, separators=(',', ':')).encode()
    if not body:
        raise FileNotFoundError(file)
    if len(body) > MAX_HISTORY_BODY:
        raise ValueError('Invalid history archive size')
    return body


class Unavailable(Exception):
    pass


class UpstreamFailure(Unavailable):
    pass


def route(path, query):
    """Only known sources and numeric pagination; never an arbitrary URL proxy."""
    match = F1.fullmatch(path)
    if match:
        year, round_no, kind = match.groups()
        if not allowed('F1', year):
            raise ValueError('Unsupported season')
        if round_no and int(round_no) > 40:
            raise ValueError('Unsupported round')
        params = parse_qs(query, keep_blank_values=True, strict_parsing=True)
        if set(params) - {'limit', 'offset'} or any(len(v) != 1 for v in params.values()):
            raise ValueError('Unsupported query')
        limit = params.get('limit', ['100'])[0]
        offset = params.get('offset', ['0'])[0]
        if not limit.isascii() or not limit.isdecimal() or not 1 <= int(limit) <= 100:
            raise ValueError('Invalid limit')
        if not offset.isascii() or not offset.isdecimal() or not 0 <= int(offset) <= 2000:
            raise ValueError('Invalid offset')
        suffix = urlencode({'limit': int(limit), 'offset': int(offset)})
        key = path + '?' + suffix
        return key, 'https://api.jolpi.ca' + key, 'application/json', match.groups()
    series = SERIES.fullmatch(path)
    if series and not query:
        name, year = series.groups()
        if name == 'fe':
            season = lookup(name, year)
            if season is None:
                raise ValueError('Unsupported Formula E season')
            return '/series/fe/' + season['key'], 'https://query.wikidata.org/sparql', 'application/json', ('series', name, season['label'])
        if not series_allowed(name, year):
            raise ValueError('Unsupported season')
        return path, 'https://query.wikidata.org/sparql', 'application/json', ('series', name, year)
    junior = JUNIOR.fullmatch(path)
    if junior and not query:
        series, year, kind = junior.groups()
        if not allowed(series, year):
            raise ValueError('Unsupported season')
        return path, f'https://www.fiaformula{series[-1]}.com/en/standings/{year}/{kind}', 'text/plain', None
    raise ValueError('Unsupported route')


def database():
    return cache_database.database(ROOT)


_cadence_slots = {}


def collection_policy(path, metadata, now, cached=None):
    base = route_policy(metadata, now, cached)
    series_route = metadata and metadata[0] == 'series'
    number = None
    if series_route:
        series, year = metadata[1], int(metadata[2][-4:])
    elif (f1 := F1.fullmatch(path)):
        series, year = 'f1', int(f1[1])
        number = int(f1[2]) if f1[2] else None
    elif (junior := JUNIOR.fullmatch(path)):
        series, year = junior[1], int(junior[2])
    else:
        return base
    current = time.gmtime(now)
    if year < current.tm_year - (current.tm_yday <= 14):
        return ARCHIVE
    cache_key = (ROOT, series, year, number)
    slot_cache = _cadence_slots.get(cache_key)
    # Each web worker shares a local calendar read across requests. Collectors run
    # independently, so a completed sheet is picked up on their next invocation.
    if not slot_cache or not 0 <= now - slot_cache[0] < 60:
        with database() as db:
            slots = slots_for(db, ROOT, series, year, now, number)
        if len(_cadence_slots) >= 32:
            _cadence_slots.clear()
        _cadence_slots[cache_key] = (now, slots)
    else:
        slots = slot_cache[1]
    return LIVE if open_sessions(slots, now) else base


def read(key, touch=True):
    with database() as db:
        row = db.execute('SELECT body,fetched,accessed FROM cache WHERE key=?', (key,)).fetchone()
        if not row:
            return None
        # Season caches are never evicted. LRU bookkeeping for other responses is optional.
        if touch and not key.startswith('/series/') and time.time() - row[2] >= TTL:
            db.execute('PRAGMA busy_timeout=0')
            try:
                db.execute('UPDATE cache SET accessed=? WHERE key=? AND accessed=?', (time.time(), key, row[2]))
                db.commit()
            except sqlite3.OperationalError as error:
                db.rollback()
                if (error.sqlite_errorcode & 255) not in (sqlite3.SQLITE_BUSY, sqlite3.SQLITE_LOCKED):
                    raise
        return row[:2]


def junior_table(body, path):
    series, year, kind = JUNIOR.fullmatch(path).groups()
    text = body.decode('utf-8')
    payload = ''.join(chunk[1] for chunk in
                       (json.loads(m) for m in re.findall(r'self\.__next_f\.push\((.*?)\)</script>', text))
                       if isinstance(chunk, list) and len(chunk) > 1 and isinstance(chunk[1], str))
    if f'/{series}/' not in text or not re.search(r'"c":\["","en","standings","' + year + r'","' + kind + r'(?:\?[^"\]]*)?"\]', payload):
        raise ValueError('Junior source mismatch')
    index = payload.find('"standings":[')
    if index < 0:
        raise ValueError('Missing standings')
    rows, _ = json.JSONDecoder().raw_decode(payload[index + len('"standings":'):])
    if not isinstance(rows, list) or not (20 <= len(rows) <= 50 if kind == 'drivers' else 10 <= len(rows) <= 11):
        raise ValueError('Incomplete junior rows')
    coverage = None
    ids = set()
    previous = float('inf')
    for row in rows:
        identity = row['driverReference' if kind == 'drivers' else 'teamKey']
        if not identity or identity in ids:
            raise ValueError('Duplicate junior entry')
        ids.add(identity)
        points = row['championshipPoints']
        if isinstance(points, bool) or not isinstance(points, (int, float)) or not 0 <= points <= previous:
            raise ValueError('Invalid points')
        previous = points
        sessions = row['points']
        if not isinstance(sessions, list) or not 1 <= len(sessions) <= 20:
            raise ValueError('Invalid junior rounds')
        mask = []
        for values in sessions:
            if not isinstance(values, list) or not 1 <= len(values) <= 4:
                raise ValueError('Invalid sessions')
            if any(v is not None and (isinstance(v, bool) or not isinstance(v, (int, float)) or not 0 <= v < float('inf')) for v in values):
                raise ValueError('Invalid session points')
            mask.append(tuple(v is not None for v in values))
        if coverage is None:
            coverage = mask
        elif mask != coverage:
            if kind != 'drivers' or len(mask) != len(coverage):
                raise ValueError('Incomplete junior update')
            for index, cells in enumerate(mask):
                previous_cells = coverage[index]
                if cells == previous_cells:
                    continue
                if len(cells) != len(previous_cells) or (any(cells) and any(previous_cells)):
                    raise ValueError('Incomplete junior update')
                if any(cells):
                    coverage[index] = cells
    round_no = max((i + 1 for i, values in enumerate(coverage) if any(values)), default=0)
    if not round_no:
        raise ValueError('No published rounds')
    return round_no


def validate(body, metadata, path=''):
    if not body or len(body) > MAX_BODY:
        raise ValueError('Invalid response size')
    if metadata is None:
        return junior_table(body, path)
    year, round_no, kind = metadata
    data = json.loads(body)['MRData']
    if data.get('series') != 'f1' or int(data['total']) < 0:
        raise ValueError('Invalid F1 response')
    table_name = 'StandingsTable' if kind.endswith('standings') else 'RaceTable'
    table = data[table_name]
    if str(table.get('season')) != year:
        raise ValueError('Season mismatch')
    rows = table['StandingsLists' if kind.endswith('standings') else 'Races']
    if not isinstance(rows, list):
        raise ValueError('Invalid rows')
    if round_no and any(str(row.get('round')) != round_no for row in rows):
        raise ValueError('Round mismatch')
    if int(data['total']) > 0 and not rows and int(data['offset']) < int(data['total']):
        raise ValueError('Incomplete response')
    return data


def fetch_for_refresh(url, background):
    if not background or urlsplit(url).hostname != 'api.jolpi.ca':
        return fetch(url, timeout=30 if background else 8)
    # Split the background read budget across two connections on a transport timeout.
    try:
        return fetch(url, timeout=15)
    except (TimeoutError, URLError) as error:
        if not isinstance(getattr(error, 'reason', error), TimeoutError):
            raise
        LOG.warning('Jolpica transport timeout, retrying once: %s', url)
    time.sleep(1.2)
    return fetch(url, timeout=15)


def refresh(path, query='', force=False, background=False):
    key, url, _, metadata = route(path, query)
    is_series = metadata is not None and metadata[0] == 'series'
    host = metadata[1] if is_series else urlsplit(url).hostname
    cooldown_key = 'next_fetch:' + host
    current = read(key, touch=False)
    policy = collection_policy(path, metadata, time.time(), current)
    max_age = policy.refresh if background else policy.ttl
    if current and not force and time.time() - current[1] < max_age:
        return current
    ROOT.mkdir(parents=True, exist_ok=True)
    # Workers and timer jobs share a lock per upstream, so one slow site cannot block the others.
    with (ROOT / f'fetch-{host}.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Unavailable('Refresh in progress')
        current = read(key, touch=False)
        if current and not force and time.time() - current[1] < max_age:
            return current
        with database() as db:
            until = db.execute('SELECT value FROM state WHERE key=?', (cooldown_key,)).fetchone()
            retry = db.execute('SELECT value FROM state WHERE key=?', ('invalid:' + key,)).fetchone()
        if retry and time.time() < retry[0]:
            raise Unavailable('Waiting to recheck this response')
        if until and time.time() < until[0]:
            raise Unavailable('Upstream cooldown')
        cooldown = 1.1
        try:
            if is_series:
                body = fetch_series(metadata[1], metadata[2])
                if current and metadata[1] in ('f2', 'f3'):
                    body = preserve_junior_aliases(body, current[0], metadata[1], metadata[2])
                if current and metadata[1] in manufacturer_cache.SOURCES and body and len(body) <= MAX_HISTORY_BODY:
                    body = manufacturer_cache.preserve_results(body, current[0], metadata[1], metadata[2])
                validate_meeting(body, metadata[1], metadata[2], current)
            else:
                body = fetch_for_refresh(url, background)
                validated = validate(body, metadata, path)
            if current and metadata is None and validated < junior_table(current[0], path):
                raise ValueError('Junior standings round regressed')
            if metadata and not is_series:
                page = validated
                previous = json.loads(current[0])['MRData'] if current else None
                if previous and int(previous['total']) > 0 and int(page['total']) == 0:
                    raise ValueError('Empty response would erase cached data')
                params = parse_qs(key.split('?', 1)[1])
                if int(page['offset']) != int(params['offset'][0]) or not 1 <= int(page['limit']) <= int(params['limit'][0]):
                    raise ValueError('Pagination mismatch')
                if previous and metadata[2].endswith('standings'):
                    old = previous['StandingsTable']['StandingsLists']
                    new = page['StandingsTable']['StandingsLists']
                    if old and new and int(new[0]['round']) < int(old[0]['round']):
                        raise ValueError('Standings round regressed')
            unchanged = bool(is_series and current and current[0] == body)
            prepared = (season_response.prepare(body, metadata[1], metadata[2])
                        if is_series and not unchanged and season_response.needs_composition(metadata[1], metadata[2]) else None)
            stamp = time.time()
            with database() as db:
                if F1.fullmatch(path):
                    pinned = f1_archive.PINNED.fullmatch(path)
                    if pinned:
                        saved = db.execute('SELECT count FROM f1_archive WHERE year=? AND round=? AND kind=?',
                                           pinned.groups()).fetchone()
                        if saved and int(page['total']) < saved[0]:
                            raise ValueError('Published F1 classification shrank')
                    f1_archive.store(db, path, body, stamp, url, page=page)
                if unchanged:
                    db.execute('UPDATE cache SET fetched=?,accessed=? WHERE key=? AND body=?',(stamp,stamp,key,body))
                else:
                    db.execute('INSERT OR REPLACE INTO cache VALUES (?,?,?,?)', (key, body, stamp, stamp))
                if prepared is not None:
                    db.execute('INSERT INTO season_response VALUES (?,?,?)', (key, *prepared))
                if is_series:
                    verified_archive.track_live(db, f'series/{metadata[1]}/{metadata[2]}')
                elif F1.fullmatch(path) and f1_archive.PINNED.fullmatch(path):
                    verified_archive.track_live(db, 'history/f1/' + F1.fullmatch(path)[1])
                db.execute('DELETE FROM pending WHERE key=?', (key,))
                db.execute('DELETE FROM state WHERE key=?', ('invalid:' + key,))
                db.execute("DELETE FROM cache WHERE key IN (SELECT key FROM cache WHERE key NOT LIKE '/series/%' ORDER BY accessed DESC LIMIT -1 OFFSET ?)", (MAX_ENTRIES,))
            return body, stamp
        except HTTPError as error:
            if error.code in (404, 410):
                LOG.info('Unpublished upstream path %s: %s', key, error.code)
                with database() as db:
                    db.execute('INSERT OR REPLACE INTO state VALUES (?,?)', ('invalid:' + key, time.time() + TTL))
                raise Unavailable('Data not published') from error
            cooldown = 60
            if error.code == 429:
                hint = error.headers.get('Retry-After', '60')
                if hint.isdecimal():
                    cooldown = min(86400, max(60, int(hint)))
            LOG.warning('Upstream HTTP %s for %s', error.code, key)
            raise UpstreamFailure('Upstream unavailable') from error
        except (ValueError, KeyError, TypeError, IndexError) as error:
            junior = JUNIOR.fullmatch(path)
            retry_delay = 86400 if junior and int(junior[2]) < time.gmtime().tm_year else TTL
            with database() as db:
                db.execute('DELETE FROM state WHERE key LIKE ? AND value<=?', ('invalid:%', time.time()))
                db.execute('INSERT OR REPLACE INTO state VALUES (?,?)', ('invalid:' + key, time.time() + retry_delay))
            LOG.warning('Rejected data for %s: %s', key, error)
            raise Unavailable('Invalid data for this request') from error
        except Exception as error:
            cooldown = 30
            LOG.warning('Refresh failed for %s: %s: %s', key, type(error).__name__, error)
            raise UpstreamFailure('Upstream unavailable') from error
        finally:
            with database() as db:
                db.execute('INSERT OR REPLACE INTO state VALUES (?,?)', (cooldown_key, time.time() + cooldown))


def preserve_junior_aliases(body, previous, series, season):
    """Reconcile verified FIA/Wikipedia sessions while retaining published IDs and complete fields."""
    if not body or len(body) > MAX_HISTORY_BODY:
        return body
    candidate, stored = json.loads(body), json.loads(previous)
    identity = (series, season)
    if any((meeting.get('series'), meeting.get('label')) != identity for meeting in (candidate, stored)):
        return body
    fresh = candidate['events']
    fresh_index = {race['id']: index for index, race in enumerate(fresh)}
    if len(fresh_index) != len(fresh):
        return body  # Leave duplicate identifiers for validate_meeting to reject.
    stored_ids = {race['id'] for race in stored['events']}
    additions = [(index, race) for index, race in enumerate(fresh) if race['id'] not in stored_ids]
    matches = {}
    for old in stored['events']:
        if not old['classification']:
            continue
        if old['id'] in fresh_index:
            index = fresh_index[old['id']]
            race = fresh[index]
            if (old.get('source') == stored.get('article') and old.get('source', '').startswith('https://en.wikipedia.org/wiki/')
                    and race.get('source', '').startswith('https://www.fia.com/')
                    and race.get('status') == old.get('status') == 'completed'
                    and old['round'] == race['round'] and old.get('sessions') and race.get('sessions')
                    and old['sessions'][0]['id'] == race['sessions'][0]['id']
                    and 0.8 * len(old['classification']) <= len(race['classification']) < len(old['classification'])
                    and matching_score(results_signature(old), results_signature(race))):
                matches.setdefault(index, []).append(old)
            continue
        aliases = []
        for index, race in additions:
            if old['round'] != race['round'] or (':wiki:' in old['id']) == (':wiki:' in race['id']):
                continue
            wiki, fia = (old, race) if ':wiki:' in old['id'] else (race, old)
            if (len(race['classification']) >= 0.8 * len(old['classification'])
                    and wiki.get('sessions') and fia.get('sessions') and same_junior_session(wiki, fia)
                    and matching_score(results_signature(old), results_signature(race))):
                aliases.append(index)
        if len(aliases) == 1:
            matches.setdefault(aliases[0], []).append(old)

    changed = False
    for index, prior in matches.items():
        if len(prior) != 1:
            continue
        old, race = prior[0], fresh[index]
        if len(race['classification']) < len(old['classification']):
            # Keep the complete classification and its actual source as a unit.
            fresh[index] = old
            credit = ''
            if old.get('source') and old['source'] == stored.get('article'):
                candidate['article'] = stored['article']
                credit = 'data: Wikipedia (CC BY-SA 4.0)'
            elif old.get('source', '').startswith('https://www.fia.com/'):
                credit = 'data: FIA'
            if credit and credit not in candidate.get('attribution', ''):
                candidate['attribution'] = '; '.join(filter(None, [candidate.get('attribution'), credit]))
        else:
            race['id'] = old['id']
        changed = True
    return json.dumps(candidate, ensure_ascii=False, separators=(',', ':')).encode() if changed else body


def validate_meeting(body, series, season, current=None):
    if not body or len(body) > MAX_HISTORY_BODY:
        raise ValueError('Invalid meeting size')
    meeting = json.loads(body)
    if series == 'fe' and meeting.get('seasonNumber') != lookup('fe', season)['number']:
        raise ValueError('Formula E season number mismatch')
    events = meeting['events']
    if (meeting['series'] != series or meeting['label'] != season or not isinstance(events, list)
            or not isinstance(meeting['standings'], list) or not (events or meeting['standings'])):
        raise ValueError('Empty or mismatched season')
    rows = {event['id']: len(event['classification']) for event in events}
    if len(rows) != len(events):
        raise ValueError('Duplicate race identifier')
    if current:
        old = json.loads(current[0])
        if old['events'] and not events:
            raise ValueError('Season calendar missing')
        by_id = {event['id']: event for event in events}
        for event in old['events']:
            previous_count = len(event['classification'])
            candidate = by_id.get(event['id'])
            if candidate and len(candidate.get('qualifyingClassification', [])) < len(event.get('qualifyingClassification', [])):
                raise ValueError('Published qualifying classification shrank')
            if rows.get(event['id'], 0) < previous_count:
                if candidate:
                    if candidate.get('status') == 'cancelled' and candidate.get('source', '').startswith('https://en.wikipedia.org/wiki/'):
                        continue
                    raise ValueError('Published classification shrank')
                alternatives = [item for item in events if len(item['classification']) >= previous_count]
                signature = results_signature(event)
                if series in ('f2', 'f3') and ':wiki:' in event['id'] and any(
                        event['round'] == candidate['round'] and same_junior_session(event, candidate)
                        for candidate in alternatives):
                    continue
                threshold = 1 if ':wiki:' in event['id'] else max(16, len(signature) * 0.8)
                if any(matching_score(signature, results_signature(candidate)) >= threshold for candidate in alternatives):
                    continue
                raise ValueError('Published classification missing')
        tables = {(t['table'], t.get('className', '')): len(t['rows']) for t in meeting['standings']}
        for table in old['standings']:
            if tables.get((table['table'], table.get('className', '')), 0) < len(table['rows']):
                raise ValueError('Published standings missing or incomplete')


def read_season_response(db, key, series, season):
    cached = season_response.read(db, key, series, season)
    if cached and series in ('f2', 'f3'):
        return junior_calendar_view(cached[0], series, season, db), cached[1]
    return cached


def junior_calendar_view(body, series, season, db):
    rounds = junior_discovery.read(db, series, season)
    calendar = junior_discovery.attach(body, series, season, rounds)
    sheets = f2_race_results.read_sheets(db, ROOT, season, series, rounds)
    return f2_race_results.season_view(calendar, sheets, season, rounds, series)


def result_changes(scope, environ):
    match = result_updates.SCOPE.fullmatch(scope)
    if not match or environ.get('QUERY_STRING'):
        raise ValueError('Invalid results scope')
    kind, series, season = match.groups()
    if (kind == 'history') != (series == 'f1'):
        raise ValueError('Unsupported archive')
    length = int(environ.get('CONTENT_LENGTH') or 0)
    if not 1 <= length <= 65536:
        raise ValueError('Invalid map size')
    known = json.loads(environ['wsgi.input'].read(length))
    reviewed, withdrawn = {}, []
    replacements = set()
    if environ.get('HTTP_X_GRIDWALK_ARCHIVE') == 'confirmed' and verified_archive.historical(scope):
        with database() as db:
            reviewed, withdrawn = verified_archive.published(db,scope)
            if environ.get('HTTP_X_GRIDWALK_REVIEWED') == '1':
                replacements.update(reviewed)
                replacements.update(withdrawn)
            if kind == 'series' and series == 'f3':
                cached = season_response.read(db, f'/series/{series}/{season}', series, season)
                if cached:
                    candidates = series_junior.reviewed_race_events(cached[0])
                    for identity in withdrawn:
                        candidates.pop(identity, None)
                    candidates.update(reviewed)
                    reviewed = candidates
                    if environ.get('HTTP_X_GRIDWALK_RESULT_FORMAT') == '2':
                        withdrawn = set(withdrawn) | series_junior.replaced_aliases(reviewed)
            if not verified_archive.tracked(db, scope):
                return result_updates.encoded({'scope':scope,'changes':result_updates.changes(reviewed,known,withdrawn,replacements)})
    if kind == 'history':
        data = json.loads(history(f'/history/f1/{season}.json'))
    elif kind == 'practice':
        with database() as db:
            if series in ('f2', 'f3'):
                data = f2_race_results.read_sheets(db, ROOT, season, series)
            else:
                data = {key:json.loads(body) for key,body in db.execute(
                    'SELECT event,body FROM practice_results WHERE scope=? ORDER BY event',(scope,))}
    else:
        key, _, _, metadata = route(f'/series/{series}/{season}', '')
        if season_response.needs_composition(series, metadata[2]):
            with database() as db:
                cached = read_season_response(db, key, series, metadata[2])
        else:
            cached = read(key, touch=False)
        body = cached[0] if cached else published_calendar(series, metadata[2], key)
        if body is None and series in ('f2', 'f3'):
            body = add_calendar(None, series, metadata[2])
        if not cached and series in ('f2','f3'):
            with database() as db:
                body = junior_calendar_view(body,series,metadata[2],db)
        if body is None:
            raise FileNotFoundError(scope)
        data = json.loads(session_clocks.apply(body,series,season,ROOT))
    withdrawals = ROOT / 'result-withdrawals.json'
    removed = ()
    if environ.get('HTTP_X_GRIDWALK_RESULT_FORMAT') == '2' and withdrawals.is_file():
        removed = json.loads(withdrawals.read_bytes()).get(scope, [])
    values = result_updates.parts(kind,data)
    values.update(reviewed)
    if kind == 'series' and series == 'f3' and environ.get('HTTP_X_GRIDWALK_RESULT_FORMAT') == '2':
        removed = set(removed) | series_junior.replaced_aliases(values)
    delta = result_updates.changes(values, known, (set(removed) - reviewed.keys()) | set(withdrawn), replacements)
    return result_updates.encoded({'scope':scope,'changes':delta})


def application(environ, start_response):
    method = environ.get('REQUEST_METHOD', 'GET')
    path = environ.get('PATH_INFO', '')
    headers = [('Cache-Control', 'no-store'), ('X-Content-Type-Options', 'nosniff')]
    status = '200 OK'
    content_type = 'application/json'
    try:
        if path.startswith('/updates/') and method == 'POST':
            try:
                body = result_changes(path[len('/updates/'):], environ)
            except FileNotFoundError:
                status, body = '404 Not Found', b'{"error":"season_not_available"}'
        elif method not in ('GET', 'HEAD'):
            status, body = '405 Method Not Allowed', b'{"error":"method_not_allowed"}'
            headers.append(('Allow', 'GET, HEAD'))
        elif re.fullmatch(r'/rosters/f[23]/[0-9]{4}\.json', path):
            _, _, series, season = path.split('/')
            try:
                body = (ROOT / 'rosters' / (series + '-' + season)).read_bytes()
            except FileNotFoundError:
                status, body = '404 Not Found', b'{"error":"roster_not_available"}'
        elif path == '/healthz':
            with database() as db:
                count, latest = db.execute('SELECT COUNT(*),MAX(fetched) FROM cache').fetchone()
            body = json.dumps({'status': 'ok', 'cachedEntries': count, 'lastFetch': latest}).encode()
        elif JUNIOR.fullmatch(path) and path in final_tables() and not environ.get('QUERY_STRING'):
            body = final_tables()[path]
            headers.append(('X-GridWalk-Source', 'fia-final-document'))
        elif re.fullmatch(r'/series/f1/[0-9]{4}', path):
            year = path.rsplit('/', 1)[1]
            if environ.get('QUERY_STRING') or not allowed('F1', year):
                raise ValueError('Unsupported F1 season request')
            try:
                archive = json.loads(history(f'/history/f1/{year}.json'))
                body = json.dumps(f1_archive.series_meeting(archive), ensure_ascii=False, separators=(',', ':')).encode()
            except FileNotFoundError:
                status, body = '404 Not Found', b'{"error":"season_not_available"}'
        elif path.startswith('/history/'):
            if environ.get('QUERY_STRING'):
                raise ValueError('Unsupported history query')
            try:
                body = history(path)
            except FileNotFoundError:
                status, body = '404 Not Found', b'{"error":"season_not_available"}'
        else:
            key, _, content_type, metadata = route(path, environ.get('QUERY_STRING', ''))
            junior_calendar = bool(metadata and metadata[0] == 'series' and metadata[1] in ('f2', 'f3'))
            if metadata and metadata[0] == 'series' and season_response.needs_composition(metadata[1], metadata[2]):
                with database() as db:
                    cached = read_season_response(db, key, metadata[1], metadata[2])
            else:
                cached = read(key)
            if f1_archive.PINNED.fullmatch(path):
                with database() as db:
                    stored = f1_archive.page(db, path, key.partition('?')[2])
                if stored and (not cached or stored[1] >= cached[1] or
                               int(json.loads(stored[0])['MRData']['total']) > int(json.loads(cached[0])['MRData']['total'])):
                    cached = stored
            if cached is None:
                calendar = published_calendar(metadata[1], metadata[2], key) if SERIES.fullmatch(path) else None
                if calendar is None:
                    with database() as db:
                        db.execute('INSERT OR IGNORE INTO pending VALUES (?,?)', (key, time.time()))
                        db.execute('DELETE FROM pending WHERE key IN (SELECT key FROM pending ORDER BY requested DESC LIMIT -1 OFFSET 128)')
                if SERIES.fullmatch(path):
                    body = calendar
                    if body is not None:
                        headers.append(('X-GridWalk-Source', 'published-calendar'))
                        headers.append(('X-GridWalk-Fetched-At', str(int(Path(__file__).with_name('published-calendars.json').stat().st_mtime))))
                    elif junior_calendar:
                        body = add_calendar(None, metadata[1], metadata[2])
                    if junior_calendar:
                        with database() as db:
                            body = junior_calendar_view(body, metadata[1], metadata[2],db)
                    if body is None:
                        raise Unavailable('Season queued for collection')
                else:
                    cached = refresh(path, environ.get('QUERY_STRING', ''))
            if cached is not None:
                body, stamp = cached
                now = time.time()
                age = max(0, int(now - stamp))
                ttl = collection_policy(path, metadata, now, cached).ttl
                headers.extend([('X-GridWalk-Fetched-At', str(int(stamp))),
                                ('X-GridWalk-Cache', 'stale' if age >= ttl else 'fresh'),
                                ('X-GridWalk-Age', str(age)), ('X-GridWalk-TTL', str(ttl))])
    except ValueError:
        status, body = '400 Bad Request', b'{"error":"unsupported_request"}'
    except Unavailable:
        status, body = '503 Service Unavailable', b'{"error":"temporarily_unavailable"}'
        headers.append(('Retry-After', '5'))
    except Exception:
        LOG.exception('Cache service failure')
        status, body = '503 Service Unavailable', b'{"error":"temporarily_unavailable"}'
    if status == '200 OK' and SERIES.fullmatch(path) and body:
        body = session_clocks.apply(body,metadata[1],metadata[2],ROOT)
    if status != '200 OK':
        content_type = 'application/json'
    headers.extend([('Content-Type', content_type + '; charset=utf-8'), ('Content-Length', str(len(body)))])
    start_response(status, headers)
    return [] if method == 'HEAD' else [body]


def warm():
    session_clocks.refresh(ROOT)
    year = time.gmtime().tm_year
    with database() as db:
        db.executemany('DELETE FROM pending WHERE key=?', ((key,) for key in final_tables()))
        keys = [row[0] for row in db.execute("""SELECT p.key FROM pending p LEFT JOIN state s ON s.key='invalid:' || p.key
            WHERE p.key NOT LIKE '/series/%' AND COALESCE(s.value,0)<=? ORDER BY p.requested LIMIT 32""", (time.time(),))]
    for season in (year, year - 1):
        for kind, limit in [('races', 100), ('driverstandings', 1), ('constructorstandings', 1)]:
            keys.append(f'/ergast/f1/{season}/{kind}.json?limit={limit}&offset=0')
    for series in ('f2', 'f3'):
        if allowed(series, year):
            for kind in ('drivers', 'teams'):
                keys.append(f'/junior/{series}/{year}/{kind}')
    with database() as db:
        keys.extend(row[0] for row in db.execute("SELECT key FROM cache WHERE key NOT LIKE '/series/%' ORDER BY fetched ASC"))
    failed_hosts = set()
    for key in dict.fromkeys(keys):
        if key in final_tables():
            continue
        path, _, query = key.partition('?')
        _, url, _, _ = route(path, query)
        host = urlsplit(url).hostname
        if host in failed_hosts:
            continue
        try:
            with database() as db:
                db.execute('UPDATE pending SET requested=? WHERE key=?', (time.time(), key))
            with database() as db:
                until = db.execute('SELECT value FROM state WHERE key=?', ('next_fetch:' + host,)).fetchone()
            delay = max(0, until[0] - time.time()) if until else 0
            if delay > 60:
                continue
            time.sleep(delay)
            body, _ = refresh(path, query, background=True)
            if path.count('/') == 4 and 'standings' in path and query == 'limit=1&offset=0':
                lists = json.loads(body)['MRData']['StandingsTable']['StandingsLists']
                if lists:
                    parts = path.split('/')
                    pinned = f'/ergast/f1/{parts[3]}/{lists[0]["round"]}/{parts[-1]}'
                    time.sleep(1.2)
                    refresh(pinned, 'limit=100&offset=0', background=True)
        except UpstreamFailure:
            failed_hosts.add(host)
            LOG.warning('Deferring %s until the next refresh cycle', host)
        except Unavailable:
            LOG.warning('Warm deferred: %s', key)
        time.sleep(1.2)


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO)
    warm()
