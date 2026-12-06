from functools import lru_cache
import json
from pathlib import Path


@lru_cache(maxsize=1)
def catalog():
    path = Path(__file__).with_name('verified-race-grids.json')
    return json.loads(path.read_text(encoding='utf-8'))


def add_verified_grids(body):
    meeting = json.loads(body)
    archives = catalog()
    changed = False
    for event in meeting['events']:
        grid = archives.get(event['id'])
        if not grid or event.get('status') != 'completed' or grid['date'] != event.get('date'):
            continue
        added = False
        for result in event.get('classification', []):
            number = str(result.get('number', ''))
            if result.get('grid') or not number.isdecimal():
                continue
            position = grid['positions'].get(number)
            if position is not None:
                result['grid'] = str(position)
                added = True
        if added:
            event['gridSource'] = grid['source']
            changed = True
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode() if changed else body
