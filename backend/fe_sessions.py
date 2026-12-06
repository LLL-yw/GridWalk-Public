"""Formula E official timing classifications and awarded championship points."""
import csv
import io
import re
import subprocess
import unicodedata


def fe_driver_key(name):
    return ''.join(c for c in unicodedata.normalize('NFKD', name.casefold()) if c.isalnum())


def parse_superpole(text):
    """Read the combined group / Super Pole sheet, keeping non-classified entrants."""
    if not re.search(r'\b(?:final|provisional|amended)\s+classification\b',text,re.I):
        return []
    lines=text.splitlines()
    rows=[]
    lap=re.compile(r"(?<![\w.':])(?:\d{1,2}:)?\d{1,2}\.\d{3}(?![\w.'])")
    def center(match):
        return (match.start()+match.end())/2
    for index,line in enumerate(lines):
        if not re.search(r'\bdriver\s+nat\s+team\b',line,re.I):
            continue
        sub=next((s for s in lines[index+1:index+5] if s.strip()),'')
        def column(pattern):
            return re.search(pattern,line,re.I) or re.search(pattern,sub,re.I)
        total=column(r'\btime\b')
        group=column(r'\b(?:groups(?:\s+qualifying session)?|qualifying session)\b')
        pole=column(r'\bsuper\s*pole(?: session)?\b')
        if not (group and pole and total):continue
        columns=[(center(group),'groupTime'),(center(pole),'superPole'),(center(total),'time')]
        for body in lines[index+1:]:
            if re.search(r'\bdriver\s+nat\s+team\b',body,re.I):break
            found=re.match(r'^\s*(?:(\d{1,2})\s+)?(\d{1,3})\s+(.+?)\s{2,}([A-Z]{3})\s+',body)
            if not found:continue
            rank,number,name,_=found.groups()
            # The team ends before the first clock, including when the group time is blank.
            times=list(lap.finditer(body,found.end()))
            team=body[found.end():times[0].start() if times else None].strip()
            if not team or not name.strip():return []
            row=dict(position=int(rank or 0),number=number,drivers=[name.strip()],team=team)
            if not rank:row.update(positionText='NC',result='未分类')
            for clock in times:
                middle=center(clock)
                if 'time' in row or middle>center(total)+7:
                    row.setdefault('gap',clock.group())
                    continue
                x,field=min(columns,key=lambda p:abs(p[0]-middle))
                if abs(x-middle)>9 or field in row:return []
                row[field]=clock.group()
            rows.append(row)
    ranks=[r['position'] for r in rows if r['position']]
    if (len(rows)<10 or len(rows)>35 or len({r['number'] for r in rows})!=len(rows)
            or ranks!=list(range(1,len(ranks)+1)) or not rows[0].get('time') or not rows[0].get('superPole')):
        return []
    return rows


def pdf_superpole(content):
    if not content.startswith(b'%PDF') or len(content)>2_000_000:return []
    result=subprocess.run(['pdftotext','-f','1','-l','3','-layout','-','-'],input=content,
                          capture_output=True,timeout=5)
    return parse_superpole(result.stdout.decode('utf8','replace')) if result.returncode==0 else []


def parse_merged_qualifying(text):
    """Read the official combined groups or groups-and-Super-Pole CSV."""
    reader = csv.DictReader(io.StringIO(text.lstrip('\ufeff')), delimiter=';')
    required = {'POSITION', 'NUMBER', 'STATUS', 'TIME', 'TEAM', 'DRIVER_FIRSTNAME', 'DRIVER_SECONDNAME'}
    if not required.issubset(reader.fieldnames or []):
        return []
    lap = re.compile(r'(?:\d{1,2}:)?\d{1,2}\.\d{3}')
    group_columns = [k for k in reader.fieldnames if re.fullmatch(r'(?:QUALIFYING_)?GROUP_[A-D1-4]', k)]
    rows, numbers = [], set()
    for record in reader:
        data = {k: (v or '').strip() for k, v in record.items() if k}
        number, rank = data['NUMBER'], data['POSITION']
        if not number.isdigit() or number in numbers or not rank.isdigit() or not data['DRIVER_SECONDNAME']:
            return []
        numbers.add(number)
        name = ' '.join(filter(None, (data['DRIVER_FIRSTNAME'], data['DRIVER_SECONDNAME'])))
        row = dict(number=number, position=int(rank), drivers=[name], team=data['TEAM'])
        if data['STATUS'].casefold() == 'not classified':
            row.update(positionText='NC', result='未分类')
        if lap.fullmatch(data['TIME']):
            row['time'] = data['TIME']
        groups = [data[k] for k in group_columns if lap.fullmatch(data[k])]
        if len(groups) == 1:
            row['groupTime'] = groups[0]
        if data.get('GROUP'):
            row['group'] = data['GROUP']
        if lap.fullmatch(data.get('SUPER_POLE', '')):
            row['superPole'] = data['SUPER_POLE']
        if re.fullmatch(r'\+?(?:\d+:)?\d+\.\d+', data.get('GAP_FIRST', '')):
            row['gap'] = data['GAP_FIRST']
        rows.append(row)
    if not rows or not rows[0].get('time') or [r['position'] for r in rows] != list(range(1, len(rows) + 1)):
        return []
    return rows


