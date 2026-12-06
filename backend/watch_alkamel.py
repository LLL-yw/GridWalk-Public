"""Collect published Formula E and WEC session classifications from official timing catalogs."""
from collections import defaultdict
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import json
import logging
import re
import subprocess
from urllib.error import HTTPError
from urllib.parse import quote, urlsplit
from urllib.request import Request, urlopen

from fe_sessions import parse_duels
from qualifying_brief import bulletin
from series_official import FE_TIMING, WEC_FILES, WEC_SETTINGS, USER_AGENT, official_enabled, polite_get

FE_ROOT = 'formula-e/files/results'
DAY = 86400
PRACTICE = re.compile(r'(?:(?:free |night )?practice(?: session)?(?: [\dA-Z]+)?|warm[ -]up)$', re.I)
RACE = re.compile(r'(?:race(?: \d+)?|e-prix(?: unleashed)?)$', re.I)
DUEL = re.compile(r'Qualifying Duel (Quarter-Final|Semi-Final|Final)(?: (\d+))?$', re.I)
GROUP = re.compile(r'Qualifying Group ([AB])$', re.I)
WEC_SESSION = re.compile(r'(?:Qualifying(?: practice| session)?|Hyperpole)(?: [12])?(?: (?:HYPERCAR|LMGT3|LMP2)(?:[ /+&-].*)?)?$', re.I)
CATEGORY = re.compile(r'(?:HYPERCAR|LMGT3|LMP[123]|LMGTE)(?:[ /_-]+(?:PRO|AM|LMP2|LMGT3))*$', re.I)


def slug(text):
    return re.sub('[^a-z0-9]+', '-', text.lower()).strip('-')


def getpdf(url):
    with urlopen(Request(url, headers={'User-Agent': USER_AGENT}), timeout=12) as response:
        raw = response.read(8_000_001)
        modified = response.headers.get('Last-Modified')
    if len(raw) > 8_000_000 or not raw.startswith(b'%PDF'):
        raise ValueError('Invalid timing PDF')
    text = subprocess.run(['pdftotext', '-layout', '-', '-'], input=raw,
                          capture_output=True, timeout=10, check=True).stdout.decode('utf8')
    return text, parsedate_to_datetime(modified).timestamp() if modified else 0


def children(path):
    try:
        items = json.loads(polite_get(FE_TIMING + quote(path) + '/index.json'))['items']
    except HTTPError as error:
        if error.code == 404:
            return []
        raise
    return [i for i in items if not i.get('passwordProtected') and i['id'].startswith(path + '/')
            and '..' not in i['id'].split('/')]


def recent_session(path, now):
    # These are local session dates without a timezone; they gate traffic, never start events.
    match = re.search(r'/(\d{8})\d{4}_', path)
    if not match:
        return False
    day = datetime.strptime(match[1], '%Y%m%d').replace(tzinfo=timezone.utc).timestamp()
    return -DAY <= now - day < 3 * DAY


def label_for(title):
    if PRACTICE.fullmatch(title):
        if title.lower().startswith('warm'):
            return 'practice', '热身赛'
        suffix = re.search(r'\d+$', title)
        return 'practice', ('夜间练习' if 'night' in title.lower() else '练习赛') + (' ' + suffix[0] if suffix else '')
    if RACE.fullmatch(title):
        suffix = re.search(r'\d+$', title)
        return 'race', '正赛' + (' ' + suffix[0] if suffix else '')
    if WEC_SESSION.fullmatch(title):
        label = re.sub(r'^qualifying(?: practice| session)?', '排位赛', title, flags=re.I)
        return 'qualifying', re.sub(r'^hyperpole', '超级杆位赛', label, flags=re.I)
    return 'qualifying', title


