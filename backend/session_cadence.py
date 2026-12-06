"""Local start times and published classifications used to schedule upstream collection."""
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import sqlite3
from contextlib import closing
from urllib.parse import unquote, urlsplit

from meeting_dates import junior_weekends
from published_data import published_calendar
import junior_discovery
import session_clocks


# Unpublished or abandoned sessions still receive hourly correction checks after this
# window. It covers a 24-hour endurance race and the initial publication delay.
FAST_WINDOW = 36 * 3600
F1_KEYS = {'FirstPractice':'practice1', 'SecondPractice':'practice2', 'ThirdPractice':'practice3',
           'Qualifying':'qualifying', 'SprintQualifying':'sprint-qualifying',
           'SprintShootout':'sprint-qualifying', 'Sprint':'sprint', 'Race':'results'}


def utc_stamp(value):
    if not value or not isinstance(value, str):
        return None
    try:
        value = datetime.fromisoformat(value.replace('Z','+00:00'))
        return value.timestamp() if value.tzinfo else None
    except (ValueError, OverflowError):
        return None


def session_id(name):
    if str(name).strip().lower() in ('free practice','practice'):
        return 'practice'
    name = re.sub(r'[ _-]+', '-', str(name).strip().lower()).replace('free-practice','practice')
    if name in ('e-prix', 'e-prix-unleashed'):
        return 'race'
    return re.sub(r'^(?:fp|练习赛|practice)-?(\d+)$', r'practice\1', name)


def official_sheet(sheet, series=None):
    source = unquote(sheet.get('source') or '').lower()
    if not sheet.get('rows') or sheet.get('classificationStatus') == 'provisional' or 'provisional' in source:
        return False
    host = urlsplit(source).hostname or ''
    if series == 'f1':
        leader = next((r for r in sheet['rows'] if str(r.get('position')) == '1'), {})
        return (host == 'www.formula1.com' and str(leader.get('laps', '')).isdigit()
                and int(leader['laps']) > 0 and re.fullmatch(r'\d+:\d{2}\.\d+', leader.get('time') or '') is not None)
    if series in ('f2', 'f3'):
        return sheet.get('classificationStatus') == 'final' and host in ('www.fia.com','api.fia.com','www.fiaformula'+series[1]+'.com')
    if sheet.get('classificationStatus') == 'final':
        return True
    return host in ('www.formula1.com', 'api.fia.com', 'www.fiaformula2.com','www.fiaformula3.com',
                    'www.indycar.com', 'files.alkamelcloud.com', 'd112sbqg9gqc2x.cloudfront.net')


def open_sessions(slots, now):
    return any(not final and 0 <= now - start < FAST_WINDOW for start, final in slots)


def next_delay(slots, now, idle, fast):
    if open_sessions(slots, now):
        return fast
    return min([idle] + [max(1,start-now) for start,_ in slots if start > now])


def sheet_ids(db, scope, key):
    row = db.execute('SELECT body FROM practice_results WHERE scope=? AND event=?',(scope,key)).fetchone()
    if not row:
        return set()
    series = scope.split('/')[1]
    return {session_id(s.get('sessionKey') or s.get('label')) for s in json.loads(row[0]) if official_sheet(s, series)}


def f1_result_evidence(kind, rows):
    leader = next((r for r in rows if str(r.get('position')) == '1'), {})
    if kind in ('qualifying','sprint-qualifying'):
        return bool(leader.get('Q1') or leader.get('Q2') or leader.get('Q3'))
    return bool(str(leader.get('laps','')).isdigit() and int(leader['laps']) > 0
                and leader.get('Time', {}).get('time'))


def cancelled(item):
    return bool(item.get('cancelled')) or str(item.get('status', '')).lower() in ('cancelled','canceled')


def delayed(item):
    return str(item.get('status','')).lower() in ('delayed','postponed')


def official_f1_archive(kind, body):
    field = {'results':'Results','sprint':'SprintResults','qualifying':'QualifyingResults',
             'sprint-qualifying':'SprintQualifyingResults'}.get(kind)
    races = json.loads(body).get('MRData', {}).get('RaceTable', {}).get('Races', [])
    if not field or len(races) != 1 or races[0].get('classificationStatus') == 'provisional':
        return False
    rows=races[0].get(field, [])
    if kind in ('qualifying','sprint-qualifying') and not any(r.get('Q3') for r in rows) and races[0].get('classificationStatus')!='final':
        return False
    return f1_result_evidence(kind, rows)


