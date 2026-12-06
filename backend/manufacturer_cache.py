"""Restore verified manufacturer evidence only for the same official race classification."""
from functools import lru_cache
import hashlib
import json
from pathlib import Path

FILENAME = 'manufacturer-race-evidence.json'
SOURCES = {'wec': 'https://files.alkamelcloud.com/wec/manifests/results.json',
           'indycar': 'https://www.indycar.com/api/results/'}
RESULT_KEYS = ('position', 'positionText', 'number', 'drivers', 'team', 'className', 'laps', 'gap', 'time', 'result')
SCORE_FIELDS = ('manufacturerPoints', 'manufacturerPointsSource')
EVENT_FIELDS = {
    'wec': SCORE_FIELDS + ('wecRaceHours', 'wecPointsFactor', 'wecHyperpoleOrder', 'wecHyperpoleSource'),
    'indycar': SCORE_FIELDS + ('indy500', 'indyPoleNumber', 'indyDayOneLeaderNumber', 'indyEnginePlaces',
                              'indyMileageAwards'),
}
ROW_FIELDS = {'wec': ('wecSeasonEntry', 'wecEligibleDrivers'), 'indycar': ('engineManufacturer', 'indyEngineEligible')}


@lru_cache(maxsize=1)
def catalog():
    return json.loads(Path(__file__).with_name(FILENAME).read_bytes())


def finish(event):
    rows = event.get('classification') or []
    if event.get('status') != 'completed' or not event.get('date') or not rows:
        return None
    if any(not row.get('number') or not row.get('drivers') or not row.get('result')
           or not isinstance(row.get('position'), int) for row in rows):
        return None
    if len({r['number'] for r in rows}) != len(rows):
        return None
    # Include order, date, all crew, class, status, laps and gap. Grid and score annotations
    # are independently published, and can differ between a raw cache and a composed response.
    race = [event['id'], event['date'], [[row.get(key) for key in RESULT_KEYS] for row in rows]]
    raw = json.dumps(race, separators=(',', ':'), ensure_ascii=False).encode()
    return hashlib.sha256(raw).hexdigest()


def subset(obj, keys):
    return {key: obj[key] for key in keys if key in obj}


def facts_from(event, series):
    facts = subset(event, EVENT_FIELDS[series])
    entries = {r['number']: subset(r, ROW_FIELDS[series]) for r in event['classification']}
    if any(entries.values()):
        facts['entries'] = {number: evidence for number, evidence in entries.items() if evidence}
    return facts


def fill_event(event, facts, series):
    # Absent fields can come from a previous publication. Explicit false, zero, an empty list
    # or a new penalty must take precedence over stored evidence, including derived points.
    pairs = [(event, subset(facts, EVENT_FIELDS[series]))]
    entries = facts.get('entries', {})
    pairs.extend((r, entries[r['number']]) for r in event['classification'] if r['number'] in entries)
    if any(k in target and target[k] != v for target, values in pairs for k, v in values.items()):
        return False, False
    changed = False
    for target, values in pairs:
        missing = {k: v for k, v in values.items() if k not in target}
        target.update(missing)
        changed |= bool(missing)
    return True, changed


def preserve_results(body, previous, series, season):
    new, old = json.loads(body), json.loads(previous)
    if not all(d.get('series') == series and d.get('source') == SOURCES[series]
               and d.get('label') == str(season) for d in (new, old)):
        return body
    old_events = {e['id']: e for e in old['events']}
    changed = False
    matched = set()
    for event in new['events']:
        prior = old_events.get(event['id'])
        if not prior or prior.get('date') != event.get('date') or prior.get('round') != event.get('round'):
            continue
        proof = finish(prior)
        if not proof or proof != finish(event):
            continue
        compatible, filled = fill_event(event, facts_from(prior, series), series)
        changed |= filled
        if compatible:
            matched.add(event['id'])
    for board in old['standings']:
        marker = old_events.get(board.get('throughEventId'))
        if board.get('table') != 'manufacturers' or not marker or marker['id'] not in matched:
            continue
        if all(e['id'] in matched for e in old['events']
               if e['status'] == 'completed' and e['round'] <= marker['round']):
            changed |= restore_board(new['standings'], board)
    return json.dumps(new, ensure_ascii=False, separators=(',', ':')).encode() if changed else body


def rows_signature(rows):
    return sorted((r.get('position'), r.get('name'), r.get('points')) for r in rows)


def restore_board(standings, board):
    tables = [t for t in standings if t.get('table') == 'manufacturers'
              and t.get('className', '') == board['className']]
    if not tables:
        standings.append(board)
        return True
    table = tables[0]
    if (table.get('source') == board['source'] and 'throughEventId' not in table
            and rows_signature(table.get('rows', [])) == rows_signature(board['rows'])):
        table['throughEventId'] = board['throughEventId']
        return True
    return False


def add_archive(body, series, season):
    data = catalog().get(f'{series}:{season}')
    if not data:
        return body
    doc = json.loads(body)
    if doc.get('series') != series or doc.get('source') != SOURCES.get(series) or str(doc.get('label')) != str(season):
        return body
    matched = set()
    changed = False
    for event in doc['events']:
        old = data['events'].get(event['id'])
        if not old or old['date'] != event.get('date') or old['finish'] != finish(event):
            continue
        if series == 'indycar' and event.get('round') != old['round']:
            # The old results dropdown numbered rounds newest first. Source IDs and full results match.
            event['round'] = old['round']
            changed = True
        if event.get('round') != old['round']:
            continue
        compatible, filled = fill_event(event, old['facts'], series)
        changed |= filled
        if compatible:
            matched.add(event['id'])
    board = data.get('board')
    if board and matched == data['events'].keys() and len(doc['events']) == len(matched):
        changed |= restore_board(doc['standings'], board)
    return json.dumps(doc, ensure_ascii=False, separators=(',', ':')).encode() if changed else body

