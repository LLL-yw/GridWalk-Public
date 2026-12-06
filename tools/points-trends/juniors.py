"""Build junior single-seater championship trends from scored classifications and official points."""
import argparse
import hashlib
import itertools
import json
import re
import urllib.request
from pathlib import Path

from bs4 import BeautifulSoup

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / 'entry/src/main/resources/rawfile'
STANDINGS = ROOT / 'tools/junior-standings'
OUTPUT = RAW / 'points-trends'


def read(path):
    return json.loads(path.read_bytes())


def text(cell):
    return cell.get_text(' ', strip=True)


def scoring_tables(soup):
    tables = {}
    for table in soup.select('table.wikitable'):
        rows = table.select('tr')
        headings = [text(c) for c in rows[0].find_all(['th', 'td'])]
        if headings[:2] != ['Position', '1st'] or 'FL' not in headings:
            continue
        values = [int(text(c)) for c in rows[1].find_all(['th', 'td'])[1:]]
        scores = dict(zip(headings[1:], values, strict=True))
        tables['feature' if 'Pole' in scores else 'sprint'] = scores
    if set(tables) != {'feature', 'sprint'}:
        raise ValueError('Missing season-specific points table')
    return tables


def expanded_rows(table):
    # Teams can span 2 or 3 cars. A non-entry can span multiple races.
    held = {}
    for tr in table.select('tr'):
        row = {}
        for column, (remaining, cell) in list(held.items()):
            row[column] = cell
            if remaining == 1:
                del held[column]
            else:
                held[column] = (remaining - 1, cell)
        col = 0
        for cell in tr.find_all(['td', 'th'], recursive=False):
            while col in row:
                col += 1
            for column in range(col, col + int(cell.get('colspan', 1))):
                row[column] = cell
                span = int(cell.get('rowspan', 1))
                if span > 1:
                    held[column] = (span - 1, cell)
            col += int(cell.get('colspan', 1))
        yield [row[k] for k in sorted(row)]


def race_score(cell, series, year, venue, session, scales):
    value = text(cell)
    match = re.match(r'^(\d+)', value)
    position = int(match[1]) if match else None
    feature = session == 'FR' or session == ('R3' if year == 2021 else 'R1')
    scale = scales['feature' if feature else 'sprint']
    places = [v for k, v in scale.items() if k[0].isdigit()]
    awarded = places[position-1] if position and position <= len(places) else 0
    pole = feature and (cell.find('b') or re.search(r'\bP\b', value))
    fastest = (cell.find('i') or re.search(r'\bF\b', value)) and position and position <= 10
    lap = scale['FL'] if fastest else 0
    key = (series, year, venue, session)
    if key in {('f2', 2020, 'SOC', 'SR'), ('f2', 2021, 'JDH', 'FR'), ('f3', 2020, 'RBR2', 'R1')}:
        awarded /= 2
        lap /= 2
    if key == ('f2', 2023, 'ZAN', 'SR'):
        return 0
    if key == ('f2', 2024, 'SPA', 'SR'):
        awarded = 6 - position if position and position <= 5 else 0
        lap = 0
    if key == ('f2', 2024, 'BAK', 'FR'):
        reduced = (19, 14, 12, 10, 8, 6, 4, 3, 2, 1)
        awarded = reduced[position-1] if position and position <= len(reduced) else 0
    if key == ('f2', 2024, 'MNZ', 'SR') and position == 8:
        awarded = 0.5
    return awarded + (scale['Pole'] if pole else 0) + lap