def report_rows(series, text, allow_group=False):
    """Parse only the numbered entries in a published classification, respecting WEC class resets."""
    if re.search(r'^\s*Provisional Classification', text, re.M | re.I):
        return {}
    header = r'^\s*(?:Final )?Classification\s*$' if allow_group else r'^\s*Final Classification(?: by Category)?\s*$'
    final = re.search(header, text, re.M | re.I)
    if not final:
        return {}
    rows = defaultdict(list)
    category = ''
    expected_category = series == 'wec' and 'by category' in final[0].lower()
    for line in text[final.end():].splitlines():
        heading = re.split(r'\s{2,}|\s+Fastest Lap\b', line.strip(), maxsplit=1, flags=re.I)[0]
        if series == 'wec' and CATEGORY.fullmatch(heading):
            category = heading.upper()
        if series == 'fe':
            match = re.match(r'^\s*(\d+)\s+(?:(?:\(\d+\)|\d+|-)\s+)?(\d+)\s+(.+?)\s{2,}[A-Z]{3}\s+', line)
        else:
            match = re.match(r'^\s*(\d+)\s+(\d+)\s+(.+?)\s{2,}\S', line)
        if match:
            pos, number, name = match.groups()
            if expected_category and not category:
                return {}
            name = f'{number} 号 {name}' if series == 'wec' else name
            row = dict(position=int(pos), name=name.strip(), id=number, className=category)
            if allow_group:
                clock = re.search(r'\b\d+:\d{2}\.\d{3}\b', line[match.end():])
                if clock:
                    row['bestLap'] = clock[0]
            rows[category].append(row)
    for entries in rows.values():
        positions = [r['position'] for r in entries]
        if positions[0] != 1 or len(set(positions)) != len(positions) or len({r['id'] for r in entries}) != len(entries):
            return {}
    return rows


def from_report(series, ref, text, at, merged=''):
    title, rnd, year = ref['title'], ref['round'], ref['year']
    if series == 'fe' and not rnd:
        official_round = re.search(r'^\s*Round\s+([1-9]\d*)\s*[-–]', text, re.I | re.M)
        if not official_round:
            return []
        rnd = int(official_round[1])
    kind, label = label_for(title)
    event = dict(series=series, eventId=f'{series}:{year}:{rnd}', eventName=ref['meeting'],
                 sessionId=slug(title), sessionName=label, kind=kind, state='final', at=at, source=ref['url'])
    duel, group = DUEL.fullmatch(title), GROUP.fullmatch(title)
    if series == 'fe' and (duel or group):
        if duel:
            phase = {'quarter-final':'quarter', 'semi-final':'semi', 'final':'final'}[duel[1].lower()]
            args = dict(phase=phase, state='classification', expectedEntries=2)
            if duel[2]:
                args['heat'] = int(duel[2])
            brief = bulletin(dict(series='fe', season=year, round=rnd, reportText=text, **args))
        else:
            rows = report_rows(series, text).get('', [])
            if not rows and merged:
                # Published group order (including ties) plus the same round's final timed laps.
                group_name = group[1].upper()
                prefix = re.search(r'^\s*(Round (\d+) .+?) - Duels Merge\s*$', merged, re.M | re.I)
                if not prefix or int(prefix[2]) != rnd or f'{prefix[1]} - {title}' not in text:
                    return []
                rows = report_rows(series, text, allow_group=True).get('', [])
                official = {r['number']: r['groupTime'] for r in parse_duels(merged)
                            if r.get('group') == group_name and r.get('groupTime')}
                if not official or {r['id']: r['bestLap'] for r in rows if r.get('bestLap')} != official:
                    return []
            if not rows:
                return []
            brief = bulletin(dict(series='fe', phase='group' + group[1].upper(), season=year,
                                  round=rnd, state='final', expectedEntries=len(rows), classification=rows))
        if not brief:
            return []
        return [dict(event, brief={'title':brief['title'], 'body':brief['body']}, classification=brief['classification'])]
    results = []
    for category, entries in report_rows(series, text).items():
        item = dict(event, classification=entries)
        if category:
            item['sessionId'] += ':' + slug(category)
            if category.casefold() not in item['sessionName'].casefold():
                item['sessionName'] += ' · ' + category
        results.append(item)
    return results


