"""Refresh and serving intervals (seconds) for the same championship season."""
from datetime import date, datetime, timedelta, timezone
import json
from typing import NamedTuple

from published_data import calendars
from meeting_dates import junior_weekends


class CachePolicy(NamedTuple):
    refresh: int
    retry: int
    ttl: int


LIVE = CachePolicy(450, 450, 900)
ARCHIVE = CachePolicy(7 * 86400, 3600, 7 * 86400)
PRESEASON = CachePolicy(86400, 86400, 86400)
UNANNOUNCED = CachePolicy(3600, 3600, 3600)
ROUTINE = CachePolicy(3600, 3600, 7200)
BETWEEN_ROUNDS = CachePolicy(6 * 3600, 3600, 6 * 3600)
AFTER_SEASON = CachePolicy(86400, 3600, 86400)
_cached_policies = {}


def season_policy(series, end, now):
    today = datetime.fromtimestamp(now, timezone.utc).date()
    if end < today.year:
        return ARCHIVE
    calendar = calendars().get(f'{series}/{end}')
    if calendar:
        opening = datetime.fromisoformat(calendar['rounds'][0][1]).date()
        return PRESEASON if today + timedelta(days=7) < opening else UNANNOUNCED
    return UNANNOUNCED


def weekend_policy(series, end, now, body):
    today = datetime.fromtimestamp(now, timezone.utc).date()
    baseline = season_policy(series, end, now)
    if end < today.year and today > date(end + 1, 1, 14) or not body:
        return baseline
    try:
        doc = json.loads(body)
        if not isinstance(doc, dict) or doc.get('series') != series or doc.get('season') != end:
            return baseline
        published = calendars().get(f'{series}/{end}')
        windows = [(date.fromisoformat(r[1]), date.fromisoformat(r[-1])) for r in published['rounds']] if published else []
        if series in ('f2', 'f3'):
            source = junior_weekends().get((series, str(end)))
            if source:
                windows.extend((date.fromisoformat(r['startDate']), date.fromisoformat(r['endDate']))
                               for r in source[1].values() if r.get('status') != 'cancelled')
        has_calendar = bool(windows)
        if not isinstance(doc.get('events'), list) or any(not isinstance(e, dict) for e in doc['events']):
            return baseline
        events = [e for e in doc['events'] if e.get('status') != 'cancelled']
        for event in events:
            last = event.get('weekendEndDate') or event.get('date')
            if not last:
                if not has_calendar:
                    return baseline
                continue
            finish = date.fromisoformat(last)
            start = event.get('weekendStartDate')
            indy500 = series == 'indycar' and '500' in event.get('name', '') and any(
                name in event['name'].casefold() for name in ('indianapolis', '印第安纳', '印地'))
            first = date.fromisoformat(start) if start and start != last else finish - timedelta(days=18 if indy500 else 2)
            windows.append((first, finish))
        if not windows or any(b < a for a,b in windows):
            return baseline
        if any(a - timedelta(days=7) <= today <= b + timedelta(days=14) for a,b in windows):
            return UNANNOUNCED
        if end < today.year:
            return ARCHIVE
        if today < min(a for a,_ in windows):
            return PRESEASON
        if today > max(b for _,b in windows) and events and all(e.get('status') == 'completed' for e in events):
            return AFTER_SEASON
        return BETWEEN_ROUNDS
    except (ValueError, TypeError, KeyError, OSError):
        return baseline


def route_policy(metadata, now, cached=None):
    if metadata and metadata[0] == 'series':
        series, end = metadata[1], int(metadata[2][-4:])
        today = datetime.fromtimestamp(now, timezone.utc).date()
        if cached and (end >= today.year or today <= date(end + 1, 1, 14)):
            body, stamp = cached
            key = (series, end, stamp, int(now // 86400))
            policy = _cached_policies.get(key)
            if policy is None:
                if len(_cached_policies) >= 64:
                    _cached_policies.clear()
                policy = weekend_policy(series, end, now, body)
                _cached_policies[key] = policy
            return policy
        return season_policy(series, end, now)
    return ROUTINE
