"""Published session clocks. All public values carry an explicit timezone and source."""
import json
import logging
import re
import time
import unicodedata
from datetime import datetime, timedelta, timezone
from pathlib import Path
from tempfile import NamedTemporaryFile
from zoneinfo import ZoneInfo
from urllib.request import Request, urlopen

LOG = logging.getLogger(__name__)
SERIES = ('f1', 'f2', 'f3', 'fe', 'indycar', 'wec')
BASE = 'https://raw.githubusercontent.com/sportstimes/f1/main/_db'
ZONES = {'IMOLA':'Europe/Rome', 'SPA FRANCORCHAMPS':'Europe/Brussels', 'LE MANS':'Europe/Paris',
         'SAO PAULO':'America/Sao_Paulo', 'CIRCUIT OF THE AMERICAS':'America/Chicago',
         'FUJI SPEEDWAY':'Asia/Tokyo', 'BARCELONA-CATALUNYA':'Europe/Madrid',
         'AUTODROMO NAZIONALE DI MONZA':'Europe/Rome', 'BAHRAIN':'Asia/Bahrain', 'QATAR':'Asia/Qatar',
         'LOSAIL':'Asia/Qatar', 'SILVERSTONE':'Europe/London', 'SEBRING':'America/New_York',
         'INTERLAGOS':'America/Sao_Paulo', 'NURBURGRING':'Europe/Berlin', 'FUJI SPEED WAY':'Asia/Tokyo',
         'BAHRAIN INTERNATIONAL CIRCUIT':'Asia/Bahrain', 'BAHRAIN INTERNATIONAL CIRCUIT 6 HOURS':'Asia/Bahrain',
         'BAHRAIN INTERNATIONAL CIRCUIT 8 HOURS':'Asia/Bahrain', 'SHANGHAI INTERNATIONAL CIRCUIT':'Asia/Shanghai',
         'AUTODROMO HERMANOS RODRIGUEZ':'America/Mexico_City', 'AUTODROMO DO ALGARVE':'Europe/Lisbon'}

WEC_CATEGORY = (r'(?:\d+_)?(?:FIA WEC(?: - TEST DAY| \([^/]*24 HEURES DU MANS\))?'
                r'|24 Heures du Mans(?:\.TEST DAY)?|TEST DAY)')
WEC_FOLDER = re.compile(
    rf'^wec/results/[^/]+/(\d+_([^/]+))/(?:\d+_TEST DAY/)?{WEC_CATEGORY}/(\d{{12}})_([^/]+)/',
    re.IGNORECASE)
WEC_CLASS = r'(?:HYPERCAR|LMGT3|LMP[12]|LMGTE (?:Pro|Am))'
WEC_SESSION = re.compile(
    rf'Race|Warm Up|Test Practice [12]|Free Practice(?: [1-9](?: Test Day| - {WEC_CLASS})?)?'
    rf'|Qualifying Practice(?: (?:Session )?[123])?|Hyperpole'
    rf'|(?:Hyperpole|Qualifying) (?:[12] )?{WEC_CLASS}(?:\s*[-+&]\s*{WEC_CLASS})*',
    re.IGNORECASE)
def slug(s):
    return re.sub(r'[^a-z0-9]+','-',unicodedata.normalize('NFKD',s).encode('ascii','ignore').decode().lower()).strip('-')

def read(url):
    with urlopen(Request(url, headers={'User-Agent':'GridWalk calendar/1'}),timeout=10) as response:
        return json.load(response)

