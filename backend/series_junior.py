"""FIA Formula 2 and Formula 3 published race classifications."""
from functools import lru_cache
from html import unescape
import json
import logging
from pathlib import Path
import re
import subprocess
import time

from series_official import meeting

LOG = logging.getLogger('gridwalk')
ORIGIN = 'https://www.fia.com'
CHAMPIONSHIPS = {'f2': 'formula-2-championship', 'f3': 'fia-formula-3-championship'}
ARCHIVES = {'f2': '/events/formula-2-championship/season-2018/formula-2-championship-archives',
            'f3': '/formula-3-championship-archives'}
RACE_LINK = r'(?:sprint-race|feature-race|race|races)-(?:[1-3]-|i{1,3}-)?classifications?(?:-(?:r[1-3]|\d+))?'
ROW = re.compile(r'<tr\b[^>]*>(.*?)</tr>', re.S | re.I)
CELL = re.compile(r'<td\b[^>]*>(.*?)</td>', re.S | re.I)
LINK = re.compile(r'href\s*=\s*"([^"]+)"', re.I)


@lru_cache(maxsize=1)
def verified_results():
    path = Path(__file__).with_name('junior-verified-results.json')
    return json.loads(path.read_text(encoding='utf-8'))


@lru_cache(maxsize=1)
def verified_events():
    return {identity: result for result in verified_results().values()
            for identity in [result.get('eventId'), *result.get('aliases', [])] if identity}


@lru_cache(maxsize=1)
def historical_gaps():
    path = Path(__file__).with_name('junior-race-gaps.json')
    return json.loads(path.read_text(encoding='utf-8'))


def fill_historical_gaps(event, record):
    if event.get('date') and event['date'] != record['date']:
        return False
    rows = {(name.casefold(), r['position']):r for r in record['rows']
            for name in [r['driver'], *r.get('driverAliases', [])]}
    changed = False
    for entry in event.get('classification', []):
        drivers = entry.get('drivers', [])
        if len(drivers) != 1 or entry.get('gap'):
            continue
        facts = rows.get((drivers[0].casefold(), entry.get('position')))
        if not facts:
            continue
        for key, value in facts.items():
            if key not in ('position', 'driver', 'driverAliases') and (key == 'result' or entry.get(key) in (None, '')):
                entry[key] = value
                changed = True
    order = record.get('unclassifiedOrder')
    if order:
        entries = event.get('classification', [])
        tail = [i for i,entry in enumerate(entries) if entry.get('position') == 0]
        cars = {entries[i].get('number'):entries[i] for i in tail}
        if len(cars) == len(tail) == len(order) and set(cars) == set(order):
            for i, number in zip(tail, order):
                if entries[i] is not cars[number]:
                    entries[i] = cars[number]
                    changed = True
    if changed:
        event['gapSource'] = record['source']
        if not event.get('date'):
            event['date'] = record['date']
    return changed


def normalize_verified_ids(events):
    """Preserve the shipped event identity if the upstream later switches to its other slug."""
    merged = {}
    for event in events:
        key = event['id']
        record = verified_events().get(key)
        if record and record.get('aliases') and event.get('source') == record['source']:
            key = record['eventId']
        previous = merged.get(key)
        if previous is None:
            merged[key] = dict(event, id=key) if event['id'] != key else event
        elif previous.get('source') == event.get('source') and record:
            for field, value in event.items():
                if field != 'id' and previous.get(field) in (None, '', []):
                    previous[field] = value
    return list(merged.values())


def replaced_aliases(values):
    return {alias for key in values for alias in verified_events().get(key, {}).get('aliases', ())
            if alias not in values}


def add_verified_classifications(body):
    meeting = json.loads(body)
    verified = verified_events()
    completed = [event for event in meeting['events'] if event.get('status') == 'completed']
    replaced = 0
    enriched = False
    for event in completed:
        record = verified.get(event['id'])
        if not record:
            correction = historical_gaps().get(event['id'])
            if correction and fill_historical_gaps(event, correction):
                enriched = True
            continue
        if event.get('date') and event['date'] != record['date']:
            continue
        event['date'] = record['date']
        event['classification'] = record['classification']
        event['classificationStatus'] = 'final'
        event['source'] = record['source']
        if record.get('gridSource'):
            event['gridSource'] = record['gridSource']
        replaced += 1
    if not replaced and not enriched:
        return body
    if replaced:
        meeting['events'] = normalize_verified_ids(meeting['events'])
    if replaced == len(completed):
        meeting['attribution'] = 'data: FIA'
        meeting['gap'] = '比赛成绩取自 FIA 最终分类，发车顺序取自最终发车表。'
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode()


def reviewed_race_events(body):
    """Only sourced historical timing corrections are eligible for confirmed deltas."""
    selected = {}
    for event in json.loads(body)['events']:
        key = event['id']
        final = verified_events().get(key)
        timing = historical_gaps().get(key)
        source = (final or timing or {}).get('source')
        if source and (event.get('source') == source or event.get('gapSource') == source):
            selected[key] = event
    return selected


def page(path):
    # Use the server's standard HTTPS client with a bounded transfer.
    return subprocess.check_output(
        ['curl', '-fsS', '--max-time', '12', '--max-filesize', '1000000', ORIGIN + path],
        timeout=15,
    ).decode('utf-8')


def plain(markup):
    return ' '.join(unescape(re.sub(r'<[^>]+>', '', markup)).split())


