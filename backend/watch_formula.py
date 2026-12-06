"""Collect F1 session starts and official classifications, and F2/F3 timing snapshots."""
import datetime as dt
import html
import json
import logging
import re
import subprocess
import unicodedata
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from qualifying_brief import bulletin, fetch_gridwalk

LOG = logging.getLogger('gridwalk.formula-watch')
HUB = 'https://ltss.fiaformula2.com/streaming/'
FIA = 'https://www.fia.com'
F1_BOARD = FIA + '/documents/championships/fia-formula-one-world-championship-14'
SKY = 'https://sport.sky.it/formula-1'
SKY_EVENT = r'https://sport\.sky\.it/formula-1/gp/(\d{4})/(granpremio-[\w-]+)/diretta/'
SLOTS = {'FirstPractice': ('fp1', '第一次练习赛', 'practice', 'prove-libere-1'),
         'SecondPractice': ('fp2', '第二次练习赛', 'practice', 'prove-libere-2'),
         'ThirdPractice': ('fp3', '第三次练习赛', 'practice', 'prove-libere-3'),
         'Qualifying': ('q', '排位赛', 'qualifying', 'pole-qualifiche'),
         'SprintQualifying': ('sq', '冲刺排位赛', 'qualifying', 'sprint-qualifying'),
         'Sprint': ('sprint', '冲刺赛', 'race', 'sprint'), 'Race': ('race', '正赛', 'race', 'gara')}


def read(url, data=None):
    request = Request(url, data=data, headers={'User-Agent': 'GridWalk/0.1', 'Accept': '*/*'})
    with urlopen(request, timeout=9) as response:
        raw = response.read(8_000_001)
    if len(raw) > 8_000_000:
        raise ValueError('Oversized timing response')
    return raw


def utc(value):
    parsed = dt.datetime.fromisoformat(value.replace('Z', '+00:00'))
    return (parsed if parsed.tzinfo else parsed.replace(tzinfo=dt.timezone.utc)).timestamp()


def junior_snapshot(series):
    query = dict(clientProtocol='2.1', connectionData='[{"name":"streaming"}]', transport='longPolling')

    def call(operation, data=None):
        return read(HUB + operation + '?' + urlencode(query), data)

    query['connectionToken'] = json.loads(call('negotiate'))['ConnectionToken']
    try:
        call('connect')
        if json.loads(call('start')).get('Response') != 'started':
            raise ValueError('Timing negotiation incomplete')
        message = dict(H='streaming', M='GetData2', A=[series.upper(), ['racedetailsfeed', 'sessionfeed', 'data']], I=1)
        return json.loads(call('send', urlencode({'data': json.dumps(message)}).encode()))['R']
    finally:
        try:
            call('abort', b'')
        except OSError:
            pass


def junior_session(series, snapshot):
    if not snapshot.get('racedetailsfeed') or not snapshot.get('sessionfeed'):
        return None
    details_at, details = snapshot['racedetailsfeed']
    status_at, status = snapshot['sessionfeed']
    season = re.fullmatch(r'Formula [23] (\d{4})', details.get('Season', ''))
    rnd = re.fullmatch(r'Round (\d+)', details.get('Round', ''))
    label = details.get('Session', '')
    session = re.fullmatch(r'(Free Practice|Practice|Qualifying|Sprint Race|Feature Race|Race)(?:\s+(\d+|Group [AB]|[AB]))?', label, re.I)
    if (not season or not details['Season'].startswith('Formula '+series[-1]+' ') or not rnd or not session
            or utc(status_at) < utc(details_at)):
        return None
    kind = 'qualifying' if 'qualifying' in label.lower() else 'practice' if 'practice' in label.lower() else 'race'
    title = {'free practice':'自由练习赛', 'practice':'练习赛', 'qualifying':'排位赛', 'sprint race':'冲刺赛',
             'feature race':'主赛', 'race':'正赛'}[session[1].lower()] + (' '+session[2] if session[2] else '')
    event = dict(series=series, eventId=f'{season[1]}-{rnd[1]}', eventName=details['Race'],
                 sessionId=label.lower().replace(' ', '-'), sessionName=title, kind=kind, at=utc(status_at),
                 source=f'https://www.fiaformula{series[-1]}.com/livetiming/index.html')
    return event, status.get('Value'), utc(details_at)


