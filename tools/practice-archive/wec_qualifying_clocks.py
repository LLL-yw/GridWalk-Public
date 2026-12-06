"""Refresh bundled WEC session clocks using the same official folders as the server."""
import json
import re
import sys
from urllib.parse import urljoin

from collect import RAW, ROOT, WEC, read

sys.path.insert(0, str(ROOT / 'backend'))
from session_clocks import from_wec


def combined_clock(row):
    return row.get('id') in ('qualifying', 'qualifying-after-hyperpole') and re.fullmatch(
        r'https://files\.alkamelcloud\.com/wec/results/.*/90_[^/]*Classification[^/]*\.(?:csv|pdf)',
        row.get('timeSource', ''), re.I)


def supplement(doc, manifest, url):
    timings = {item['eventFolder']: item for item in from_wec(manifest, url)}
    added = removed = 0
    for event in doc['events']:
        if event.get('status') == 'cancelled':
            continue
        previous = event.get('raceSchedule', [])
        schedule = [row for row in previous if not combined_clock(row)]
        removed += len(previous) - len(schedule)
        timing = timings.get(event['id'].split(':')[-1])
        if timing:
            indexed = {row['id']: row for row in schedule}
            for key, start in timing['sessions'].items():
                current = indexed.get(key)
                if current and current.get('startAtUtc'):
                    continue
                if current is None:
                    if any(row.get('startAtUtc') == start for row in schedule):
                        continue
                    current = {'id': key}
                    schedule.append(current)
                current.update(date=timing['localDates'][key], startAtUtc=start, timeSource=url)
                added += 1
        if schedule != previous or any(row.get('timeSource') == url for row in schedule):
            event['raceSchedule'] = sorted(schedule, key=lambda row: row.get('startAtUtc') or row['date'])
    return added, removed


def main():
    index = read('https://5ucg0oksmg.execute-api.us-west-2.amazonaws.com/dev/v2/settings',
                 {'url': 'fiawec.alkamelcloud.com'})
    for season in read(index['galleriesUrl'])['seasons']:
        file = RAW / 'offline' / f"series-wec-{season['name']}.json"
        if not file.exists() or not re.fullmatch(r'\d{4}(?:-\d{4})?', season['name']):
            continue
        doc = json.loads(file.read_bytes())
        url = urljoin(WEC, season['manifestUrl'])
        added, removed = supplement(doc, read(url), url)
        if added or removed:
            file.write_text(json.dumps(doc, ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf-8')
        print(season['name'], added, removed)


if __name__ == '__main__':
    main()
