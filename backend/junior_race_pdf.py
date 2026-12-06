"""Read final Formula 2/3 race classification tables published by the FIA."""
import re
from urllib.parse import urlsplit


def session_document(name):
    """Read only classification filenames, never grids, decisions or provisional sheets."""
    name = name.lower().replace('_-_group_', '_group_')
    match = re.fullmatch(r'(race_\d+_(?:sprint|feature)(?:_[12])?|(?:free_)?practice(?:_[12])?|qualifying(?:_(?:group_)?[ab12])?)'
                         r'_(?:-_)?(?:(amended|revised)_)?(final_)?classification(?:_v?(\d+))?\.pdf', name, re.I)
    if not match:
        return None
    kind = match[1].lower()
    if not match[3] and 'practice' not in kind:
        return None
    if kind.startswith('race_'):
        _, _, category, *suffix = kind.split('_')
        key = '-'.join([category, 'race', *suffix])
    else:
        key = kind.removeprefix('free_').replace('_group_', '_').replace('_','-')
    return key, bool(match[2]), int(match[4] or 1)


def revision(sheet, series, year, event=None):
    if not sheet or sheet.get('classificationStatus') != 'final':
        return None
    url = urlsplit(sheet.get('source') or '')
    prefix = re.match(rf'/system/files/decision-document/{year}_([\w-]+?)_event_-_{series}_', url.path, re.I)
    if url.scheme != 'https' or url.netloc != 'www.fia.com' or not prefix:
        return None
    if event:
        venue = event.removeprefix(f'{series}-{year}-')
        aliases = {'monte-carlo':'monaco','barcelona-catalunya':'barcelona','qatar':'lusail'}
        if prefix[1].replace('_','-').lower() not in (venue, aliases.get(venue)):
            return None
    doc = session_document(url.path[prefix.end():])
    if not doc or doc[0] != sheet.get('sessionKey'):
        return None
    number, stamp = sheet.get('fiaDocument',0), sheet.get('fiaPublishedAt',0)
    if type(number) != int or type(stamp) != int or number < 0 or stamp < 0 or bool(number) != bool(stamp):
        return None
    return (number, doc[1], doc[2], stamp)


def newer(candidate, previous):
    if candidate[0] and previous[0]:
        return candidate > previous
    return candidate[1:] > previous[1:] or bool(candidate[0]) and candidate[1:] == previous[1:]


def complete_document(sheet, series):
    rows = sheet['rows']
    minimum = 24 if series == 'f3' else 18
    if re.fullmatch(r'qualifying-[ab]', sheet['sessionKey']):
        minimum //= 2
    ranked = [int(row['position']) for row in rows if row['position'].isdigit()]
    return (len(rows) >= minimum and ranked and ranked == list(range(1, len(ranked)+1)) and
            len({row['number'] for row in rows}) == len(rows) and all(r['number'] and r['drivers'] for r in rows)
            and bool(rows[0]['time']))


def preserve_driver_keys(sheet, previous):
    indexed = {r['number']:r for r in previous.get('rows', [])}
    rows = []
    for row in sheet['rows']:
        prior = indexed.get(row['number'], {})
        if prior.get('drivers') and row['drivers'] and prior['drivers'].split()[-1].casefold() == row['drivers'].split()[-1].casefold():
            row = dict(row)
            if prior.get('driverId'):
                row.setdefault('driverId',prior['driverId'])
            if prior.get('teamKey') and prior['team'] == row['team']:
                row.setdefault('teamKey',prior['teamKey'])
        rows.append(row)
    result = dict(sheet,rows=rows)
    if '-race' in sheet['sessionKey'] and rows[0]['laps'].isdigit():
        distance = {**sheet.get('distance',{}), 'completedLaps':int(rows[0]['laps'])}
        if previous.get('distance',{}).get('scheduledLaps'):
            distance.setdefault('scheduledLaps',previous['distance']['scheduledLaps'])
            if previous.get('distanceSource'):
                result.setdefault('distanceSource',previous['distanceSource'])
        result['distance'] = distance
    return result