def junior_event(series, snapshot):
    session = junior_session(series, snapshot)
    if not session:
        return None
    event, value, details_at = session
    if value == 'Started':
        return dict(event, state='started')
    if value != 'Finalised' or event['kind'] == 'qualifying':
        return None
    data = snapshot.get('data')
    if not data or data[1].get('DataWithheld') or data[1].get('Series') != series.upper() or utc(data[0]) < details_at:
        return None
    rows = []
    for row in data[2].values():
        pos = str(row.get('position', {}).get('Value', ''))
        if pos.isdigit() and int(pos) > 0:
            name = row.get('driver', {}).get('FullName')
            if not name:
                return None
            entry = dict(position=int(pos), name=name)
            if event['kind'] == 'race':
                for field, value in (('number', row['driver'].get('RacingNumber')),
                                     ('gap', row.get('gap', {}).get('Value')),
                                     ('laps', row.get('laps', {}).get('Value'))):
                    if isinstance(value, (str, int)) and not isinstance(value, bool) and str(value).strip():
                        entry[field] = str(value).strip()
                if row.get('status', {}).get('Retired') in (1, '1'):
                    entry['status'] = 'DNF'
            rows.append(entry)
    return final_rows(event, rows)


def final_rows(event, rows):
    ordered = sorted(rows, key=lambda r:r['position'])
    if len(rows) < 3 or [r['position'] for r in ordered[:3]] != [1,2,3] or len(set(r['position'] for r in rows)) != len(rows):
        return None
    return dict(event, state='final', classification=ordered)


def blog_rows(page):
    def walk(value):
        if isinstance(value, dict):
            if 'liveBlogUpdate' in value:
                yield from value['liveBlogUpdate']
            else:
                for child in value.values():
                    yield from walk(child)
        elif isinstance(value, list):
            for child in value:
                yield from walk(child)
    for block in re.findall(r'<script\b[^>]*>(.*?)</script\s*>', page, re.S | re.I):
        if 'liveBlogUpdate' in block:
            try:
                yield from walk(json.loads(block, strict=False))
            except ValueError:
                continue


def f1_starts(page, base, now):
    seen = set()
    for row in blog_rows(page):
        if not isinstance(row, dict) or not row.get('datePublished'):
            continue
        ts = utc(row['datePublished'])
        if not 0 <= now-ts <= 240:
            continue
        message = ' '.join(html.unescape(re.sub('<[^>]+>', ' ', ' '.join(row.get(k) or '' for k in ('headline','articleBody','text')))).split())
        event = dict(base, state='started', at=ts)
        sid = event['sessionId']
        if sid in ('q','sq'):
            phase = re.match(r'^(?:via (?:al|alla)|scatta (?:il|la)|inizia (?:il|la))\s+(S?Q[123])\b', message, re.I)
            if not phase or (phase[1].upper().startswith('S') != (sid=='sq')):
                continue
            event.update(sessionId=phase[1].lower(),sessionName=phase[1].upper())
        elif sid.startswith('fp'):
            if not re.match(r'^(?:(?:via (?:alle|alla)|scattano le|iniziano le|partono le) (?:prime |seconde |terze |prove )?libere|(?:via (?:alla|al)|inizia la) FP[123])\b',message,re.I):
                continue
        elif not re.match(r'^(?:scattat[oa]|partit[oa]|inizia|via a[l]) (?:il |la )?(?:GP|gran premio|gara|sprint)\b',message,re.I):
            continue
        if event['sessionId'] not in seen:
            seen.add(event['sessionId'])
            yield event


def fold(name):
    return ''.join(c for c in unicodedata.normalize('NFKD', name.casefold()) if not unicodedata.combining(c))


def venue_key(name):
    return re.sub('[^a-z0-9]', '', fold(name.lower().removesuffix(' grand prix')))


def weekend_matches(race, venue):
    circuit = race.get('Circuit', {})
    names = (race.get('raceName',''), circuit.get('circuitId',''), circuit.get('Location',{}).get('locality',''))
    return bool(venue_key(venue)) and venue_key(venue) in {venue_key(name) for name in names}


def note_signal(state, event, session, phase, at, now):
    if not 0 <= now-at <= 36*3600 or not re.fullmatch(r'\d{4}-\d{1,2}',event):
        return
    signals=state.setdefault('formulaSignals',{})
    key = event+'/'+session
    prior=signals.get(key, {})
    if (at < prior.get('at',0) or (prior.get('phase') == phase and (phase != 'official' or at == prior['at']))
            or (prior.get('phase') == 'official' and phase != 'official')
            or (prior.get('phase') == 'finished' and phase == 'started')):
        return
    signals[key] = dict(phase=phase, at=at, next=now)


