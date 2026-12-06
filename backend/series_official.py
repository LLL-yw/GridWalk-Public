"""Official public results for a permanently free app.

The owner accepted the takedown risk on 2026-11-19. These calls use only the
unauthenticated JSON and CSV that the official sites themselves load. There is
no login, no token, and no private endpoint. Set GRIDWALK_OFFICIAL_SOURCES to
a comma list (fe,indycar,wec) or to "none" to fall back to Wikidata immediately.
"""
import csv
import gzip
import io
import json
import os
import re
import time
import subprocess
from concurrent.futures import ThreadPoolExecutor
from datetime import date as calendar_date
from functools import lru_cache
from pathlib import Path
from series_wikipedia import lookup
from fe_sessions import apply_scores, championship_scores, fe_driver_key, manufacturer_championship, parse_merged_qualifying, pdf_duels, pdf_superpole
from urllib.parse import quote, urlencode, urlsplit
from urllib.error import HTTPError
from urllib.request import Request, urlopen

USER_AGENT = 'GridWalk/0.1 (https://github.com/LLL-yw/HarF1; free app; results cache)'
INDYCAR_SERIES_ID = 'b856a4f1-e85c-4fac-8c36-fd58d962227a'
# Public resolvers return SERVFAIL: formula-e.pulselive.com is delegated to nameservers that REFUSE queries.
# The call stays so a network that still has the name can use it; fetch() falls back to Wikidata and Wikipedia.
FE_ORIGIN = 'https://api.formula-e.pulselive.com/formula-e/v1'
WEC_SETTINGS = 'https://5ucg0oksmg.execute-api.us-west-2.amazonaws.com/dev/v2/settings'
WEC_FILES = 'https://files.alkamelcloud.com'
FE_TIMING = 'https://d112sbqg9gqc2x.cloudfront.net/'
_LAST = {}


def official_enabled(series):
    raw = os.environ.get('GRIDWALK_OFFICIAL_SOURCES', 'fe,indycar,wec').strip().lower()
    if raw in ('', '0', 'off', 'none', 'wikidata'):
        return False
    return series in {part.strip() for part in raw.split(',') if part.strip()}


def polite_get(url, timeout=12, opener=None, data=None, accept='application/json'):
    host = urlsplit(url).hostname or url
    wait = 0.4 - (time.time() - _LAST.get(host, 0))
    if wait > 0:
        time.sleep(wait)
    headers = {'User-Agent': USER_AGENT, 'Accept': accept}
    body = None
    if data is not None:
        body = json.dumps(data).encode('utf-8')
        headers['Content-Type'] = 'application/json'
    request = Request(url, data=body, headers=headers)
    open_url = opener or urlopen
    with open_url(request, timeout=timeout) as response:
        limit = 8_000_000
        payload = response.read(limit + 1)
        if len(payload) > limit:
            raise ValueError('Oversized official file')
        if payload.startswith(b'\x1f\x8b'):
            with gzip.GzipFile(fileobj=io.BytesIO(payload)) as stream:
                payload = stream.read(limit + 1)
            if len(payload) > limit:
                raise ValueError('Oversized official file')
    _LAST[host] = time.time()
    return payload


def _num(value):
    if value is None or value == '':
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    if number != number:
        return None
    return int(number) if number.is_integer() else number


def _text(value):
    return value.strip() if isinstance(value, str) else ''


def _end_year(year):
    return int(str(year).split('-')[-1])


def meeting(series, year, events, standings, source, attribution, coverage, gap=''):
    return {
        'series': series,
        'season': _end_year(year),
        'label': str(year),
        'source': source,
        'license': 'official-public-results-free-app',
        'attribution': attribution,
        'coverage': coverage,
        'gap': gap,
        'events': events,
        'standings': standings,
    }


def indycar_races(event):
    stages = {item['SessionName'].strip().lower(): item for item in event.get('Sessions') or []
              if _text(item.get('SessionName'))}
    if 'race' in stages:
        return [('', '正赛', stages['race'])]
    if 'all star race' not in stages:
        return []
    return [(suffix, label, stages[name]) for name, suffix, label in (
        ('heat race 1', ':heat-1', '预赛 1'),
        ('heat race 2', ':heat-2', '预赛 2'),
        ('all star race', '', '决赛'),
    ) if name in stages]


