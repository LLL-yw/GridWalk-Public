"""Read actual start clocks from the two public Al Kamel timing feeds."""
from collections import defaultdict
from contextlib import closing
from datetime import datetime
import json
import math
import re
import time
import unicodedata
from urllib.parse import unquote, urlsplit
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from websocket import create_connection

from series_official import FE_TIMING, WEC_FILES, official_enabled
from session_clocks import ZONES
from watch_alkamel import DUEL, GROUP, PRACTICE, RACE, WEC_SESSION, label_for

BASE = 'livetiming.alkamelsystems.com'
FEEDS = {'fe': 'fiaformulae', 'wec': 'fiawec'}


# Official series venue names are matched exactly after normalizing circuit/event
# prefixes. The time zone converts the timing folder's local date and start clock.
FE_ZONES = {
    'diriyah':'Asia/Riyadh', 'jeddah':'Asia/Riyadh',
    'beijing olympic park':'Asia/Shanghai', 'berlin':'Europe/Berlin', 'bern':'Europe/Zurich',
    'buenos aires':'America/Argentina/Buenos_Aires', 'cape town':'Africa/Johannesburg',
    'hong kong':'Asia/Hong_Kong', 'hyderabad':'Asia/Kolkata', 'jakarta':'Asia/Jakarta',
    'london':'Europe/London', 'long beach':'America/Los_Angeles', 'madrid':'Europe/Madrid',
    'marrakesh':'Africa/Casablanca', 'mexico city':'America/Mexico_City', 'miami':'America/New_York',
    'misano':'Europe/Rome', 'monaco':'Europe/Monaco', 'montreal':'America/Toronto',
    'moscow':'Europe/Moscow', 'new york city':'America/New_York', 'paris':'Europe/Paris',
    'portland':'America/Los_Angeles', 'puebla':'America/Mexico_City', 'punta del este':'America/Montevideo',
    'putrajaya':'Asia/Kuala_Lumpur', 'rome':'Europe/Rome', 'santiago':'America/Santiago',
    'sanya':'Asia/Shanghai', 'seoul':'Asia/Seoul', 'shanghai':'Asia/Shanghai',
    'sao paulo':'America/Sao_Paulo', 'tokyo':'Asia/Tokyo', 'valencia':'Europe/Madrid', 'zurich':'Europe/Zurich',
}
VENUE_ALIASES = {'mexico':'mexico city', 'new york':'new york city', 'sao paolo':'sao paulo',
                 'monza':'autodromo nazionale di monza', 'spa':'spa francorchamps', 'ad diriyah':'diriyah',
                 '24 heures du mans':'le mans', '24h le mans':'le mans',
                 'bahrain':'bahrain international circuit', 'fuji':'fuji speedway',
                 'fuji speed way':'fuji speedway'}


def words(name):
    plain = ''.join(c for c in unicodedata.normalize('NFKD', name.casefold())
                    if not unicodedata.combining(c))
    return ' '.join(re.findall(r'[a-z0-9]+', plain))


def timing_venue(name):
    name = words(name)
    rounds = {int(n) for n in re.findall(r'\b(?:round|r)\s*(\d+)\b', name)}
    name = re.sub(r'\b(?:round|r)\s*\d+\b', '', name).strip()
    name = re.sub(r'^(?:fia wec |abb fia formula e )', '', name)
    name = re.sub(r'^(?:\d+|six|eight|twenty four) hours (?:of |du )?', '', name)
    name = re.sub(r' (?:e prix|eprix|\d+ hours)$', '', name)
    return VENUE_ALIASES.get(name, name), rounds


def report_session(series, row):
    url = urlsplit(row['source'])
    expected = urlsplit(FE_TIMING if series == 'fe' else WEC_FILES)
    if url.scheme != 'https' or url.netloc != expected.netloc:
        return None
    path = unquote(url.path)
    root = '/formula-e/files/results/' if series == 'fe' else '/wec/results/'
    match = re.fullmatch(re.escape(root) + r'[^/]+/\d+_([^/]+)/[^/]+/(\d{12})_([^/]+)/.+\.pdf', path, re.I)
    event = re.fullmatch(series + r':(?:\d{4}-)?\d{4}:(\d+)', row['event'])
    if not match or not event:
        return None
    venue, rounds = timing_venue(match[1])
    number = int(event[1])
    if rounds and number not in rounds:
        return None
    zone = FE_ZONES.get(venue) if series == 'fe' else ZONES.get(venue.upper())
    if not zone:
        return None
    try:
        local = datetime.strptime(match[2], '%Y%m%d%H%M').replace(tzinfo=ZoneInfo(zone))
        if local.replace(fold=1).utcoffset() != local.utcoffset():
            return None
    except (ValueError, ZoneInfoNotFoundError):
        return None
    return venue, number, local, match[3]