def f1_document_signal(event, state, now):
    keys={'fp1':'practice1','fp2':'practice2','fp3':'practice3','q3':'qualifying','sq3':'sprint-qualifying',
          'sprint':'sprint','race':'results'}
    kind=keys.get(event.get('sessionId'))
    if not kind or not event['source'].startswith(FIA+'/system/files/decision-document/'):
        return
    year, _, venue = event['eventId'].partition('-')
    candidates = [r for r in state.get('weekends', []) if str(r['season'])==year and weekend_matches(r, venue)
                  and abs((dt.date.fromisoformat(r['date'])-dt.datetime.fromtimestamp(event['at'],dt.timezone.utc).date()).days)<=4]
    if len(candidates)==1:
        note_signal(state, year+'-'+str(candidates[0]['round']),kind,'official',event['at'],now)
        return True
    return False


def f1_finish_time(page, now):
    for item in blog_rows(page):
        if not isinstance(item,dict) or not item.get('datePublished'):
            continue
        at=utc(item['datePublished'])
        headline=html.unescape(re.sub('<[^>]+>', ' ', item.get('headline') or '')).strip()
        if 0 <= now-at <= 900 and re.match(r'^bandiera a scacchi(?:\s*[!.:–-]|$)',headline,re.I):
            return at
    return None


def entry_roster(pdf):
    text = subprocess.run(['pdftotext','-layout','-','-'],input=pdf,capture_output=True,timeout=10,check=True).stdout.decode()
    roster = {}
    for line in re.split('in addition to the list of cars and drivers', text, flags=re.I)[0].splitlines():
        m = re.match(r'^\s*\d+\s+[A-Z]{3}\s+(.+?)\s{2,}[A-Z]{3}\s+(.+?)\s{2,}', line)
        if m:
            name, team = m.groups()
            family = fold(name.split()[-1])
            if family in roster:
                return {}
            roster[family] = dict(id=family, name=name, teamId=team, teamName=team)
    return roster


def sky_eliminations(page, base, now, roster, season, round_no):
    # The qualifying field leaves ten for Q3, split evenly over the knockout rounds.
    drop, odd = divmod(len(roster)-10, 2)
    if odd or drop <= 0:
        return
    for row in blog_rows(page):
        if not isinstance(row, dict) or not row.get('datePublished'):
            continue
        at = utc(row['datePublished'])
        if not 0 <= now-at <= 900:
            continue
        msg = fold(' '.join(html.unescape(re.sub('<[^>]+>', ' ', (row.get('headline') or '')+' '+(row.get('articleBody') or ''))).split()))
        match = re.search(r'\bpunto (q[12])\s*[-–:]\s*([a-z-]+)\b[^.!?]{0,100}il piu veloce\b',msg)
        exits = re.search(r'\beliminati(?: q[12])?\s*:\s*([^.!?]+)',msg)
        if not match or not exits or match[2] not in roster:
            continue
        names = [part.strip() for part in exits[1].split(',')]
        if len(names)!=drop or len(set(names))!=drop or any(n not in roster for n in names) or match[2] in names:
            continue
        phase = match[1].upper()
        brief = bulletin(dict(season=int(season),round=int(round_no),phase=phase,state='final',leader=roster[match[2]],
                              expectedEliminations=drop,eliminated=[roster[n] for n in names]))
        if brief:
            yield dict(base,sessionId=match[1],sessionName=phase,at=at,state='final',brief=brief)


def docs_clock(stamp):
    from zoneinfo import ZoneInfo
    return dt.datetime.strptime(stamp,'%d.%m.%y %H:%M').replace(tzinfo=ZoneInfo('Europe/Paris')).timestamp()


def current_entry_list(page,now):
    for path,stamp in re.findall(r'<a\s+href="(/system/files/decision-document/[^"]+?_entry_list(?:_v\d+)?\.pdf)"[^>]*>(?:(?!</a>).)*?date-display-single">([\d.]+ [\d:]+)<',page,re.S|re.I):
        if 0<=now-docs_clock(stamp)<=5*86400:
            return FIA+path
    return None