def parse_duels(text):
    lines = text.splitlines()
    header = next((line for line in lines if 'POS' in line and 'SEMIS' in line and 'FINAL' in line), '')
    if not header or not ('QUARTERS' in header or 'DUELS' in header) or not re.search(r'FINAL\s+CLASSIFICATION', text, re.I):
        return []
    stages = [(header.index(label), key) for label, key in (
        ('QUARTERS' if 'QUARTERS' in header else 'DUELS', 'quarter'), ('SEMIS', 'semi'), ('FINAL', 'final'))]
    group_time = re.search(r'(?:QP\s+)?GROUPS\b', header)
    if group_time:
        stages.insert(0, (group_time.start(), 'groupTime'))
    results = []
    for line in lines:
        match = re.match(r'^\s*(\d+)\s+(\d+)\s+(.+?)\s{2,}([A-Z]{3})\s+(.+?)\s*$', line[:108])
        if not match:
            continue
        position, number, name, _, team = match.groups()
        row = dict(position=int(position), number=number, drivers=[name.strip()], team=team.strip())
        tail = line[108:]
        group = re.match(r'\s*([AB])\b', tail)
        if group:
            row['group'] = group[1]
        for clock in re.finditer(r'\b(?:\d+:)?\d{1,2}\.\d{3}\b', tail):
            offset = 108 + clock.start()
            location, key = min(stages, key=lambda stage: abs(stage[0] - offset))
            if abs(location - offset) < 10:
                row[key] = clock.group()
        results.append(row)
    return results


def pdf_duels(content):
    if not content.startswith(b'%PDF'):
        return []
    process = subprocess.run(['pdftotext', '-layout', '-', '-'], input=content, capture_output=True, timeout=10)
    return parse_duels(process.stdout.decode('utf-8', 'replace')) if process.returncode == 0 else []


def score(value):
    if value is not None and re.fullmatch(r'-?\d+(?:\.\d+)?', value.strip()):
        number = float(value)
        return int(number) if number.is_integer() else number
    return None


def championship_scores(text):
    reader = csv.DictReader(io.StringIO(text.lstrip('\ufeff')), delimiter=';')
    columns = {}
    for field in reader.fieldnames or []:
        match = re.fullmatch(r'R(\d+)\s+.+?_(Race|Qualifying)_(.+)', field, re.I)
        if match:
            columns.setdefault(int(match[1]), {})[(match[2].lower(), match[3].lower())] = field
    result = {}
    for record in reader:
        name = ' '.join(filter(None, [record.get('DRIVER_NAME'), record.get('DRIVER_LASTNAME')]))
        driver = fe_driver_key(name or record.get('Participant') or '')
        if not driver:
            continue
        for number, fields in columns.items():
            def value(session, kind):
                return record.get(fields.get((session, kind)))
            raw = value('race', 'points')
            race = score(raw)
            race_pole = score(value('race', 'polepoints'))
            qualifying_pole = score(value('qualifying', 'polepoints'))
            pole = qualifying_pole if qualifying_pole is not None else race_pole
            fastest = score(value('race', 'fastestlappoints'))
            extra = score(value('race', 'totalextrapoints'))
            qualifying = score(value('qualifying', 'points'))
            if race is None and (raw or '').strip() in ('', 'NC', 'NS', 'DNR', 'DSQ') and extra is not None:
                race = 0
            values = {k:v for k,v in [('points', race), ('polePoints', pole), ('fastestLapPoints', fastest),
                                      ('duelPoints', qualifying)] if v is not None}
            qual_extra = score(value('qualifying', 'totalextrapoints'))
            if (extra is not None and race is not None
                    and (('qualifying', 'points') not in fields or qualifying is not None)
                    and (qualifying_pole is None or qual_extra is not None)):
                values['roundPoints'] = race + extra + (qualifying or 0) + (qual_extra or 0)
                if pole is not None and fastest is not None and extra + (qual_extra or 0) != pole + fastest:
                    values['otherPoints'] = extra + (qual_extra or 0) - pole - fastest
            if values:
                result.setdefault(number, {})[driver] = values
    return result


