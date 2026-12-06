"""Present F2 and F3 timing bulletins and official race sheets through the existing App feeds."""
from collections import defaultdict
from contextlib import closing
import json
import logging
import re
import sqlite3
import unicodedata

from meeting_dates import junior_weekends

TIMING = 'https://www.fiaformula2.com/livetiming/index.html'
RACE = re.compile(r'(?:sprint|feature)-race(?:-[12])?')
PROVISIONAL = '暂定成绩'
LOG = logging.getLogger('gridwalk.junior.results')


def driver_key(name):
    return ''.join(c for c in unicodedata.normalize('NFKD', name).casefold() if c.isalnum())


def timing_source(series):
    return 'https://www.fiaformula3.com/livetiming/index.html' if series == 'f3' else TIMING


def weekend_rounds(series, season, discovered):
    calendar = junior_weekends().get((series, season))
    rounds = {row['id']:row for row in calendar[1].values()} if calendar else {}
    for row in (discovered or {}).values():
        prior = rounds.get(row['id'], {})
        merged = {**prior, **row}
        if (not row.get('sessions') and prior.get('startDate') == row.get('startDate')
                and prior.get('endDate') == row.get('endDate')):
            merged['sessions'] = prior.get('sessions', [])
        rounds[row['id']] = merged
    return rounds.values()


def session_key(key):
    # The FIA archive uses Roman numerals for double feature races; the
    # championship calendar and official timing use numeric suffixes.
    start, _, suffix = key.rpartition('-')
    return start+'-'+{'i':'1','ii':'2'}[suffix] if start in ('sprint-race','feature-race') and suffix in ('i','ii') else key


def live_sheet(session, timing, sheets, series='f2'):
    entrants = defaultdict(list)
    for sheet in sheets:
        if sheet.get('sessionKey') == 'entries':
            for row in sheet['rows']:
                entrants[driver_key(row['drivers'])].append(row)
    rows = []
    for item in timing:
        name = item['name']
        matches = entrants.get(driver_key(name), [])
        number = item.get('number', '')
        entrant = matches[0] if len(matches) == 1 and (not number or matches[0]['number'] == number) else {}
        rows.append(dict(position=str(item['position']), drivers=name, number=number or entrant.get('number',''),
                         team=entrant.get('team',''), group='', laps=item.get('laps',''), time='',
                         gap=item.get('gap','') if item['position'] != 1 else '', status=item.get('status','')))
    # Older clients project championship points from sheets that carry a round. Live
    # timing has no official points; the event and session already identify this race.
    return dict(sessionKey=session['id'], label=session['label']+' · '+PROVISIONAL,
                classificationStatus='provisional', date=session['startAtUtc'][:10], source=timing_source(series), rows=rows)


def practice_view(root, season, sheets, discovered=None, series='f2'):
    path = root / 'session-watch.sqlite3'
    if not path.is_file():
        return sheets
    rounds = {str(r['round']):r for r in weekend_rounds(series, season, discovered) if r.get('status') != 'cancelled'}
    if not rounds:
        return sheets
    try:
        with closing(sqlite3.connect(path.resolve().as_uri()+'?mode=ro', uri=True, timeout=1)) as watch:
            bulletins = watch.execute("""SELECT event,session,classification FROM bulletins
                WHERE series=? AND event GLOB ? AND kind='race' AND transition='final' AND source=?
                ORDER BY source_at DESC, revision DESC""", (series, season+'-*', timing_source(series))).fetchall()
    except sqlite3.OperationalError as error:
        LOG.warning('Cannot read %s timing bulletins: %s', series, error)
        return sheets
    for event, key, raw in bulletins:
        race = rounds.get(event.partition('-')[2])
        if not race or not RACE.fullmatch(key):
            continue
        slots = [s for s in race['sessions'] if s['id'] == key and not s.get('cancelled')]
        if len(slots) != 1:
            continue
        tables = sheets.get(race['id'], [])
        if any(s.get('sessionKey') == key for s in tables):
            continue
        rows = json.loads(raw)
        if not rows or not all(isinstance(r, dict) and type(r.get('position')) is int and
                               r['position'] > 0 and isinstance(r.get('name'), str) and r['name'].strip() for r in rows):
            continue
        positions = [r['position'] for r in rows]
        if 1 not in positions or len(set(positions)) != len(rows):
            continue
        sheets[race['id']] = tables + [live_sheet(slots[0], sorted(rows, key=lambda r:r['position']), tables, series)]
    return sheets


def read_sheets(db, root, season, series='f2', discovered=None):
    import junior_discovery
    if discovered is None:
        discovered = junior_discovery.read(db, series, season)
    rows = db.execute('SELECT event,body FROM practice_results WHERE scope=? ORDER BY event', ('practice/'+series+'/'+season,))
    return practice_view(root, season, {event:json.loads(body) for event,body in rows},discovered, series)