def historic(series, year, html):
    soup = BeautifulSoup(html, 'html.parser')
    for note in soup.select('sup.reference'):
        note.decompose()
    scales = scoring_tables(soup)
    tables = []
    for table in soup.select('table.wikitable'):
        heads = [text(c) for c in table.tr.find_all(['th', 'td'])]
        if heads[0:2] not in (['Pos.', 'Driver'], ['Pos.', 'Team']) or heads[-1] != 'Points':
            continue
        expanded = iter(expanded_rows(table))
        venues = next(expanded)
        sessions = next(expanded)
        first = heads.index('No.')+1 if 'No.' in heads else 2
        circuit_codes = [text(v).split()[0] for v in venues[first:-1]]
        run_names = [text(c) for c in sessions[first:-1]]
        groups = [len(list(g)) for _, g in itertools.groupby(circuit_codes)]
        round_codes = [key for key, _ in itertools.groupby(circuit_codes)]
        counted = {}
        for cells in expanded:
            if len(cells) != len(sessions) or not text(cells[0]).isdigit():
                continue
            name = text(cells[1])
            total = float(text(cells[-1]))
            record = counted.setdefault(name, [total, [0]*len(groups), [False]*len(groups)])
            step = 0
            for i, length in enumerate(groups):
                for idx in range(step, step+length):
                    cell = cells[first+idx]
                    record[1][i] += race_score(cell, series, year, round_codes[i], run_names[idx], scales)
                    record[2][i] |= bool(text(cell))
                step += length
        kind = 'drivers' if heads[1] == 'Driver' else 'teams'
        tables.append((kind, round_codes, counted))
    return tables


def source_file(directory, name, url):
    path = directory / name
    if not path.exists():
        directory.mkdir(parents=True, exist_ok=True)
        request = urllib.request.Request(url, headers={'User-Agent': 'GridWalk championship archive/1.0'})
        with urllib.request.urlopen(request, timeout=45) as response:
            data = response.read()
        path.write_bytes(data)
    return path


def pdf_points(path, series, kind, snapshot):
    """Read the awards line; adjacent lines contain cars' finishing positions."""
    import pdfplumber
    rows = {}
    offset = 4.4 if kind == 'drivers' else (8.9 if series == 'f2' else 13.4)
    with pdfplumber.open(path) as pdf:
        for page in pdf.pages:
            words = page.extract_words(x_tolerance=0.8)
            header = next((w for w in words if w['text'] == 'TOTAL'), None)
            if not header:
                continue  # signed cover sheet
            headings = [w for w in words if w['x0'] > header['x1'] and abs(w['top'] - header['top']) < 1.5]
            centers = []
            for country, race in zip(headings[::2], headings[1::2], strict=True):
                if race['text'] not in ('1', '2') or not country['text'].isalpha():
                    raise ValueError(f'Unknown FIA race column {country["text"]} {race["text"]}')
                centers.append((country['x0'] + race['x1']) / 2)
            if len(centers) != 2 * snapshot['round']:
                raise ValueError(f'Unexpected race count in {path.name}')
            for rank in words:
                if not (25 <= rank['x0'] <= 39 and rank['text'].isdecimal() and
                        1 <= int(rank['text']) <= len(snapshot[kind]) and rank['top'] > header['top']):
                    continue
                position = int(rank['text'])
                if position in rows:
                    raise ValueError(f'Duplicate FIA rank {position}')
                awards = [0] * len(centers)
                participated = [False] * len(centers)
                for word in words:
                    center = (word['x0'] + word['x1']) / 2
                    if center < centers[0] - 9 or center > centers[-1] + 9:
                        continue
                    index = min(range(len(centers)), key=lambda idx: abs(center - centers[idx]))
                    y = word['top'] - rank['top']
                    if abs(y + offset) < 1 and re.fullmatch(r'\d+(?:\.\d+)?', word['text']):
                        awards[index] = float(word['text'])
                    if 0 < y < offset + 1.5 and re.search(r'\d|NC|DQ|DNS|DNF', word['text']):
                        participated[index] = True
                rows[position] = ([a+b for a, b in zip(awards[::2], awards[1::2])],
                                  [a or b for a, b in zip(participated[::2], participated[1::2])])
    if set(rows) != {r['position'] for r in snapshot[kind]}:
        raise ValueError(f'Missing rows in {path.name}')
    return rows


def chart_row(identity, awards, seen=None):
    if sum(awards) != identity['points']:
        raise ValueError(f'Sum {sum(awards)} differs from published {identity["points"]} for {identity["name"]}')
    total = 0
    active = seen is None
    values = []
    for i, award in enumerate(awards):
        active = active or bool(award) or seen[i]
        total += award
        values.append((int(total) if int(total) == total else total) if active else None)
    return dict(id=identity['id'], name=identity['name'], values=values)


