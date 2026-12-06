"""Attach archived FIA calendar dates without inferring a session start time."""
from functools import lru_cache
import json
from pathlib import Path
import re
import unicodedata


ALIASES = {
    'ALB': r'albert park|melbourne|australian?', 'BAK': r'baku|azerbai[d]?jan',
    'BHR': r'bahrain|sakhir', 'CAT': r'barcelona|catalunya|spain|spanish|espana',
    'HUN': r'hungary|hungarian|hungaroring|budapest|magyar', 'IMO': r'imola|emilia romagna',
    'JED': r'jeddah|saudi', 'JER': r'jerez', 'LEC': r'le castellet|paul ricard|france',
    'LUS': r'lusail|losail|qatar', 'MNZ': r'monza|grand prix of italy|italian grand prix|italia',
    'MON': r'monaco|monte carlo', 'MUG': r'mugello|tuscany|toscana',
    'RBR': r'spielberg|red bull ring|austrian?|osterreich|steiermark|styri[an]+',
    'SIL': r'silverstone|great britain|british|70th anniversary',
    'SOC': r'sochi|russia(?:n)?', 'SPA': r'spa francorchamps|belgium|belgian',
    'YMC': r'yas marina|abu dhabi', 'ZAN': r'zandvoort|dutch',
}
CODE_ALIASES = {'JDH': 'JED', 'MCO': 'MON', 'YAS': 'YMC'}
SECOND_VISIT = {'RBR': r'steiermark|styria|styrian',
                'SIL': r'70th anniversary', 'BHR': r'outer|grand prix of sakhir|sakhir grand prix'}


@lru_cache(maxsize=1)
def catalog():
    path = Path(__file__).with_name('junior-calendar-dates.json')
    return json.loads(path.read_text(encoding='utf-8'))


def normalized(text):
    folded = unicodedata.normalize('NFKD', text.casefold()).encode('ascii', 'ignore').decode('ascii')
    return re.sub(r'[^a-z0-9]+', ' ', folded).strip()


def calendar_round(event, rounds):
    indexed = dict(enumerate(rounds, start=1))
    prefix = event['name'].split(' · ', 1)[0]
    id_parts = event['id'].split(':')
    code = id_parts[3] if len(id_parts) == 5 and id_parts[2] == 'wiki' else prefix
    code = CODE_ALIASES.get(code, code)
    for index, round_ in indexed.items():
        if code == round_[0]:
            return index

    identity = normalized(f"{prefix} {event.get('circuit', '')} {' '.join(id_parts[2:-1])}")
    candidates = [(index, round_[0]) for index, round_ in indexed.items()
                  if re.search(r'\b(?:' + ALIASES[round_[0].rstrip('12')] + r')\b', identity)
                  or code == round_[0].rstrip('12')]
    if len(candidates) == 1:
        return candidates[0][0]
    if len(candidates) == 2 and candidates[0][1].rstrip('12') == candidates[1][1].rstrip('12'):
        base = candidates[0][1].rstrip('12')
        if re.search(SECOND_VISIT[base], identity):
            return candidates[1][0]
        for index, _ in candidates:
            if event['round'] == index:
                return index
    date = event.get('date')
    matched = [i for i, round_ in indexed.items() if date and round_[2] <= date <= round_[3]]
    return matched[0] if len(matched) == 1 else None


def add_calendar(body, series, year):
    data = catalog().get(f'{series}-{year}')
    if not data:
        return body
    rounds = data['rounds']
    meeting = json.loads(body) if body else {
        'series': series, 'season': int(year), 'label': str(year), 'events': [], 'standings': [],
        'gap': 'FIA 历史赛历 · 比赛成绩暂未载入', 'source': data['source'], 'attribution': 'data: FIA',
    }
    covered = set()
    has_session_dates = False
    schedules = {}
    for code, dates in data['sessionDates'].items():
        times = data.get('sessionTimes', {}).get(code, {})
        schedules[code] = [
            {'id': session, 'date': date,
             **({'localTime': times[session], 'timeSource': times['source']} if session in times else {})}
            for session, date in dates.items()
        ]
    for event in meeting['events']:
        index = calendar_round(event, rounds)
        if index is None:
            continue
        round_ = rounds[index - 1]
        status = round_[4] if len(round_) > 4 else 'completed'
        if status == 'cancelled' and event['classification']:
            continue
        covered.add(index)
        event['round'] = index
        event['weekendStartDate'], event['weekendEndDate'] = round_[2:4]
        sessions = event.get('sessions') or []
        if event.get('status') == 'completed':
            session_ids = [session['id'].replace('races-', 'race-') for session in sessions]
            canonical = {data['sessionAliases'].get(session, session) for session in session_ids}
            schedule = [race for race in schedules.get(round_[0], []) if race['id'] in canonical
                        and (len(sessions) != 1 or not event.get('date') or race['date'] == event['date'])]
            if not sessions and event['id'].endswith(':calendar:' + round_[0]):
                schedule = schedules.get(round_[0], [])
            if schedule:
                event['raceSchedule'] = schedule
                has_session_dates = True
                if not event.get('date') and len(sessions) == 1:
                    event['date'] = schedule[0]['date']

    for index, (code, name, start, end, *status) in enumerate(rounds, start=1):
        if index not in covered:
            schedule = schedules.get(code, [])
            has_session_dates |= bool(schedule)
            meeting['events'].append({
                'id': f'{series}:{year}:calendar:{code}', 'name': name, 'circuit': '',
                'round': index, 'date': '', 'weekendStartDate': start, 'weekendEndDate': end,
                'status': status[0] if status else 'completed', 'sessions': [], 'classification': [],
                'raceSchedule': schedule,
            })
    meeting['events'].sort(key=lambda event: (event['round'], event.get('date') or ''))
    meeting['calendarSource'] = data['source']
    if has_session_dates:
        meeting['sessionDateSource'] = data['sessionDateSource']
    return json.dumps(meeting, ensure_ascii=False).encode('utf-8')