def indycar_meeting(dropdown, sessions, points, year, now=None, engine_board=None):
    from indy_manufacturers import apply_checked_events, apply_eligibility, live_table
    stamp = time.time() if now is None else now
    today = time.strftime('%Y-%m-%d', time.gmtime(stamp))
    season = next((item for item in dropdown if str(item.get('Year')) == str(year)), None)
    if season is None:
        raise ValueError('IndyCar season missing')
    events = []
    for index, event in enumerate(season.get('Events') or [], start=1):
        races = indycar_races(event)
        for suffix, label, race in races or [('', '正赛', {})]:
            detail = sessions.get(str(race.get('EventsSessionID'))) or {}
            events.append(indycar_event(event, detail, year, index, today, suffix, label))
    standings = indycar_standings(points, year)
    checked = indycar_checked_points()
    snapshots = checked['manufacturerAwards'].get(str(year))
    ordered = apply_checked_events(events, season, points, snapshots)
    for event in events:
        apply_eligibility(event, checked.get('engineEligibility', {}).get(event['id']))
    engine = live_table(engine_board, ordered)
    if engine:
        standings = [s for s in standings if s['table'] != 'manufacturers'] + [engine]
    elif ordered and snapshots and len(snapshots['rows'][0].get('awards', [])) == len(ordered) and all(
            e['status'] == 'completed' for e in ordered):
        next(s for s in standings if s['table'] == 'manufacturers')['throughEventId'] = ordered[-1]['id']
    elif snapshots and snapshots.get('eventIds'):
        standings = [s for s in standings if s['table'] != 'manufacturers']
    return meeting('indycar', year, events, standings,
                   'https://www.indycar.com/api/results/', 'data: INDYCAR',
                   'race-classification-and-driver-standings',
                   '正赛结果含发车位。引擎厂商按具备资格的赛车计分。')


@lru_cache(maxsize=1)
def indycar_checked_points():
    return json.loads(Path(__file__).with_name('indycar_checked_points.json').read_bytes())


def indycar_standings(points, year):
    year = str(year)
    checked = indycar_checked_points()
    drivers = []
    for row in (points or {}).get('DriverList') or []:
        total = next((item.get('Points') for item in row.get('Points') or [] if item.get('Track') == 'Total'), None)
        drivers.append({
            'position': _num(row.get('OverallPosition')) or 0,
            'name': _text(row.get('DriverName')),
            'team': '',
            'points': _num(total),
            'detail': f"胜 {_num(row.get('TotalWins')) or 0}",
        })
    if year in ('1996', '1997'):
        # The upstream splits by calendar year; the second IRL championship began in August 1996.
        drivers = [{k: row[k] for k in ('position', 'name', 'points')} for row in checked[year]]
    elif drivers:
        extra = checked['singleEntries'].get(year)
        if extra and not any(r['name'] == extra['name'] for r in drivers):
            drivers.append({k: extra[k] for k in ('position', 'name', 'points')})
        # Some older matrices append the champion after the unranked rows.
        drivers.sort(key=lambda r: (-(r['points'] or 0), r['position'] or 999))
        for i, row in enumerate(drivers, 1):
            if not row['position']:
                row['position'] = i
    standings = [{'table': 'drivers', 'className': '', 'rows': drivers}] if drivers else []
    if year in ('1996', '1997'):
        standings[0]['source'] = checked['sources'][2 if year == '1996' else 3]
    engine = checked['manufacturerAwards'].get(year)
    if engine:
        standings.append({'table': 'manufacturers', 'className': '', 'source': engine['source'],
                          'rows': [dict(name=r['name'], position=i, points=r['points'])
                                   for i, r in enumerate(engine['rows'], 1)]})
    return standings