def f1_board(page, now):
    for path, block in re.findall(r'<a\s+href="(/system/files/decision-document/[^"]+\.pdf)"[^>]*>(.*?)</a>', page, re.S|re.I):
        m = re.fullmatch(r'/system/files/decision-document/(\d{4})_([\w-]+?)_grand_prix_-_(?:amended_)?(free_practice_[123]_classification|final_(?:race|sprint|qualifying|sprint_qualifying)_classification)(?:_v?[0-9]+)?\.pdf', path, re.I)
        date = re.search(r'date-display-single">([\d.]+ [\d:]+)<',block)
        if not m or not date:
            continue
        ts = docs_clock(date[1])
        if not 0 <= now-ts <= 36*3600:
            continue
        kind = m[3]
        if 'practice' in kind:
            slot = ('FirstPractice','SecondPractice','ThirdPractice')[int(kind.split('_')[2])-1]
        else:
            slot = {'race':'Race','sprint':'Sprint','qualifying':'Qualifying','sprint_qualifying':'SprintQualifying'}[kind[6:-15]]
        sid,label,category,_ = SLOTS[slot]
        if category == 'qualifying':
            sid = sid+'3'
            label = sid.upper()
        yield dict(series='f1',eventId=m[1]+'-'+m[2],eventName=m[2].replace('_',' ').title(),
                   sessionId=sid,sessionName=label,kind=category,at=ts,source=FIA+path)


def junior_qualifying_docs(series, page, now):
    for path, block in re.findall(r'<a\s+href="(/system/files/decision-document/[^"]+\.pdf)"[^>]*>(.*?)</a>', page, re.S|re.I):
        name = re.fullmatch(r'/system/files/decision-document/(\d{4})_([\w-]+?)_event_-_'+series+
                            r'_qualifying(?:_(\d+))?_-_(?:combined_)?final_classification(?:_v?\d+)?\.pdf', path, re.I)
        stamp = re.search(r'date-display-single">([\d.]+ [\d:]+)<',block)
        if not name or not stamp:
            continue
        ts=docs_clock(stamp[1])
        if 0 <= now-ts <= 36*3600:
            number=name[3] or ''
            yield dict(series=series,eventId=name[1]+'-'+name[2],eventName=name[2].replace('_',' ').title(),
                       sessionId='qualifying'+number,sessionName='排位赛'+number,kind='qualifying',at=ts,source=FIA+path)


def classified_pdf(event, pdf):
    if not pdf.startswith(b'%PDF'):
        return None
    text = subprocess.run(['pdftotext','-layout','-','-'],input=pdf,capture_output=True,timeout=12,check=True).stdout.decode()
    rows = [dict(position=int(pos),name=name.strip()) for pos, name in re.findall(
        r'^\s*(\d+)[ \t]+\d+[ \t]+([^\n]+?)[ \t]{2,}[^\s].*$',text,re.M)]
    return final_rows(event, rows)


def collect_documents(series, now, state):
    if state.get('docsNext', 0) > now:
        return []
    board = F1_BOARD if series == 'f1' else F1_BOARD.rsplit('/', 1)[0] + '/' + {
        'f2': 'formula-2-championship-44', 'f3': 'formula-3-championship-1012'}[series]
    page = read(board).decode()
    if series == 'f1':
        state['entryList'] = current_entry_list(page, now)
        records = f1_board(page, now)
    else:
        records = junior_qualifying_docs(series, page, now)
    events = []
    seen = state.get('documents', {})
    for event in records:
        if seen.get(event['source']) == event['at']:
            continue
        try:
            result = classified_pdf(event, read(event['source']))
        except (OSError, subprocess.SubprocessError) as exc:
            LOG.warning('%s classification unavailable: %s', series, exc)
            continue
        if result:
            events.append(result)
            seen[event['source']] = event['at']
    state['documents'] = {url: ts for url, ts in seen.items() if ts > now - 48*3600}
    state['docsNext'] = now + 120
    return events


def refresh_roster(state, season, round_no):
    source = state.get('entryList')
    if not source:
        return {}
    if state.get('rosterSource') != source:
        roster = entry_roster(read(source))
        if not roster:
            return {}
        if int(round_no) > 1:
            # Standings only help identify the subject. An unavailable standings
            # table must not prevent coverage of a confirmed section result.
            try:
                result = fetch_gridwalk(f"{season}/{int(round_no)-1}/driverstandings.json")
                for table in result['StandingsTable']['StandingsLists']:
                    for standing in table['DriverStandings']:
                        driver = standing['Driver']
                        family = fold(driver['familyName'])
                        if family in roster:
                            roster[family]['id'] = driver['driverId']
            except (KeyError, ValueError, OSError):
                pass
        state.update(roster=roster, rosterSource=source)
    return state.get('roster', {})


