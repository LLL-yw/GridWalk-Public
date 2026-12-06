"""Reviewed FIA final tables and announced calendars are independent of upstream refreshes."""
from functools import lru_cache
import json
from pathlib import Path

BASE = Path(__file__).resolve().parent


@lru_cache(maxsize=1)
def final_tables():
    paths = sorted(BASE.glob('archive-*-source.json')) or sorted(
        (BASE.parent / 'tools/junior-standings').glob('archive-*-source.json'))
    if not paths:
        raise FileNotFoundError('Missing reviewed junior standings archive')
    tables = {}
    for path in paths:
        for snapshot in json.loads(path.read_text(encoding='utf-8'))['snapshots']:
            for kind in ('drivers', 'teams'):
                key = f"/junior/{snapshot['series'].lower()}/{snapshot['season']}/{kind}"
                doc = {k: v for k, v in snapshot.items() if k not in ('drivers', 'teams')}
                doc.update(kind=kind, rows=snapshot[kind])
                tables[key] = json.dumps(doc, ensure_ascii=False).encode()
    return tables


@lru_cache(maxsize=1)
def calendars():
    return json.loads((BASE / 'published-calendars.json').read_text(encoding='utf-8'))


def published_calendar(series, label, key):
    year = int(label[-4:])
    catalog = calendars().get(f'{series}/{year}')
    if catalog is None:
        return None
    source = catalog['source']
    events = []
    for number, (name, start, *end) in enumerate(catalog['rounds'], 1):
        events.append({'id': f'{series}:{label}:calendar:{name}', 'round': number, 'name': name,
                       'date': '' if end else start, 'weekendStartDate': start,
                       'weekendEndDate': end[0] if end else start, 'status': 'scheduled',
                       'sessions': [], 'classification': []})
    doc = {'series': series, 'season': year, 'label': label, 'events': events, 'standings': [],
           'calendarSource': source, 'source': source, 'attribution': 'data: ' + series.upper(),
           'coverage': 'published-calendar', 'gap': '已公布赛历，赛果待更新。'}
    if series == 'fe':
        doc['seasonNumber'] = int(key.rsplit('season-', 1)[1])
    return json.dumps(doc, ensure_ascii=False).encode()