def indycar_event(event, detail, year, index, today, suffix, label):
    records = detail.get('records') or []
    date = _us_date(detail.get('SessionDate'))
    final_report = any(r.get('IsActive') and r.get('DocumentType') == 'Event Summary'
                       for r in detail.get('SessionReports') or [])
    age = (calendar_date.fromisoformat(today) - calendar_date.fromisoformat(date)).days if date else -1
    status = 'completed' if records and (age > 1 or (age >= 0 and (final_report or detail.get('resultsOfficial') is True))) else 'scheduled'
    if _text(detail.get('SessionType')).upper() == 'C':
        status = 'cancelled'
    rows = []
    for record in records:
        if record.get('IsDeleted'):
            continue
        rows.append({
            'position': _num(record.get('PositionFinish')) or len(rows) + 1,
            **({} if _num(record.get('PositionFinish')) else {'positionText': '—'}),
            'number': _text(record.get('CarNumber')),
            'drivers': [name for name in [_text(record.get('DriverName'))] if name],
            'team': _text(record.get('TeamName')),
            'className': {'O': '椭圆赛', 'R': '公路赛', 'S': '街道赛'}.get(_text(detail.get('TrackType')).upper(), ''),
            'laps': _num(record.get('LapsComplete')),
            'gap': _text(record.get('Gap')) or _text(record.get('Difference')) or _text(record.get('ElapsedTime')),
            'points': _num(record.get('PointsEarned')) if label == '正赛' else None,
            'grid': _text(str(record.get('PositionStart') or '')),
            'result': _text(record.get('Status')) or 'finished',
        })
    name = _text(event.get('EventName'))
    return {
        'id': f"indycar:{year}:{event.get('EventID') or index}{suffix}",
        'name': f'{name} · {label}（非积分）' if label != '正赛' else name,
        'circuit': name,
        'round': index,
        'date': date,
        'status': status,
        **({'classificationStatus':'final'} if rows and (final_report or detail.get('resultsOfficial') is True) else {}),
        'sessions': [{'id': suffix.lstrip(':') or 'race', 'label': label, 'status': status}],
        'classification': rows,
    }


def _us_date(value):
    text = _text(value)
    parts = text.split('/')
    if len(parts) != 3 or not all(part.isdigit() for part in parts):
        return ''
    month, day, year = (int(part) for part in parts)
    try:
        return calendar_date(year, month, day).isoformat()
    except ValueError:
        return ''


def parse_wec_csv(text):
    sample = text.lstrip('\ufeff')
    reader = csv.DictReader(io.StringIO(sample, newline=''), delimiter=';')
    rows = []
    for raw in reader:
        drivers = []
        for index in range(1, 7):
            first = _text(raw.get(f'DRIVER{index}_FIRSTNAME'))
            last = _text(raw.get(f'DRIVER{index}_SECONDNAME'))
            name = _text(raw.get(f'DRIVER_{index}')) or ' '.join(filter(None, (first, last)))
            if name:
                drivers.append(name)
        single = ' '.join(filter(None, (_text(raw.get('DRIVER_FIRSTNAME')), _text(raw.get('DRIVER_SECONDNAME')))))
        if not drivers and single:
            drivers.append(single)
        if not drivers and not _text(raw.get('TEAM')):
            continue
        rows.append({
            'position': _num(raw.get('POSITION')) or len(rows) + 1,
            **({} if _num(raw.get('POSITION')) else {'positionText': _text(raw.get('POSITION')) or '—'}),
            'number': _text(raw.get('NUMBER')),
            'drivers': drivers,
            'team': _text(raw.get('TEAM')),
            'className': _text(raw.get('CLASS')),
            'laps': _num(raw.get('LAPS')),
            'gap': _text(raw.get('GAP_FIRST')) or _text(raw.get('TOTAL_TIME')),
            'points': None,
            'grid': '',
            'result': _text(raw.get('STATUS')) or 'classified',
        })
    return rows


def decode_timing_csv(content):
    try:
        return content.decode('utf-8-sig')
    except UnicodeDecodeError:
        return content.decode('cp1252', errors='replace')


def wec_files(manifest):
    grouped = {}
    def walk(node):
        if isinstance(node, dict):
            url = str(node.get('url') or '')
            name = url.rsplit('/', 1)[-1]
            is_wec = re.search(r'/(?:\d+_)?FIA WEC(?:[ /])', url, re.I)
            is_le_mans = re.search(r'/\d+_LE MANS/\d+_24 Heures du Mans/\d{12}_Race/', url, re.I)
            if (is_wec or is_le_mans) and re.match(
                    r'\d+_(?:Final[ _])?Classification_Race.*\.csv$', name, re.I):
                parts = url.split('/')
                event_parts = []
                for part in parts:
                    if len(part) >= 12 and part[:12].isdigit():
                        break
                    event_parts.append(part)
                event = '/'.join(event_parts)
                marker = re.search(r'Hour[ _]+(\d+)', url, re.I)
                hour = int(marker[1]) if marker else 1000
                current = grouped.get(event)
                if current is None or hour >= current[0]:
                    grouped[event] = (hour, url, name)
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)
    walk(manifest)
    return [item[1] for item in grouped.values()]


