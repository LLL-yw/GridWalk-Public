"""Convert the reviewed circuit-local race times into native JuniorSeason records."""
import json
from datetime import datetime, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / 'entry/src/main/resources/rawfile'
# Named zones retain the offset in force on the actual race date.
ZONES = {
    'ALB': 'Australia/Melbourne', 'BAK': 'Asia/Baku', 'BHR': 'Asia/Bahrain',
    'CAT': 'Europe/Madrid', 'HUN': 'Europe/Budapest', 'IMO': 'Europe/Rome',
    'JED': 'Asia/Riyadh', 'JER': 'Europe/Madrid', 'LEC': 'Europe/Paris',
    'LUS': 'Asia/Qatar', 'MNZ': 'Europe/Rome', 'MON': 'Europe/Monaco',
    'MUG': 'Europe/Rome', 'RBR': 'Europe/Vienna', 'SIL': 'Europe/London',
    'SOC': 'Europe/Moscow', 'SPA': 'Europe/Brussels', 'YMC': 'Asia/Dubai',
    'ZAN': 'Europe/Amsterdam',
}
LABELS = {
    'feature-race': '主赛', 'sprint-race': '冲刺赛', 'sprint-race-1': '冲刺赛 1',
    'sprint-race-2': '冲刺赛 2', 'race-1': '第一场', 'race-2': '第二场', 'race-3': '第三场',
}


def build(season):
    rounds = []
    archive = RAW / 'practice-archive' / f"{season['series']}-{season['season']}.json"
    practice = json.loads(archive.read_text('utf8')) if archive.exists() else {}
    for event in season['events']:
        code = event['id'].split(':')[-1]
        zone = ZONES[code.rstrip('12')]
        sessions = []
        for race in event['raceSchedule']:
            local = datetime.fromisoformat(race['date'] + 'T' + race['localTime'])
            start = local.replace(tzinfo=ZoneInfo(zone)).astimezone(timezone.utc)
            sessions.append(dict(id=race['id'], label=LABELS[race['id']],
                                 startAtUtc=start.isoformat().replace('+00:00', 'Z')))
        start_day = event['weekendStartDate']
        for sheet in practice.get(event['id'], []):
            if sheet['label'] != 'Practice' or not sheet.get('startAtUtc'):
                continue
            local = datetime.fromisoformat(sheet['startAtUtc'].replace('Z', '+00:00')).astimezone(ZoneInfo(zone))
            if local.date().isoformat() != sheet['date'] or not sheet.get('timeSource'):
                raise ValueError(f"Unverified practice date or source for {event['id']}")
            sessions.append(dict(id='practice', label='练习赛', startAtUtc=sheet['startAtUtc'],
                                 localDate=sheet['date'], sourceUrl=sheet['timeSource']))
            start_day = min(start_day, sheet['date'])
        rounds.append(dict(id=event['id'], round=event['round'], name=event['name'], country='',
                           circuit='', circuitId=code, startDate=start_day,
                           endDate=event['weekendEndDate'], timeZone=zone, status=event['status'],
                           sessions=sorted(sessions, key=lambda s: s['startAtUtc']),
                           sourceUrl=next((s['timeSource'] for s in event['raceSchedule'] if s.get('timeSource')),
                                          season['calendarSource'])))
    return dict(series=season['series'].upper(), season=season['season'], verifiedAt='',
                sourceUrl=season['calendarSource'], rounds=rounds)


if __name__ == '__main__':
    source = json.loads((RAW / 'junior-calendar-dates.json').read_text('utf8'))
    output = RAW / 'historical-weekends.json'
    output.write_text(json.dumps({key: build(season) for key, season in source.items()},
                                 ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf8')
