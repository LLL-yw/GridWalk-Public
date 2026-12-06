"""Materialized API responses; the collector always validates against the original raw row."""
import hashlib
from pathlib import Path
import sqlite3
from threading import RLock

import fe_race_points
import formula_distance
import junior_calendar_dates
import meeting_dates
import manufacturer_cache
import season_rankings
import series_junior
import verified_race_grids
import wec_race_points
from series_official import official_enabled


BASE = Path(__file__).resolve().parent
ALTERNATE_PATHS = {
    'calendar-source.json': BASE.parent / 'tools/junior-calendar/calendar-source.json',
    season_rankings.ARCHIVE_NAME: BASE.parent / 'entry/src/main/resources/rawfile' / season_rankings.ARCHIVE_NAME,
}
JUNIOR_FILES = ('junior-calendar-dates.json', 'junior-verified-results.json', 'junior-race-gaps.json', 'calendar-source.json', 'formula-race-distances.json')
DATA_FILES = {
    'f2': JUNIOR_FILES, 'f3': JUNIOR_FILES, 'indycar': (manufacturer_cache.FILENAME,),
    'wec': ('verified-race-grids.json', 'wec-race-points.json', season_rankings.ARCHIVE_NAME,
            manufacturer_cache.FILENAME),
    'fe': ('verified-race-grids.json', 'fe-race-points.json', 'fe-session-results.json', season_rankings.ARCHIVE_NAME),
}
_catalog_lock = RLock()
_catalog_revisions = {}


def setup(db):
    db.execute('CREATE TABLE IF NOT EXISTS season_response (key TEXT PRIMARY KEY, revision TEXT NOT NULL, body BLOB NOT NULL)')
    # Also cover old collectors, direct corrections and same-timestamp reimports.
    for operation, event, row in [('insert', 'INSERT', 'NEW'), ('delete', 'DELETE', 'OLD')]:
        db.execute(f"""CREATE TRIGGER IF NOT EXISTS invalidate_season_{operation} AFTER {event} ON cache
                       WHEN {row}.key GLOB '/series/*'
                       BEGIN DELETE FROM season_response WHERE key={row}.key; END""")
    db.execute('DROP TRIGGER IF EXISTS invalidate_season_update')
    db.execute("""CREATE TRIGGER IF NOT EXISTS invalidate_season_content AFTER UPDATE OF body, key ON cache
                  WHEN OLD.key GLOB '/series/*' OR NEW.key GLOB '/series/*'
                  BEGIN DELETE FROM season_response WHERE key IN (OLD.key, NEW.key); END""")


def code_revision():
    # Code is loaded once by each worker; responses from a different release may be incompatible.
    digest = hashlib.sha256()
    for name in ('season_response', 'fe_race_points', 'fe_sessions', 'formula_distance', 'junior_calendar_dates',
                 'meeting_dates', 'manufacturer_cache', 'season_rankings', 'series_junior', 'verified_race_grids',
                 'wec_race_points'):
        digest.update((BASE / (name + '.py')).read_bytes())
    return digest.digest()


CODE_REVISION = code_revision()


def revision(series):
    paths = []
    for name in DATA_FILES[series]:
        path = BASE / name
        if name in ALTERNATE_PATHS and not path.exists():
            path = ALTERNATE_PATHS[name]
        stat = path.stat()
        paths.append((path, stat.st_mtime_ns, stat.st_ctime_ns, stat.st_size))
    suffix = '-official' if series in ('fe', 'wec') and official_enabled(series) else ''
    previous = _catalog_revisions.get(series)
    if previous is not None and previous[0] == paths:
        return previous[1] + suffix
    with _catalog_lock:
        previous = _catalog_revisions.get(series)
        if previous is None or previous[0] != paths:
            digest = hashlib.sha256(CODE_REVISION)
            for path, *_ in paths:
                digest.update(path.read_bytes())
            version = digest.hexdigest()
            # Collection code uses the same memoized catalogs. Flush even on first composition
            # in case the process has already used a catalog to collect this season.
            for loader in (formula_distance.catalog, junior_calendar_dates.catalog, meeting_dates.junior_weekends,
                           series_junior.verified_results, series_junior.verified_events, series_junior.historical_gaps, verified_race_grids.catalog,
                           fe_race_points.catalog, wec_race_points.catalog, season_rankings.standings_archive,
                           manufacturer_cache.catalog):
                loader.cache_clear()
            _catalog_revisions[series] = (paths, version)
        else:
            version = previous[1]
    return version + suffix


def needs_composition(series, season):
    return series != 'indycar' or season == '2012' or f'{series}:{season}' in manufacturer_cache.catalog()


def compose(body, series, season):
    if series in ('f2', 'f3'):
        body = junior_calendar_dates.add_calendar(body, series, season)
        body = meeting_dates.add_weekends(series_junior.add_verified_classifications(body), series, season)
        return formula_distance.add_junior(body, series, season)
    if series == 'indycar':
        if season == '2012':
            return meeting_dates.add_indy_dates(body)
        return manufacturer_cache.add_archive(body, series, season)
    body = verified_race_grids.add_verified_grids(body)
    body = wec_race_points.add_driver_points(body) if series == 'wec' else fe_race_points.add_race_points(body)
    body = season_rankings.add_archived_standings(body, series, season)
    return manufacturer_cache.add_archive(body, series, season) if series == 'wec' else body


def prepare(body, series, season):
    with _catalog_lock:
        return revision(series), compose(body, series, season)


def read(db, key, series, season):
    row = db.execute("""SELECT COALESCE(r.body,c.body), c.fetched, r.revision FROM cache c
                        LEFT JOIN season_response r USING (key) WHERE c.key=?""", (key,)).fetchone()
    if not row:
        return None
    body, stamp, stored_revision = row
    if stored_revision is not None:
        if revision(series) == stored_revision:
            return body, stamp
        raw = db.execute('SELECT body,fetched FROM cache WHERE key=?', (key,)).fetchone()
        if raw is None:
            return None
        body, stamp = raw
    version, presentation = prepare(body, series, season)
    # Migrate restored or legacy rows lazily. A competing collector may have published a
    # different body after the SELECT. Never attach an older response to the new row.
    db.execute('PRAGMA busy_timeout=0')
    try:
        db.execute("""INSERT OR REPLACE INTO season_response SELECT key,?,? FROM cache
                      WHERE key=? AND fetched=? AND body=?""", (version, presentation, key, stamp, body))
        db.commit()
    except sqlite3.OperationalError as error:
        db.rollback()
        if (error.sqlite_errorcode & 255) not in (sqlite3.SQLITE_BUSY, sqlite3.SQLITE_LOCKED):
            raise
    return presentation, stamp
