"""Collect finished practice sessions; publish per-event corrections to SQLite or a HAP snapshot."""
import argparse
import datetime as dt
import json
import logging
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote
from zoneinfo import ZoneInfo
from bs4 import BeautifulSoup
import requests

from collect import fe_event, get, indy_jobs, indy_rows, OUT, RAW, ROOT, timing_csv, wec_jobs
from junior import practice_page

BACKEND = Path(os.environ.get('GRIDWALK_BACKEND', ROOT/'backend'))
sys.path.insert(0,str(BACKEND))
from result_updates import import_practice
from published_data import published_calendar
from verified_archive import track_live
from session_cadence import open_sessions, regional_slots
from season_window import last_year
import junior_discovery


def finished(series, year, db, today):
    if series in ('f2','f3'):
        file = BACKEND/'calendar-source.json'
        if not file.exists():
            file = ROOT/'tools/junior-calendar/calendar-source.json'
        seasons = json.loads(file.read_bytes())['seasons']
        cutoff = (dt.date.fromisoformat(today) + dt.timedelta(days=1)).isoformat()
        reviewed = next((s for s in seasons if s['season']==year and s['series'].lower()==series),None)
        known={r['id']:r for r in reviewed['rounds']} if reviewed else {}
        if db and (not reviewed or year >= int(today[:4])-1):
            for key,row in junior_discovery.refresh(db,series,year,get,time.time()).items():
                prior=known.get(key,{})
                merged={**prior,**row}
                if not row.get('sessions') and (prior.get('startDate'),prior.get('endDate')) == (
                        row.get('startDate'),row.get('endDate')):
                    merged['sessions']=prior.get('sessions',[])
                known[key]=merged
        rounds=known.values()
        return {r['id']:r for r in rounds if r.get('startDate','9999')<=cutoff and r.get('status')!='cancelled'}
    label = f'{year-1}-{year}' if series=='fe' else str(year)
    if db:
        api = f'/series/fe/season-{year-2014}' if series=='fe' else f'/series/{series}/{year}'
        record = db.execute('SELECT body FROM cache WHERE key=?',(api,)).fetchone()
        announced = published_calendar(series, label, api)
        meeting = json.loads(record[0]) if record else {'events': []}
        if announced:
            known_ids = {e['id'] for e in meeting['events']}
            meeting['events'].extend(e for e in json.loads(announced)['events'] if e['id'] not in known_ids)
    else:
        file = RAW/'offline'/f'series-{series}-{label}.json'
        if not file.exists():
            return {}
        meeting = json.loads(file.read_bytes())
    eligible = {}
    for e in meeting['events']:
        if e.get('status') == 'cancelled' or (len(e['id'].split(':')) != 3 and ':calendar:' not in e['id']):
            continue
        end = e.get('weekendEndDate') or e.get('date')
        if not end:
            continue
        # The official sheet is the evidence of results. This window only decides when to look.
        indy500 = series == 'indycar' and '500' in e['name'] and any(
            name in e['name'].lower() for name in ('indianapolis', '印第安纳', '印地'))
        lead = 18 if indy500 else 3 if series == 'indycar' else 7
        first = e.get('weekendStartDate')
        if not first or first == end:
            first = (dt.date.fromisoformat(end)-dt.timedelta(days=lead)).isoformat()
        if first <= today:
            eligible[e['id']] = {**e, 'startDate':first, 'endDate':end}
    return eligible


def junior_board(series, year, event):
    # Match the current weekend by series, year and venue before reading names.
    slug = event['sourceUrl'].rstrip('/').rsplit('/', 1)[-1]
    venues = [slug] + {'monte-carlo': ['monaco'], 'barcelona-catalunya': ['barcelona']}.get(slug, [])
    venue = '(?:' + '|'.join('[-_ ]'.join(re.escape(word) for word in name.split('-')) for name in venues) + ')'
    board = 'https://www.fia.com/documents/championship/championships/' + (
        'formula-2-championship-44' if series == 'f2' else 'fia-formula-3-championship-1012')
    page = BeautifulSoup(get(board), 'html.parser')
    prefix = rf'/system/files/decision-document/{year}_{venue}_event_-_{series}_'
    today = dt.datetime.now(dt.timezone.utc).date()
    if (event.get('endDate') and dt.date.fromisoformat(event['startDate']) <= today <=
            dt.date.fromisoformat(event['endDate']) + dt.timedelta(days=7)
            and not page.find('a', href=re.compile(prefix, re.I))):
        # Once a new round opens the championship landing page collapses earlier weekends.
        page = BeautifulSoup(get('https://www.fia.com/documents/list/event/' + quote(slug.replace('-', ' ').title())), 'html.parser')
    return page, prefix


