"""Collect Formula 1 classifications into the permanent archive using official season links."""
import datetime as dt
import json
import logging
import re
import time
import unicodedata
from html.parser import HTMLParser
from http.client import HTTPException
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

import cache_service as service
import f1_archive
import result_updates
import verified_archive
from session_cadence import F1_KEYS, cancelled, delayed, f1_result_evidence, f1_slots, formula_signals, official_f1_archive, open_sessions, sheet_ids, utc_stamp

ORIGIN = 'https://www.formula1.com'
LOG = logging.getLogger('gridwalk.archive')


class ResultsPage(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.links = []
        self.rows = []
        self.row_links = []
        self.body = False
        self.row = self.cell = None
        headings=' '.join(re.findall(r'<(?:h[123]|caption|title)\b[^>]*>(.*?)</(?:h[123]|caption|title)>', html, re.I|re.S))
        self.provisional = bool(re.search(r'\bprovisional (?:race |practice |qualifying |sprint )?(?:classification|results)\b',
                                          re.sub(r'<[^>]+>', ' ', headings), re.I))
        self.feed(html)
        if self.body:
            raise ValueError('Truncated results table')

    def handle_starttag(self, tag, attrs):
        if tag == 'a':
            href = dict(attrs).get('href', '')
            self.links.append(href)
            if self.row is not None:
                self.row_links[-1].append(href)
        elif tag == 'tbody':
            self.body = True
        elif tag == 'tr' and self.body:
            self.row = []
            self.row_links.append([])
        elif tag == 'td' and self.row is not None:
            self.cell = []

    def handle_data(self, data):
        if self.cell is not None and data.strip():
            self.cell.append(data.strip())

    def handle_endtag(self, tag):
        if tag == 'td' and self.cell is not None:
            self.row.append(self.cell)
            self.cell = None
        elif tag == 'tr' and self.row is not None:
            self.rows.append(self.row)
            self.row = None
        elif tag == 'tbody':
            self.body = False


def fetch(path):
    req = Request(ORIGIN + path, headers={'User-Agent': 'GridWalkCache/0.1.0'})
    with urlopen(req, timeout=15) as response:
        actual = urlsplit(response.geturl())
        if actual.hostname != 'www.formula1.com' or actual.path.rstrip('/') != path.rstrip('/'):
            raise ValueError('Official results page redirected to a different event or session')
        raw = response.read(5_000_001)
    if len(raw) > 5_000_000:
        raise ValueError('Page exceeds maximum size')
    return ResultsPage(raw.decode('utf8'))


def slug(value):
    ascii_name = unicodedata.normalize('NFKD', value).encode('ascii', 'ignore').decode().lower()
    return re.sub('[^a-z0-9]+', '_', ascii_name).strip('_')


def preserve_driver_details(rows, previous):
    by_number = {r['number']:r for r in previous if r.get('number')}
    for row in rows:
        other = by_number.get(row['number'])
        if not other or slug(f1_archive.name(other['Driver'])) != slug(f1_archive.name(row['Driver'])):
            continue
        for field in ('grid','FastestLap'):
            if field in other:
                row[field] = other[field]
        team = other.get('Constructor', {})
        if team.get('constructorId') and slug(team.get('name','')) == slug(row['Constructor']['name']):
            row['Constructor'] = {**row['Constructor'], 'constructorId':team['constructorId']}


def classification(page, kind, identities):
    rows = []
    for cells in page.rows:
        if len(cells) == 1 and 'No results available' in ' '.join(cells[0]):
            continue
        if len(cells) not in ((8,) if kind in ('qualifying', 'sprint-qualifying') else (6, 7)):
            raise ValueError('Unexpected result columns')
        pos, num, driver_parts, team_parts = cells[:4]
        given, family, code = driver_parts
        team = ' '.join(team_parts)
        driver = identities.get(('driver', slug(given + ' ' + family)), {
            'driverId': slug(given + ' ' + family), 'givenName': given, 'familyName': family, 'code': code})
        constructor = identities.get(('team', slug(team)), {'constructorId': slug(team), 'name': team})
        row = {'number': num[0], 'Driver': driver, 'Constructor': constructor, 'positionText': pos[0]}
        if pos[0].isdigit():
            row['position'] = pos[0]
        else:
            row['position'] = '0'
        if not num[0].isdigit() or not driver['driverId'] or not team:
            raise ValueError('Invalid competitor')
        if kind in ('qualifying', 'sprint-qualifying'):
            if cells[7] and cells[7][0].isdigit():
                row['laps'] = cells[7][0]
            for key, parts in zip(('Q1', 'Q2', 'Q3'), cells[4:7]):
                if parts and re.fullmatch(r'\d+:\d{2}\.\d+', parts[0]):
                    row[key] = parts[0]
        else:
            laps, timing = (' '.join(cell) for cell in cells[4:6])
            points = ' '.join(cells[6]) if len(cells) == 7 else ''
            if laps.isdigit():
                row['laps'] = laps
            if re.fullmatch(r'\d+(?:\.\d+)?', points):
                row['points'] = points
            elif points not in ('', '-', '—', '–'):
                raise ValueError('Invalid points')
            if timing.startswith('+') or ':' in timing:
                row['Time'] = {'time': timing}
            else:
                row['status'] = timing
        rows.append(row)
    return rows


def practice_sheet(page, number, url):
    rows = []
    for cells in page.rows:
        if len(cells)==1 and 'No results available' in ' '.join(cells[0]):
            continue
        if len(cells)!=6 or len(cells[2])!=3:
            raise ValueError('Unexpected F1 practice classification')
        pos,num,driver,team,timing,laps = [' '.join(c) for c in cells]
        given, family, _ = cells[2]
        if not num.isdigit() or not pos or not given or not family or not team:
            raise ValueError('Invalid F1 practice competitor')
        rows.append(dict(position=pos, number=num, drivers=given+' '+family, team=team, group='',
                         time=timing if ':' in timing else '', gap=timing if timing.startswith('+') else '',
                         laps=laps if laps.isdigit() else ''))
    leader = next((r for r in rows if r['position'] == '1'), {})
    if (not any(r['laps'] and int(r['laps']) > 0 and (r['time'] or r['gap']) for r in rows)
            or len({r['number'] for r in rows})!=len(rows)):
        return None
    measured = (re.fullmatch(r'\d+:\d{2}\.\d+', leader.get('time', '')) and leader.get('laps')
                and int(leader['laps']) > 0 and not page.provisional)
    return dict(label=f'练习赛 {number}',classificationStatus='final' if measured else 'provisional',source=url,date='',rows=rows)


def collect(year, only_round=None, only_kind=None, official_document=False):
    index = fetch(f'/en/results/{year}/races')
    pattern = re.compile(fr'/en/results/{year}/races/\d+/([a-z0-9-]+)/race-result')
    links = list(dict.fromkeys(h for h in index.links if pattern.fullmatch(h)))
    dates = {}
    for cells, hrefs in zip(index.rows, index.row_links):
        href = next((h for h in hrefs if pattern.fullmatch(h)), None)
        if href:
            dates[href] = dt.datetime.strptime(' '.join(cells[1]) + f' {year}', '%d %b %Y').date()
    with service.database() as db:
        saved = db.execute("SELECT key,body,fetched FROM cache WHERE key LIKE '/ergast/f1/%'").fetchall()
        for key, body, stamp in saved:
            if only_round:
                continue
            f1_archive.store(db, key.partition('?')[0], body, stamp, 'https://api.jolpi.ca' + key)
        old = db.execute('SELECT body FROM f1_archive WHERE year=? ORDER BY fetched', (year,)).fetchall()
    # Preserve the season schedule independently of the ordinary cache so that
    # qualifying/sprint can be archived before Sunday has a published result.
    with service.database() as db:
        db.execute("CREATE TABLE IF NOT EXISTS f1_schedules(year INTEGER PRIMARY KEY, body BLOB NOT NULL, fetched REAL NOT NULL)")
        for key, body, stamp in saved:
            if key != f'/ergast/f1/{year}/races.json?limit=100&offset=0':
                continue
            m = json.loads(body)['MRData']
            races = m['RaceTable']['Races']
            if races and len(races) == int(m['total']) and int(m['offset']) == 0:
                db.execute("""INSERT INTO f1_schedules VALUES(?,?,?) ON CONFLICT(year) DO UPDATE SET
                            body=excluded.body, fetched=excluded.fetched WHERE excluded.fetched > f1_schedules.fetched""",
                           (year, body, stamp))
        persisted = db.execute("SELECT body FROM f1_schedules WHERE year=?", (year,)).fetchone()
    calendar = {int(e['round']): e for e in json.loads(persisted[0])['MRData']['RaceTable']['Races']} if persisted else {}
    identities = {}
    for (body,) in old:
        m = json.loads(body)['MRData']
        for e in m.get('RaceTable', {}).get('Races', []) + m.get('StandingsTable', {}).get('StandingsLists', []):
            for field in [*f1_archive.FIELDS.values(), *f1_archive.STANDINGS.values()]:
                for r in e.get(field, []):
                    if 'Driver' in r:
                        identities['driver', slug(f1_archive.name(r['Driver']))] = r['Driver']
                    for t in r.get('Constructors', []) + ([r['Constructor']] if 'Constructor' in r else []):
                        identities['team', slug(t['name'])] = t
    today = dt.datetime.now(dt.timezone.utc).date()
    signals = formula_signals(service.ROOT, 'f1')
    if not links:
        raise ValueError("No official race links found")
    archive_slot = True
    for number, link in reversed(list(enumerate(links, 1))):
        if only_round is not None and only_round != number:
            continue
        race = calendar.get(number)
        date = dt.date.fromisoformat(race['date']) if race else dates.get(link)
        if not date or date > today + dt.timedelta(days=4):
            continue
        if link in dates and abs((dates[link] - date).days) > 1:
            raise ValueError('Season index disagrees with calendar date')
        with service.database() as db:
            active = open_sessions(f1_slots(db, year, time.time(), number, service.ROOT), time.time()) if abs((today-date).days) <= 5 else False
        if date < today and not active and only_round is None:
            with service.database() as db:
                last = db.execute('SELECT value FROM state WHERE key=?',(f'f1-official-check:{year}:{number}',)).fetchone()
            if last and time.time() - last[0] < (7 * 86400 if (today - date).days > 14 else 3600):
                continue
        age = (today-date).days
        if age>14 and not archive_slot:
            continue
        retry = 86400 if age>14 else 240 if active else 3600
        with service.database() as db:
            if only_round is None and not db.execute('''INSERT INTO state VALUES (?,?) ON CONFLICT(key) DO UPDATE
                    SET value=excluded.value WHERE state.value<=excluded.value-?''',
                    (f'f1-official-attempt:{year}:{number}',time.time(),retry)).rowcount:
                continue
        if age>14:
            archive_slot = False
        prefix = link.rsplit('/', 1)[0]
        location = pattern.fullmatch(link)[1]
        event = {k: race[k] for k in ('season','round','raceName','Circuit','date')} if race else {
            'season': str(year), 'round': str(number), 'date': date.isoformat(),
            'raceName': location.replace('-', ' ').title() + ' Grand Prix', 'Circuit': {'circuitId': slug(location)}}
        try:
            race_page = fetch(link)
        except (OSError, HTTPException, ValueError) as error:
            LOG.warning('Round page %s unavailable: %s', link, error)
            continue
        sessions = [('results', link)]
        for kind, action in [('qualifying', 'qualifying'), ('sprint-qualifying', 'sprint-qualifying'), ('sprint', 'sprint-results')]:
            if prefix + '/' + action in race_page.links:
                sessions.append((kind, prefix + '/' + action))
        published_race = False
        retry_session = False
        def started(kind):
            if only_kind and only_kind != kind:
                return False
            if not race:
                return date<=today or bool(only_kind and official_document)
            if cancelled(race):
                return False
            field = next((k for k,v in F1_KEYS.items() if v == kind and (k == 'Race' or k in race)), None)
            slot = race if field == 'Race' else race.get(field, {})
            stamp = utc_stamp(slot.get('date','')+'T'+slot.get('time',''))
            signal=signals.get(f'{year}-{number}/{kind}', {})
            if cancelled(slot) or signal.get('phase')=='cancelled':
                return False
            if stamp is None:
                # An index can expose links and provisional rosters days before a
                # session. With no clock, only a published date or a real signal
                # can bring that individual session into the collection window.
                day = slot.get('date') or date.isoformat()
                return (only_kind is not None or signal.get('phase') in ('started','finished','official')
                        or (day<=today.isoformat() and not delayed(slot) and not delayed(race) and signal.get('phase')!='delayed'))
            if only_kind or signal.get('phase') in ('started','finished','official'):
                return stamp is None or stamp<=time.time() or signal.get('phase')=='started'
            return not (delayed(slot) or delayed(race)) and signal.get('phase')!='delayed' and (stamp is None or stamp<=time.time())
        for kind, path in sessions:
            if not started(kind):
                continue
            try:
                page = race_page if path == link else fetch(path)
                rows = classification(page, kind, identities) if not page.provisional else []
            except (OSError, HTTPException, ValueError, IndexError, KeyError) as error:
                LOG.warning('Classification %s unavailable: %s', path, error)
                retry_session = True
                continue
            if not f1_result_evidence(kind,rows):
                continue
            if kind in ('qualifying','sprint-qualifying') and not official_document and not any(r.get('Q3') for r in rows):
                continue
            published_race |= kind == 'results'
            if kind in ('results', 'sprint') and any(r.get('points') is None for r in rows):
                retry_session = True
            field = f1_archive.FIELDS[kind]
            payload = {'series':'f1','total':str(len(rows)),'offset':'0','limit':'100',
                        'RaceTable':{'season':str(year),'round':str(number),'Races':[{**event,field:rows,'classificationStatus':'final'}]}}
            with service.database() as db:
                api_path = f'/ergast/f1/{year}/{number}/{kind}.json'
                # Keep supplementary fields already published for the same driver.
                previous = f1_archive.page(db, api_path, '')
                if previous:
                    prior = json.loads(previous[0])['MRData']['RaceTable']['Races'][0][field]
                    preserve_driver_details(rows, prior)
                body = json.dumps({'MRData':payload}, ensure_ascii=False).encode()
                if f1_archive.store(db, api_path, body, time.time(), ORIGIN + path):
                    LOG.info('Archived %s: %s rows', api_path, len(rows))
                verified_archive.track_live(db, 'history/f1/' + str(year))
        for n in (1,2,3):
            path = f'{prefix}/practice/{n}'
            if started(f'practice{n}') and path in race_page.links:
                try:
                    sheet = practice_sheet(fetch(path),n,ORIGIN+path)
                except (OSError, HTTPException, ValueError) as error:
                    LOG.warning('Practice %s unavailable: %s', path, error)
                    retry_session = True
                    continue
                if sheet and sheet['classificationStatus']=='final':
                    with service.database() as db:
                        result_updates.import_practice(db,'f1',str(year),{f'f1:{year}:{number}':[sheet]})
                        verified_archive.track_live(db,'history/f1/' + str(year))
        if published_race and not retry_session:
            with service.database() as db:
                db.execute('INSERT OR REPLACE INTO state VALUES (?,?)',(f'f1-official-check:{year}:{number}',time.time()))


def index_interval(today, dates):
    if not dates or any(not day for day in dates):
        return 3600
    days=[(dt.date.fromisoformat(day)-today).days for day in dates]
    if any(-14<=day<=7 for day in days):return 3600
    return 86400 if max(days)<0 or min(days)>0 else 21600


def collect_event(year, number, kind, official_document=False):
    if kind not in F1_KEYS.values():
        return False
    def published(db):
        if kind.startswith('practice'):
            return kind in sheet_ids(db, f'practice/f1/{year}', f'f1:{year}:{number}')
        row=db.execute('SELECT body FROM f1_archive WHERE year=? AND round=? AND kind=? AND source LIKE ?',
                       (year,number,kind,ORIGIN+'/%')).fetchone()
        return bool(row and official_f1_archive(kind,row[0]))
    with service.database() as db:
        if not official_document and published(db):
            return True
    collect(year, number, kind, official_document)
    with service.database() as db:
        return published(db)


def scheduled_collect(year, today, now):
    key=f'f1-index:{year}'
    with service.database() as db:
        cached=db.execute('SELECT body FROM cache WHERE key=?',
            (f'/ergast/f1/{year}/races.json?limit=100&offset=0',)).fetchone()
        if not cached and db.execute("SELECT 1 FROM sqlite_master WHERE name='f1_schedules'").fetchone():
            cached=db.execute('SELECT body FROM f1_schedules WHERE year=?',(year,)).fetchone()
        dates=[]
        if cached:
            data=json.loads(cached[0])['MRData']
            races=data['RaceTable']['Races']
            if len(races)==int(data['total']) and int(data['offset'])==0:
                dates=[r.get('date') for r in races]
        interval=300 if open_sessions(f1_slots(db,year,now,root=service.ROOT),now) else index_interval(today,dates)
        done=db.execute('SELECT value FROM state WHERE key=?',(key,)).fetchone()
        if done and now-done[0]<interval:return
        if not db.execute('''INSERT INTO state VALUES (?,?) ON CONFLICT(key) DO UPDATE
            SET value=excluded.value WHERE state.value<=excluded.value-?''',
            (key+':attempt',now,min(900,interval))).rowcount:return
    collect(year)
    with service.database() as db:
        db.execute('INSERT OR REPLACE INTO state VALUES (?,?)',(key,now))


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO)
    today=dt.datetime.now(dt.timezone.utc).date()
    try:
        scheduled_collect(today.year,today,time.time())
    finally:
        if today.month==1 and today.day<=14:
            scheduled_collect(today.year-1,today,time.time())
