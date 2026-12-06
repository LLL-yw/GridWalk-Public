"""Render one confirmed qualifying update as a Chinese bulletin."""
import json
import re
import sys
from datetime import datetime
from http.client import HTTPException
from urllib.request import urlopen


def instant(value):
    try:
        stamp = datetime.fromisoformat(value.replace('Z', '+00:00'))
        return stamp if stamp.utcoffset() is not None else None
    except (AttributeError, TypeError, ValueError):
        return None


def fetch_gridwalk(path):
    with urlopen('http://127.0.0.1:8787/ergast/f1/' + path + '?limit=100&offset=0', timeout=3) as response:
        return json.load(response)['MRData']


def pre_qualifying_ranks(season, round_no, fetch=fetch_gridwalk):
    """A previous-round table is applicable only before this round has awarded points."""
    if round_no == 1:
        return {}
    try:
        races = fetch(f'{season}/races.json')['RaceTable']['Races']
        race = next(r for r in races if r['season'] == str(season) and r['round'] == str(round_no))
        if 'Sprint' in race:
            sprint, quali = (instant(race[k]['date'] + 'T' + race[k]['time']) for k in ('Sprint', 'Qualifying'))
            if not sprint or not quali or sprint <= quali:
                return {}
        tables = fetch(f'{season}/{round_no - 1}/driverstandings.json')['StandingsTable']['StandingsLists']
        table, = tables
        if (table['season'], table['round']) != (str(season), str(round_no - 1)):
            return {}
        return top_eight([(r['Driver']['driverId'], int(r['position'])) for r in table['DriverStandings']])
    except (StopIteration, KeyError, TypeError, ValueError, OSError, HTTPException):
        return {}


def top_eight(rows):
    if any(not isinstance(driver, str) or not driver for driver, _ in rows):
        return {}
    ranks = {driver: rank for driver, rank in rows if type(rank) is int and 1 <= rank <= 8}
    if len({driver for driver, _ in rows}) != len(rows) or sorted(ranks.values()) != list(range(1, 9)):
        return {}
    return ranks


def named_driver(value):
    return isinstance(value, dict) and all(
        isinstance(value.get(key), str) and value[key].strip() for key in ('id', 'name'))


def confirmed(update):
    phase = update['phase']
    if phase not in ('Q1', 'Q2', 'Q3'):
        raise ValueError('Unknown qualifying phase')
    if update.get('state') != 'final' or not named_driver(update.get('leader')):
        return False
    if phase == 'Q3':
        return True
    eliminated = update.get('eliminated')
    expected = update.get('expectedEliminations')
    if type(expected) is not int or not isinstance(eliminated, list) or len(eliminated) != expected:
        return False
    if not all(named_driver(driver) for driver in eliminated):
        return False
    ids = {driver['id'] for driver in eliminated}
    return len(ids) == len(eliminated) and update['leader']['id'] not in ids


def render(update, ranks):
    phase = update['phase']
    leader = update['leader']['name']
    variant = (update['season'] + update['round'] + int(phase[-1])) % 4
    first = (f'{phase} 结束，{leader}第一', f'{leader}拿下 {phase} 头名',
             f'{leader}在 {phase} 跑出最快圈', f'{phase} 最快的是{leader}')[variant]
    eliminated = update.get('eliminated', []) if phase != 'Q3' else []
    upset = sorted((driver for driver in eliminated if driver['id'] in ranks),
                   key=lambda driver: ranks[driver['id']])
    title = first
    details = []
    if upset:
        focus = upset[0]
        team_id = focus.get('teamId')
        pair = [d for d in eliminated if team_id and d.get('teamId') == team_id]
        team = focus.get('teamName')
        if isinstance(team, str) and team.strip() and len(pair) == 2 and all(d.get('teamName') == team for d in pair):
            title = (f'{phase} 结束，{team}双车出局', f'{team}双车止步 {phase}',
                     f'{phase} 收官，{team}双车淘汰', f'{team}两位车手均在 {phase} 出局')[variant]
        else:
            names = '、'.join(d['name'] for d in upset)
            title = (f'{names}止步 {phase}', f'{phase} 结束，{names}出局',
                     f'{names}在 {phase} 遭淘汰', f'{phase} 收官，{names}未能晋级')[variant]
        details.append(f'{leader}本节第一')
    if eliminated:
        names = '、'.join(d['name'] for d in eliminated)
        details.append((f'本节出局的有{names}', f'{names}止步本节',
                        f'淘汰名单：{names}', f'{names}未能晋级')[variant])
    if phase == 'Q3' and named_driver(update.get('gridPole')):
        details.append('正赛杆位：' + update['gridPole']['name'])
    return {'phase': phase, 'state': 'final', 'title': title,
            'body': '。'.join(details) + ('。' if details else ''), 'upsetDriverIds': [d['id'] for d in upset]}