def wec_meeting(files, csv_text, year, now=None):
    events = []
    for index, url in enumerate(sorted(files), start=1):
        rows = parse_wec_csv(csv_text[url])
        slug = url.split('/')[3] if len(url.split('/')) > 3 else str(index)
        events.append({
            'id': f'wec:{year}:{slug}',
            'name': slug.split('_', 1)[-1].title(),
            'circuit': slug.split('_', 1)[-1].title(),
            'round': index,
            'date': timing_date(url),
            'status': 'completed' if rows else 'scheduled',
            **({'classificationStatus':'final'} if rows and 'provisional' not in url.lower() and
                ('hour' not in url.lower() or 'final' in url.lower()) else {}),
            'sessions': [{'id': 'race', 'label': '正赛', 'status': 'completed' if rows else 'scheduled'}],
            'classification': rows,
        })
    return meeting('wec', year, events, [],
                   'https://files.alkamelcloud.com/wec/manifests/results.json',
                   'data: FIA WEC (Al Kamel)',
                   'latest-published-race-classification',
                   '分站显示计时方最新公布的正赛分类。进行中的耐力赛可能只有分小时成绩。')


def fe_meeting(championships, races, driver_rows, team_rows, year):
    events = []
    for index, race in enumerate(races, start=1):
        results = race.get('results') or race.get('raceResults') or []
        rows = []
        for result in results:
            drivers = result.get('drivers') or [result.get('driverName') or result.get('name') or '']
            drivers = [item for item in drivers if item]
            rows.append({
                'position': _num(result.get('position') or result.get('finishPosition')) or len(rows) + 1,
                **({} if _num(result.get('position') or result.get('finishPosition')) else {'positionText': '—'}),
                'number': _text(str(result.get('carNumber') or result.get('number') or '')),
                'drivers': drivers,
                'team': _text(result.get('teamName') or result.get('team') or ''),
                'className': '',
                'laps': _num(result.get('laps')),
                'gap': _text(result.get('gap') or result.get('time') or ''),
                'points': _num(result.get('points')),
                'grid': _text(str(result.get('grid') or '')),
                'result': _text(result.get('status') or result.get('result') or 'finished'),
            })
        status = _text(race.get('status')).lower()
        if 'cancel' in status:
            event_status = 'cancelled'
        elif status in ('completed', 'complete', 'finished', 'provisional', 'final') or (rows and not status):
            event_status = 'completed'
        else:
            event_status = 'scheduled'
        events.append({
            'id': f"fe:{year}:{race.get('id') or index}",
            'name': _text(race.get('name') or race.get('raceName')),
            'circuit': _text(race.get('circuitName') or race.get('circuit') or ''),
            'round': _num(race.get('sequence') or race.get('round')) or index,
            'date': _text(race.get('date') or race.get('startDate'))[:10],
            **({'scheduledLaps': int(race['scheduledLaps'])} if str(race.get('scheduledLaps')).isdigit() else {}),
            'status': event_status,
            **({'classificationStatus':status} if rows and status in ('provisional','final') else {}),
            'sessions': [{'id': 'race', 'label': '正赛', 'status': event_status}],
            'classification': rows,
        })
    standings = []
    if driver_rows:
        standings.append({'table': 'drivers', 'className': '', 'rows': [_standing(row, 'driver') for row in driver_rows]})
    if team_rows:
        standings.append({'table': 'teams', 'className': '', 'rows': [_standing(row, 'team') for row in team_rows]})
    gap = '' if any(event['classification'] for event in events) else '公开的 Pulselive 接口给出赛历和积分榜。单场完赛名次只在该场详情带 results 时填入。'
    return meeting('fe', year, events, standings, FE_ORIGIN, 'data: Formula E',
                   'calendar-standings-and-results-when-published', gap)


def _standing(row, kind):
    if kind == 'driver':
        name = _text(row.get('driverName')) or f"{_text(row.get('driverFirstName'))} {_text(row.get('driverLastName'))}".strip()
        points = row.get('driverPoints', row.get('points'))
        position = row.get('driverPosition', row.get('position'))
        team = row.get('teamName') or ''
    else:
        name = _text(row.get('teamName') or row.get('name'))
        points = row.get('teamPoints', row.get('points'))
        position = row.get('teamPosition', row.get('position'))
        team = ''
    return {'position': _num(position) or 0, 'name': name, 'team': team, 'points': _num(points), 'detail': ''}


