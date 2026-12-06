"""Durable full F1 result pages, separate from the evictable request cache."""
from collections import Counter
import json
import re
from urllib.parse import parse_qs

import formula_distance

FIELDS = {'sprint-qualifying': 'SprintQualifyingResults', 'qualifying': 'QualifyingResults', 'sprint': 'SprintResults', 'results': 'Results'}
TITLES = {'sprint-qualifying': '冲刺排位赛', 'qualifying': '排位赛', 'sprint': '冲刺赛', 'results': '正赛'}
STANDINGS = {'driverstandings': 'DriverStandings', 'constructorstandings': 'ConstructorStandings'}
PINNED = re.compile(r'/ergast/f1/(\d{4})/(\d{1,2})/(results|qualifying|sprint-qualifying|sprint|driverstandings|constructorstandings)\.json')


def setup(db):
    db.execute("""CREATE TABLE IF NOT EXISTS f1_archive
        (year INTEGER, round INTEGER, kind TEXT, body BLOB NOT NULL, fetched REAL NOT NULL,
         source TEXT NOT NULL, count INTEGER NOT NULL, PRIMARY KEY(year, round, kind))""")


def store(db, path, body, fetched, source, *, page=None):
    match = PINNED.fullmatch(path)
    if not match:
        return False
    year, number, kind = match.groups()
    m = page if page is not None else json.loads(body)['MRData']
    standings = kind in STANDINGS
    table = m['StandingsTable' if standings else 'RaceTable']
    events = table['StandingsLists' if standings else 'Races']
    if int(m['offset']) or len(events) != 1:
        return False
    event = events[0]
    rows = event.get((STANDINGS if standings else FIELDS)[kind], [])
    if (event.get('season') != year or event.get('round') != number or not rows
            or len(rows) != int(m['total']) or len(rows) > 60):
        return False
    key = 'Constructor' if kind == 'constructorstandings' else 'Driver'
    identity = 'constructorId' if key == 'Constructor' else 'driverId'
    ids = {r.get(key, {}).get(identity) for r in rows}
    if len(ids) != len(rows) or not all(ids):
        return False
    if standings:
        try:
            for r in rows:
                float(r['points'])
                if not r.get('position') or not (name(r['Driver']) if kind == 'driverstandings' else r['Constructor']['name']):
                    return False
        except (KeyError, TypeError, ValueError):
            return False
    elif (not event.get('Circuit', {}).get('circuitId') or not event.get('date') or not event.get('raceName')
          or any(not r.get('Constructor', {}).get('name') or not r.get('Driver', {}).get('familyName')
                 or not r['Driver'].get('givenName') or not r.get('position') for r in rows)):
        return False
    result = db.execute("""INSERT INTO f1_archive VALUES(?,?,?,?,?,?,?)
        ON CONFLICT(year,round,kind) DO UPDATE SET body=excluded.body,fetched=excluded.fetched,
        source=excluded.source,count=excluded.count
        WHERE excluded.fetched >= f1_archive.fetched AND excluded.count >= f1_archive.count
        AND (excluded.body!=f1_archive.body OR excluded.source!=f1_archive.source)""",
        (year, number, kind, body, fetched, source, len(rows)))
    return bool(result.rowcount)


def page(db, path, query):
    match = PINNED.fullmatch(path)
    if not match:
        return None
    record = db.execute('SELECT body,fetched FROM f1_archive WHERE year=? AND round=? AND kind=?',
                        match.groups()).fetchone()
    if not record:
        return None
    m = json.loads(record[0])['MRData']
    kind = match[3]
    standings = kind in STANDINGS
    event = (m['StandingsTable']['StandingsLists'] if standings else m['RaceTable']['Races'])[0]
    field = (STANDINGS if standings else FIELDS)[kind]
    args = parse_qs(query)
    limit, offset = int(args.get('limit', ['100'])[0]), int(args.get('offset', ['0'])[0])
    event[field] = event[field][offset:offset + limit]
    m.update(limit=str(limit), offset=str(offset))
    return json.dumps({'MRData': m}, ensure_ascii=False).encode(), record[1]


def name(driver):
    return (driver['givenName'] + ' ' + driver['familyName']).strip()