def has_final_race_gaps(sheet):
    if sheet.get('classificationStatus') != 'final':
        return False
    classified = [r for r in sheet.get('rows', []) if r.get('position', '').isdigit()
                  and int(r['position']) > 1 and r.get('status', '').upper() not in ('DNF', 'DNS', 'DSQ', 'DQ', 'NC')]
    return bool(classified) and all(r.get('gap') for r in classified)


def junior_documents(series, event, board, previous, failures=None):
    """Only download a classification if its FIA document number or publication revision advanced."""
    from junior_race_pdf import classification, newer, revision, session_document, timed_classification
    from watch_formula import docs_clock
    page, prefix = board
    known = {s['id']: s for s in event['sessions'] if not s.get('cancelled')}
    year = event['startDate'][:4]
    candidates = {}
    for link in page.select('a[href]'):
        match = re.fullmatch(prefix + r'(.+)', link['href'], re.I)
        if not match:
            continue
        identity = session_document(match[1])
        if not identity or identity[0] not in known:
            continue
        key = identity[0]
        document = re.match(r'Doc\s+(\d+)\b', link.get_text(' ', strip=True), re.I)
        stamp = link.select_one('.date-display-single')
        if not document or not stamp:
            continue
        try:
            published = int(docs_clock(stamp.get_text(strip=True)))
        except ValueError:
            continue
        sheet = dict(sessionKey=key, round=event['round'], label=known[key]['label'],
                     source='https://www.fia.com' + link['href'], classificationStatus='final',
                     fiaDocument=int(document[1]), fiaPublishedAt=published)
        candidate = revision(sheet, series, year)
        saved = revision(previous.get(key), series, year)
        if candidate and (not saved or newer(candidate, saved)) and (
                key not in candidates or newer(candidate, candidates[key][0])):
            candidates[key] = (candidate, sheet)
    for key, (_, sheet) in candidates.items():
        try:
            pdf = get(sheet['source'])
            if len(pdf) > 4_000_000 or not pdf.startswith(b'%PDF-'):
                raise ValueError('Invalid FIA PDF')
            text = subprocess.run(['pdftotext', '-layout', '-', '-'], input=pdf, capture_output=True,
                                  check=True, timeout=12).stdout.decode()
            cover = text.partition('\f')[0]
            document = re.search(r'\bDocument\s*:?\s*(\d+)\b', cover, re.I)
            if not document or int(document[1]) != sheet['fiaDocument'] or not re.search(r'Timekeeper\s*:', text, re.I):
                raise ValueError('Incomplete or mismatched FIA document')
            minimum = 24 if series == 'f3' else 18
            if key.startswith('qualifying-') and key[-1] in 'ab':
                minimum //= 2
            if '-race' in key:
                entries = classification(text, minimum, strict=True)
                rows = []
                for r in entries:
                    row = dict(position=str(r['position']) if r['position'] else r['result'], drivers=r['drivers'][0],
                               number=r['number'], team=r['team'], group='', laps=str(r['laps']) if r['laps'] is not None else '',
                               time=r['time'], gap=r['gap'] if r['position'] != 1 else '', status=r['result'])
                    if r['points'] is not None:
                        row['racePoints'] = r['points']
                    rows.append(row)
            else:
                rows = timed_classification(text, minimum)
            start = known[key].get('startAtUtc')
            if not start:
                continue
            day = known[key].get('localDate', '')
            if not day and event.get('timeZone'):
                local = dt.datetime.fromisoformat(start.replace('Z','+00:00')).astimezone(ZoneInfo(event['timeZone']))
                day = local.date().isoformat()
            yield dict(sheet, date=day, startAtUtc=start, timeSource=event['sourceUrl'], rows=rows)
        except (OSError, ValueError, subprocess.SubprocessError) as err:
            if failures is not None:
                failures.add(key)
            logging.warning('%s %s FIA document: %s', event['id'], key, err)


