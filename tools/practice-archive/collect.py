"""Read the public timing feeds into a resumable local download cache."""
import concurrent.futures
import csv
import datetime as dt
import hashlib
import io
import json
import os
import re
import sqlite3
import sys
import threading
import time
from collections import defaultdict
from contextlib import closing
from pathlib import Path
from tempfile import NamedTemporaryFile
from urllib.parse import quote, unquote, urljoin, urlsplit

import requests

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / 'entry/src/main/resources/rawfile'
CACHE = Path(os.environ.get('GRIDWALK_PRACTICE_CACHE',ROOT / '.cache/historical-practice'))
OUT = RAW / 'practice-archive'
CACHE.mkdir(parents=True, exist_ok=True)
if not os.environ.get('GRIDWALK_PRACTICE_CACHE'):
    OUT.mkdir(exist_ok=True)
FE = 'https://d112sbqg9gqc2x.cloudfront.net/'
WEC = 'https://files.alkamelcloud.com/'
INDY = 'https://www.indycar.com/api/results/'
DROP = INDY + 'SeasonDropDown?id=b856a4f1-e85c-4fac-8c36-fd58d962227a'
local = threading.local()


def get(url, body=None):
    target = CACHE / hashlib.sha256((url + str(body)).encode()).hexdigest()
    ttl = os.environ.get('GRIDWALK_PRACTICE_CACHE_SECONDS')
    if target.exists() and (not ttl or time.time()-target.stat().st_mtime < int(ttl)):
        return target.read_bytes()
    if not hasattr(local, 'client'):
        local.client = requests.Session()
        local.client.headers.update({'User-Agent': 'GridWalk/1.0 public timing archive', 'Accept': '*/*'})
    for attempt in range(3):
        try:
            r = local.client.request('POST' if body else 'GET', url, json=body, timeout=(8, 22))
            r.raise_for_status()
            data = r.content
            if data.startswith(b'\x1f\x8b'):
                import gzip
                data = gzip.decompress(data)
            temp = target.with_suffix(f'.{os.getpid()}-{threading.get_ident()}')
            temp.write_bytes(data)
            temp.replace(target)
            return data
        except requests.RequestException as err:
            if attempt == 2 or getattr(err.response, 'status_code', None) == 404:
                raise
            time.sleep(1 + attempt)


def read(url, body=None):
    return json.loads(get(url, body))


def archive(series):
    current_year = dt.datetime.now(dt.timezone.utc).year
    return {e['id']: e for p in sorted((RAW / 'offline').glob('series-' + series + '-*.json'))
            if int(p.stem.rsplit('-', 1)[1]) < current_year for e in json.loads(p.read_bytes())['events']}


def walk(node):
    if isinstance(node, dict):
        if isinstance(node.get('url'), str):
            yield node['url']
        for v in node.values():
            yield from walk(v)
    elif isinstance(node, list):
        for v in node:
            yield from walk(v)


def timing_csv(url):
    b = get(url)
    try:
        txt = b.decode('utf-8-sig')
    except UnicodeDecodeError:
        txt = b.decode('cp1252', errors='replace')
    rows = []
    for raw in csv.DictReader(io.StringIO(txt), delimiter=';'):
        r = {k.strip().upper(): (v or '').strip() for k, v in raw.items() if isinstance(k, str)}
        drivers = []
        for i in ['', '1','2','3','4','5','6']:
            name = r.get('DRIVER_' + i) or ' '.join(filter(None, [r.get('DRIVER' + i + '_FIRSTNAME'), r.get('DRIVER' + i + '_SECONDNAME')]))
            if name and name not in drivers:
                drivers.append(name)
        team = r.get('TEAM') or r.get('COMPETITOR','')
        if not drivers and r.get('DRIVER'):
            drivers.append(r['DRIVER'])
        if not drivers and not team:
            continue
        rows.append(dict(position=r.get('POS') or r.get('POSITION',''), number=r.get('NUMBER',''), drivers=' / '.join(drivers),
                         team=team, group=r.get('CLASS',''), laps=r.get('LAPS',''),
                         time=r.get('TIME') or r.get('BEST_LAP_TIME') or r.get('FL_TIME',''),
                         gap=r.get('GAP_FIRST','')))
    return rows


def date(path):
    m = re.search(r'/(\d{4})(\d\d)(\d\d)\d{4}_', path)
    return '-'.join(m.groups()) if m else ''