def fetch_indycar(year, opener=None):
    dropdown = json.loads(polite_get(
        f'https://www.indycar.com/api/results/SeasonDropDown?id={INDYCAR_SERIES_ID}', opener=opener))
    season = next(item for item in dropdown if str(item.get('Year')) == str(year))
    sessions = {}
    for event in season.get('Events') or []:
        for _, _, race in indycar_races(event):
            session_id = str(race.get('EventsSessionID'))
            sessions[session_id] = json.loads(polite_get(
                f'https://www.indycar.com/api/results/EventsSessionDetails?id={session_id}', opener=opener))
    today = calendar_date.fromisoformat(time.strftime('%Y-%m-%d', time.gmtime()))
    recent = {sid for sid, detail in sessions.items() if detail.get('records') and _us_date(detail.get('SessionDate'))
              and 0 <= (today - calendar_date.fromisoformat(_us_date(detail['SessionDate']))).days <= 1}
    if recent:
        from watch_indycar import ACTIVITY, nearby
        try:
            active = nearby(json.loads(polite_get(ACTIVITY, opener=opener)), time.time())
            for sid in recent.intersection(active):
                sessions[sid]['resultsOfficial'] = active[sid][1]
        except (OSError, ValueError, TypeError, KeyError):
            pass
    try:
        points = json.loads(polite_get(
            'https://www.indycar.com/api/results/YearPointSummary?' + urlencode({'year': year, 'id': INDYCAR_SERIES_ID}),
            opener=opener))
    except (OSError, ValueError):
        if not any(s.get('records') for s in sessions.values()):
            raise
        points = {}
    engine_board = None
    if int(year) == today.year:
        from indy_manufacturers import BOARD, read_board
        try:
            engine_board = read_board(polite_get(BOARD, opener=opener, timeout=5, accept='text/html')
                                      .decode('utf-8', 'replace'), year)
        except (OSError, ValueError):
            pass
    result = indycar_meeting(dropdown, sessions, points, year, engine_board=engine_board)
    # A current engine-eligible finishing order can precede the updated season
    # total. The season article identifies both eligible places per manufacturer.
    if recent and int(year) == 2026:
        from indy_manufacturers import ordered_events, apply_engine_places
        ordered = ordered_events(season, points, result['events'])
        if any(e['status'] == 'completed' and not e.get('indyEnginePlaces') for e in ordered):
            article = f'https://en.wikipedia.org/wiki/{year}_IndyCar_Series'
            try:
                html = polite_get(article, opener=opener, timeout=4, accept='text/html').decode('utf-8', 'replace')
                apply_engine_places(html, points, ordered, article + '#Engine_manufacturer_standings')
            except (OSError, ValueError):
                pass
    if any('wikipedia.org' in e.get('manufacturerPointsSource', '') for e in result['events']):
        result.update(article=f'https://en.wikipedia.org/wiki/{year}_IndyCar_Series',
                      attribution='data: INDYCAR; engine classification: Wikipedia (CC BY-SA 4.0)')
    return result


def fetch_wec(year, opener=None):
    from wec_manufacturers import attach_recent_pole
    from wec_place_evidence import enrich_latest
    settings = json.loads(polite_get(WEC_SETTINGS, opener=opener, data={'url': 'fiawec.alkamelcloud.com'}))
    index = json.loads(polite_get(settings['galleriesUrl'], opener=opener))
    season = next(item for item in index.get('seasons') or [] if str(item.get('name')) == str(year))
    manifest_url = season['manifestUrl']
    if not manifest_url.startswith('http'):
        manifest_url = WEC_FILES + '/' + manifest_url
    manifest = json.loads(polite_get(manifest_url, opener=opener))
    paths = wec_files(manifest)
    csv_text = {}
    for path in paths:
        url = WEC_FILES + '/' + quote(path, safe='/%')
        csv_text[path] = polite_get(url, opener=opener, accept='text/csv').decode('utf-8', 'replace')
    result = wec_meeting(paths, csv_text, year)
    def read(url, accept):
        return polite_get(url, opener=opener, timeout=5, accept=accept)
    with ThreadPoolExecutor(max_workers=1) as pool:
        pole = pool.submit(attach_recent_pole, result['events'], manifest, year, read)
        enrich_latest(result['events'], paths, manifest, year, read)
        pole.result()
    return result