def junior_entry_sheet(series, year, event, board=None):
    page, prefix = board or junior_board(series, year, event)
    pattern = re.compile(prefix + r'[a-z_]*entry_list[a-z_0-9-]*\.pdf', re.I)
    link = next((a['href'] for a in page.select('a[href]') if pattern.fullmatch(a['href'])), None)
    if not link:
        return None
    url = 'https://www.fia.com' + link
    pdf = get(url)
    if len(pdf) > 4000000 or not pdf.startswith(b'%PDF-'):
        raise ValueError('Invalid entry list document')
    text = subprocess.run(['pdftotext','-layout','-','-'], input=pdf, capture_output=True, check=True, timeout=12).stdout.decode()
    rows = []
    for line in text.splitlines():
        item = re.fullmatch(r'\s*(\d{1,3})\s+(.+?)\s{2,}[A-Z]{3}\s{2,}(.+?)\s*', line)
        if item:
            number, name, team = item.groups()
            rows.append(dict(number=number,drivers=name.strip(),team=team.strip(),group='',position='',time='',laps='',gap=''))
    if len(rows) < 10 or len(set(r['number'] for r in rows)) != len(rows):
        raise ValueError('Incomplete entry list')
    return dict(sessionKey='entries',label='参赛名单',source=url,date=event['startDate'],rows=rows)


def junior_poles(series, event, board, entrants):
    page, prefix = board
    if int(event['startDate'][:4]) < 2022:
        return
    pattern = re.compile(prefix + r'race_\d+_feature(?:_([12]))?_-_(amended_)?(final|provisional)_(?:starting_)?grid(?:_v(\d+))?\.pdf', re.I)
    grids = {}
    for a in page.select('a[href]'):
        match = pattern.fullmatch(a['href'])
        if not match:
            continue
        race = 'feature-race' + ('-' + match[1] if match[1] else '')
        if not any(s['id'] == race for s in event['sessions']):
            continue
        priority = (match[3].lower() == 'final', bool(match[2]), int(match[4] or 1))
        if race not in grids or priority > grids[race][0]:
            grids[race] = (priority, 'https://www.fia.com' + a['href'])
    for race, (priority, url) in grids.items():
        pdf = get(url)
        if len(pdf) > 4000000 or not pdf.startswith(b'%PDF-'):
            continue
        text = subprocess.run(['pdftotext','-layout','-','-'],input=pdf,capture_output=True,check=True,timeout=12).stdout.decode()
        row = pole_grid_entry(text, entrants['rows'])
        if row:
            final = priority[0]
            yield dict(sessionKey=race+('-pole' if final else '-provisional-pole'),round=event['round'],
                       label='主赛杆位' if final else '主赛杆位（暂定发车表）',date=event['startDate'],
                       source=url,rows=[{**row,'position':'1','polePoints':2}])


def pole_grid_entry(text, entrants):
    # The position marker can be on the team line underneath the driver.
    lines = text.partition('\f')[2].splitlines()
    for index, line in enumerate(lines):
        slot = re.match(r'^ {0,24}1\s+(.*)', line)
        if not slot:
            continue
        for candidate in (slot[1].lstrip(), lines[index-1].lstrip() if index else ''):
            driver = re.match(r'^(\d{1,3})\s+(\S+(?: \S+)*)', candidate)
            if driver:
                matches = [r for r in entrants if r['number'] == driver[1] and
                           r['drivers'].split()[-1].casefold() in driver[2].casefold().split()]
                if len(matches) == 1:
                    return matches[0]
        return None
    return None


