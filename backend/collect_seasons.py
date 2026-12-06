"""Refresh active calendars and explicitly requested seasons without sweeping historical archives."""
import logging
import sys
import time

from cache_service import Unavailable, collection_policy, database, refresh
from verified_archive import track_live
from season_window import first_year, last_year
from series_junior import CHAMPIONSHIPS as JUNIOR
from series_wikipedia import seasons

LOG = logging.getLogger('gridwalk')


def collection_intervals(series, end, now, cached=None):
    policy = collection_policy(f'/series/{series}/{end}', ('series', series, str(end)), now, cached)
    return policy.refresh, policy.retry


def collect(series):
    now = time.time()
    year = time.gmtime(now).tm_year
    prefix = f'/series/{series}/'
    if series in JUNIOR:
        catalog = {prefix + str(item): item for item in range(last_year(now), first_year(series) - 1, -1)}
    else:
        catalog = {prefix + item['key']: int(item['label'][-4:]) for item in reversed(seasons(series, now))}
    if not catalog:
        raise ValueError('Unknown series')
    with database() as db:
        cached = dict(db.execute('SELECT key,fetched FROM cache WHERE key LIKE ?', (prefix + '%',)))
        pending = dict(db.execute('SELECT key,requested FROM pending WHERE key LIKE ?', (prefix + '%',)))
        attempts = dict(db.execute("SELECT substr(key,9),value FROM state WHERE key LIKE ?", ('attempt:' + prefix + '%',)))
        current = {}
        for key, end in catalog.items():
            if (end >= year or end == year - 1 and time.gmtime(now).tm_yday <= 14) and key in cached:
                row = db.execute('SELECT body,fetched FROM cache WHERE key=?', (key,)).fetchone()
                if row:
                    current[key] = row
                    label = f'{end-1}-{end}' if series == 'fe' else key.rsplit('/',1)[1]
                    track_live(db, f'series/{series}/{label}')
    # Keep the previous season eligible briefly for final December classifications.
    rollover = time.gmtime(now).tm_yday <= 14
    due = []
    for key, end in catalog.items():
        if end < year and not (rollover and end == year-1) and key not in pending:
            continue
        interval, retry = collection_intervals(series, end, now, current.get(key))
        if now - cached.get(key, 0) >= interval and now - attempts.get(key, 0) >= retry:
            due.append(key)
    recent = sorted((key for key in due if catalog[key] >= year), key=catalog.get)
    requested = [key for key in due if key in pending]
    previous = [key for key in due if rollover and catalog[key] == year-1]
    jobs = []
    for group in (recent, requested, previous):
        if group:
            jobs.append(min(group, key=lambda key: attempts.get(key, 0)))
    for key in dict.fromkeys(jobs):
        with database() as db:
            row = db.execute('SELECT value FROM state WHERE key=?', ('next_fetch:' + series,)).fetchone()
        delay = max(0, row[0] - time.time()) if row else 0
        if delay > 60:
            break
        time.sleep(delay)
        with database() as db:
            db.execute('INSERT OR REPLACE INTO state VALUES (?,?)', ('attempt:' + key, time.time()))
        try:
            refresh(key, background=True)
        except Unavailable:
            LOG.warning('Deferred %s', key)


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO)
    collect(sys.argv[1])
