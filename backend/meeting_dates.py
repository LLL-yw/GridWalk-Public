"""Match published dates by venue or event ID, preserving existing session dates and results."""
from functools import lru_cache
import json
from pathlib import Path

VENUES = {
    'grand-prix-australia': 'melbourne', 'ALB': 'melbourne', 'monaco': 'monte-carlo',
    'miami': 'miami-gardens', 'barcelona-catalunya': 'barcelona', 'CAT': 'barcelona',
    'SIL': 'silverstone', 'SPA': 'spa-francorchamps', 'YAS': 'yas-marina',
    'MTL': 'montreal', 'MON': 'monte-carlo', 'MCO': 'monte-carlo', 'RBR': 'spielberg',
    'MAD': 'madrid', 'MIA': 'miami-gardens', 'HUN': 'budapest', 'MNZ': 'monza',
    'BAK': 'baku', 'LUS': 'lusail', 'YMC': 'yas-marina',
}


@lru_cache(maxsize=1)
def junior_weekends():
    path = Path(__file__).with_name('calendar-source.json')
    if not path.exists():
        path = path.parent.parent / 'tools/junior-calendar/calendar-source.json'
    return {(season['series'].lower(), str(season['season'])): (season['sourceUrl'], {
        r['id'].split('-', 2)[2]: r for r in season['rounds']})
        for season in json.loads(path.read_text(encoding='utf-8'))['seasons']}


def add_weekends(body, series, year):
    season = junior_weekends().get((series, year))
    if not season:
        return body
    source, rounds = season
    meeting = json.loads(body)
    for event in meeting['events']:
        parts = event['id'].split(':')
        if len(parts) < 4 or parts[:2] != [series, year]:
            continue
        venue = parts[3] if parts[2] == 'wiki' else parts[2]
        match = rounds.get(VENUES.get(venue, venue))
        if match:
            event['weekendStartDate'] = event.get('weekendStartDate') or match['startDate']
            event['weekendEndDate'] = event.get('weekendEndDate') or match['endDate']
            event['calendarSource'] = match['sourceUrl']
            meeting['calendarSource'] = source
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode()


# Official final schedule, matched to INDYCAR EventID rather than round order.
INDY_SOURCE = 'https://www.indycar.com/schedule/?year=2012'
INDY_DATES = {
    'indycar:2012:3431': '2012-05-27', 'indycar:2012:3432': '2012-06-03',
    'indycar:2012:3433': '2012-06-09', 'indycar:2012:3470': '2012-06-16',
    'indycar:2012:3434': '2012-06-23', 'indycar:2012:3435': '2012-07-08',
    'indycar:2012:3436': '2012-07-22', 'indycar:2012:3437': '2012-08-05',
    'indycar:2012:3439': '2012-08-26', 'indycar:2012:3440': '2012-09-02',
    'indycar:2012:3442': '2012-09-15',
}


def add_indy_dates(body):
    meeting = json.loads(body)
    for event in meeting['events']:
        if not event.get('date') and event['id'] in INDY_DATES:
            event['date'] = INDY_DATES[event['id']]
            meeting['calendarSource'] = INDY_SOURCE
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode()
