"""Observe INDYCAR's public leaderboard and official session classifications."""
import hashlib
import json
import logging
from datetime import datetime, timezone
from http.client import HTTPException

from series_official import official_enabled, polite_get

LOG = logging.getLogger('gridwalk.indywatch')
FEEDS = 'https://indycar.blob.core.windows.net/racecontrol/'
ACTIVITY = FEEDS + 'trackactivityleaderboardfeed.json'
TIMING = FEEDS + 'timingscoring-ris.json'
DETAIL = 'https://www.indycar.com/api/results/EventsSessionDetails?id='
KINDS = {'P': 'practice', 'Q': 'qualifying', 'R': 'race', 'W': 'practice'}
NETWORK_ERRORS = (OSError, HTTPException, UnicodeError, ValueError)


def read_json(url):
    return json.loads(polite_get(url, timeout=12))


def sequence(value):
    return value if isinstance(value, list) else [value] if isinstance(value, dict) else []


def timestamp(value, *, schedule=False):
    if not isinstance(value, str):
        return None
    try:
        clock = datetime.fromisoformat(value.replace('Z', '+00:00'))
        if clock.tzinfo is None:
            if not schedule:
                return None
            # Schedule is only used for the generous polling window. Actual flag
            # times in the RIS heartbeat carry the venue's UTC offset.
            clock = clock.replace(tzinfo=timezone.utc)
        return clock.timestamp()
    except (ValueError, OverflowError):
        return None


def session_kind(session):
    label = str(session.get('sessionlabel') or '').strip().lower()
    if (not label or 'combined' in label or 'test' in label
            or session.get('status', '').upper() in ('CANCELLED', 'CANCELED')):
        return None
    return KINDS.get(str(session.get('sessiontype')).upper())


def nearby(activity, now):
    active = {}
    for event in sequence(activity['trackactivity']['event']):
        event_id = str(event.get('eventid') or '')
        name = event.get('eventname')
        if not event_id.isdigit() or not name:
            continue
        for session in sequence((event.get('sessions') or {}).get('session')):
            sid = str(session.get('sessionid') or '')
            when = timestamp(session.get('startdatetime'), schedule=True)
            end = timestamp(session.get('enddatetime'), schedule=True) or when
            kind = session_kind(session)
            if not (kind and sid.isdigit() and when and when - 86400 <= now <= end + 36 * 3600):
                continue
            descriptor = dict(series='indycar', eventId=event_id, eventName=name, sessionId=sid,
                              sessionName=session['sessionlabel'], kind=kind)
            active[sid] = (descriptor, str(session.get('resultsofficial')) == '1')
    return active


def start_notice(heartbeat, active, now):
    sid = str(heartbeat.get('EventSessionID') or '')
    if sid not in active:
        return None
    event, official = active[sid]
    if official or event['eventId'] != str(heartbeat.get('EventID')):
        return None
    greens = (heartbeat.get('flagCounts') or {}).get('green')
    if not isinstance(greens, list) or not greens:
        return None
    stamps = [timestamp(value) for value in greens]
    if None in stamps:
        return None
    at = min(stamps)
    if not now - 240 <= at <= now:
        return None
    return dict(event, state='started', at=at, source=TIMING)


def final_rows(detail, event):
    rows = []
    if str(detail.get('SessionName') or '').strip().casefold() != event['sessionName'].strip().casefold():
        return []
    for entry in detail.get('records') or []:
        if entry.get('IsDeleted'):
            continue
        position = entry.get('PositionFinish')
        name = entry.get('DriverName')
        if (str(entry.get('EventsSessionsID')) != event['sessionId'] or not isinstance(name, str)
                or not name.strip() or type(position) is not int or position < 1):
            return []
        rows.append(dict(position=position, name=name.strip()))
    rows.sort(key=lambda row: row['position'])
    if [row['position'] for row in rows] != list(range(1, len(rows) + 1)):
        return []
    return rows


def collect(series, now, state):
    if series != 'indycar':
        raise ValueError('Expected INDYCAR')
    if not official_enabled(series):
        state['pollAfter'] = now + 900
        return []
    active = nearby(read_json(ACTIVITY), now)
    state['pollAfter'] = now + (30 if active else 900)
    previous = state.get('sessions', {})
    sessions = {}
    notices = []
    if any(not official for _, official in active.values()):
        try:
            start = start_notice(read_json(TIMING)['timing_results']['heartbeat'], active, now)
        except NETWORK_ERRORS as error:
            LOG.warning('INDYCAR heartbeat unavailable: %s', error)
        else:
            if start:
                notices.append(start)
    for sid, (event, official) in active.items():
        marker = sessions[sid] = previous.get(sid, {}).copy()
        if not official:
            marker['lastUnofficial'] = now
            continue
        # No native publication timestamp on this flag. Only date a result on
        # observing its transition during monitoring, never on a cold start.
        if 'published' not in marker:
            if now - marker.get('lastUnofficial', 0) > 600:
                continue
            marker['published'] = now
        if now < marker.get('recheck', 0):
            continue
        source = DETAIL + sid
        try:
            rows = final_rows(read_json(source), event)
        except NETWORK_ERRORS as error:
            LOG.warning('INDYCAR official result %s unavailable: %s', sid, error)
            continue
        if not rows:
            continue
        digest = hashlib.sha256(json.dumps(rows, ensure_ascii=False).encode()).hexdigest()
        marker['recheck'] = now + 300
        if marker.get('digest') != digest:
            at = now if marker.get('digest') else marker['published']
            notices.append(dict(event, state='final', classification=rows, at=at,
                                source=source, atBasis='officialResultObserved'))
            marker['digest'] = digest
    state['sessions'] = sessions
    return notices