def matching_sheet(race, sheets, key, series, season):
    for sheet in sheets.get(race['id'], []):
        if sheet.get('sessionKey') != key or not sheet.get('rows'):
            continue
        source = sheet['source']
        if source in (race['sourceUrl'], timing_source(series)):
            return sheet
        if (sheet.get('round') == race['round'] and sheet.get('classificationStatus') == 'final'
                and source.startswith('https://www.fia.com/system/files/decision-document/' + season + '_')
                and '_event_-_' + series + '_race_' in source):
            return sheet
    return None


def season_view(body, sheets, season, discovered=None, series='f2'):
    if not body or not sheets:
        return body
    venues = {r['sourceUrl']:r for r in weekend_rounds(series, season, discovered)}
    if not venues:
        return body
    meeting = json.loads(body)
    # A newly discovered weekend can have an official sheet before a secondary
    # season summary has ever listed the race. Keep the calendar and race identities
    # distinct, and publish each documented session only once across both API views.
    existing = {(event.get('calendarSource'), session_key(s['id'])) for event in meeting['events']
                for s in event.get('sessions', [])}
    new_ids = set()
    ids = {event['id'] for event in meeting['events']}
    for template in list(meeting['events']):
        race = venues.get(template.get('calendarSource'))
        if (not race or template.get('round') != race['round'] or template.get('status') == 'cancelled'
                or not sheets.get(race['id'])):
            continue
        for slot in race.get('sessions', []):
            key = slot['id']
            identity = (race['sourceUrl'], key)
            race_id = f"{series}:{season}:{race['id'].split('-', 2)[-1]}:{key}"
            if (identity in existing or race_id in ids or slot.get('cancelled') or not RACE.fullmatch(key)
                    or not matching_sheet(race, sheets, key, series, season)):
                continue
            event = {field:template[field] for field in ('round','name','circuit','weekendStartDate',
                     'weekendEndDate','calendarSource','raceSchedule') if field in template}
            event.update(id=race_id, date=slot['startAtUtc'][:10], status='completed', classification=[],
                         sessions=[dict(id=key, label=slot['label'], status='completed')])
            meeting['events'].append(event)
            existing.add(identity)
            ids.add(race_id)
            new_ids.add(race_id)
    changed = False
    for event in meeting['events']:
        # FIA adjudications keep precedence over the timing feed. Only replace the
        # secondary season summary, using the verified venue and exact race identity.
        if event.get('status') == 'cancelled':
            continue
        race = venues.get(event.get('calendarSource'))
        sessions = event.get('sessions', [])
        if not race or len(sessions) != 1 or not RACE.fullmatch(session_key(sessions[0]['id'])):
            continue
        sheet = matching_sheet(race, sheets, session_key(sessions[0]['id']), series, season)
        if not sheet:
            continue
        if event['id'] not in new_ids and not event.get('source','').startswith('https://en.wikipedia.org/'):
            from junior_race_pdf import revision, newer
            candidate = revision(sheet, series, season, race['id'])
            if not candidate or not candidate[0]:
                continue
            previous = revision(dict(event, sessionKey=sheet['sessionKey']), series, season, race['id'])
            if previous and not newer(candidate, previous):
                continue
        classification = []
        provisional = sheet.get('classificationStatus') == 'provisional'
        previous = event.get('classification', [])
        if provisional and len(sheet['rows']) < len(previous):
            continue
        previous_by_name = defaultdict(list)
        for old in previous:
            if len(old.get('drivers', [])) == 1:
                previous_by_name[driver_key(old['drivers'][0])].append(old)
        for i, row in enumerate(sheet['rows']):
            position = row['position']
            entry = dict(position=int(position) if position.isdigit() else 0, positionText=position,
                         drivers=[row['drivers']], number=row['number'], team=row['team'], gap=row['gap'],
                         time=row['time'], result=row.get('status',''))
            if provisional and i == 0:
                entry['result'] = ' · '.join(filter(None,(PROVISIONAL,entry['result'])))
            if row['laps'].isdigit():
                entry['laps'] = int(row['laps'])
            if 'racePoints' in row:
                entry['points'] = row['racePoints']
            if row.get('driverId'):
                entry['driverId'] = row['driverId']
            prior = previous_by_name[driver_key(row['drivers'])]
            if len(prior) == 1 and prior[0].get('grid'):
                entry['grid'] = prior[0]['grid']
            classification.append(entry)
        event.update(classification=classification, source=sheet['source'], status='completed')
        if sheet.get('classificationStatus'):
            event['classificationStatus'] = sheet['classificationStatus']
        if sheet.get('fiaDocument'):
            event['fiaDocument'] = sheet['fiaDocument']
            event['fiaPublishedAt'] = sheet['fiaPublishedAt']
        if provisional:
            event['classificationStatus'] = 'provisional'
            sessions[0]['label'] = sheet['label']
        changed = True
    return json.dumps(meeting, ensure_ascii=False,separators=(',',':')).encode() if changed else body
