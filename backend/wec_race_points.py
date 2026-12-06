from functools import lru_cache
import json
from pathlib import Path
import unicodedata


@lru_cache(maxsize=1)
def catalog():
    path = Path(__file__).with_name('wec-race-points.json')
    return json.loads(path.read_text(encoding='utf-8'))


def driver_key(name):
    folded = unicodedata.normalize('NFKD', name.lower().replace('ø', 'o'))
    return ''.join(char for char in folded if char.isalnum())


def add_driver_points(body):
    meeting = json.loads(body)
    archives = catalog()
    changed = False
    for event in meeting['events']:
        archived = archives.get(event['id'])
        if not archived or event.get('status') != 'completed' or archived['date'] != event.get('date'):
            continue
        added = False
        for result in event.get('classification', []):
            points = archived['cars'].get(result.get('number'), {})
            driver_points = [
                {'name': name, 'points': points[key]}
                for name in result.get('drivers', []) if (key := driver_key(name)) in points
            ]
            if driver_points:
                result['driverPoints'] = driver_points
                added = True
        if added:
            event['pointsSource'] = archived['source']
            if archived.get('extraSource'):
                event['extraPointsSource'] = archived['extraSource']
            changed = True
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode() if changed else body