def history_rows(rows):
    out = []
    for r in rows:
        item = {'id': r['Driver']['driverId'], 'name': name(r['Driver']),
                'position': r.get('positionText') or r['position'], 'team': r['Constructor']['name']}
        for key in ('number', 'grid', 'status', 'Q1', 'Q2', 'Q3'):
            if r.get(key):
                item[key.lower()] = r[key]
        for key in ('laps', 'points'):
            if r.get(key) is not None:
                item[key] = float(r[key])
        if r.get('Time', {}).get('time'):
            item['time'] = r['Time']['time']
        out.append(item)
    return out


def merge_archive_rows(previous, revised):
    """Keep archived identities when the timing provider uses a different driver ID."""
    by_id = {row['id']: row for row in previous}
    by_name = {}
    for row in previous:
        name_key = row.get('name', '').strip().casefold()
        if name_key:
            by_name[name_key] = None if name_key in by_name else row
    revised_ids = {row['id'] for row in revised}
    revised_names = Counter(row['name'].strip().casefold() for row in revised)
    merged = []
    for row in revised:
        old = by_id.get(row['id'])
        if old is None:
            name_key = row['name'].strip().casefold()
            candidate = by_name.get(name_key)
            if candidate and revised_names[name_key] == 1 and candidate['id'] not in revised_ids:
                old = candidate
        if old:
            combined = {**old, **row, 'id': old['id']}
            if 'points' not in row and old.get('position') != row.get('position'):
                combined.pop('points', None)
            merged.append(combined)
        else:
            merged.append(row)
    return merged


def season(db, year, base):
    indexed = {r['number']: r for r in base.get('rounds', [])} if base else {}
    data = db.execute('SELECT round,kind,body,source FROM f1_archive WHERE year=? ORDER BY round,kind', (year,))
    new_tables = {}
    sources = set()
    for number, kind, body, source in data:
        m = json.loads(body)['MRData']
        if kind in STANDINGS:
            rows = m['StandingsTable']['StandingsLists'][0][STANDINGS[kind]]
            drivers = kind == 'driverstandings'
            table = [{'id': r['Driver']['driverId'] if drivers else r['Constructor']['constructorId'],
                      'name': name(r['Driver']) if drivers else r['Constructor']['name'],
                      'points': float(r['points']), 'position': r['position']} for r in rows]
            new_tables.setdefault(number, []).append({'title': '车手' if drivers else '车队', 'rows': table})
            continue
        e = m['RaceTable']['Races'][0]
        if number in indexed and indexed[number]['date'] != e['date']:
            continue
        r = indexed.setdefault(number, {'number': number, 'name': e['raceName'], 'date': e['date'],
                                        'sessions': [], 'standings': []})
        session_id = 'race' if kind == 'results' else kind
        previous = next((s for s in r['sessions'] if s['id']==session_id), None)
        rows = history_rows(e[FIELDS[kind]])
        if previous:
            if len(previous['rows']) > len(rows):
                continue
            rows = merge_archive_rows(previous['rows'], rows)
        sources.add('Formula 1' if 'formula1.com' in source else 'Jolpica')
        session = {'id': session_id, 'title': TITLES[kind], 'rows': rows, 'sourceUrl': source}
        if previous:
            previous.update(session)
        else:
            r['sessions'].append(session)
    if not sources and not any(n in indexed for n in new_tables):
        return formula_distance.add_f1(base, year)
    base = base or {'version': 1, 'series': 'F1', 'season': str(year), 'source': '',
                    'license': '见各场次来源', 'sourceUrl': 'https://www.formula1.com/en/results',
                    'standingsBasis': 'published-archive'}
    for number,r in indexed.items():
        tables = {t['title']:t for t in r['standings']}
        for new in new_tables.get(number, []):
            if len(new['rows']) >= len(tables.get(new['title'], {}).get('rows', [])):
                tables[new['title']] = new
        r['standings'] = sorted(tables.values(), key=lambda t: t['title'] != '车手')
        r['sessions'].sort(key=lambda s: s['id'] != 'race')
    base['rounds'] = [indexed[n] for n in sorted(indexed)]
    base['source'] = ' / '.join(dict.fromkeys(filter(None, [*base['source'].split(' / '), *sorted(sources)])))
    return formula_distance.add_f1(base, year)


