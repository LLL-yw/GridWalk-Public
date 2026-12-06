"""Build IndyCar championship checkpoints from the series' actual awarded points."""
import json
import re
import unicodedata
from itertools import accumulate
from pathlib import Path
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / 'entry/src/main/resources/rawfile'
SERIES_ID = 'b856a4f1-e85c-4fac-8c36-fd58d962227a'
BASE = 'https://www.indycar.com/api/results/'
CACHE = ROOT / '.cache/points-review'
CHECKED = json.loads((ROOT / 'backend/indycar_checked_points.json').read_bytes())


def source(name, path):
    cache = CACHE / name
    if not cache.exists():
        with urlopen(Request(BASE + path, headers={'User-Agent': 'GridWalk historic results'}), timeout=30) as res:
            body = res.read()
        json.loads(body)
        cache.write_bytes(body)
    return json.loads(cache.read_bytes())


def key(name):
    plain = unicodedata.normalize('NFKD', name).encode('ascii', 'ignore').decode().lower()
    result = re.sub('[^a-z0-9]', '', plain).removesuffix('jr')
    return {'michaelshank': 'mikeshank', 'juancarloscarbonell': 'jccarbonell',
            'drjackmiller': 'jackmiller'}.get(result, result)


def make_season(year, event_index):
    query = f'YearPointSummary?year={year}&id={SERIES_ID}'
    official = source(f'indy-{year}.json', query)
    # Toronto 2021 was cancelled. The 2024 Thermal exhibition paid no championship points.
    ids = [c['EventsSessionsID'] for c in official['RaceAbbreviations']
           if c['EventsSessionsID'] not in (0, 5804, 6345)]
    if year == 1996:
        ids = ids[:3]
    if year == 1997:
        ids = [1084, 1086] + ids

    rounds = []
    events = []
    archives = {}
    for i, sid in enumerate(ids, 1):
        y, event = event_index[sid]
        archive_path = RAW / f'offline/series-indycar-{y}.json'
        if y not in archives:
            archives[y] = {e['id']: e for e in json.loads(archive_path.read_bytes())['events']}
        ident = f"indycar:{y}:{event['EventID']}"
        events.append(archives[y].get(ident, {}))
        rounds.append(dict(id=ident, label=f"R{i} · {event['EventName']}"))
    if year == 1996:
        rows = [dict(id=key(r['name']), name=r['name'], values=r['firstTwo'] + [r['points']])
                for r in CHECKED['1996']]
    else:
        awards = {}
        names = {}
        positions = {}
        for r in official['DriverList']:
            name = r['DriverName']
            driver = key(name)
            if driver in awards:
                raise ValueError(f'Duplicate driver {year} {name}')
            names[driver] = name
            positions[driver] = r['OverallPosition'] or 999
            points = {p['EventsSessionsID']: p['Points'] for p in r['Points'] if p['EventsSessionsID']}
            if sum(points.values()) != r['TotalPoints']:
                raise ValueError(f'Official row does not reconcile: {year} {name}')
            awards[driver] = [points.get(sid, 0) for sid in ids]
        extra = CHECKED['singleEntries'].get(str(year))
        if extra:
            name, sid, points = extra['name'], extra['session'], extra['points']
            driver = key(name)
            awarded = [points if event_id == sid else 0 for event_id in ids]
            if sid not in ids or awards.get(driver, awarded) != awarded:
                raise ValueError(f'Conflicting single-event entry: {year} {name}')
            names[driver] = name
            awards[driver] = awarded
            positions[driver] = extra['position']
        if year == 1997:
            for i, event in enumerate(events[:2]):
                for r in event['classification']:
                    name = r['drivers'][0]
                    driver = key(name)
                    names.setdefault(driver, name)
                    awards.setdefault(driver, [0] * len(ids))[i] = r['points'] or 0
            for r in CHECKED['1997']:
                driver = key(r['name'])
                total = sum(awards.get(driver, []))
                if total != r['points']:
                    raise ValueError(f"1996–97 {driver}: {total} vs {r['points']}")
                positions[driver] = r['position']
        rows = [dict(id=driver, name=names[driver], values=list(accumulate(pts))) for driver, pts in awards.items()]
        rows.sort(key=lambda r: (-r['values'][-1], positions.get(r['id'], 999)))
    result = dict(series='IndyCar', season=str(year), source=CHECKED['sources'][2] if year == 1996 else BASE + query,
                  rounds=rounds, tables=[dict(kind='drivers', className='', rows=rows)])
    if year in (1996, 1997):
        result['sources'] = CHECKED['sources'][:3] if year == 1996 else [BASE + query, *CHECKED['sources'][3:]]
    elif extra:
        result['sources'] = [BASE + query, extra['source']]
    engine = CHECKED['manufacturerAwards'].get(str(year))
    if engine:
        manufacturers = []
        for row in engine['rows']:
            if len(row['awards']) != len(rounds) or sum(row['awards']) != row['points']:
                raise ValueError(f'Engine points do not reconcile: {year} {row["name"]}')
            manufacturers.append(dict(id=key(row['name']), name=row['name'], values=list(accumulate(row['awards']))))
        result['tables'].append(dict(kind='manufacturers', className='',
                                     source=engine.get('awardSource', engine['source']), rows=manufacturers))
    return result


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    seasons = source('indy-events.json', f'SeasonDropDown?id={SERIES_ID}')
    index = {int(s['EventsSessionID']): (int(y['Year']), e)
             for y in seasons for e in y['Events'] for s in e['Sessions']}
    out = RAW / 'points-trends'
    out.mkdir(exist_ok=True)
    for year in sorted({int(s['Year']) for s in seasons if (RAW / f'offline/series-indycar-{s["Year"]}.json').exists()}):
        result = make_season(year, index)
        (out / f'indycar-{year}.json').write_text(json.dumps(result, ensure_ascii=False, separators=(',', ':')) + '\n',
                                                   encoding='utf-8')
        print(year, len(result['rounds']), len(result['tables'][0]['rows']))


if __name__ == '__main__':
    main()