def is_practice(name):
    return bool(re.search(r'practic|freies training|essais libres|warm[ -]?up', name, re.I)) and not re.search(r'(?<!non )(?<!non-)qualifying practice|combined|aggregate|cumulative|rookie test', name, re.I)


def choose_csv(paths):
    candidates = [p for p in paths if p.lower().endswith('.csv') and 'classification' in p.rsplit('/', 1)[-1].lower()
                  and not re.search(r'by.?class|by.?category|by.?driver|group|sector|lap analysis', p.rsplit('/',1)[-1],re.I)]
    return min(candidates, key=lambda p: ('amended' not in p.lower(), 'final' not in p.lower(), len(p)), default='')


def wec_jobs(events):
    settings = read('https://5ucg0oksmg.execute-api.us-west-2.amazonaws.com/dev/v2/settings', {'url':'fiawec.alkamelcloud.com'})
    for s in read(settings['galleriesUrl'])['seasons']:
        year = str(s['name'])
        season_events = [e for e in events.values() if e['id'].split(':')[1] == year]
        if not season_events:
            continue
        known_slugs = {e['id'].split(':')[2] for e in season_events if len(e['id'].split(':')) == 3}
        announced = [e for e in season_events if ':calendar:' in e['id']]
        manifest = read(urljoin(WEC,s['manifestUrl']))
        sessions = defaultdict(list)
        for path in set(walk(manifest)):
            parts = path.split('/')
            if len(parts)<7 or not re.search(r'fia wec|24 (?:heures|hours)',parts[4],re.I):
                continue
            slug, folder = parts[3], parts[5]
            title = folder[13:]
            if not re.match(r'^\d{12}_',folder) or not (is_practice(title) or re.fullmatch(
                    r'(?:Qualifying(?: practice| session)?|Hyperpole)(?: [12])?(?: (?:HYPERCAR|LMGT3|LMP2)(?:[ /+&-].*)?)?',title,re.I)):
                continue
            day = date('/'+folder)
            prefix = slug.partition('_')[0]
            matches = [e for e in announced if prefix.isdigit() and int(prefix) == e['round']
                       and e['weekendStartDate'] <= day <= e['weekendEndDate']]
            if slug in known_slugs or len(matches) == 1:
                alias = matches[0]['id'] if len(matches) == 1 else ''
                sessions[(slug,folder,alias)].append(path)
        for (slug,folder,alias), files in sorted(sessions.items()):
            source = choose_csv(files)
            if not source:
                continue
            day = date('/'+folder)
            yield f'wec:{year}:{slug}', folder[13:], day, WEC + quote(source)
            if alias:
                yield alias, folder[13:], day, WEC + quote(source)


def fe_event(e):
    grid = next((e.get(key,'') for key in ('gridSource','qualifyingSource') if e.get(key,'').startswith(FE)), '')
    if grid:
        prefix = grid.rsplit('/',2)[0]
    else:
        # Locate early double-headers by their race date inside the official round directory.
        number = int(e['id'].split(':')[1][:4]) - 2013
        seasons = read(FE+'formula-e/files/results/index.json')['items']
        label = e['id'].split(':')[1]
        season = next(s for s in seasons if re.match(rf'^Season 0*{number}\b',s['title'],re.I)
                      or s['title'] == f'Season {label[-4:]} - {label[:4]}-{label[-2:]}')
        weekends = read(FE+quote(season['id'])+'/index.json')['items']
        prefix = ''
        for weekend in weekends:
            if weekend['title'].lower() != e['name'].lower() and not re.match(rf'^R0*{e["round"]}\b',weekend['title'],re.I):
                continue
            groups = [g for g in read(FE+quote(weekend['id'])+'/index.json')['items']
                      if re.search(r'formula e|^round',g['title'],re.I)]
            for group in groups:
                base = FE+quote(group['id'])
                sessions = read(base+'/index.json')['items']
                group_round = re.match(r'^round\s+0*(\d+)\b',group['title'],re.I)
                if group_round and int(group_round[1]) != e['round']:
                    continue
                race_days = {date('/'+item['id']) for item in sessions
                             if re.fullmatch(r'Race(?: \d+)?',item['title'],re.I)} - {''}
                if (e['date'] in race_days or
                        not race_days and re.match(rf'^R0*{e["round"]}\b',weekend['title'],re.I) and
                        (group_round or len(groups) == 1)):
                    prefix = base
                    break
            if prefix:
                break
        if not prefix:
            raise ValueError('no official round matched race date')
    found = []
    for session in read(prefix+'/index.json')['items']:
        if session.get('extention') != 'catalog' or not (is_practice(session['title']) or
                re.fullmatch(r'Qualifying(?: (?:Session|Group [AB]|Final|Duels))?|Duels Merge',session['title'],re.I)):
            continue
        path = session['id']
        files = [f['id'] for f in read(FE+quote(path)+'/index.json')['items']]
        source = choose_csv(files)
        found.append((e['id'],session['title'],date('/'+path),FE+quote(source) if source else ''))
    return found


