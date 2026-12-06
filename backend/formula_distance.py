"""Scheduled race lengths from event-specific FIA permits and timetables."""
from functools import lru_cache
import json
from pathlib import Path


@lru_cache(maxsize=1)
def catalog():
    return json.loads(Path(__file__).with_name('formula-race-distances.json').read_bytes())


def add_distance(target, series, year, number, day, session, rows):
    item = catalog().get(f'{series}/{year}/{number}')
    if not item:
        return False
    if day and not item['start'] <= day <= item['end']:
        return False
    if not day and target.get('id') not in item.get('eventIds', []):
        return False
    key = session.removesuffix('-ii') + '-2' if session.endswith('-ii') else (
        session.removesuffix('-i') + '-1' if session.endswith('-i') else session)
    rule = item['sessions'].get(key)
    if not rule or not rows:
        return False
    distance = dict(target.get('distance') or {})
    distance.setdefault('scheduledLaps', rule['laps'])
    leader = next((r for r in rows if str(r.get('position')) == '1'), None)
    if leader and type(leader.get('laps')) in (int, float) and leader['laps'] >= 0:
        distance['completedLaps'] = int(leader['laps'])
    target['distance'] = distance
    target.setdefault('distanceSource', rule['source'])
    return True


def add_junior(body, series, year):
    meeting = json.loads(body)
    changed = False
    for event in meeting['events']:
        if event.get('status') == 'completed':
            changed |= add_distance(event, series, year, event.get('round'), event.get('date') or event.get('weekendEndDate'),
                                    event['id'].split(':')[-1], event.get('classification', []))
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode() if changed else body


def add_f1(archive, year):
    for race in (archive or {}).get('rounds', []):
        for session in race.get('sessions', []):
            add_distance(session, 'f1', year, race['number'], race['date'], session['id'], session['rows'])
    return archive