def apply_scores(event, scores, archived=False):
    count = 0
    for group in ('classification', 'qualifyingClassification'):
        for row in event.get(group, []):
            names = row.get('drivers')
            values = scores.get(fe_driver_key(names[0])) if names else None
            if values:
                if archived and ('roundPoints' in row or (row.get('points') is not None
                        and group == 'classification' and row['points'] != values.get('points'))):
                    continue
                row.update(values)
                count += 1
    return count


def manufacturer_championship(events, text, source, issued_round):
    """Attach FIA manufacturer awards and the exact race covered by the season total."""
    reader = csv.DictReader(io.StringIO(text.lstrip('\ufeff')), delimiter=';')
    fields = reader.fieldnames or []
    if not {'Pos', 'Participant', 'Points', 'MANUFACTURER'}.issubset(fields):
        return None
    races = {}
    for key in fields:
        match = re.fullmatch(r'R(\d+)\s+.+_Race_Points', key, re.I)
        if match:
            races[int(match[1])] = key
    records = list(reader)
    names = [(r.get('Participant') or '').strip() for r in records]
    totals = []
    if not names or not all(names) or len({name.casefold() for name in names}) != len(names):
        return None
    for row, name in zip(records, names):
        rank, points = score(row.get('Pos')), score(row.get('Points'))
        if not isinstance(rank, int) or rank < 1 or points is None:
            return None
        totals.append(dict(position=rank, name=name, points=points))
    covered = None
    for event in events:
        number = event['round']
        field = races.get(number)
        if number > issued_round or not field or event['status'] != 'completed':
            continue
        raw = [(row.get(field) or '').strip() for row in records]
        # Missing race cells in the timing export denote a non-scoring manufacturer only
        # after this round has been awarded. Empty future columns must never create a zero.
        if not any(score(value) is not None for value in raw):
            continue
        extras = [score(row.get(field[:-len('Points')] + 'TotalExtraPoints')) for row in records]
        awards = []
        for name, value, extra in zip(names, raw, extras):
            base = score(value) if value else 0
            if base is not None and extra is not None:
                awards.append(dict(name=name, group='', points=base + extra))
        if awards:
            event.update(manufacturerPoints=awards, manufacturerPointsSource=source)
        if number == issued_round and len(awards) == len(records):
            covered = event['id']
    if covered:
        return dict(table='manufacturers', className='', source=source, throughEventId=covered, rows=totals)
    return None


# The original timing CSV for each of these rounds still includes an overturned five-second penalty.
# Use the FIA's amended classification only when the input matches the superseded result.
def apply_classification_appeal(event):
    appeals = {
        'fe:2023-2024:5': ('2024-03-30', '17', 'normannato', 15, 6, '+9.573', '+4.573', 'tokyo'),
        'fe:2024-2025:12': ('2025-06-21', '16', 'sebastienbuemi', 8, 3, '+7.513', '+2.513', 'jakarta'),
    }
    record = appeals.get(event.get('id'))
    if not record or record[0] != event.get('date'):
        return False
    _, car, driver, old, new, old_gap, gap, city = record
    rows = event.get('classification', [])
    if len(rows) < old or any(r.get('position') != i for i, r in enumerate(rows[:old], 1)):
        return False
    row = rows[old - 1]
    if (row.get('number') != car or row.get('gap') != old_gap
            or not row.get('drivers') or fe_driver_key(row['drivers'][0]) != driver):
        return False
    row['gap'] = gap
    rows.insert(new - 1, rows.pop(old - 1))
    for i in range(new - 1, old):
        rows[i]['position'] = i + 1
    season = event['id'].split(':')[1]
    event['source'] = (f'https://www.fia.com/events/abb-fia-formula-e-world-championship/'
                       f'season-{season}/{city}-e-prix/race-classifications')
    return True