def indy_jobs(events):
    for season in read(DROP):
        for event in season.get('Events') or []:
            eid = 'indycar:{}:{}'.format(season['Year'],event['EventID'])
            if eid not in events:
                continue
            for s in event.get('Sessions') or []:
                if is_practice(s['SessionName']) or (re.search(r'qualif', s['SessionName'], re.I) and not re.search(r'practice|order', s['SessionName'], re.I)):
                    yield eid,s['SessionName'].strip(),'',INDY+'EventsSessionDetails?id='+str(s['EventsSessionID'])


def indy_rows(url):
    data = read(url)
    rows = []
    for r in data.get('records') or []:
        if not r.get('IsDeleted') and r.get('DriverName'):
            rows.append(dict(position=str(r.get('PositionFinish') or ''),number=str(r.get('CarNumber') or ''),drivers=r['DriverName'],
                             team=r.get('TeamName') or '',group='',laps=str(r['LapsComplete']) if r.get('LapsComplete') is not None else '',time=r.get('BestLapTime') or r.get('ElapsedTime') or '',
                             gap=r.get('Difference') or r.get('Gap') or ''))
    timed = [row for row in rows if re.fullmatch(r'\d{1,2}:\d{2}\.\d+', str(row['time'])) and float(str(row['time']).replace(':','')) > 0]
    seconds = [int(r['time'].split(':')[0])*60 + float(r['time'].split(':')[1]) for r in timed]
    # Earlier feeds order the results by fastest lap but leave PositionFinish null.
    # Only derive ranks for timed laps when the published row order confirms that order.
    if timed and not any(row['position'] for row in rows) and seconds == sorted(seconds):
        for index, row in enumerate(timed):
            row['position'] = str(index + 1)
    d = str(data.get('SessionDate') or '').split('/')
    return rows, '{}-{:02}-{:02}'.format(int(d[2]),int(d[0]),int(d[1])) if len(d)==3 else ''


def collect(series):
    events = archive(series)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        if series == 'fe':
            jobs = []
            for e, future in [(e,pool.submit(fe_event,e)) for e in events.values()]:
                try:
                    jobs.extend(future.result())
                except Exception as ex:
                    print(e['id'],ex,flush=True)
        else:
            jobs = list(indy_jobs(events) if series=='indycar' else wec_jobs(events))
        print(series,len(jobs),'indexed',flush=True)
        by_year = defaultdict(lambda: defaultdict(list))
        def run(job):
            eid,label,day,url = job
            if not url:
                return
            rows,day = indy_rows(url) if series=='indycar' else (timing_csv(url),day)
            if rows:
                return dict(label=label,date=day,source=url,rows=rows)
        audit = []
        for job,f in [(j,pool.submit(run,j)) for j in jobs]:
            try:
                result = f.result()
                if result:
                    by_year[job[0].split(':')[1]][job[0]].append(result)
                else:
                    audit.append([*job,'no published rows in selected format'])
            except Exception as ex:
                audit.append([*job,str(ex)])
        for year, content in by_year.items():
            for sessions in content.values():
                sessions.sort(key=lambda s:(s['date'],unquote(s['source']) if series!='indycar' else int(s['source'].split('=')[-1])))
            update_archive(OUT / f'{series}-{year}.json', content)
        write(CACHE / (series+'-unresolved.json'),audit)
        print(series,'imported',sum(len(s) for m in by_year.values() for s in m.values()),'unresolved',len(audit),flush=True)


def write(path,value):
    path.write_text(json.dumps(value,ensure_ascii=False,separators=(',',':'))+'\n', encoding='utf-8')


def session_key(sheet, junior):
    if sheet.get('sessionKey'):
        return sheet['sessionKey']
    if junior and sheet['label'].strip().lower() == 'practice':
        return 'practice'
    return ''


