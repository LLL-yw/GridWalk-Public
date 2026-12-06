"""INDYCAR engine records. Race wins on the official table identify its round."""
import re
from html import unescape

BOARD = 'https://www.indycar.com/standings?standings=EngineManufacturer'


def text(markup):
    return ' '.join(unescape(re.sub(r'<[^>]*>', ' ', markup)).split())


def read_board(html, year):
    # The URL is for the active championship, even if a historical year is requested.
    if not re.search(r'<h1\b[^>]*>\s*' + re.escape(str(year)) + r'\s+Standings\s*</h1>', html, re.I):
        return []
    for table in re.findall(r'<table\b[^>]*>(.*?)</table>', html, re.I | re.S):
        headers = [text(c).casefold() for c in re.findall(r'<th\b[^>]*>(.*?)</th>', table, re.I | re.S)]
        if headers != ['rank', 'manufacturer', 'wins', 'poles', 'points']:
            continue
        board = []
        for row in re.findall(r'<tr\b[^>]*>(.*?)</tr>', table, re.I | re.S):
            cells = [text(c) for c in re.findall(r'<td\b[^>]*>(.*?)</td>', row, re.I | re.S)]
            if not cells:
                continue
            if len(cells) != 5 or not cells[1] or not all(cells[i].isdigit() for i in (0, 2, 3, 4)):
                return []
            board.append(dict(position=int(cells[0]), name=cells[1], wins=int(cells[2]), points=int(cells[4])))
        if len(board) >= 2 and len({row['name'] for row in board}) == len(board):
            return board
    return []


def ordered_events(season, points, events):
    # Use INDYCAR's points matrix: the dropdown is newest first, and exhibition
    # races and cancelled rounds can also be present on the calendar.
    by_session = {str(s['EventsSessionID']): str(e['EventID']) for e in season.get('Events') or []
                  for s in e.get('Sessions') or [] if s.get('SessionName', '').lower() == 'race'}
    by_id = {e['id'].split(':')[-1]: e for e in events}
    ordered = []
    for col in (points or {}).get('RaceAbbreviations') or []:
        sid = str(col.get('EventsSessionsID') or 0)
        if sid in ('0', '5804', '6345'):  # Totals, cancelled Toronto 2021, 2024 Thermal exhibition.
            continue
        event = by_id.get(by_session.get(sid))
        if not event or event in ordered:
            return []
        ordered.append(event)
    return ordered


def live_table(board, ordered):
    if not board:
        return None
    table = dict(table='manufacturers', className='', source=BOARD,
                 rows=[{k: row[k] for k in ('position', 'name', 'points')} for row in board])
    races = sum(r['wins'] for r in board)
    if 0 < races <= len(ordered) and all(e['status'] == 'completed' for e in ordered[:races]):
        table['throughEventId'] = ordered[races - 1]['id']
    return table


def apply_checked_events(events, season, points, checked):
    ordered = ordered_events(season, points, events)
    if season.get('Year') and int(season['Year']) == 2026:
        for i, event in enumerate(ordered, 1):
            event['round'] = i
    if checked and checked.get('eventIds'):
        for event in events:
            if event['status'] != 'completed' or event['id'] not in checked['eventIds']:
                continue
            i = checked['eventIds'].index(event['id'])
            entries = [dict(name=r['name'], positions=r['places'][i]) for r in checked['rows']]
            for entry, row in zip(entries, checked['rows']):
                if 'W' in row['bonuses'][i]:
                    entry['wonRace'] = True
                if 'P' in row['bonuses'][i]:
                    entry['wonPole'] = True
            event['indyEnginePlaces'] = entries
            event['manufacturerPointsSource'] = checked['awardSource']
        # The archived 2026 event breakdown is a cross-check, not an INDYCAR bulletin.
        return ordered
    if not checked or not ordered or not all(e['status'] == 'completed' for e in ordered):
        return ordered
    rows = checked['rows']
    if not all(len(r.get('awards', [])) == len(ordered) and sum(r['awards']) == r['points'] for r in rows):
        return ordered
    for i, event in enumerate(ordered):
        event['manufacturerPoints'] = [dict(name=r['name'], group='', points=r['awards'][i]) for r in rows]
        event['manufacturerPointsSource'] = checked['source']
    return ordered


def apply_eligibility(event, evidence):
    if not evidence or event['status'] != 'completed':
        return
    for row in event['classification']:
        engine = evidence.get('cars', {}).get(row['number'])
        if engine and row['drivers'] == [engine['driver']]:
            row['engineManufacturer'] = engine['name']
            row['indyEngineEligible'] = engine['eligible']
    if evidence.get('pole'):
        event['indyPoleNumber'] = evidence['pole']
    if evidence.get('indy500'):
        event['indy500'] = True
    event['manufacturerPointsSource'] = evidence['source']


def apply_engine_places(html, points, ordered, source):
    """Join the published eligible finishing positions to official race IDs, including doubleheaders."""
    from race_wikipedia import Table
    aliases = {'LB': 'LBH', 'GPI': 'IGP', 'IND': 'INDY', 'STL': 'GTW', 'R-AM': 'ROA',
               'NAS': 'NSS', 'MRKM': 'MRK', 'WASH': 'DC', 'WRLS': 'LAG'}
    official = [c['Track'] for c in points.get('RaceAbbreviations') or [] if c.get('EventsSessionsID')]
    official = [aliases.get(name, name) for name in official]
    if not ordered or len(official) != len(ordered):
        return
    for raw in re.findall(r'<table\b[^>]*class="[^"]*wikitable[^"]*"[^>]*>.*?</table>', html, re.S | re.I):
        # Preserve the explicit W/P superscripts but drop footnotes normally.
        marked = re.sub(r'<sup\b[^>]*>\s*([PW]{1,2})\s*</sup>', r'\1', raw, flags=re.I)
        rows = Table(marked).rows
        if not rows or len(rows[0]) < 4 or [r[0].lower().strip('.') for r in rows[0][:2]] != ['pos', 'manufacturer']:
            continue
        tracks = [col[0].replace('.', '').upper() for col in rows[0][2:-1] for _ in range(col[1])]
        if tracks[:len(ordered)] != official:
            continue
        makers = {}
        for i in range(1, len(rows) - 1):
            if i+2 >= len(rows):
                continue
            row, second, totals = rows[i:i + 3]
            if len(row) != len(tracks) + 3 or not row[0][0].isdigit() or len(second) != len(tracks) or len(totals) != len(tracks):
                continue
            name = row[1][0]
            if name not in ('Honda', 'Chevrolet') or name in makers:
                return
            credited = []
            for first, other, total in zip(row[2:-1], second, totals):
                places = [int(c[0]) for c in (first, other) if re.fullmatch(r'[1-9]\d?', c[0])]
                entry = dict(name=name, positions=places)
                flags = re.fullmatch(r'\d+\s*([PW]{1,2})', total[0].upper())
                if flags and 'W' in flags[1]:
                    entry['wonRace'] = True
                if flags and 'P' in flags[1]:
                    entry['wonPole'] = True
                credited.append(entry if places and places == sorted(set(places)) and max(places) <= 33 else None)
            makers[name] = credited
        for i, event in enumerate(ordered):
            if event['status'] != 'completed':
                continue
            entries = [values[i] for values in makers.values() if values[i]]
            ranks = [rank for item in entries for rank in item['positions']]
            if entries and len(set(ranks)) == len(ranks):
                event['indyEnginePlaces'] = entries
                event['manufacturerPointsSource'] = source
        return