def practice(db,year,archive):
    weeks = {str(r['number']):r for r in (archive or {}).get('rounds',[])}
    schedule = None
    for key,body in db.execute('SELECT event,body FROM practice_results WHERE scope=?',(f'practice/f1/{year}',)):
        number = key.rsplit(':',1)[-1]
        race = weeks.get(number)
        if not race:
            if schedule is None:
                schedule = {}
                if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='f1_schedules'").fetchone():
                    saved = db.execute('SELECT body FROM f1_schedules WHERE year=?',(year,)).fetchone()
                    if saved:
                        schedule = {r['round']:r for r in json.loads(saved[0])['MRData']['RaceTable']['Races']
                                    if r['season'] == str(year)}
            event = schedule.get(number)
            if not event:
                continue
            race = dict(number=int(number),name=event['raceName'],date=event['date'],sessions=[],standings=[])
        for sheet in json.loads(body):
            match = re.search(r'/practice/([123])$',sheet['source'])
            if not match:
                continue
            sid = 'free-practice-'+match[1]
            previous = next((s for s in race['sessions'] if s['id']==sid),None)
            if previous and len(previous['rows'])>len(sheet['rows']):
                continue
            by_name = {row['name'].casefold():row for s in race['sessions'] for row in s['rows']}
            rows = []
            for row in sheet['rows']:
                identity=by_name.get(row['drivers'].casefold(),{}).get('id') or row['drivers'].casefold().replace(' ','_')
                item=dict(id=identity,name=row['drivers'],position=row['position'],team=row['team'],number=row['number'])
                for field in ('time','gap','laps'):
                    if row[field]:
                        item[field]=int(row[field]) if field=='laps' else row[field]
                rows.append(item)
            entry=dict(id=sid,title=sheet['label'],sourceUrl=sheet['source'],rows=rows)
            if previous:
                previous.update(entry)
            else:
                race['sessions'].append(entry)
            weeks[number] = race
    if not weeks:
        return archive
    if not archive:
        archive = dict(version=1, series='F1', season=str(year), source='Formula 1',
                       license='见各场次来源', sourceUrl='https://www.formula1.com/en/results',
                       standingsBasis='published-archive')
    archive['rounds'] = sorted(weeks.values(), key=lambda r:r['number'])
    return archive

def series_meeting(archive):
    """Expose archived F1 sessions through the same season contract as the five collectors."""
    year = archive['season']
    events = []
    standings = []
    for race in archive['rounds']:
        for session in race['sessions']:
            rows = []
            for r in session['rows']:
                if not r.get('name'):
                    continue
                pos = str(r['position'])
                row = {'position': int(pos) if pos.isdecimal() else 0, 'positionText': pos,
                       'drivers': [r['name']], 'team': r.get('team', ''), 'number': r.get('number', ''),
                       'className': '', 'result': r.get('status', ''), 'grid': r.get('grid', ''),
                       'gap': r.get('gap', ''), 'time': r.get('time', ''), 'laps': r.get('laps')}
                for key in ('points', 'q1', 'q2', 'q3'):
                    if key in r:
                        row[key] = r[key]
                rows.append(row)
            if not rows:
                continue
            event_id = f"f1-{year}-{race['number']}-{session['id']}"
            distance = {key: session[key] for key in ('distance','distanceSource') if key in session}
            events.append({'id': event_id, 'round': race['number'], 'name': race['name'] + ' · ' + session['title'],
                           'date': race['date'] if session['id'] == 'race' else '', 'weekendEndDate': race['date'],
                           'status': 'completed', 'source': session.get('sourceUrl') or archive['sourceUrl'],
                           'sessions': [{'id': session['id'], 'label': session['title'], 'status': 'completed'}],
                           'classification': rows, **distance})
        if race['standings']:
            standings = [{'table': 'drivers' if t['title'] == '车手' else 'teams', 'className': '',
                          'rows': [{**r, 'position': int(r['position']) if str(r['position']).isdigit() else 0}
                                   for r in t['rows']]} for t in race['standings'] if t['title'] in ('车手', '车队')]
    return {'series': 'f1', 'season': int(year), 'source': archive['source'], 'license': archive['license'],
            'attribution': archive['source'], 'coverage': 'archived', 'gap': '',
            'events': events, 'standings': standings}