def from_json(doc,series,url):
    items=[]
    for r in doc['races']:
        if r.get('tbc') or r.get('cancelled'): continue
        sessions={}
        for k,v in r['sessions'].items():
            if not isinstance(v,str) or not re.fullmatch(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ',v): continue
            key={'gp':'race','feature':'feature-race','sprint':'sprint-race' if series in ('f2','f3') else 'sprint'}.get(k,k.lower())
            sessions[key]=v
        main=sessions.get('race') or sessions.get('feature-race')
        if sessions:
            items.append(dict(round=r.get('round'), name=r['name'], venue=r.get('location',''),
                              day=main[:10] if main else '', sessions=sessions, source=url))
    return items

def from_wec(doc,url):
    events={}
    folders=set()
    def visit(nodes):
        for node in nodes:
            yield node.get('url','')
            yield from visit(node.get('children') or [])
    for path in visit(doc['folders']):
        m=WEC_FOLDER.match(path)
        if not m: continue
        if m[0] in folders: continue
        folders.add(m[0])
        event_folder,venue,stamp,label=m.groups()
        zone=ZONES.get(venue.upper())
        if not zone or not WEC_SESSION.fullmatch(label): continue
        try: local=datetime.strptime(stamp,'%Y%m%d%H%M').replace(tzinfo=ZoneInfo(zone))
        except ValueError: continue
        key=slug(label).replace('free-practice-','practice')
        event=events.setdefault(event_folder,dict(name=venue,venue=venue,eventFolder=event_folder,
                                                  day='',sessions={},localDates={},source=url))
        event['sessions'][key]=local.astimezone(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
        event['localDates'][key]=local.date().isoformat()
        if key=='race': event['day']=local.date().isoformat()
    for event in events.values():
        if any(re.fullmatch(r'qualifying-practice-(?:session-)?[123]',key) for key in event['sessions']):
            event['sessions'].pop('qualifying-practice',None)
            event['localDates'].pop('qualifying-practice',None)
    return list(events.values())

def announced_wec(year):
    host='https://www.fiawec.com'
    def html(url):
        req=Request(url,headers={'User-Agent':'Mozilla/5.0 (compatible; GridWalk)'})
        with urlopen(req,timeout=8) as response: return response.read(4000000).decode()
    urls=set(re.findall(r'/en/race/[a-z0-9-]+-'+str(year)+r'(?=["\x27])',html(f'{host}/en/season/{year}')))
    items=[]
    for path in sorted(urls):
        if 'prologue' in path: continue
        try:
            scripts=re.findall(r'<script[^>]+application/ld\+json[^>]*>(.*?)</script>',html(host+path),re.S|re.I)
            for script in scripts:
                data=json.loads(script)
                if not isinstance(data,dict) or 'subEvent' not in data: continue
                sessions={}
                day=''
                for sub in data['subEvent']:
                    if 'Cancelled' in sub.get('eventStatus',''): continue
                    title=sub['name'].split(' - '+data['name'].removeprefix('WEC ').removesuffix(' '+str(year)))[0]
                    label=title.split(' - ')[0] if ' - ' in title else title
                    key=slug(label).replace('free-practice-','practice')
                    when=datetime.fromisoformat(sub['startDate'].replace('Z','+00:00'))
                    if not when.tzinfo or 'T' not in sub['startDate']: continue
                    if key=='race': day=when.date().isoformat()
                    if key not in sessions:
                        sessions[key]=when.astimezone(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
                # Some future WEC pages assign the same noon placeholder to sequential sessions.
                if len(set(sessions.values()))!=len(sessions): continue
                if day: items.append(dict(day=day,name=data['name'],venue='',sessions=sessions,source=host+path))
        except (OSError,ValueError,KeyError) as error:
            LOG.info('WEC timetable %s: %s',path,error)
    return items

def collect(series,year):
    if series!='wec':
        url=f'{BASE}/{series}/{year}.json'
        try: data=read(url)
        except OSError:
            url=f'https://cdn.jsdelivr.net/gh/sportstimes/f1@main/_db/{series}/{year}.json'
            data=read(url)
        return from_json(data,series,url)
    from series_official import WEC_SETTINGS, WEC_FILES, polite_get
    try: advance=announced_wec(year)
    except (OSError,ValueError): advance=[]
    try: return wec_timing(year,advance,WEC_SETTINGS,WEC_FILES,polite_get)
    except (OSError,ValueError,KeyError): return advance

def wec_timing(year,advance,WEC_SETTINGS,WEC_FILES,polite_get):
    settings=json.loads(polite_get(WEC_SETTINGS,data={'url':'fiawec.alkamelcloud.com'}))
    seasons=read(settings['galleriesUrl'])['seasons']
    path=next((s['manifestUrl'] for s in seasons if str(s['name'])==str(year)), '')
    if not path and re.fullmatch(r'\d{4}',str(year)):
        path=next((s['manifestUrl'] for s in seasons if re.fullmatch(r'\d{4}-'+str(year),str(s['name']))), '')
    if not path: return advance
    url=path if path.startswith(WEC_FILES+'/') else WEC_FILES+'/'+path
    timing=from_wec(read(url),url)
    for event in timing:
        match=next((r for r in advance if r['day']==event['day']),None)
        if match:
            for key,value in match['sessions'].items():
                if key not in event['sessions']:
                    event['sessions'][key]=value
                    event.setdefault('sources',{})[key]=match.get('sources',{}).get(key,match['source'])
                    local_time=datetime.fromisoformat(value.replace('Z','+00:00')).astimezone(ZoneInfo(ZONES[event['venue'].upper()]))
                    event['localDates'][key]=local_time.date().isoformat()
            advance.remove(match)
    return timing+advance

def merge_catalog(old,new):
    for item in new:
        folder=item.get('eventFolder')
        candidates=[r for r in old if r['name']==item['name'] and (r['day']==item['day'] or not r['day'])
                    and (not folder or not r.get('eventFolder') or r['eventFolder']==folder)]
        match=next((r for r in old if folder and r.get('eventFolder')==folder),None)
        if match is None and len(candidates)==1: match=candidates[0]
        if match:
            if match.get('source')!=item.get('source') or match.get('sources') or item.get('sources'):
                sources={key:match.get('sources',{}).get(key,match['source']) for key in match['sessions']}
                sources.update({key:item.get('sources',{}).get(key,item['source']) for key in item['sessions']})
                match['sources']=sources
            match['sessions'].update(item['sessions'])
            dates=match.get('localDates',{}).copy()
            for key in item['sessions']:
                dates.pop(key,None)
            dates.update(item.get('localDates',{}))
            if dates or 'localDates' in match: match['localDates']=dates
            match.update({k:v for k,v in item.items() if k not in ('sessions','sources','localDates') and v})
        else: old.append(item)
    return old


def clock_interval(items,today,year):
    dates=[datetime.fromisoformat(t.replace('Z','+00:00')).date() for row in items for t in row['sessions'].values()]
    if not dates:return 3600 if year==today.year else 21600
    days=[(day-today).days for day in dates]
    if any(-7<=day<=7 for day in days):return 3600
    if max(days)<-14 or min(days)>30:return 86400
    return 21600


def replace_text(path,text):
    with NamedTemporaryFile('w',dir=path.parent,prefix=path.name+'.',encoding='utf8',delete=False) as out:
        out.write(text)
    Path(out.name).replace(path)

def refresh(root):
    now=time.time()
    folder=Path(root)/'session-clocks'
    folder.mkdir(exist_ok=True)
    today=datetime.fromtimestamp(now,timezone.utc).date()
    year=today.year
    for y in ([year,year+1,year-1] if today.month==1 and today.day<=14 else [year,year+1]):
        for series in SERIES:
            path=folder/f'{series}-{y}.json'
            marker=path.with_suffix('.check')
            if marker.exists():
                due=marker.read_text().strip()
                if now<(float(due) if due.isdecimal() else marker.stat().st_mtime+21600):continue
            old=json.loads(path.read_text()) if path.exists() else []
            interval=clock_interval(old,today,y)
            try:
                items=collect(series,y)
                if items:
                    old=[row for row in old if not ('fiawec.com/en/race/' in row.get('source','') and len(set(row['sessions'].values()))!=len(row['sessions']))]
                    old=merge_catalog(old,items)
                    content=json.dumps(old)
                    if not path.exists() or path.read_text()!=content:replace_text(path,content)
                    interval=clock_interval(old,today,y)
            except (OSError,ValueError,KeyError) as exc:
                LOG.info('Calendar %s %s: %s',series,y,exc)
                interval=min(interval,900 if interval<=900 else 3600)
            replace_text(marker,str(int(now+interval)))

def attach(doc,items,series):
    for e in doc.get('events',[]):
        if e.get('status')=='cancelled': continue
        date=e.get('date') or e.get('weekendEndDate','')
        start=e.get('weekendStartDate') or date
        end=e.get('weekendEndDate') or date
        title=slug(e.get('name',''))
        nearby=[r for r in items if r['day'] and (start<=r['day']<=end or
              (date and abs((datetime.fromisoformat(r['day'])-datetime.fromisoformat(date)).days)<=2))]
        named=[r for r in nearby if any(x and (x in title or title and title in x) for x in (slug(r['name']),slug(r['venue'])))]
        exact=[r for r in nearby if r['day']==date]
        matches=named if len(named)==1 else [r for r in named if r['day']==date] if named else exact
        if not matches and series in ('f2','f3') and nearby:
            parts=e['id'].split(':')
            if len(parts)>2 and parts[2]!='wiki':
                matches=[r for r in nearby if r.get('round')==e.get('round') and slug(r['venue'])==slug(parts[2])]
        if not date and not end and series in ('f2','f3'):
            from junior_calendar_dates import ALIASES
            parts=e['id'].split(':')
            code=parts[3] if len(parts)>3 and parts[2]=='wiki' else ''
            alias=dict(ALIASES,MIA='miami',MTL='montreal').get(code,'')
            if alias:
                matches=[r for r in items if r.get('round')==e.get('round') and re.search(alias,slug(r['name']+' '+r['venue']).replace('-',' '))]
            elif len(parts)>2 and parts[2]!='wiki':
                matches=[r for r in items if r.get('round')==e.get('round') and slug(r['venue'])==slug(parts[2])]
        if series=='wec' and len(matches)>1:
            timing=[r for r in matches if 'alkamel' in r.get('source','')]
            if len(timing)==1: matches=timing
        if series=='wec':
            folder=e.get('id','').split(':')[-1]
            from_folder=[r for r in items if r.get('eventFolder')==folder]
            if len(from_folder)==1: matches=from_folder
        if not matches:
            # A practice start can be published before the race start. Require both
            # round and venue; an unconfirmed race time must never be synthesized.
            identity = slug(' '.join([e.get('name',''),e.get('circuit',''),e['id']]))
            matches = [r for r in items if not r.get('day') and r.get('round') == e.get('round')
                       and slug(r.get('venue','')) and slug(r['venue']) in identity]
        if len(matches)!=1: continue
        item=matches[0]
        current={r['id']:r for r in e.get('raceSchedule',[])}
        race_ids={r['id'] for r in e.get('sessions',[])}
        for key,utc in item['sessions'].items():
            if series in ('f2','f3') and key in ('feature-race','sprint-race') and race_ids.intersection(('sprint-race','feature-race')) and key not in race_ids: continue
            row=current.setdefault(key,{'id':key})
            source=item.get('sources',{}).get(key,item['source'])
            if row.get('startAtUtc') and row.get('timeSource')!=source: continue
            row.update(date=item.get('localDates',{}).get(key,utc[:10]),startAtUtc=utc,timeSource=source)
        e['raceSchedule']=sorted(current.values(),key=lambda row: (row.get('startAtUtc') or row.get('date') or '9999', row['id']))
    return doc

def apply(body,series,label,root):
    path=Path(root)/'session-clocks'/f'{series}-{str(label)[-4:]}.json'
    if not path.exists() or not body: return body
    items=json.loads(path.read_text())
    if series=='wec':
        items=[r for r in items if 'fiawec.com/en/race/' not in r.get('source','') or len(set(r['sessions'].values()))==len(r['sessions'])]
    return json.dumps(attach(json.loads(body),items,series),ensure_ascii=False,separators=(',',':')).encode()