def timing_date(path):
    stamp = re.search(r'/(\d{4})(\d{2})(\d{2})\d{4}_', path)
    return '-'.join(stamp.groups()) if stamp else ''


def attach_fe_race_points(events, text):
    rounds = championship_scores(text)
    return sum(apply_scores(event, rounds.get(event['round'], {})) for event in events)


def fe_grid_laps(content):
    if not content.startswith(b'%PDF-') or len(content) > 4_000_000:
        return None
    process = subprocess.run(['pdftotext', '-f', '1', '-l', '1', '-layout', '-', '-'],
                             input=content, capture_output=True, timeout=3)
    header = process.stdout[:2500].decode('utf-8', 'replace')
    match = re.search(r'\bRace(?:\s+\d+)?\s*\(\s*(\d{1,3})\s+laps?\b', header, re.I)
    if process.returncode == 0 and match and re.search(r'final\s+starting\s+grid', header, re.I):
        return int(match[1]) or None
    return None


def add_recent_fe_distances(events, grid_urls, opener=None, today=None):
    today = today or calendar_date.fromisoformat(time.strftime('%Y-%m-%d', time.gmtime()))
    completed = sorted((event for event in events if event.get('status') == 'completed'),
                       key=lambda event: event.get('date') or '', reverse=True)
    for event in completed[:2]:
        try:
            age = (today - calendar_date.fromisoformat(event['date'])).days
        except (ValueError, TypeError, KeyError):
            continue
        url = grid_urls.get(event['round'])
        if not url or age < 0 or age > 3 or event.get('scheduledLaps'):
            continue
        if not any(r.get('points') is None and r.get('roundPoints') is None and 1 <= r['position'] <= 10
                   for r in event['classification']):
            continue
        try:
            distance = fe_grid_laps(polite_get(url, timeout=4, opener=opener, accept='application/pdf'))
        except (OSError, ValueError, subprocess.TimeoutExpired):
            continue
        if distance:
            event.update(scheduledLaps=distance, gridSource=url)


def fe_merged_qualifying(sessions, race, children, opener):
    day = timing_date(race['id'])
    same_day = [s for s in sessions if s.get('extention') == 'catalog' and day and timing_date(s['id']) == day]
    merged = [s for s in same_day if re.fullmatch(r'merge qualifying|qualifying\s*-\s*super\s*pole', s['title'], re.I)]
    if len(merged) > 1:
        return [], None
    printed = [s for s in same_day if re.fullmatch(r'qualifying(?: session| [1-3])?|super\s*pole',s['title'],re.I)]
    for session in merged + printed:
        try:
            files = [f for f in children(session['id']) if 'classification' in f['title'].lower() and
                     (f.get('extention','').lower()=='pdf' or session in merged and f.get('extention','').lower()=='csv')]
        except (OSError,ValueError):
            continue
        for file in sorted(files,key=lambda f:('provisional' in f['title'].lower(),
                           'amended' not in f['title'].lower(),f['extention'].lower()!='csv'))[:2]:
            url = FE_TIMING + quote(file['id'])
            try:
                if file['extention'].lower()=='csv':
                    rows = parse_merged_qualifying(decode_timing_csv(polite_get(url, opener=opener, accept='text/csv')))
                else:
                    rows = pdf_superpole(polite_get(url,opener=opener,accept='application/pdf'))
            except (OSError,ValueError,subprocess.TimeoutExpired):
                continue
            if rows:
                return rows, url
    return [], None