def junior_lap_limits(series, year, event, board):
    page, _ = board
    venue = re.escape(event['sourceUrl'].rstrip('/').rsplit('/', 1)[-1]).replace(r'\-', '[-_ ]')
    pattern = re.compile(rf'/system/files/(?:decision-document|documents)/[^/]*{year}[_-]{venue}[_-]event[_-][^/]*\.pdf', re.I)
    for a in page.select('a[href]'):
        path = a['href']
        if not pattern.fullmatch(path) or 'visa' not in path.lower() or not re.search(rf'\b{series}\b', path.lower().replace('_', ' ')):
            continue
        source = 'https://www.fia.com' + path
        pdf = get(source)
        if len(pdf) > 4000000 or not pdf.startswith(b'%PDF-'):
            continue
        content = subprocess.run(['pdftotext','-layout','-','-'], input=pdf, capture_output=True, check=True, timeout=12).stdout.decode()
        limits = {}
        # The licence can spell out "Twenty-three (23) laps". Stop before
        # the appended timetable, which lists races from other championships.
        section = re.search(r'Number of laps for (?:the )?Races\b(.{0,550})', content, re.I | re.S)
        if not section:
            continue
        label = r'\b(Sprint|Feature)\s+Race(?:\s+([12]))?\s*[=:–-]?\s*(?:[A-Za-z -]+\s*\()?'+r'(\d{1,2})\)?\s+laps\b'
        for race, number, laps in re.findall(label, section[1], re.I):
            key = race.lower() + '-race' + ('-' + number if number else '')
            if key in limits and limits[key] != int(laps):
                return {}, ''
            limits[key] = int(laps)
        if limits:
            return limits, source
    return {}, ''


def official_junior_sheets(series, year, event, board=None):
    url = event['sourceUrl']
    if not url.startswith(f'https://www.fiaformula{series[1]}.com/en/racing/{year}/'):
        return
    page = BeautifulSoup(get(url), 'html.parser')
    packets = []
    for script in page.select('script'):
        text = script.string or ''
        if text.startswith('self.__next_f.push('):
            packet = json.loads(text[len('self.__next_f.push('):-1])
            if len(packet) > 1 and isinstance(packet[1], str):
                packets.append(packet[1])
    payload = ''.join(packets)
    decoder = json.JSONDecoder()
    api = None
    for match in re.finditer(r'"api":\{', payload):
        config, _ = decoder.raw_decode(payload[match.end()-1:])
        if config.get('baseUrl') == 'https://api.formula1.com' and config.get('endpoint',{}).get('results') == '/v2/core-fom-results':
            api = config
            break
    known = {s['id']:s for s in event['sessions']}
    seen = set()
    lap_limits = None
    lap_source = ''
    for match in re.finditer(r'\{"session":"[^"]+","shortName":', payload):
        s, _ = decoder.raw_decode(payload[match.start():])
        if s.get('state') != 'completed' or not s.get('isAvailable') or s.get('sessionType') not in ('Practice','Qualifying','Race'):
            continue
        key = s['shortName'].lower().replace('group a - qualifying','qualifying-a').replace('group b - qualifying','qualifying-b').replace(' ','-')
        value = s.get('value','')
        day = s['startTime'][:10]
        if key not in known or key in seen or not event['startDate'] <= day <= event['endDate'] or not re.fullmatch(
                rf'{series}/(?:practice|qualifying|race)\?meeting=\d+&session=\d+', value):
            continue
        rows = s.get('results')
        session_details = s
        if not rows and api:
            endpoint = 'https://api.formula1.com/v2/core-fom-results/' + value
            try:
                res = requests.get(endpoint,headers={'apikey':api['key']['public'],'locale':'en'},timeout=(8,20))
                res.raise_for_status()
                sheet = res.json()['sessionResults']
            except (requests.RequestException, ValueError, KeyError, TypeError) as err:
                logging.warning('%s %s unavailable: %s', event['id'], key, err)
                continue
            if not isinstance(sheet, dict):
                continue
            if any(sheet.get(k) != s.get(k) for k in ('state','startTime','sessionType','sessionNumber')):
                continue
            rows = sheet.get('results')
            session_details = sheet
        if not isinstance(rows, list) or not rows or not all(isinstance(r,dict) and
                r.get('racingNumber') is not None and isinstance(r.get('driverFirstName'),str) and
                isinstance(r.get('driverLastName'),str) for r in rows):
            continue
        entries = [dict(position=str(r.get('displayPosition') or r.get('positionValue') or ''),
                        number=str(r['racingNumber']),drivers=(r['driverFirstName']+' '+r['driverLastName']).strip(),
                        team=r.get('displayTeamName') or r.get('teamName') or '', group='',
                        time=str(r.get('classifiedTime') or r.get('raceTime') or ''),laps=str(r['lapsCompleted']) if r.get('lapsCompleted') is not None else '',
                        gap=str(r.get('gapToLeader') or '')) for r in rows]
        if entries[0]['position'] != '1' or (s['sessionType'] != 'Race' and not entries[0]['time']) or len({r['number'] for r in entries}) != len(entries):
            continue
        metadata = {}
        versions = {str(r.get('version') or '').lower() for r in rows}
        if versions - {'', 'final', 'provisional'}:
            continue
        metadata['classificationStatus'] = 'final' if versions == {'final'} else 'provisional'
        if s['sessionType'] == 'Race':
            for entry, row in zip(entries, rows):
                points = row.get('racePoints')
                if type(points) in (int, float) and 0 <= points < float('inf'):
                    entry['racePoints'] = points
                entry['teamKey'] = str(row.get('teamKey') or '')
                if row.get('completionStatusCode'):
                    entry['status'] = str(row['completionStatusCode'])
            distance = {}
            if entries[0]['laps'].isdigit():
                distance['completedLaps'] = int(entries[0]['laps'])
            # Meeting-level scheduledLapCount is the F1 grand prix, including on junior pages.
            scheduled = session_details.get('scheduledLapCount', s.get('scheduledLapCount'))
            if str(scheduled).isdigit() and int(scheduled) > 0:
                distance['scheduledLaps'] = int(scheduled)
            elif board and event.get('sourceUrl'):
                if lap_limits is None:
                    try:
                        lap_limits, lap_source = junior_lap_limits(series, year, event, board)
                    except (OSError, ValueError, subprocess.SubprocessError) as err:
                        logging.warning('%s race distances: %s', event['id'], err)
                        lap_limits = {}
                if key in lap_limits:
                    distance['scheduledLaps'] = lap_limits[key]
                    metadata['distanceSource'] = lap_source
            if distance:
                metadata['distance'] = distance
        for entry, row in zip(entries, rows):
            if row.get('driverReference'):
                entry['driverId'] = row['driverReference']
        if metadata.get('classificationStatus') == 'final':
            from junior_race_pdf import complete_document
            candidate = dict(metadata, rows=entries, sessionKey=key)
            if not complete_document(candidate,series) or s['sessionType'] == 'Race' and not has_final_race_gaps(candidate):
                metadata['classificationStatus'] = 'provisional'
        seen.add(key)
        label = known[key]['label']
        if metadata.get('classificationStatus') == 'provisional':
            label += ' · 暂定成绩'
        yield dict(round=event.get('round'),sessionKey=key,label=label,source=url,date=day,rows=entries,**metadata)