# The producer passes the published session identity, including special formats.
SERIES_PHASES = {
    'indycar': {'group1': '首轮第一组', 'group2': '首轮第二组', 'round2': '第二轮',
                'fast12': 'Fast 12', 'fast6': 'Fast Six', 'lastChance': '最后机会排位',
                'qualifying': '排位赛', 'day1': '首日排位'},
    'wec': {'qualifying': '排位赛', 'hyperpole': 'Hyperpole',
            'hyperpole1': 'Hyperpole 1', 'hyperpole2': 'Hyperpole 2'},
    'fe': {'groupA': '排位 A 组', 'groupB': '排位 B 组', 'quarter': '四分之一决赛',
           'semi': '半决赛', 'final': '排位决赛'},
    'f2': {'overall': '排位赛'}, 'f3': {'overall': '排位赛'},
}


def fe_duel_classification(update, text):
    phase = update['phase']
    stage = {'quarter': 'Quarter-Final', 'semi': 'Semi-Final', 'final': 'Final'}[phase]
    if phase != 'final':
        stage += f" {update['heat']}"
    # The analysis page also contains numbered laps. Only read the classification page.
    page = re.split(r'\f|^[ \t]*ANALYSIS[ \t]*\r?$', text, flags=re.M | re.I)[0]
    heading = rf"^\s*Round\s+0*{update['round']}\s+-\s+[^\n]+? - Qualifying Duel {stage}[ \t]*\r?$"
    if not re.search(heading, page, re.M | re.I):
        return None
    table = re.search(r'^[ \t]*(?:FINAL )?CLASSIFICATION[ \t]*\r?\n\s*POS\s+NO\s+DRIVER\b[^\n]*\n',
                      page, re.M | re.I)
    if not table or re.search(r'\bPROVISIONAL\b', page, re.I):
        return None
    rows = []
    for line in page[table.end():].splitlines():
        entry = re.match(r'^\s*(\d+)\s+(\d+)\s+(.+?)\s{2,}[A-Z]{3}\s+(.+)$', line)
        if entry:
            pos, number, name, detail = entry.groups()
            row = dict(id=number, name=name.strip(), position=int(pos))
            lap = re.search(r'\b\d+:\d{2}\.\d{3}\b', detail)
            if lap:
                row['bestLap'] = lap.group()
            rows.append(row)
    return rows if sorted(row['position'] for row in rows) == [1, 2] else None


