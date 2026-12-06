from functools import lru_cache
from html import unescape
import json
from pathlib import Path
import re

from series_official import official_enabled, polite_get


ARCHIVE_NAME = 'regional-season-standings.json'
FIA_EVENTS = 'https://www.fia.com/events'
TABLE = re.compile(r'<table\b[^>]*>(.*?)</table>', re.I | re.S)
ROW = re.compile(r'<tr\b[^>]*>(.*?)</tr>', re.I | re.S)
HEADER = re.compile(r'<th\b[^>]*>(.*?)</th>', re.I | re.S)
CELL = re.compile(r'<td\b[^>]*>(.*?)</td>', re.I | re.S)
NAME = re.compile(r'<div\b[^>]*\bclass=["\']name["\'][^>]*>(.*?)</div>', re.I | re.S)
STANDING_TYPES = {'drivers', 'teams', 'manufacturers'}


def cell_text(html):
    return ' '.join(unescape(re.sub(r'<[^>]+>', '', html)).split())


def group_name(series, title):
    if series != 'wec':
        return ''
    if re.search(r'\b(?:private lmp1|lmp1 private)\b', title, re.I):
        return 'LMP1 Private'
    group = re.search(r'\b(lmp2 pro/am|(?:lm)?gte (?:pro|am)|hypercar|lmgt3|lmp[12]|(?:lm)?gte|gt)\b', title, re.I)
    return group[0].upper().replace('LMP2 PRO/AM', 'LMP2 Pro/Am').replace('GTE AM', 'GTE Am') if group else ''


def fia_position(text, score, previous):
    if text.isdecimal():
        return int(text)
    if text == '=' and previous and score is not None and score == previous[1]:
        return previous[0]
    return None


def parse_fia_standings(html, series, season, source):
    tables = []
    used = set()
    for markup in TABLE.findall(html):
        rows = ROW.findall(markup)
        if len(rows) < 3:
            continue
        title_cells = HEADER.findall(rows[0])
        headers = [cell_text(value).casefold() for value in HEADER.findall(rows[1])]
        if not title_cells or len(headers) < 3 or headers[0] not in ('pos', 'pos.') or headers[-1] != 'pts':
            continue
        title = cell_text(title_cells[0])
        year = re.match(r'^(\d{4}(?:[-–]\d{4})?)\b', title)
        if year and year[1].replace('–', '-') != str(season):
            continue
        if series == 'wec' and (not year or not re.search(r'\bendurance\b|\bhypercar\b', title, re.I)):
            continue
        if series == 'fe' and 'formula e' not in title.casefold():
            continue
        category = headers[1]
        class_name = group_name(series, title)
        if category not in STANDING_TYPES or (category, class_name) in used:
            continue
        entries = []
        previous = None
        for row in rows[2:]:
            tied_to, previous = previous, None
            cells = CELL.findall(row)
            if len(cells) < 3:
                continue
            position = cell_text(cells[0])
            name = NAME.search(cells[1])
            points = re.fullmatch(r'(-?(?:\d+(?:[.,]\d+)?|[.,]\d+))\s*(?:pts)?', cell_text(cells[-1]), re.I)
            if not name or not points:
                continue
            score = float(points[1].replace(',', '.'))
            rank = fia_position(position, score, tied_to)
            if rank is None:
                continue
            label = cell_text(name[1])
            if label:
                previous = (rank, score)
                entries.append({'position': rank, 'name': label, 'points': score})
        if entries and entries[0]['position'] == 1:
            tables.append({'table': category, 'className': class_name, 'rows': entries, 'source': source})
            used.add((category, class_name))
    return tables


@lru_cache(maxsize=1)
def standings_archive():
    local = Path(__file__).with_name(ARCHIVE_NAME)
    if not local.is_file():
        local = Path(__file__).resolve().parent.parent / 'entry/src/main/resources/rawfile' / ARCHIVE_NAME
    return json.loads(local.read_text(encoding='utf-8'))


def archived_standings(series, season):
    return standings_archive().get(f'{series}:{season}', [])


def fetch_fia_standings(series, season, opener=None, events=None):
    routes = {'fe': 'abb-fia-formula-e-world-championship', 'wec': 'world-endurance-championship'}
    url = f'{FIA_EVENTS}/{routes[series]}/season-{season}/standings'
    response = polite_get(url, timeout=6, opener=opener, accept='text/html')
    html = response.decode('utf-8-sig')
    tables = parse_fia_standings(html, series, season, url)
    if series == 'wec' and events:
        from wec_manufacturers import attach_matrix
        attach_matrix(html, season, events, tables)
    return tables


def restore_fia_ties(table, archive):
    source = table.get('source', '')
    if not source.startswith('https://www.fia.com/') or not source.endswith('/standings'):
        return table
    official = next((t for t in archive if t.get('source') == source and t['table'] == table['table']
                     and t.get('className') == table.get('className')), None)
    if official and len(official['rows']) > len(table.get('rows', [])):
        rows = official['rows']
        # Older parsers skipped '=' but retained every explicitly numbered row.
        numbered = [r for i, r in enumerate(rows) if not i or r['position'] != rows[i-1]['position']]
        if table.get('rows') == numbered:
            return dict(table, rows=rows)
    return table


def add_archived_standings(body, series, season):
    use_archive = official_enabled(series)
    if not use_archive and series != 'wec':
        return body
    meeting = json.loads(body)
    original = meeting.get('standings') or []
    tables = original or (archived_standings(series, season) if use_archive else [])
    if original and use_archive and series == 'fe':
        archive = archived_standings(series, season)
        tables = [restore_fia_ties(table, archive) for table in original]
    if series == 'fe' and season == '2023-2024' and use_archive and not any(t['table'] == 'manufacturers' for t in tables):
        tables = tables + [t for t in archived_standings(series, season) if t['table'] == 'manufacturers']
    if series == 'wec':
        tables = [table for table in tables if wec_standing_in_app(table, season)]
        if not tables and original and use_archive:
            tables = [t for t in archived_standings(series, season) if wec_standing_in_app(t, season)]
        elif original and use_archive:
            # Previously served seasons may contain the factory board but omit the team cups.
            present = {(t['table'], t.get('className')) for t in tables if t.get('rows')}
            missing = [t for t in archived_standings(series, season) if t['table'] == 'teams'
                       and (t['table'], t.get('className')) not in present and t.get('rows')]
            if missing:
                restored = {(t['table'], t.get('className')) for t in missing}
                tables = [t for t in tables if (t['table'], t.get('className')) not in restored] + missing
    if tables == original:
        return body
    meeting['standings'] = tables
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode()


def wec_standing_in_app(table, season):
    kind = table.get('table')
    group = (table.get('className') or '').strip().upper()
    if kind in ('drivers', 'teams'):
        return True
    year = int(str(season)[-4:])
    return kind == 'manufacturers' and (
        (group == 'HYPERCAR' and year >= 2022) or
        (group in ('', 'LMP1') and 2012 <= year <= 2017) or
        (2012 <= year <= 2022 and re.fullmatch(r'(LM)?GTE?( (PRO|AM))?', group) is not None))