def fia_practice(series, year, event):
    venue=event['sourceUrl'].rstrip('/').rsplit('/',1)[-1]
    venue={'monte-carlo':'monaco'}.get(venue,venue)
    championship='formula-2-championship' if series=='f2' else 'fia-formula-3-championship'
    url=f'https://api.fia.com/events/{championship}/season-{year}/{venue}/session-classifications'
    page=BeautifulSoup(get(url),'html.parser')
    title=next(h for h in page.find_all(['h2','h3','h4','h5']) if h.get_text(strip=True).upper()=='PRACTICE RESULTS')
    trs=title.find_next('table').find_all('tr')
    headers=[c.get_text(' ',strip=True).lower() for c in trs[0].find_all(['th','td'])]
    rows=[]
    for tr in trs[1:]:
        fields=dict(zip(headers,tr.find_all('td')))
        if 'nr' not in fields:
            continue
        cells={k:v.get_text(' ',strip=True) for k,v in fields.items()}
        name=fields['driver'].select_one('.name')
        if not name or not cells['nr'].isdigit():
            raise ValueError('Incomplete FIA practice sheet')
        rows.append(dict(position=cells['pos'],number=cells['nr'],drivers=name.get_text(' ',strip=True),
                         team=cells['team'],group='',laps=cells['laps'],time=cells['best lap'],gap=cells['gap first']))
    if len(rows)<10 or len({r['number'] for r in rows})!=len(rows) or rows[0]['position']!='1':
        raise ValueError('Incomplete FIA classification')
    return url,rows