def fe_timing_rows(update, text):
    from fe_sessions import parse_duels
    phase = update['phase']
    if phase in ('quarter', 'semi', 'final') and (
            update.get('state') == 'classification' or re.search(r'\bQualifying Duel\b', text, re.I)):
        return fe_duel_classification(update, text)
    merged = update.get('finalReportText', text)
    if not isinstance(merged, str) or re.search('provisional', merged, re.I):
        return None
    event = re.search(r'^\s*(Round (\d+) .+?) - Duels Merge\s*$', merged, re.M | re.I)
    if not event or int(event[2]) != update['round']:
        return None
    official = parse_duels(merged)
    if phase == 'final':
        finalists = [r for r in official if r.get('final')]
        if sorted(r['position'] for r in finalists) != [1, 2]:
            return None
        return [dict(id=r['number'], name=r['drivers'][0], position=r['position'],
                     bestLap=r['final']) for r in finalists]
    if phase in ('groupA', 'groupB'):
        group = [r for r in official if r.get('group') == phase[-1]]
        # Equal or missing laps require the official group order or explicit statuses.
        times = [r.get('groupTime') for r in group]
        if not all(times) or len(set(times)) != len(times):
            return None
        def seconds(row):
            minutes, secs = row['groupTime'].split(':')
            return int(minutes) * 60 + float(secs)
        if not all(re.fullmatch(r'\d+:\d{2}\.\d{3}', t) for t in times):
            return None
        return [dict(id=r['number'], name=r['drivers'][0], position=i, bestLap=r['groupTime'])
                for i, r in enumerate(sorted(group, key=seconds), 1)]

    return None


def published_rows(update):
    """Read a published classification; the producer binds the report to the event."""
    series, phase = update['series'], update['phase']
    if 'classification' in update:
        return update['classification']
    if series == 'indycar':
        report = update.get('sessionReport')
        if not isinstance(report, dict) or not isinstance(report.get('records'), list):
            return None
        sessions = {
            'group1': ('qualifying - round 1 group 1',), 'group2': ('qualifying - round 1 group 2',),
            'round2': ('qualifying - round 2',), 'fast6': ('qualifying - firestone fast 6',),
            'fast12': ('top 12 qualifying', 'qualifying - top 12', 'qualifying - fast 12'),
            'qualifying': ('qualifying', 'qualifications'), 'day1': ('qualifying - day 1',),
            'lastChance': ('last chance qualifying', 'qualifying - last chance') }
        if str(report.get('SessionName')).strip().casefold() not in sessions[phase]:
            return None
        rows = []
        for row in report['records']:
            if not isinstance(row, dict) or row.get('IsDeleted') or not row.get('DriversID'):
                return None
            rows.append(dict(id=str(row['DriversID']), name=row.get('DriverName'),
                             position=row.get('PositionFinish'), team=row.get('TeamName'),
                             bestLap=row.get('BestLapTime')))
        return rows
    text = update.get('reportText')
    if series == 'fe' and isinstance(text, str):
        return fe_timing_rows(update, text)
    if not isinstance(text, str) or not re.search(r'(?:final classification|classification final)', text, re.I):
        return None
    if re.search(r'provisional classification', text, re.I):
        return None
    if series in ('f2', 'f3'):
        if not re.search(r'\b' + series + r'\b', text, re.I) or not re.search(r'qualifying', text, re.I) or re.search(r'qualifying[^\n]{0,30}\b(?:group\s*)?[AB]\b', text, re.I):
            return None
    if series == 'wec':
        phase_name = SERIES_PHASES[series][phase]
        session = 'Qualifying' if phase == 'qualifying' else phase_name
        heading = re.escape(session) + r'\s+' + re.escape(update['className'])
        if not re.search(r'^\s*' + heading + r'\s*$', text, re.I | re.M):
            return None
    rows = []
    for line in text.splitlines():
        match = re.match(r'^\s*(\d+)\s+(\d+)\s+(.+?)\s{2,}(.+)$', line)
        if match:
            pos, number, name, rest = match.groups()
            if series == 'wec':
                name = number + ' 号 ' + name
            row = dict(id=number, name=name.strip(), position=int(pos))
            time = re.search(r'\b\d+:\d{2}\.\d{3}\b', rest)
            if time:
                row['bestLap'] = time.group()
            rows.append(row)
    return rows