def resolved_starts(series, starts, finals):
    # A repeated/corrected PDF, or separate rows from the same by-class sheet,
    # confirms one session. Ambiguous starts or overlapping reports stay open.
    candidates = defaultdict(set)
    owners = defaultdict(set)
    for end in finals:
        report = report_session(series, end)
        if not report:
            continue
        venue, number, planned, name = report
        for start in starts:
            if start['source'] != f'https://{BASE}/{FEEDS[series]}' or start['kind'] != end['kind']:
                continue
            if start['source_at'] > end['source_at'] or abs(start['source_at'] - planned.timestamp()) > 30 * 60:
                continue
            if datetime.fromtimestamp(start['source_at'], planned.tzinfo).date() != planned.date():
                continue
            site, rounds = timing_venue(start['event'])
            if site != venue or rounds and rounds != {number}:
                continue
            if start['raw_name']:
                if words(start['raw_name']) != words(name):
                    continue
            else:
                # Pre-upgrade records only retain a translated label. Accept
                # the old spelling only for unambiguous numbered sessions.
                if not re.fullmatch(r'(?:free practice|race) [1-9]', name, re.I):
                    continue
                if not start['title'].endswith(' · ' + label_for(name)[1] + '开始了'):
                    continue
            key = (venue, number, planned.timestamp(), words(name))
            candidates[start['seq']].add(key)
            owners[key].add(start['seq'])
    return {seq for seq, keys in candidates.items() if len(keys) == 1 and len(owners[next(iter(keys))]) == 1}


def snapshot(series):
    deadline = time.monotonic() + 18
    with closing(create_connection(f'wss://{BASE}/websocket', timeout=6)) as socket:
        def send(**message):
            socket.send(json.dumps(message))

        def receive():
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError('Timing snapshot expired')
            socket.settimeout(min(6, remaining))
            item = json.loads(socket.recv())
            if item.get('msg') == 'ping':
                send(msg='pong', **({'id': item['id']} if 'id' in item else {}))
            return item

        def subscribe(name, param, allowed):
            docs = {}
            send(msg='sub', id=name, name=name, params=[param])
            for _ in range(200):
                item = receive()
                if name in item.get('subs', []) and item.get('msg') == 'ready':
                    return list(docs.values())
                if item.get('msg') == 'nosub' and item.get('id') == name:
                    raise ValueError(f'Public timing subscription unavailable: {name}')
                if item.get('collection') != allowed[0]:
                    continue
                key = json.dumps(item.get('id'), sort_keys=True)
                if item.get('msg') == 'removed':
                    docs.pop(key, None)
                elif item.get('msg') in ('added', 'changed'):
                    doc = docs.setdefault(key, {})
                    doc.update({k: v for k, v in item.get('fields', {}).items() if k in allowed[1:]})
                    for k in item.get('cleared', []):
                        doc.pop(k, None)
            raise ValueError('Unexpected timing snapshot size')

        send(msg='connect', version='1', support=['1'])
        for _ in range(6):
            if receive().get('msg') == 'connected':
                break
        else:
            raise ValueError('Public timing connection unavailable')
        feeds = subscribe('livetimingFeed', FEEDS[series], ('feeds', 'running', 'isPrivate', 'isInternal', 'sessions'))
        if len(feeds) != 1:
            raise ValueError('Public timing feed unavailable')
        feed = feeds[0]
        if feed.get('isPrivate') is not False or feed.get('isInternal') is not False or not feed.get('running'):
            return []
        sessions = feed.get('sessions') or []
        if not isinstance(sessions, list) or len(sessions) > 24:
            raise ValueError('Unexpected active timing session list')
        if not sessions:
            return []
        infos = subscribe('sessionInfo', sessions, ('session_info', 'session', 'info'))
        result = []
        # DDP subscription ids must differ when several sessions are present. Open the
        # current session selected by the public viewer (the first published info row).
        if infos and infos[0].get('session') is not None:
            info = infos[0]
            statuses = subscribe('sessionStatus', info['session'], ('session_status', 'session', 'status'))
            for doc in statuses:
                if doc.get('session', info['session']) == info['session']:
                    result.append((info['session'], info.get('info') or {}, doc.get('status') or {}))
        return result


def collect(series, now, state, fetch=snapshot):
    if not official_enabled(series):
        state['pollAfter'] = now + 900
        return []
    observations = fetch(series)
    state['pollAfter'] = now + (30 if observations else 90)
    previous = state.pop('clock', {})
    updates = []
    for identity, info, status in observations:
        key = identity.get('$value') if isinstance(identity, dict) else identity
        title, meeting = str(info.get('name') or '').strip(), str(info.get('eventShortName') or '').strip()
        if not key or not meeting or not title:
            continue
        if not any(p.fullmatch(title) for p in (PRACTICE, RACE, DUEL, GROUP, WEC_SESSION)):
            continue
        start = status.get('startTime')
        if type(start) not in (int, float) or not math.isfinite(start):
            continue
        state['clock'] = {'key': key, 'start': start, 'at': now}
        if status.get('isSessionRunning') is not True or status.get('isFinished') or status.get('isClosed') or start <= 0:
            continue
        if now - 240 <= start <= now + 10:
            at = start
        elif start < 172800 and previous.get('key') == key and previous.get('start') == 0 and 0 <= now - previous['at'] <= 180:
            # Some timing systems expose seconds since local midnight. Require a
            # continuously observed zero-to-positive clock for that exact session.
            at = now
        else:
            continue
        kind, label = label_for(title)
        updates.append(dict(series=series, eventId=meeting, eventName=meeting, sessionId=str(key),
                            sessionName=label, timingTitle=title, kind=kind, state='started', at=at,
                            source=f'https://{BASE}/{FEEDS[series]}'))
    return updates