def same_session(previous, incoming, junior):
    old_key, new_key = session_key(previous, junior), session_key(incoming, junior)
    source = incoming['source']
    if old_key == source + incoming['label']:
        return True  # Original menu key kept after substituting a verified classification.
    if old_key and new_key:
        return old_key == new_key
    if previous['source'] == source:
        return not junior or previous['label'] == incoming['label']
    # Al Kamel replaces the classification filename when publishing an amendment.
    return (urlsplit(source).hostname in ('files.alkamelcloud.com', 'd112sbqg9gqc2x.cloudfront.net')
            and previous['source'].rsplit('/', 1)[0] == source.rsplit('/', 1)[0]
            and previous['label'] == incoming['label'])


def classification_revision(sheet):
    status = sheet.get('classificationStatus')
    url = urlsplit(sheet['source'])
    if url.hostname in ('files.alkamelcloud.com', 'd112sbqg9gqc2x.cloudfront.net'):
        revision = re.search(r'_(amended|final)\.csv$', unquote(url.path), re.I)
        if revision:
            status = revision[1].lower()
    return {'final': 1, 'amended': 2}.get(status, 0)


def updated_sheet(previous, incoming):
    source = incoming['source']
    if previous.get('fiaDocument'):
        # The bundle importer can also run without current.py configuring the backend module path.
        backend = str(Path(os.environ.get('GRIDWALK_BACKEND', ROOT/'backend')))
        if backend not in sys.path:
            sys.path.append(backend)
        from junior_race_pdf import newer, revision
        identity = re.search(r'/(\d{4})_[\w-]+?_event_-_(f[23])_', previous['source'])
        if not identity:
            return previous
        year, series = identity.groups()
        old, new = revision(previous,series,year), revision(incoming,series,year)
        if not new or old and not newer(new,old):
            return previous
    if (previous['source'] != source and previous.get('sessionKey') == source + incoming['label']
            or classification_revision(previous) > classification_revision(incoming)
            or urlsplit(source).hostname == 'f1pedia.com' and urlsplit(previous['source']).hostname != 'f1pedia.com'):
        return previous
    result = {**previous, **incoming}
    if previous.get('date') and (not incoming.get('date') or
            (previous.get('dateSource') or previous.get('timeSource')) and not incoming.get('dateSource')):
        result['date'] = previous['date']
        if previous.get('dateSource'):
            result['dateSource'] = previous['dateSource']
    if previous.get('timeSource') and not (incoming.get('startAtUtc') and incoming.get('timeSource')):
        if result.get('date') == previous.get('date'):
            result['startAtUtc'] = previous['startAtUtc']
            result['timeSource'] = previous['timeSource']
        else:
            result.pop('startAtUtc', None)
            result.pop('timeSource', None)
    if previous.get('sessionKey') and not incoming.get('sessionKey'):
        result['label'] = previous['label']
    speeds = {(r['number'], r['drivers'], r['time']): r['speedMph']
              for r in previous['rows'] if r.get('speedMph')}
    if speeds and previous['source'] == source:
        rows = []
        for row in incoming['rows']:
            speed = speeds.get((row['number'], row['drivers'], row['time']))
            if speed and 'speedMph' not in row:
                row = {**row, 'speedMph': speed}
            rows.append(row)
        result['rows'] = rows
    return result


def update_archive(path, events, duplicate=None):
    if not any(events.values()):
        return
    # Bulk feeds, press reports and PDF imports can finish the same year concurrently.
    # SQLite releases this short local lock even if an importer is interrupted.
    with closing(sqlite3.connect(CACHE / 'bundle-rebuild.sqlite', timeout=60)) as lock:
        lock.execute('BEGIN IMMEDIATE')
        archive = json.loads(path.read_bytes()) if path.exists() else {}
        changed = False
        for event, sheets in events.items():
            junior = event.startswith(('f2-', 'f3-'))
            sessions = archive.get(event, [])
            for sheet in sheets:
                if not sheet.get('rows'):
                    continue
                index = next((i for i, old in enumerate(sessions) if same_session(old, sheet, junior)), None)
                if index is None:
                    if duplicate and any(duplicate(old, sheet) for old in sessions):
                        continue
                    sessions.append(sheet)
                    archive[event] = sessions
                    changed = True
                else:
                    updated = updated_sheet(sessions[index], sheet)
                    if updated != sessions[index]:
                        sessions[index] = updated
                        changed = True
        if changed:
            with NamedTemporaryFile(dir=path.parent, prefix=path.name+'.', delete=False) as temp:
                temporary = Path(temp.name)
            try:
                write(temporary, archive)
                temporary.replace(path)
            finally:
                temporary.unlink(missing_ok=True)


if __name__ == '__main__':
    collect(sys.argv[1])