def series_bulletin(update):
    series, phase = update['series'], update.get('phase')
    label = SERIES_PHASES[series].get(phase)
    duel = series == 'fe' and phase in ('quarter', 'semi', 'final')
    state = update.get('state')
    if not label or not (state == 'final' or (duel and state == 'classification')):
        return None
    section = [series, str(update['season']), str(update['round']), phase]
    if series == 'wec':
        category = update.get('className')
        if not isinstance(category, str) or not category.strip():
            return None
        category = category.strip()
        label = category + ' ' + label
        section.append(category)
    if duel and phase != 'final':
        heat = update.get('heat')
        if type(heat) is not int or not 1 <= heat <= (4 if phase == 'quarter' else 2):
            return None
        section.append(str(heat))
        label += f'第{heat}场'

    rows = published_rows(update)
    count = update.get('expectedEntries')
    if (type(count) is not int or count <= 0 or not isinstance(rows, list)
            or len(rows) != count or (duel and count != 2)):
        return None
    if not all(named_driver(row) for row in rows) or len({row['id'] for row in rows}) != count:
        return None

    # Classified and unclassified entrants together account for the entire section.
    classified = []
    eliminated = []
    for row in rows:
        pos = row.get('position')
        if type(pos) is int and pos > 0:
            classified.append(row)
        elif pos is not None or row.get('status') not in ('DNS', 'DNQ', 'DSQ', 'NC', 'NT', 'DNF'):
            return None
        if row.get('outcome') == 'eliminated':
            eliminated.append(row)
    classified.sort(key=lambda row: row['position'])
    if (not classified or classified[0]['position'] != 1
            or len({row['position'] for row in classified}) != len(classified)):
        return None
    winner = classified[0]
    if winner in eliminated:
        return None
    name = winner['name']
    if duel:
        opponent = next(row['name'] for row in rows if row['id'] != winner['id'])
        title = f'{label}，{name}胜出'
        body = f'对手是{opponent}。'
    else:
        title = (f'{label}结束，{name}第一', f'{name}拿下{label}头名',
                 f'{label}，{name}排名第一')[(update['round'] + sum(map(ord, phase))) % 3]
        podium = [f"第{row['position']}名是{row['name']}" for row in classified[1:] if row['position'] <= 3]
        body = '，'.join(podium) + '。' if podium else ''
        if eliminated and series not in ('f2', 'f3'):
            body += '止步本节的有' + '、'.join(row['name'] for row in eliminated) + '。'
    return dict(series=series, phase=phase, state=state, sectionId=':'.join(section),
                title=title, body=body, classification=rows)


def bulletin(update, fetch=fetch_gridwalk):
    season, round_no = update['season'], update['round']
    if type(season) is not int or not 1950 <= season <= 9999 or type(round_no) is not int or not 1 <= round_no <= 40:
        raise ValueError('Invalid season or round')
    series = update.get('series', 'f1')
    if series in SERIES_PHASES:
        return series_bulletin(update)
    if series != 'f1':
        raise ValueError('Unknown qualifying series')
    if not confirmed(update):
        return None
    ranks = {}
    if update['phase'] != 'Q3' and update['eliminated']:
        snapshot = update.get('standingsAtQualifyingStart')
        if snapshot is None:
            ranks = pre_qualifying_ranks(season, round_no, fetch)
        elif isinstance(snapshot, dict) and (snapshot.get('season'), snapshot.get('round')) == (season, round_no):
            start = instant(update.get('qualifyingStart'))
            # The collector freezes the latest published standings at this specific session start.
            if start and start == instant(snapshot.get('asOf')):
                drivers = snapshot.get('drivers')
                if isinstance(drivers, list) and all(isinstance(r, dict) for r in drivers):
                    ranks = top_eight([(r.get('id'), r.get('position')) for r in drivers])
    return render(update, ranks)


if __name__ == '__main__':
    result = bulletin(json.load(sys.stdin))
    if result is not None:
        print(json.dumps(result, ensure_ascii=False))