def timed_classification(text, minimum):
    """The extra % column in qualifying precedes GAP. The final column is local time of day."""
    header = re.search(r'(?m)^\s*NO\s+DRIVER\s+NAT\s+TEAM\s+TIME\s+LAPS\s+(%\s+)?GAP\s+INT\s+KM/H\s+TIME OF DAY', text)
    if not header:
        raise ValueError('Missing timed classification columns')
    rows = []
    unranked = ''
    for line in text[header.end():].splitlines():
        if re.match(r'^\s*Timekeeper\s*:', line, re.I):
            break
        if line.strip().startswith(('NOT CLASSIFIED','DISQUALIFIED','EXCLUDED')):
            unranked = 'NC' if 'NOT CLASSIFIED' in line else 'DQ'
            continue
        if not re.match(r'^\s*\d+\s', line):
            continue
        if unranked:
            line = unranked + ' ' + line.strip()
        match = re.fullmatch(r'\s*(\d+|NC|DQ)\s+(\d+)\s+(.+?)\s{2,}(\S.*?)\s{2,}((?:\d+:)?\d+\.\d+)\s+(\d+)\s+(.+?)\s*', line)
        if not match:
            raise ValueError('Unrecognized timed classification row')
        rank, number, name, team, lap, laps, tail = match.groups()
        values = tail.split()
        if header[1]:
            values = values[1:]
        if (rank.isdigit() and int(rank) != len(rows)+1 or len(values) != (2 if rank=='1' else 4)
                or not re.fullmatch(r'\d\d:\d\d:\d\d', values[-1])
                or not all(re.fullmatch(r'(?:\d+:)?\d+\.\d+', v) for v in values[:-1])):
            raise ValueError('Incomplete timed classification')
        rows.append(dict(position=rank, number=number, drivers=name.strip(), team=team.strip(), group='',
                         time=lap, laps=laps, gap='' if rank=='1' else values[0]))
    if len(rows) < minimum or len({r['number'] for r in rows}) != len(rows):
        raise ValueError('Incomplete timed classification field')
    return rows


def classification(text, minimum, strict=False):
    heading = re.search(r'(?im)^\s*(?:(?:Sprint|Feature) Race(?: [12])?|Race [123]) Final Classification after (\d+) Laps?\b', text)
    if not heading and not re.search(r'(?im)^Title\s+(?:F[23]\s+)?(?:(?:SPRINT|FEATURE) RACE(?: [12])?|Race [123](?:\s*\((?:Sprint|Feature)(?: [12])?\))?)\s+(?:-\s*)?(?:(?:amended|revised)\s+)?Final Classification\b', text):
        raise ValueError('Missing final race heading')
    lines = text[heading.end() if heading else 0:].splitlines()
    header = next((i for i, line in enumerate(lines) if all(word in line for word in
                   ('DRIVER', 'TEAM', 'LAPS', 'TIME', 'GAP', 'INT', 'KM/H', 'PTS'))), None)
    if header is None:
        raise ValueError('Missing classification columns')
    cols = lines[header]
    points = cols.index('PTS') - 1
    rows = []
    numbers = set()
    disqualified = False
    for line in lines[header + 1:]:
        if re.search(r'OVERALL FASTEST LAP|FASTEST LAP BY', line, re.I):
            break
        if line.strip() in ('DISQUALIFIED', 'EXCLUDED'):
            disqualified = True
            continue
        if disqualified:
            line = line.rstrip() + '  DQ'
        driver = re.match(r'^\s*(?:(\d+)\s+)?(\d{1,3})\s+([^\d].*?)\s{2,}(\S.*?)\s{2,}(\S.*)$', line)
        if not driver:
            if strict and re.match(r'^\s*\d+\s',line):
                raise ValueError('Unrecognized FIA classification row')
            continue
        rank, number, name, team, times = driver.groups()
        if number in numbers:
            raise ValueError('Duplicate classified car')
        numbers.add(number)
        name = name.strip('* ').strip()
        values = times.split()
        laps_done = values.pop(0) if values and values[0].isdigit() else ''
        race_time = values.pop(0) if values and re.fullmatch(r'(?:\d+:){1,2}\d+\.\d+', values[0]) else ''
        leader_gap = ''
        if rank != '1' and values:
            leader_gap = values[0]
            if len(values) > 1 and values[1].upper() in ('LAP', 'LAPS'):
                leader_gap += ' ' + values[1].upper()
        award = line[points:].strip()
        status = 'DQ' if disqualified else leader_gap.upper() if leader_gap.upper() in ('DQ', 'DSQ', 'DNS', 'DNF', 'NC', 'DNC') else ''
        if rank and (not laps_done.isdigit() or not race_time or
                     int(rank) > 1 and not status and not re.fullmatch(r'(?:\d+:)?\d+\.\d+|\d+ LAPS?', leader_gap, re.I)):
            raise ValueError('Incomplete classified result for ' + number)
        rows.append(dict(position=int(rank or 0), number=number, drivers=[name], team=team,
                         className='', laps=int(laps_done) if laps_done.isdigit() else None,
                         time=race_time, gap=race_time if rank == '1' else '' if status else leader_gap,
                         points=float(award) if re.fullmatch(r'\d+(?:\.\d+)?',award) else None,
                         grid='', result=status or ('classified' if rank else 'NC')))
    ranked = [row['position'] for row in rows if row['position']]
    if (len(rows) < minimum or not ranked or ranked != list(range(1, len(ranked) + 1))
            or (heading and rows[0]['laps'] != int(heading[1]))):
        raise ValueError('Incomplete FIA race classification')
    return rows