def fe_candidates(now, state):
    # Round catalogs have no dates. Keep the newest rounds plus a rotating older one
    # for delayed/double-header folder creation; avoid crawling the whole season.
    if now >= state.get('seasonsUntil', 0):
        items = children(FE_ROOT)
        state['seasons'] = [x['id'] for x in sorted(items, key=lambda x:x['id'], reverse=True)
                            if x['extention'] == 'catalog'][:2]
        state['seasonsUntil'] = now + 3600
    refs = []
    active = False
    cache = state.setdefault('catalogs', {})
    file_lists = state.setdefault('files', {})
    def dirs(path, ttl):
        item = cache.get(path)
        if not item or now >= item['until']:
            item = cache[path] = {'until':now + ttl, 'paths':[[x['id'], x['title']] for x in children(path)
                                                             if x['extention'] == 'catalog']}
        return item['paths']
    for season in state['seasons']:
        years = re.search(r'(20\d\d)-(\d{2})$', season)
        if not years:
            continue
        year = int(years[1][:2] + years[2])
        rounds = sorted((p for p in dirs(season, 300)
                         if not re.search(r'^(?:R0+\b)|\b(?:test(?:s|ing)?|pre.season)\b', p[1], re.I)),
                        key=lambda p:p[0])
        selected = rounds[-3:]
        if len(rounds) > 3:
            selected.append(rounds[int(now//300) % (len(rounds)-3)])
        for rnd_path, rnd_name in selected:
            round_number = re.match(r'R(\d+)\b', rnd_name, re.I)
            for path, name in dirs(rnd_path, 300):
                if not re.search('Formula E|^Round ', name, re.I):
                    continue
                group_number = re.match(r'Round\s+(\d+)\b', name, re.I)
                match = group_number or round_number
                rnd = int(match[1]) if match else 0
                for session_path, title in dirs(path, 30 if state.get('activeUntil',0) > now else 300):
                    if not recent_session(session_path, now):
                        continue
                    active = True
                    if title != 'Duels Merge' and not any(p.fullmatch(title) for p in (PRACTICE, RACE, GROUP, DUEL)):
                        continue
                    files = file_lists.get(session_path, {})
                    if now >= files.get('until', 0):
                        tables = [f for f in children(session_path) if f['extention'].lower() == 'pdf'
                                  and re.search(r'\bClassification(?: Practice With Analysis)?_', f['title'], re.I)]
                        latest = max(tables, key=lambda f:f.get('lastModified', 0), default=None)
                        report = (dict(title=title, round=rnd, meeting=rnd_name, year=year,
                                       modified=latest.get('lastModified', 0), url=FE_TIMING+quote(latest['id']))
                                  if latest else None)
                        files = file_lists[session_path] = {'until': now + (300 if report else 30), 'report': report}
                    if files['report']:
                        refs.append(dict(files['report']))
    state['catalogs'] = {k:v for k,v in cache.items() if v['until'] > now - DAY}
    state['files'] = {k:v for k,v in file_lists.items() if v['until'] > now - DAY}
    merged = {(r['year'], r['meeting'], r['round']):r for r in refs if r['title'] == 'Duels Merge'}
    for r in refs:
        key = (r['year'], r['meeting'], r['round'])
        if GROUP.fullmatch(r['title']) and key in merged:
            r['merged'] = merged[key]
    return [r for r in refs if r['title'] != 'Duels Merge'], active


def wec_candidates(now, state):
    year = datetime.fromtimestamp(now, timezone.utc).year
    if state.get('indexYear') != year or now >= state.get('indexUntil', 0):
        settings = json.loads(polite_get(WEC_SETTINGS, data={'url':'fiawec.alkamelcloud.com'}))
        host = urlsplit(settings['galleriesUrl'])
        if host.scheme != 'https' or host.hostname != urlsplit(WEC_FILES).hostname:
            raise ValueError('Unexpected WEC manifest host')
        seasons = json.loads(polite_get(settings['galleriesUrl']))['seasons']
        path = next((x['manifestUrl'] for x in seasons if str(x['name']) == str(year)), '')
        if path.startswith(WEC_FILES + '/'):
            path = path[len(WEC_FILES)+1:]
        if path and not re.fullmatch(r'wec/manifests/[\w.-]+\.json', path):
            raise ValueError('Unexpected WEC season manifest')
        state.update(indexYear=year, indexUntil=now + 21600, manifest=path)
    if not state['manifest']:
        return [], False
    doc=json.loads(polite_get(WEC_FILES+'/'+state['manifest']))
    def walk(nodes):
        for n in nodes:
            yield from walk(n.get('children') or [])
            path=n.get('url','')
            m=re.fullmatch(r'wec/results/[^/]+/(\d+)_([^/]+)/(?:\d+_)?(?:FIA WEC(?: [^/]*)?|24 Heures du Mans)/'
                           r'\d{12}_([^/]+)/(?:[^/]+/)?(\d+_(?:Final[ _])?ClassificationByCategory_[^/]+\.pdf)',path,re.I)
            if not m or not recent_session(path,now):
                continue
            rnd, meeting, title, filename=m.groups()
            if not any(p.fullmatch(title) for p in (PRACTICE, RACE, WEC_SESSION)):
                continue
            # Prefer the by-category tables. Intermediate hour tables are filtered by their PDF heading.
            yield dict(title=title, round=int(rnd), year=year, meeting=meeting,
                       version=n.get('date',''), url=WEC_FILES+'/'+quote(path))
    selected = {}
    for ref in walk(doc['folders']):
        # Only the latest hourly checkpoint can end a race; other hours remain intermediate.
        hour = re.search(r'Hour(?:%20|_)+(\d+)', ref['url'], re.I)
        priority = (int(hour[1]) if hour else 0, 'amended' in ref['url'].lower())
        identity = (ref['round'], ref['title'], bool(hour))
        if identity not in selected or priority > selected[identity][0]:
            selected[identity] = (priority, ref)
    refs = [ref for _,ref in selected.values()]
    return refs, bool(refs)


def collect(series, now, state):
    if not official_enabled(series):
        state['pollAfter'] = now + 900
        return []
    refs, active = (fe_candidates if series == 'fe' else wec_candidates)(now, state)
    if active:
        state['activeUntil'] = now + 900
    state['pollAfter'] = now + (45 if active else 300)
    seen = state.setdefault('processed', {})
    retry = state.setdefault('reportRetries', {})
    events = []
    merged_text = {}
    n = 0
    for ref in sorted(refs, key=lambda r:r.get('modified', 0)):
        if n >= 8:
            break
        url = ref['url']
        stamp = ref.get('modified', 0)
        merged = ref.get('merged', {})
        stamp = max(stamp, merged.get('modified', 0))
        if stamp and (stamp > now+60 or now-stamp > 36*3600):
            continue
        revision = (str(ref.get('modified')) + ':' + str(merged.get('modified', ''))
                    if stamp else str(ref.get('version', '')))
        if seen.get(url) == revision or retry.get(url, 0) > now:
            continue
        n += 1
        try:
            text, header_time = getpdf(url)
            at = stamp or header_time
            if 0 < at <= now+60 and now-at <= 36*3600:
                if merged and merged['url'] not in merged_text:
                    merged_text[merged['url']] = getpdf(merged['url'])[0]
                events.extend(from_report(series, ref, text, at, merged_text.get(merged.get('url'), '')))
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            logging.getLogger(__name__).warning('Timing report pending %s: %s', url, error)
            retry[url] = now + 120
            continue
        seen[url]=revision
    current = {r['url'] for r in refs}
    state['processed'] = {k:v for k,v in seen.items() if k in current}
    state['reportRetries'] = {k:v for k,v in retry.items() if k in current and v > now}
    return events
