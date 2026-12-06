"""Probe the same loopback HTTP routes used by the app. Exit nonzero on degraded data."""
from datetime import date, datetime, timedelta, timezone
from contextlib import closing
import json
import sqlite3
import sys
from urllib.request import Request, urlopen

from cache_database import DATA_ROOT
from cache_service import TTL, junior_table
from published_data import calendars, final_tables
from meeting_dates import INDY_DATES, junior_weekends
from series_wikipedia import seasons


def checks(today):
    year = today.year
    yield f'/ergast/f1/{year}/races.json?limit=100&offset=0', 'f1'
    for path in final_tables():
        yield path, 'archive'
    for series in ('f2', 'f3', 'wec', 'indycar', 'fe'):
        labels = {str(year)}
        labels.update(key.split('/')[1] for key in calendars() if key.startswith(series + '/') and int(key.split('/')[1]) >= year)
        for label in sorted(labels):
            key = label
            if series == 'fe':
                key = next(s['key'] for s in seasons('fe') if s['label'].endswith('-' + label))
            calendar = calendars().get(f'{series}/{label}')
            preseason = calendar and today <= date.fromisoformat(calendar['rounds'][0][-1]) + timedelta(days=1)
            yield f'/series/{series}/{key}', 'calendar' if preseason else 'results'
            if series in ('f2', 'f3') and int(label) == year and not preseason:
                for kind in ('drivers', 'teams'):
                    yield f'/junior/{series}/{label}/{kind}', 'junior'
    yield f'/history/f1/{year - 1}.json', 'history'
    dated = set(junior_weekends())
    dated.update(tuple(key.split(':')[:2]) for key in INDY_DATES)
    for series, label in sorted(dated):
        if int(label) < year:
            yield f'/series/{series}/{label}', 'historical-results'


def verify(path, kind, headers, body):
    round_no = None
    if kind == 'junior':
        round_no = junior_table(body, path)
    else:
        data = json.loads(body)
        if kind == 'f1':
            page = data['MRData']
            if 'StandingsTable' in page:
                lists = page['StandingsTable']['StandingsLists']
                column = 'DriverStandings' if 'driverstandings' in path else 'ConstructorStandings'
                valid = bool(lists and lists[0].get(column))
                if valid:
                    round_no = int(lists[0]['round'])
            else:
                races = page['RaceTable']['Races']
                valid = bool(races) and ('/results.json' not in path or bool(races[0].get('Results')))
        elif kind == 'archive':
            valid = data == json.loads(final_tables()[path])
        elif kind == 'history':
            valid = bool(data['rounds'])
        else:
            valid = (data['series'] == path.split('/')[2] and bool(data['events']) and
                     (kind == 'calendar' or any(e.get('classification') for e in data['events'])))
            for event in data['events']:
                if event.get('status') == 'completed' and not event.get('classification'):
                    raise ValueError('Missing published classification: ' + event['id'])
                if event.get('status') == 'completed' and not (event.get('date') or
                        (event.get('weekendStartDate') and event.get('weekendEndDate'))):
                    raise ValueError('Missing event date: ' + event['id'])
            if data.get('coverage') == 'published-calendar' and int(headers.get('X-GridWalk-Fetched-At', 0)) <= 0:
                raise ValueError('Missing calendar revision')
        if not valid:
            raise ValueError('Missing expected season data')
    if kind in ('junior', 'f1', 'results'):
        # Allow four cache lifetimes for collector retries before reporting a failure.
        ttl = int(headers.get('X-GridWalk-TTL', TTL))
        if ttl <= 0 or int(headers['X-GridWalk-Age']) >= 4 * ttl:
            raise ValueError(f'Cache exceeded its freshness budget ({4 * ttl} seconds)')
    return round_no


def check_published_practice(year, db, read_delta):
    """Compare imported session sheets to the same incremental routes used by the app."""
    scopes = [f'practice/{series}/{year}' for series in ('f1','f2','f3','wec','indycar')]
    scopes.extend(f'practice/fe/{end-1}-{end}' for end in (year, year+1))
    checked = 0
    for scope in scopes:
        records = db.execute('SELECT event,body FROM practice_results WHERE scope=?',(scope,)).fetchall()
        if not records:
            continue
        f1 = scope.startswith('practice/f1/')
        changes = read_delta(f'history/f1/{year}' if f1 else scope)
        events = {item['key']:item['value'] for item in changes if item['key'] != '@'}
        for event, body in records:
            sheets = json.loads(body)
            if f1:
                number = event.rsplit(':',1)[-1]
                sessions = events.get(number,{}).get('sessions',[])
                delivered = {s['id']:len(s['rows']) for s in sessions}
            else:
                delivered = {s.get('sessionKey') or s['source']:len(s['rows']) for s in events.get(event,[])}
            for sheet in sheets:
                key = ('free-practice-'+sheet['source'].rsplit('/',1)[-1] if f1
                       else sheet.get('sessionKey') or sheet['source'])
                if delivered.get(key,0) < len(sheet['rows']):
                    raise ValueError(f'{event} {key}: expected {len(sheet["rows"])} rows, App returned {delivered.get(key,0)}')
                checked += 1
    return checked


def fetch_delta(scope):
    request = Request('http://127.0.0.1:8787/updates/'+scope,data=b'{}',headers={'Content-Type':'application/json'})
    with urlopen(request,timeout=12) as response:
        data = json.load(response)
    if data['scope'] != scope:
        raise ValueError('Wrong scope: '+scope)
    return data['changes']


def main():
    today = datetime.now(timezone.utc).date()
    failures = []
    paths = list(checks(today))
    rounds = {}
    for path, kind in paths:
        try:
            with urlopen('http://127.0.0.1:8787' + path, timeout=12) as response:
                body = response.read()
                current_round = verify(path, kind, response.headers, body)
                if kind == 'f1' and '/races.json' in path:
                    races = json.loads(body)['MRData']['RaceTable']['Races']
                    first_race = min(date.fromisoformat(r['date']) for r in races)
                    if today > first_race:
                        for table in ('driverstandings', 'constructorstandings'):
                            paths.append((f'/ergast/f1/{today.year}/{table}.json?limit=1&offset=0', 'f1'))
                if current_round is not None:
                    series = 'f1' if kind == 'f1' else path.split('/')[2]
                    if series in rounds and rounds[series] != current_round:
                        raise ValueError('Driver and team standings disagree on the round')
                    rounds[series] = current_round
                    if kind == 'f1' and '/driverstandings' in path:
                        paths.append((path.split('/driverstandings')[0] +
                                      f'/{current_round}/results.json?limit=100&offset=0', 'f1'))
        except (OSError, ValueError, KeyError, TypeError) as error:
            failures.append(f'{path}: {error}')
    count = len(paths)
    try:
        uri = (DATA_ROOT/'cache.sqlite3').resolve().as_uri()+'?mode=ro'
        with closing(sqlite3.connect(uri,uri=True,timeout=5)) as db:
            try:
                sheets = check_published_practice(today.year,db,fetch_delta)
            except ValueError:
                # A concurrent official correction may change row counts between SQLite and HTTP.
                sheets = check_published_practice(today.year,db,fetch_delta)
        print(f'{sheets} published session sheets verified through App updates')
    except (OSError, ValueError, KeyError, TypeError, sqlite3.Error) as error:
        failures.append(f'published session updates: {error}')
    for failure in failures:
        print(failure, file=sys.stderr)
    print(f'{count + 1 - len(failures)}/{count + 1} data checks passed')
    return int(bool(failures))


if __name__ == '__main__':
    sys.exit(main())