def early_indy_sessions(projected):
    from watch_indycar import ACTIVITY, DETAIL, nearby, read_json, sequence
    activity = read_json(ACTIVITY)
    active = nearby(activity, time.time())
    for event in sequence(activity['trackactivity']['event']):
        eid = str(event.get('eventid') or '')
        dates = {str(s.get('startdatetime', ''))[:10] for s in sequence((event.get('sessions') or {}).get('session'))
                 if s.get('sessiontype') == 'R' and re.match(r'^\d{4}-\d{2}-\d{2}', str(s.get('startdatetime', '')))}
        matches = [e for e in projected if e['endDate'] in dates]
        if len(matches) != 1:
            continue
        calendar = matches[0]
        for sid, (session, official) in active.items():
            if session['eventId'] == eid and official and session['kind'] in ('practice','qualifying'):
                for key in (calendar['id'], f"indycar:{calendar['endDate'][:4]}:{eid}"):
                    yield key, session['sessionName'], '', DETAIL + sid


def read_sheets(series, year, events, stored=None, targeted=False, checked=None):
    if series in ('f2','f3'):
        for key,event in events.items():
            existing = (stored or {}).get(key, {})
            complete = bool(event['sessions']) and all(s.get('cancelled') or existing.get(s['id'], {}).get('fiaDocument')
                                                       for s in event['sessions'])
            board = None
            try:
                board = junior_board(series,year,event)
                if not targeted and not complete and dt.date.today() <= dt.date.fromisoformat(event['endDate']) + dt.timedelta(days=7):
                    entries = junior_entry_sheet(series,year,event,board)
                    if entries:
                        yield key,entries
                        for pole in junior_poles(series,event,board,entries):
                            yield key,pole
            except (ValueError,KeyError,OSError,subprocess.SubprocessError) as err:
                logging.warning('%s documents: %s', key, err)
            official = {}
            if not complete:
                try:
                    for sheet in official_junior_sheets(series, year, event, board):
                        official[sheet['sessionKey']] = sheet
                except (ValueError,KeyError,OSError,TypeError) as err:
                    logging.warning('%s official results: %s',key,err)
            if board:
                from junior_race_pdf import preserve_driver_keys
                failures = set()
                for sheet in junior_documents(series, event, board, existing, failures):
                    sid = sheet['sessionKey']
                    official[sid] = preserve_driver_keys(sheet, official.get(sid, {}))
                if checked is not None and not failures:
                    checked.add(key)
            for sheet in official.values():
                yield key,sheet
            if targeted or complete:
                continue
            expected = {s['id'] for s in event['sessions'] if s['id'].startswith(('practice','qualifying'))}
            if expected and expected <= official.keys():
                continue
            try:
                try:
                    url,rows=fia_practice(series,year,event)
                    sessions=[('Practice',rows)]
                except (KeyError,ValueError,StopIteration,OSError,AttributeError):
                    url = f'https://f1pedia.com/en/{series}/{year}/{event["round"]}'
                    day,sessions = practice_page(get(url))
                    start = dt.date.fromisoformat(event['startDate'])-dt.timedelta(days=3)
                    if not start <= dt.date.fromisoformat(day) <= dt.date.fromisoformat(event['endDate']):
                        sessions = []
                times=[s['startAtUtc'] for s in event['sessions'] if s['id']=='practice' and s.get('startAtUtc')]
                date = ''
                if len(times)==1 and event.get('timeZone'):
                    date=dt.datetime.fromisoformat(times[0].replace('Z','+00:00')).astimezone(ZoneInfo(event['timeZone'])).date().isoformat()
                for label,rows in sessions:
                    session_key = 'practice' if len(sessions)==1 else label
                    if session_key not in official:
                        yield key,dict(label=label,date=date,source=url,rows=rows,sessionKey=session_key)
            except Exception as err:
                logging.warning('%s: %s', key,err)
            try:
                url = f'https://f1pedia.com/en/{series}/{year}/{event["round"]}'
                day,tables = practice_page(get(url), r'qual')
                if not event['startDate'] <= day <= event['endDate']:
                    continue
                for label,rows in tables:
                    suffix = label.lower().split()[1:]
                    session_key = '-'.join(['qualifying'] + suffix)
                    if session_key not in official:
                        yield key,dict(label=label,date='',source=url,rows=rows,sessionKey=session_key)
            except Exception as err:
                logging.warning('%s qualifying: %s', key, err)
        return
    if series=='fe':
        jobs = []
        for e in events.values():
            try:
                jobs.extend(fe_event(e))
            except Exception as err:
                logging.warning('%s: %s',e['id'],err)
    elif series == 'indycar':
        try:
            jobs = list(indy_jobs(events))
        except (ValueError, KeyError, OSError) as err:
            logging.warning('INDYCAR results directory: %s', err)
            jobs = []
        projected = [e for e in events.values() if ':calendar:' in e['id'] and e['endDate'] >= dt.datetime.now(dt.timezone.utc).date().isoformat()]
        if projected:
            try:
                jobs.extend(early_indy_sessions(projected))
            except (ValueError, KeyError, OSError) as err:
                logging.warning('INDYCAR active weekend: %s', err)
    else:
        jobs = wec_jobs(events)
    for key,label,day,url in jobs:
        if not url:
            continue
        try:
            rows,day = indy_rows(url) if series=='indycar' else (timing_csv(url),day)
            if rows:
                sheet = dict(label=label,date=day,source=url,rows=rows)
                if series == 'wec' and re.match(r'Qualifying|Hyperpole', label, re.I):
                    sheet['sessionKey'] = re.sub(r'[^a-z0-9]+', '-', label.lower()).strip('-')
                if series == 'indycar' and re.search(r'qualif|fast (?:six|6|12)',label,re.I):
                    sheet['sessionKey'] = 'qualifying' if re.fullmatch(r'(?:combined )?qualif(?:ying|ications?)',label,re.I) else re.sub(r'[^a-z0-9]+','-',label.lower().replace('qualifications','qualifying')).strip('-')
                yield key,sheet
                if series == 'fe' and ':calendar:' in key:
                    yield f"fe:{year-1}-{year}:{events[key]['round']}",sheet
        except Exception as err:
            logging.warning('%s %s: %s',key,label,err)


