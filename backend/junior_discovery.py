"""Discover unbundled F2/F3 weekends from the championship's own calendar."""
from datetime import date, datetime, timedelta, timezone
import json
import logging
import re
from zoneinfo import ZoneInfo

LOG = logging.getLogger('gridwalk.calendar')
MONTHS = 'jan feb mar apr may jun jul aug sep oct nov dec'.split()
DATE_RANGE = re.compile(r'\b(\d{1,2})(?:\s+([A-Za-z]{3}))?\s*[-–]\s*(\d{1,2})\s+([A-Za-z]{3})\b')
LABELS = {'Practice':'练习赛', 'Qualifying':'排位赛', 'Sprint Race':'冲刺赛', 'Feature Race':'主赛',
          'Group A - Qualifying':'排位赛 A 组', 'Group B - Qualifying':'排位赛 B 组',
          'Qualifying A':'排位赛 A 组', 'Qualifying B':'排位赛 B 组'}
for _name in ('Practice', 'Qualifying', 'Sprint Race', 'Feature Race'):
    for _n in (1, 2, 3):
        LABELS[f'{_name} {_n}'] = f'{LABELS[_name]} {_n}'


def calendar_url(series, year):
    if series not in ('f2','f3'):
        raise ValueError('Unknown junior championship')
    return f'https://www.fiaformula{series[1]}.com/en/racing/{int(year)}'


def parse_calendar(html, series, year):
    from bs4 import BeautifulSoup
    page = BeautifulSoup(html, 'html.parser')
    heading = page.find('h1')
    if not heading or heading.get_text(' ',strip=True).upper() != f'CALENDAR FORMULA {series[1]} {year}':
        raise ValueError('Missing requested calendar year')
    rounds = {}
    for link in page.select('a[href]'):
        match = re.fullmatch(rf'/en/racing/{year}/([a-z0-9-]+)', link['href'])
        if not match:
            continue
        for parent in list(link.parents)[:5]:
            text = ' '.join(parent.stripped_strings)
            numbers = re.findall(r'\bROUND\s+(\d{1,2})\b',text,re.I)
            days = DATE_RANGE.findall(text)
            if len(numbers) != 1 or len(days) != 1:
                continue
            number, slug = int(numbers[0]),match[1]
            a, month, b, last = days[0]
            start = date(year, MONTHS.index((month or last).lower())+1,int(a))
            end = date(year, MONTHS.index(last.lower())+1,int(b))
            if not 0 <= (end-start).days <= 8:
                raise ValueError('Inconsistent weekend range')
            key = f'{series}-{year}-{slug}'
            item = dict(id=key,round=number,name=link.get_text(' ',strip=True),startDate=str(start),endDate=str(end),
                        sourceUrl=calendar_url(series,year)+'/'+slug,sessions=[])
            if re.search(r'\bcancell?ed\b',text,re.I):
                item['status']='cancelled'
            if key in rounds and any(rounds[key].get(k) != item.get(k) for k in ('round','startDate','endDate')):
                raise ValueError('Conflicting weekend identity')
            rounds[key]=item
            break
    numbers = sorted(r['round'] for r in rounds.values())
    if not numbers or numbers != list(range(1,len(numbers)+1)):
        raise ValueError('Incomplete calendar or duplicate round')
    return rounds


def timetable(html, event):
    from bs4 import BeautifulSoup
    page = BeautifulSoup(html,'html.parser')
    sports = [json.loads(s.get_text()) for s in page.select('script[type="application/ld+json"]')]
    official = next((o for o in sports if isinstance(o,dict) and o.get('@type')=='SportsEvent'
                     and o.get('@id')==event['sourceUrl']),None)
    if not official or official.get('endDate')!=event['endDate'] or not event['startDate']<=official.get('startDate','')<=event['endDate']:
        raise ValueError('Weekend identity or dates differ')
    declared = {s['startDate']:s for s in official.get('subEvent',[]) if s.get('startDate','').endswith('Z')}
    packets = []
    for script in page.select('script'):
        text = script.string or ''
        if text.startswith('self.__next_f.push('):
            value = json.loads(text[len('self.__next_f.push('):-1])
            if len(value)>1 and isinstance(value[1],str):packets.append(value[1])
    payload = ''.join(packets)
    slots = {}
    for found in re.finditer(r'\{"session":"[^"}]+","shortName":',payload):
        row,_ = json.JSONDecoder().raw_decode(payload[found.start():])
        name,local,offset = row['shortName'],row.get('startTime',''),row.get('gmtOffset','')
        if name not in LABELS or not re.fullmatch(r'[+-]\d\d:\d\d',offset):
            continue
        at = datetime.fromisoformat(local+offset)
        if at.astimezone(ZoneInfo(row['timezone'])).replace(tzinfo=None)!=datetime.fromisoformat(local):
            raise ValueError('Track timezone disagrees with offset')
        utc=at.astimezone(timezone.utc).isoformat(timespec='milliseconds').replace('+00:00','Z')
        if utc not in declared or not event['startDate']<=local[:10]<=event['endDate']:
            raise ValueError('Structured times disagree')
        key=name.lower().replace('group a - qualifying','qualifying-a').replace('group b - qualifying','qualifying-b').replace(' ','-')
        item=dict(id=key,label=LABELS[name],startAtUtc=utc,localDate=local[:10])
        if 'Cancelled' in declared[utc].get('eventStatus',''):item['cancelled']=True
        if key in slots and slots[key]!=item:raise ValueError('Conflicting session')
        slots[key]=item
    if not slots or len(declared)!=len(official.get('subEvent',[])) or {s['startAtUtc'] for s in slots.values()}!=set(declared) or len(slots)!=len(declared):
        raise ValueError('Incomplete or placeholder session times')
    return sorted(slots.values(),key=lambda s:s['startAtUtc'])