def fetch_fe_timing(year, opener=None):
    root = 'formula-e/files/results'
    def children(path):
        try:
            raw = polite_get(FE_TIMING + quote(path) + '/index.json', opener=opener)
        except HTTPError as error:
            if error.code == 404:
                return []
            raise
        return [item for item in json.loads(raw)['items'] if not item.get('passwordProtected')
                and item['id'].startswith(path + '/') and '..' not in item['id'].split('/')]

    expected = lookup('fe', year)
    if expected is None:
        raise ValueError('Unknown Formula E season')
    year = expected['label']
    directories = children(root)
    season = next((item for item in directories
                   if re.match(rf'^Season\s+0*{expected["number"]}\b', item['title'], re.I)), None)
    if season is None:
        start, end = year.split('-')
        # The Season 13 directory is published as "Season 2027 - 2026-27".
        season = next(item for item in directories if item['title'] == f'Season {end} - {start}-{end[-2:]}')
    events = []
    championship_paths = {}
    manufacturer_table = None
    grid_urls = {}
    has_unnumbered_rounds = False
    for item in sorted(children(season['id']), key=lambda folder: folder['id']):
        match = re.match(r'R(\d+)\s+(.+)', item['title'])
        if item.get('extention') != 'catalog' or (match and not int(match[1])) or re.search(
                r'\b(?:test(?:s|ing)?|donington|pre.season)\b', item['title'], re.I):
            continue
        has_unnumbered_rounds = has_unnumbered_rounds or match is None
        number, name = (int(match[1]), match[2]) if match else (len(events) + 1, item['title'])
        rows = []
        race = None
        qualifying = []
        qualifying_source = None
        for group in children(item['id']):
            if group.get('extention') != 'catalog' or not re.search(r'formula e|^round\s+\d+', group['title'], re.I):
                continue
            sessions = children(group['id'])
            duels = next((session for session in sessions if session['title'].casefold() == 'duels merge'), None)
            if duels:
                try:
                    files = [f for f in children(duels['id']) if f.get('extention', '').lower() == 'pdf'
                             and 'classification' in f['title'].casefold()]
                    for file in sorted(files, key=lambda f: 'amended' not in f['title'].casefold()):
                        url = FE_TIMING + quote(file['id'])
                        qualifying = pdf_duels(polite_get(url, opener=opener, accept='application/pdf'))
                        if qualifying:
                            qualifying_source = url
                            break
                except (OSError, ValueError, subprocess.TimeoutExpired):
                    pass
            championship = next((entry for entry in sessions if entry.get('extention') == 'catalog'
                                 and entry['title'].casefold() == 'final championships'), None)
            if championship:
                championship_paths[number] = championship['id']
            for session in sessions:
                if session.get('extention') != 'catalog' or not re.fullmatch(r'race(?:\s+\d+)?', session['title'], re.I):
                    continue
                race = session
                files = children(race['id'])
                grids = [f for f in files if f.get('extention', '').lower() == 'pdf'
                         and re.search(r'\bgrid[_ ]race(?:[ _]\d+)?(?:[ _-]+amended)?$', f['title'], re.I)]
                if grids:
                    grid = sorted(grids, key=lambda f: 'amended' not in f['title'].lower())[0]
                    grid_urls[number] = FE_TIMING + quote(grid['id'])
                tables = [file for file in files if file.get('extention', '').lower() == 'csv'
                          and re.search(r'\bclassification(?:[_ ]race(?:[ _]\d+)?)?(?:[ _-]+(?:provisional|amended|final))*$',
                                        file['title'], re.I)]
                tables.sort(key=lambda file: ('provisional' in file['title'].lower(), 'amended' not in file['title'].lower(),
                                              'final' not in file['title'].lower()))
                for table in tables:
                    try:
                        data = polite_get(FE_TIMING + quote(table['id']), opener=opener, accept='text/csv')
                    except HTTPError as error:
                        if error.code == 404:
                            continue
                        raise
                    rows = parse_wec_csv(decode_timing_csv(data))
                    if rows:
                        break
                if rows:
                    break
            if rows:
                if not qualifying:
                    qualifying, qualifying_source = fe_merged_qualifying(sessions, race, children, opener)
                break
        status = 'completed' if rows else 'scheduled'
        events.append({'id': f'fe:{year}:{number}', 'round': number, 'name': name, 'circuit': '',
                       'date': timing_date(race['id']) if race else '', 'status': status,
                       **({'classificationStatus':'provisional' if 'provisional' in table['title'].lower() else 'final'} if rows else {}),
                       'sessions': [{'id': 'race', 'label': '正赛', 'status': status}], 'classification': rows})
        if qualifying:
            events[-1].update(qualifyingClassification=qualifying, qualifyingSource=qualifying_source)
    if not events:
        raise ValueError('No Formula E rounds published')
    gap = '分站成绩来自 FIA 计时文件。'
    completed_rounds = sorted((e['round'] for e in events if e['status'] == 'completed'
                               and e['round'] in championship_paths), reverse=True)
    if completed_rounds and not has_unnumbered_rounds:
        latest = completed_rounds[0]
        championship_files = []
        try:
            championship_files = children(championship_paths[latest])
            points = next((entry for entry in championship_files if entry.get('extention', '').lower() == 'csv'
                           and entry['title'].lstrip('_').strip().casefold() == 'drivers championship'), None)
            if points:
                source = polite_get(FE_TIMING + quote(points['id']), opener=opener, accept='text/csv')
                if attach_fe_race_points(events, decode_timing_csv(source)):
                    for event in events:
                        if any('roundPoints' in row for row in event['classification']):
                            event['pointsSource'] = FE_TIMING + quote(points['id'])
        except (OSError, ValueError, csv.Error):
            pass
        # A race classification can precede the new championship CSV. In that interval,
        # retain the most recent published manufacturer total as a dated calculation baseline.
        for number in completed_rounds if expected['number'] >= 11 else []:
            try:
                files = championship_files if number == latest else children(championship_paths[number])
                makers = next((f for f in files if f.get('extention', '').lower() == 'csv'
                               and f['title'].lstrip('_').strip().casefold() == 'manufacturers championship'), None)
                if not makers:
                    continue
                url = FE_TIMING + quote(makers['id'])
                raw = polite_get(url, opener=opener, accept='text/csv')
                candidate = [dict(event) for event in events]
                manufacturer_table = manufacturer_championship(candidate, decode_timing_csv(raw), url, number)
                for event, row in zip(events, candidate):
                    if row.get('manufacturerPoints') and not event.get('manufacturerPoints'):
                        event.update(manufacturerPoints=row['manufacturerPoints'],
                                     manufacturerPointsSource=row['manufacturerPointsSource'])
                if manufacturer_table:
                    break
            except (OSError, ValueError, csv.Error):
                continue
    if _end_year(year) in (2026, 2027):
        add_recent_fe_distances(events, grid_urls, opener)
    result = meeting('fe', year, sorted(events, key=lambda event: event['round']), [],
                     'https://results.formulae.fia.com/results', 'data: FIA Formula E Timing',
                     'race-classification', gap)
    if manufacturer_table:
        result['feManufacturerStandings'] = manufacturer_table
    return result