def stored_sheets(db, series, year, key):
    row = db.execute('SELECT body FROM practice_results WHERE scope=? AND event=?',
                     (f'practice/{series}/{year}',key)).fetchone()
    return {s.get('sessionKey') or 'practice':s for s in json.loads(row[0])} if row else {}


def collect_event(series, year, event_id, session_id, db):
    """Check the one officially identified session without refreshing a calendar or another event."""
    from meeting_dates import junior_weekends
    if series not in ('f2','f3'):
        raise ValueError('Targeted reads require a junior series')
    known = {r['id']:r for r in junior_weekends().get((series,str(year)),(None,{}))[1].values()}
    for key, live in junior_discovery.read(db,series,year).items():
        prior = known.get(key, {})
        known[key] = {**prior, **live}
        if not live.get('sessions') and all(prior.get(k) == live.get(k) for k in ('startDate','endDate')):
            known[key]['sessions'] = prior.get('sessions', [])
    event_id = event_id.replace('_','-')
    matches = [r for r in known.values() if event_id in (r['id'],r['id'].removeprefix(series+'-'), f"{year}-{r['round']}")]
    if len(matches) != 1 or matches[0].get('status') == 'cancelled':
        return False
    event = matches[0]
    sessions = [s for s in event.get('sessions',[]) if s['id'] == session_id and not s.get('cancelled')]
    if len(sessions) != 1:
        return False
    key = event['id']
    current = stored_sheets(db,series,year,key)
    if current.get(session_id, {}).get('classificationStatus') == 'final':
        return True
    for _,sheet in read_sheets(series,year,{key:dict(event,sessions=sessions)}, {key:current}, targeted=True):
        with db:
            import_practice(db,series,str(year),{key:[sheet]})
            track_live(db, f'practice/{series}/{year}')
    return stored_sheets(db,series,year,key).get(session_id,{}).get('classificationStatus') == 'final'


def next_revision_check(first, last):
    for delay in (3600, 6*3600, 86400):
        if first + delay > last:
            return first + delay
    return last + 7*86400