def formula_signals(root, series):
    path = Path(root)/'session-watch.sqlite3' if root else None
    if path is None or not path.is_file():
        return {}
    with closing(sqlite3.connect(path.resolve().as_uri()+'?mode=ro',uri=True,timeout=2)) as watch:
        row=watch.execute('SELECT state FROM checkpoints WHERE series=?',(series,)).fetchone()
    return json.loads(row[0]).get('formulaSignals', {}) if row else {}


def signal_slot(start, final, signal, now):
    if signal and 0 <= now-signal['at'] < FAST_WINDOW:
        phase=signal['phase']
        if phase in ('delayed','cancelled'):
            return None
        if phase=='started':
            start=signal['at']
        elif phase=='official' or signal.get('published'):
            final=True
    return start,final


def f1_slots(db, year, now, only_round=None, root=None, signals=None):
    if signals is None:
        signals=formula_signals(root,'f1')
    row = db.execute('SELECT body FROM cache WHERE key=?',
                     (f'/ergast/f1/{year}/races.json?limit=100&offset=0',)).fetchone()
    if not row and db.execute("SELECT 1 FROM sqlite_master WHERE name='f1_schedules'").fetchone():
        row = db.execute('SELECT body FROM f1_schedules WHERE year=?',(year,)).fetchone()
    slots = []
    for race in json.loads(row[0])['MRData']['RaceTable']['Races'] if row else []:
        number = int(race['round'])
        if (only_round and number != only_round) or cancelled(race):
            continue
        final = None
        for field, key in F1_KEYS.items():
            session = race if field == 'Race' else race.get(field,{})
            start = utc_stamp(session.get('date','')+'T'+session.get('time',''))
            if start is None or start < now - FAST_WINDOW or cancelled(session):
                continue
            signal=signals.get(f'{year}-{number}/{key}')
            if (delayed(session) or delayed(race)) and (not signal or signal['phase'] not in ('started','finished','official')):
                continue
            if start>now:
                slot=signal_slot(start,False,signal,now)
                if slot is not None:
                    slots.append(slot)
                continue
            if final is None:
                final = {kind:fetched for kind,body,fetched in db.execute(
                    'SELECT kind,body,fetched FROM f1_archive WHERE year=? AND round=? AND count>0 AND source LIKE ?',
                    (year,number,'https://www.formula1.com/%')) if official_f1_archive(kind, body)}
                final.update(dict.fromkeys(sheet_ids(db,f'practice/f1/{year}',f'f1:{year}:{number}'), float('inf')))
            slot=signal_slot(start,final.get(key, 0) >= start,signal,now)
            if slot is not None:
                slots.append(slot)
    return slots