def classifications(html, minimum_rows):
    columns = {}
    rows = []
    numbers = set()
    for row in ROW.findall(html):
        cells = CELL.findall(row)
        headings = [plain(cell).lower() for cell in cells]
        if {'pos', 'nr', 'driver', 'team', 'laps', 'gap first'} <= set(headings):
            columns = {name: i for i, name in enumerate(headings)}
            continue
        if not columns or len(cells) != len(columns):
            continue
        fields = {name: plain(cells[index]) for name, index in columns.items()}
        driver = re.search(r'<div class="name">(.*?)</div>', cells[columns['driver']], re.S)
        number = fields['nr']
        name = plain(driver[1]) if driver else ''
        if not name or not number.isdecimal():
            continue
        if number in numbers:
            raise ValueError('FIA race has duplicate car numbers')
        numbers.add(number)
        rank_match = re.fullmatch(r'(\d+)[PF]*', fields['pos'])
        rank = int(rank_match[1]) if rank_match else 0
        position = rank if 0 < rank <= 40 else 0
        points = fields.get('points', '')
        rows.append({'position': position, 'number': number, 'drivers': [name], 'team': fields['team'],
                     'className': '', 'laps': int(fields['laps']) if fields['laps'].isdecimal() else None,
                     'gap': fields['gap first'] or fields.get('time', ''),
                     'points': float(points) if re.fullmatch(r'\d+(?:\.\d+)?', points) else None,
                     'grid': '', 'result': 'classified' if position else fields['gap first'] or fields['pos']})
    if len(rows) < minimum_rows or not any(row['position'] == 1 for row in rows):
        raise ValueError('FIA race table is missing or incomplete')
    return rows


def fetch(series, year):
    prefix = f'/events/{CHAMPIONSHIPS[series]}/season-{year}/'
    source = prefix + 'fia-formula-' + series[-1]
    race_path = re.compile(re.escape(prefix) + rf'(?:[a-z0-9-]+/)?{RACE_LINK}')
    def matching(html):
        paths = (link.removeprefix(ORIGIN) for link in LINK.findall(html))
        return [path for path in paths if race_path.fullmatch(path)]

    links = []
    for index in (source, source + '-0', ARCHIVES[series]):
        try:
            links = matching(page(index))
        except subprocess.SubprocessError:
            continue
        if links:
            source = index
            break
    verified = verified_results()
    weekends = {}
    links.extend(path for path in verified if race_path.fullmatch(path))
    for link in links:
        weekend = link.rsplit('/', 1)[0]
        weekends.setdefault(weekend, set()).add(link)

    events = []
    for round_no, (weekend, paths) in enumerate(weekends.items(), 1):
        first_path = min(paths, key=lambda path: (path in verified, path))
        time.sleep(0.3)
        try:
            first_page = page(first_path)
        except subprocess.SubprocessError as error:
            LOG.warning('FIA %s %s: unable to read %s: %s', series, year, first_path, error)
            if first_path not in verified:
                paths.remove(first_path)
            first_page = ''
        paths.update(link for link in matching(first_page) if link.rsplit('/', 1)[0] == weekend)
        for path in sorted(paths, key=lambda link: ('sprint' not in link.rsplit('/', 1)[-1], link)):
            fallback = verified.get(path, {})
            if fallback:
                tables = [(path.rsplit('/', 1)[-1].removesuffix('-classification'), fallback['classification'])]
                html = ''
            else:
                try:
                    if path != first_path:
                        time.sleep(0.3)
                    html = first_page if path == first_path else page(path)
                    tables = race_tables(html, path, 18 if series == 'f2' else 24)
                except (ValueError, subprocess.SubprocessError) as error:
                    LOG.warning('FIA %s %s: skipping %s: %s', series, year, path, error)
                    continue
            title = re.search(r'<h1>(.*?)</h1>', html, re.S)
            name = plain(title[1]) if title else weekend.rsplit('/', 1)[-1].replace('-', ' ').title()
            if not name:
                name = weekend.rsplit('/', 1)[-1].replace('-', ' ').title()
            name = fallback.get('name', name)
            slug = weekend.rsplit('/', 1)[-1] if weekend != prefix.rstrip('/') else path.rsplit('/', 1)[-1]
            for session, rows in tables:
                identity = fallback.get('eventId') or f'{series}:{year}:{slug}:{session}'
                if any(event['id'] == identity for event in events):
                    continue
                label = session.replace('-', ' ').title()
                if label.endswith((' I', ' Ii', ' Iii')):
                    name_part, numeral = label.rsplit(' ', 1)
                    label = f'{name_part} {numeral.upper()}'
                events.append({'id': identity,
                               'round': fallback.get('round', round_no), 'name': f'{name} · {label}',
                               'circuit': fallback.get('circuit', name),
                               'date': fallback.get('date', ''), 'status': 'completed',
                               'source': fallback.get('source', ORIGIN + path),
                               'sessions': [{'id': session, 'label': label, 'status': 'completed'}],
                               'classification': rows})
    if not events:
        raise ValueError('No FIA HTML race classifications published for this season')
    return meeting(series, year, events, [], ORIGIN + source, 'data: FIA',
                   'published-race-classifications',
                   '成绩来自 FIA 网页或已核对的正式分类。赛季车手及车队积分由独立积分接口提供。')


def race_tables(html, path, minimum_rows):
    numbered = re.split(r'<h3\b[^>]*>\s*RACE\s+([1-3])\s+RESULTS\s*</h3>', html, flags=re.I)
    if len(numbered) > 1:
        return [(f'race-{number}', classifications(table, minimum_rows))
                for number, table in zip(numbered[1::2], numbered[2::2])]
    slug = path.rsplit('/', 1)[-1]
    session = re.sub(r'-classifications?(?:-r(\d))?(?:-\d+)?$', lambda m: '-' + m[1] if m[1] else '', slug)
    return [(session, classifications(html, minimum_rows))]