def f1_live(now, state):
    events = []
    if now >= state.get('calendarNext',0):
        year = dt.datetime.fromtimestamp(now, dt.timezone.utc).year
        races = fetch_gridwalk(f'{year}/races.json')['RaceTable']['Races']
        state['weekends'] = races
        state['calendarNext'] = now+3600
    slots = []
    for race in state.get('weekends',[]):
        for key, (sid,label,kind,tail) in SLOTS.items():
            slot = race if key=='Race' else race.get(key,{})
            if not slot.get('time') or not slot.get('date'):
                continue
            scheduled = utc(slot['date']+'T'+slot['time'])
            if -900 <= now-scheduled <= 4*3600:
                slots.append((race,sid,label,kind,tail))
    if slots:
        if now >= state.get('skyNext',0):
            state['skyPages'] = list(dict.fromkeys(re.findall(SKY_EVENT,read(SKY).decode())))
            state['skyNext'] = now+240
        for race,sid,label,kind,tail in slots:
            for season,slug in state.get('skyPages',[])[:2]:
                if season != str(race['season']):
                    continue
                url = f'{SKY}/gp/{season}/{slug}/diretta/{tail}'
                event = dict(series='f1',eventId=f'{season}-{slug.removeprefix("granpremio-").replace("-","_")}',
                             eventName=race['raceName'],sessionId=sid,sessionName=label,kind=kind,source=url)
                try:
                    page = read(url).decode()
                    started=list(f1_starts(page,event,now))
                    events.extend(started)
                    if weekend_matches(race,slug.removeprefix('granpremio-')):
                        key={'fp1':'practice1','fp2':'practice2','fp3':'practice3','sprint':'sprint','race':'results',
                             'q':'qualifying','sq':'sprint-qualifying'}[sid]
                        if started:
                            note_signal(state,f"{season}-{race['round']}",key,'started',min(s['at'] for s in started),now)
                        finished=f1_finish_time(page,now) if sid not in ('q','sq') else None
                        if finished is not None:
                            note_signal(state,f"{season}-{race['round']}",key,'finished',finished,now)
                    if sid == 'q':
                        roster = refresh_roster(state, season, race['round'])
                        events.extend(sky_eliminations(page, event, now, roster, season, race['round']))
                except OSError as exc:
                    LOG.info('F1 live blog unavailable: %s',exc)
    state['pollAfter'] = now + (30 if slots else 120)
    return events


def collect(series, now, state):
    if 'formulaSignals' in state:
        state['formulaSignals']={k:v for k,v in state['formulaSignals'].items() if now-v['at']<36*3600}
    try:
        events = collect_documents(series, now, state)
    except (ValueError, OSError) as exc:
        LOG.warning('%s bulletin board unavailable: %s', series, exc)
        events = []
    try:
        if series == 'f1':
            events.extend(f1_live(now, state))
        else:
            snapshot = junior_snapshot(series)
            session = junior_session(series, snapshot)
            if session:
                identity, value, _ = session
                phase = {'Delayed':'delayed','Postponed':'delayed','Cancelled':'cancelled','Canceled':'cancelled',
                         'Started':'started','Finished':'finished','Finalised':'finished'}.get(value)
                if phase:
                    key=identity['sessionId'].replace('free-practice','practice').replace('qualifying-group-','qualifying-')
                    note_signal(state, identity['eventId'],key,phase,identity['at'],now)
            event = junior_event(series, snapshot)
            state['pollAfter'] = now + (120 if not event or now-event['at'] > 4*3600 else 30)
            if event and 0 <= now-event['at'] <= (240 if event['state'] == 'started' else 36*3600):
                events.append(event)
    except (KeyError, ValueError, OSError, subprocess.SubprocessError) as exc:
        # FIA documents and timing feeds are independently useful upstreams.
        LOG.warning('%s live timing unavailable: %s', series, exc)
        state['pollAfter'] = now + 60
    if series=='f1':
        hints=state.pop('f1DocumentHints',[])
        hints.extend({key:event[key] for key in ('eventId','sessionId','at','source')} for event in events
                     if event.get('state')=='final' and event['source'].startswith(FIA+'/system/files/decision-document/'))
        state['f1DocumentHints']=[h for h in hints if 0<=now-h['at']<36*3600 and not f1_document_signal(h,state,now)][-24:]
    return events