def regional_slots(db, root, series, year, now, only_event=None, signals=None):
    label = f'{year-1}-{year}' if series == 'fe' else str(year)
    key = f'/series/fe/season-{year-2014}' if series == 'fe' else f'/series/{series}/{year}'
    row = db.execute('SELECT body FROM cache WHERE key=?',(key,)).fetchone()
    doc = json.loads(row[0]) if row else {}
    events = doc.get('events',[])
    if series not in ('f2','f3'):
        calendar = published_calendar(series,label,key)
        if calendar:
            announced = json.loads(calendar)['events']
            covered = {e.get('round') for e in events}
            events.extend(e for e in announced if e.get('round') not in covered)
            doc['events'] = events
    starts, finished = {}, set()
    verified_junior = {}
    signal_keys = {}
    cancelled_sessions=set()
    if series in ('f2','f3'):
        if signals is None:
            signals = formula_signals(root,series)
        known = junior_weekends().get((series,str(year)), (None,{}))[1]
        rounds = {r['id']:r for r in known.values()}
        for event, current in junior_discovery.read(db,series,year).items():
            previous = rounds.get(event,{})
            if not current.get('sessions') and (previous.get('startDate'),previous.get('endDate')) == (
                    current.get('startDate'),current.get('endDate')):
                current = dict(current,sessions=previous.get('sessions',[]))
            rounds[event] = current
        for event, r in rounds.items():
            if only_event and event != only_event:
                continue
            sessions = r.get('sessions', [])
            cancelled_sessions.update((r['round'],session_id(s['id'])) for s in sessions if cancelled(r) or cancelled(s))
            if cancelled(r):
                continue
            sessions = [s for s in sessions if not cancelled(s)]
            times = [s.get('startAtUtc') for s in sessions if s.get('startAtUtc')]
            if len(set(times)) != len(times):
                continue
            for s in sessions:
                start = utc_stamp(s.get('startAtUtc'))
                if start is not None and start >= now - FAST_WINDOW:
                    sid = session_id(s['id'])
                    signal_key=f"{year}-{r['round']}/{sid}"
                    if (delayed(r) or delayed(s)) and (signals.get(signal_key,{}).get('phase') not in ('started','finished','official')):
                        cancelled_sessions.add((r['round'],sid))
                        continue
                    starts[event,sid] = start
                    signal_keys[event,sid] = signal_key
                    verified_junior[r['round'],sid] = start
        by_source = {r.get('sourceUrl'):event for event,r in rounds.items() if r.get('sourceUrl')}
    else:
        by_source = {}
    clock = Path(root)/'session-clocks'/f'{series}-{year}.json'
    catalog = json.loads(clock.read_bytes()) if clock.exists() else []
    if series == 'wec':
        catalog = [r for r in catalog if 'fiawec.com/en/race/' not in r.get('source','')
                   or len(set(r['sessions'].values())) == len(r['sessions'])]
    if catalog and events:
        events = session_clocks.attach(doc,catalog,series)['events']
    bulletins = set()
    watch_db = Path(root)/'session-watch.sqlite3'
    if series in ('fe','wec') and watch_db.exists():
        # The timing provider can publish the final PDF separately from its CSV.
        with closing(sqlite3.connect(watch_db.resolve().as_uri()+'?mode=ro',uri=True)) as watch:
            bulletins = {(event,session_id(session)) for event,session in watch.execute(
                "SELECT event,session FROM bulletins WHERE series=? AND transition='final' AND source_at>=?",
                (series,now-FAST_WINDOW))}
    for e in events:
        if e.get('status') == 'cancelled':
            continue
        event = by_source.get(e.get('calendarSource'), e.get('id'))
        if not event or only_event and event != only_event:
            continue
        bulletin_events = {f"{series}:{label}:{e.get('round')}"}
        if series == 'fe':
            # The timing reports use the ending year, the season feed uses the cross-year label.
            bulletin_events.add(f"fe:{year}:{e.get('round')}")
        for s in e.get('raceSchedule',[]):
            if s.get('cancelled'):
                continue
            sid = session_id(s['id'])
            if (e.get('round'),sid) in cancelled_sessions:
                continue
            start = verified_junior.get((e.get('round'),sid),utc_stamp(s.get('startAtUtc')))
            if start is not None and start >= now - FAST_WINDOW:
                starts[event,sid] = start
                if any((identity,sid) in bulletins for identity in bulletin_events):
                    finished.add((event,sid))
        if e.get('status') == 'completed' and e.get('classification') and e.get('classificationStatus') != 'provisional':
            source = unquote(e.get('source') or doc.get('source','')).lower()
            if e.get('classificationStatus') == 'final' or (series not in ('f2','f3') and source and 'provisional' not in source and
                urlsplit(source).hostname in ('www.fia.com','www.fiaformula2.com','www.fiaformula3.com')):
                finished.update((event,session_id(s['id'])) for s in e.get('sessions',[]) if s.get('status') == 'completed')
        qualifying_source=unquote(e.get('qualifyingSource') or '').lower()
        if e.get('qualifyingClassification') and qualifying_source and 'provisional' not in qualifying_source:
            if (series not in ('f2','f3') or e.get('qualifyingClassificationStatus')=='final'
                    or (urlsplit(qualifying_source).hostname=='www.fia.com' and 'final' in qualifying_source and qualifying_source.endswith('.pdf'))):
                finished.add((event,'qualifying'))
    for event in {e for (e,k),t in starts.items() if t <= now}:
        finished.update((event,k) for k in sheet_ids(db,f'practice/{series}/{label}',event))
    # Some providers add the meeting to their results list only after the
    # first classification appears. Its verified calendar can already be live.
    if not only_event:
        attached = {(k,t) for (_,k),t in starts.items()}
        cancelled_days = {e.get('date') for e in events if e.get('status') == 'cancelled'}
        for r in catalog:
            if r.get('day') in cancelled_days:
                continue
            for sid, value in r.get('sessions',{}).items():
                start = utc_stamp(value)
                key = session_id(sid)
                if (r.get('round'),key) in verified_junior or (r.get('round'),key) in cancelled_sessions:
                    continue
                if start is not None and start >= now-FAST_WINDOW and (key,start) not in attached:
                    starts[(r.get('day'),r.get('venue')),key] = start
    by_start = {}
    for identity,start in starts.items():
        signal = (signals or {}).get(signal_keys.get(identity))
        resolved=signal_slot(start,identity in finished,signal,now)
        if resolved is None:
            continue
        start, final = resolved
        slot = (start,identity[1])
        by_start[slot] = by_start.get(slot,False) or final
    return [(start,final) for (start,_),final in by_start.items()]


def slots_for(db, root, series, year, now, only_event=None, signals=None):
    if series == 'f1':
        return f1_slots(db,year,now,only_event,root,signals)
    return regional_slots(db,root,series,year,now,only_event,signals)