def read(db, series, year):
    if not db.execute("SELECT 1 FROM sqlite_master WHERE name='junior_live_weekends'").fetchone():
        return {}
    return {k:json.loads(v) for k,v in db.execute(
        'SELECT event,body FROM junior_live_weekends WHERE series=? AND year=?',(series,year))}


def claim(db, key, now, interval):
    with db:
        return bool(db.execute('''INSERT INTO state VALUES (?,?) ON CONFLICT(key) DO UPDATE
            SET value=excluded.value WHERE state.value <= excluded.value-?''',(key,now,interval)).rowcount)


def refresh(db,series,year,get,now):
    known=read(db,series,year)
    prefix=f'junior-calendar:{series}:{year}'
    today=datetime.fromtimestamp(now,timezone.utc).date()
    if claim(db,prefix,now,86400 if known or year>today.year else 21600):
        try:
            observed=parse_calendar(get(calendar_url(series,year)),series,year)
            if not known.keys() <= observed.keys():
                raise ValueError('Previously published rounds missing')
            with db:
                db.execute('BEGIN IMMEDIATE')
                db.execute('''CREATE TABLE IF NOT EXISTS junior_live_weekends
                    (series TEXT,year INTEGER,event TEXT PRIMARY KEY,body TEXT NOT NULL)''')
                # Re-read after the network request so a concurrent timetable update is preserved.
                current=read(db,series,year)
                if not current.keys() <= observed.keys():
                    raise ValueError('Previously published rounds missing')
                for key,row in observed.items():
                    old=current.get(key,{})
                    if (row['startDate'],row['endDate'])==(old.get('startDate'),old.get('endDate')):
                        row['sessions']=old['sessions']
                    db.execute('INSERT OR REPLACE INTO junior_live_weekends VALUES (?,?,?,?)',
                               (series,year,key,json.dumps(row,sort_keys=True)))
            known=observed
        except (OSError,ValueError,KeyError) as err:
            LOG.info('%s calendar discovery: %s',prefix,err)
    for row in sorted(known.values(),key=lambda r:abs((date.fromisoformat(r['startDate'])-today).days)):
        ahead=(date.fromisoformat(row['startDate'])-today).days
        if row.get('status')=='cancelled' or ahead>30:continue
        interval=3600 if -14<=ahead<=7 else 7*86400
        if not claim(db,prefix+':'+row['id'],now,interval):continue
        try:
            slots=timetable(get(row['sourceUrl']),row)
            if not {s['id'] for s in row['sessions']} <= {s['id'] for s in slots}:
                raise ValueError('A published session is missing')
            if slots!=row['sessions']:
                previous=json.dumps(row,sort_keys=True)
                updated=dict(row,sessions=slots)
                with db:
                    changed=db.execute('UPDATE junior_live_weekends SET body=? WHERE event=? AND body=?',
                        (json.dumps(updated,sort_keys=True),row['id'],previous)).rowcount
                if changed:known[row['id']]=updated
                else:known=read(db,series,year)
        except (OSError,ValueError,KeyError) as err:
            LOG.info('%s timetable: %s',row['id'],err)
        break
    return known


def attach(body,series,year,rounds):
    if not rounds:return body
    source=calendar_url(series,year)
    doc=json.loads(body) if body else dict(series=series,season=int(year),label=str(year),events=[],standings=[],
        gap='赛程来自赛事官网，成绩随官方发布更新。',source=source,attribution='data: Formula '+series[1])
    for row in rounds.values():
        slug=row['id'].split('-',2)[2]
        candidates=[e for e in doc['events'] if (e.get('round')==row['round']
                    and row['startDate']<=(e.get('date') or e.get('weekendEndDate') or '~')<=row['endDate'])
                    or slug in e['id'].casefold().replace(' ','-').split(':')[2:]]
        if not candidates:
            event=dict(id=f'{series}:{year}:calendar:{slug}',round=row['round'],name=row['name'],circuit='',
                       date='',status=row.get('status','scheduled'),sessions=[],classification=[])
            candidates=[event];doc['events'].append(event)
        for event in candidates:
            event.update(weekendStartDate=row['startDate'],weekendEndDate=row['endDate'],calendarSource=row['sourceUrl'])
            sessions={s['id']:s for s in event.get('raceSchedule',[])}
            for s in row['sessions']:
                old=sessions.get(s['id'],{})
                sessions[s['id']]={**old,**s,'date':s['startAtUtc'][:10],'timeSource':row['sourceUrl']}
            event['raceSchedule']=list(sessions.values())
    doc['calendarSource']=source
    doc['events'].sort(key=lambda e:(e['round'],e.get('date') or ''))
    return json.dumps(doc,ensure_ascii=False,separators=(',',':')).encode()