def collect(series,year,database=None):
    label = f'{year-1}-{year}' if series=='fe' else str(year)
    today = dt.datetime.now(dt.timezone.utc).date().isoformat()
    events = finished(series,year,database,today)
    stored = {}
    junior = series in ('f2','f3')
    if database:
        scope = f'practice/{series}/{label}'
        if database.execute('SELECT 1 FROM practice_results WHERE scope=? LIMIT 1',(scope,)).fetchone():
            with database:track_live(database,scope)
        now = time.time()
        prefix = f'practice-check:{series}-{year}-' if series in ('f2','f3') else f'practice-check:{series}:{label}:'
        attempts = dict(database.execute('SELECT key,value FROM state WHERE key GLOB ?', (prefix + '*',)))
        finals = dict(database.execute('SELECT key,value FROM state WHERE key GLOB ?', (f'practice-fia-final:{series}-{year}-*',))) if junior else {}
        reviews = dict(database.execute('SELECT key,value FROM state WHERE key GLOB ?', (f'practice-fia-reviewed:{series}-{year}-*',))) if finals else {}
        due = []
        for key,e in events.items():
            age = (dt.date.fromisoformat(today)-dt.date.fromisoformat(e.get('endDate') or e['date'])).days
            recent = age < 14
            last = attempts.get('practice-check:'+key,0)
            end = e.get('endDate') or e['date']
            complete_at = finals.get('practice-fia-final:'+key)
            if complete_at:
                last_review = reviews.get('practice-fia-reviewed:'+key,complete_at)
                if now >= next_revision_check(complete_at, last_review) and now-last >= 900:
                    due.append((1,last,end,key))
                continue
            active = False
            if recent and age >= -18:
                from cache_database import DATA_ROOT
                active = open_sessions(regional_slots(database, DATA_ROOT, series, year, now, key), now)
            if now-last > (240 if active else 3600 if recent else 7*86400):
                due.append((0 if active else 1 if recent else 2,last,end,key))
        selected=sorted(due)[:3]
        events={key:events[key] for _,_,_,key in selected}
        if junior:
            stored = {key:stored_sheets(database,series,year,key) for key in events}
        with database:
            database.executemany('INSERT OR REPLACE INTO state VALUES (?,?)',
                                 [('practice-check:'+k,now) for k in events])
    if not events:
        return
    results={}
    changed = 0
    checked = set()
    for key,sheet in read_sheets(series,year,events,stored,checked=checked):
        if database:
            with database:
                changed += import_practice(database,series,label,{key:[sheet]})
                track_live(database, f'practice/{series}/{label}')
        else:
            results.setdefault(key,[]).append(sheet)
    if database:
        if junior:
            for key,event in events.items():
                current = stored_sheets(database,series,year,key)
                session_ids = [s['id'] for s in event.get('sessions',[]) if not s.get('cancelled')]
                stamps = [current.get(sid,{}).get('fiaPublishedAt') or 0 for sid in session_ids]
                if stamps and all(stamps):
                    with database:
                        database.execute('INSERT OR REPLACE INTO state VALUES (?,?)',('practice-fia-final:'+key,max(stamps)))
                        if key in checked:
                            database.execute('INSERT OR REPLACE INTO state VALUES (?,?)',('practice-fia-reviewed:'+key,now))
        print(series,label,changed,'session sheets updated')
    else:
        from collect import update_archive
        path=OUT/f'{series}-{label}.json'
        update_archive(path, results)
        print(series,label,len(results),'of',len(events),'finished events with practice')


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('series',choices=['f2','f3','fe','wec','indycar'])
    p.add_argument('--year',type=int,default=dt.datetime.now(dt.timezone.utc).year)
    p.add_argument('--bundle',action='store_true')
    p.add_argument('--event')
    p.add_argument('--session')
    args=p.parse_args()
    if args.event or args.session:
        if not (args.event and args.session) or args.bundle or args.series not in ('f2','f3'):
            p.error('--event and --session require a database-backed F2/F3 collection')
        from cache_database import DATA_ROOT, database
        with database(DATA_ROOT) as db:
            final = collect_event(args.series,args.year,args.event,args.session,db)
        sys.exit(0 if final else 3)
    if args.bundle:
        collect(args.series,args.year)
    else:
        from cache_database import DATA_ROOT,database
        with database(DATA_ROOT) as db:
            collect(args.series,args.year,db)
            if args.series=='fe' or (args.series in ('f2','f3') and args.year < last_year()):
                collect(args.series,args.year+1,db)
            today=dt.datetime.now(dt.timezone.utc).date()
            if today.month==1 and today.day<=14 and args.year==today.year:
                collect(args.series,args.year-1,db)