def build(snapshot, calendar, article_dir, pdf_dir, docs):
    series = snapshot['series'].lower()
    year = snapshot['season']
    key = f'{series}-{year}'
    tables = {}
    rounds = calendar['rounds'][:snapshot['round']]
    sources = [snapshot['sourceUrl'], snapshot.get('teamSourceUrl', snapshot['sourceUrl'].replace('/drivers', '/teams'))]
    if snapshot.get('sourceType') == 'championship-season-table':
        path = source_file(article_dir, key + '-wiki.html', sources[0])
        aliases = {'MCO': 'MON', 'JDH': 'JED', 'YAS': 'YMC'}
        by_code = {r['circuitId']: r for r in calendar['rounds']}
        expected = None
        for kind, codes, rows in historic(series, year, path.read_bytes()):
            if expected is not None and codes != expected:
                raise ValueError(f'Driver/team weekend order differs for {key}')
            expected = codes
            rounds = [by_code[aliases.get(code, code)] for code in codes]
            if set(rows) != {r['name'] for r in snapshot[kind]}:
                raise ValueError(f'Participant identities differ for {key} {kind}')
            tables[kind] = [chart_row(r, *rows[r['name']][1:]) for r in snapshot[kind]]
    elif snapshot.get('sourceType') == 'fia-final-document':
        for kind in ('drivers', 'teams'):
            document = next(d for d in docs if d['series'] == snapshot['series'] and d['kind'] == kind)
            path = source_file(pdf_dir, f'{series}-{kind}.pdf', document['url'])
            if hashlib.sha256(path.read_bytes()).hexdigest() != document['sha256']:
                raise ValueError(f'Changed source document {path.name}')
            points = pdf_points(path, series, kind, snapshot)
            tables[kind] = [chart_row(r, *points[r['position']]) for r in snapshot[kind]]
    else:
        for kind in ('drivers', 'teams'):
            tables[kind] = [chart_row(r, r['roundPoints']) for r in snapshot[kind]]
    if set(tables) != {'drivers', 'teams'} or any(
            len(r['values']) != len(rounds) for rows in tables.values() for r in rows):
        raise ValueError(f'Incomplete season {key}')
    payload = dict(series=series, season=str(year), source=sources[0],
                   rounds=[dict(id=r['id'], label=r['name']) for r in rounds],
                   tables=[dict(kind=kind, className='', source=url, rows=tables[kind])
                           for kind, url in zip(('drivers', 'teams'), sources, strict=True)])
    if snapshot.get('sourceType') == 'championship-season-table':
        payload['license'] = 'Wikipedia contributors · CC BY-SA 4.0'
    return key, payload


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--articles', type=Path, default=ROOT / '.cache/junior-date-sources')
    parser.add_argument('--pdfs-2025', type=Path, default=ROOT / '.cache/standings-2025')
    parser.add_argument('--check', action='store_true', help='compare with the bundled JSON without rewriting it')
    args = parser.parse_args()
    calendars = read(RAW / 'historical-weekends.json')
    for item in read(ROOT / 'tools/junior-calendar/calendar-source.json')['seasons']:
        calendars[f'{item["series"].lower()}-{item["season"]}'] = item
    archive = read(STANDINGS / 'archive-2025-source.json')
    snapshots = [*read(STANDINGS / 'historical-season-tables.json'), *archive['snapshots'],
                 *read(STANDINGS / 'standings-source.json')['snapshots']]
    OUTPUT.mkdir(exist_ok=True)
    for item in snapshots:
        calendar = calendars[f'{item["series"].lower()}-{item["season"]}']
        key, chart = build(item, calendar, args.articles, args.pdfs_2025, archive['documents'])
        path = OUTPUT / (key + '.json')
        if args.check:
            if read(path) != chart:
                raise ValueError(f'{key} needs rebuilding')
        else:
            path.write_text(json.dumps(chart, ensure_ascii=False, separators=(',', ':'))+'\n', encoding='utf8')
        print(f'{key}: {len(chart["rounds"])} rounds')