def fetch_fe(year, opener=None):
    expected = lookup('fe', year)
    if expected is None:
        raise ValueError('Unknown Formula E season')
    year = expected['label']
    championships = json.loads(polite_get(FE_ORIGIN + '/championships', opener=opener))
    rows = championships if isinstance(championships, list) else championships.get('championships') or championships.get('content') or []
    chosen = None
    for item in rows:
        label = f"{item.get('name') or ''} {item.get('description') or ''} {item.get('year') or ''}"
        number = re.search(r'\bSeason\s+0*(\d+)\b', label, re.I)
        ordinal = item.get('seasonNumber')
        if ordinal is not None and str(ordinal) != str(expected['number']):
            continue
        if number and int(number[1]) != expected['number']:
            continue
        if number or ordinal is not None or re.search(rf'(?<!\d){year}(?!\d)', label):
            chosen = item
            break
    if chosen is None:
        raise ValueError('Formula E championship missing')
    identity = chosen.get('id')
    race_payload = json.loads(polite_get(FE_ORIGIN + '/races?' + urlencode({'championshipId': identity}), opener=opener))
    races = race_payload.get('races') if isinstance(race_payload, dict) else race_payload
    detailed = []
    for race in races or []:
        if race.get('hasRaceResults') and race.get('id'):
            try:
                detail = json.loads(polite_get(f"{FE_ORIGIN}/races/{race['id']}", opener=opener))
                if isinstance(detail, dict):
                    race = {**race, **detail}
            except Exception:
                pass
        detailed.append(race)
    drivers = json.loads(polite_get(FE_ORIGIN + '/driverStandings?' + urlencode({'championshipId': identity}), opener=opener))
    teams = json.loads(polite_get(FE_ORIGIN + '/teamStandings?' + urlencode({'championshipId': identity}), opener=opener))
    if isinstance(drivers, dict):
        drivers = drivers.get('drivers') or drivers.get('content') or []
    if isinstance(teams, dict):
        teams = teams.get('teams') or teams.get('content') or []
    return fe_meeting(rows, detailed, drivers, teams, year)


def build(series, year, opener=None):
    if series == 'indycar':
        return fetch_indycar(year, opener)
    if series == 'wec':
        return fetch_wec(year, opener)
    if series == 'fe':
        try:
            return fetch_fe_timing(year, opener)
        except (ValueError, StopIteration, OSError):
            return fetch_fe(year, opener)
    raise ValueError('Unsupported series')
