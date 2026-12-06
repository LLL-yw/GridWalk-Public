"""Build F1 points curves from published standings, preserving historical scoring and penalties."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / 'entry/src/main/resources/rawfile'
OUT = RAW / 'points-trends'


def by_id(rows):
    return {row['id']: row for row in rows}


def score_points(rows, field):
    scores = {}
    for row in rows:
        key = row[field]
        scores[key] = scores.get(key, 0) + row.get('points', 0)
    return scores


def sprint_checkpoint(round_data, previous, kind, year):
    sessions = {session['id']: session['rows'] for session in round_data['sessions']}
    if 'sprint' not in sessions:
        return None
    # The result records carry the actual awards, including reduced distances.
    # Cross-check the contemporary scale independently of the championship totals.
    scale = [3, 2, 1] if year == 2021 else [8, 7, 6, 5, 4, 3, 2, 1]
    for row in sessions['sprint']:
        position = str(row['position'])
        maximum = scale[int(position) - 1] if position.isdigit() and 1 <= int(position) <= len(scale) else 0
        if (maximum and 'points' not in row) or not 0 <= row.get('points', 0) <= maximum:
            raise ValueError(f'Invalid sprint award at {year}/{round_data["number"]}: {row}')
    field = 'id' if kind == 'drivers' else 'team'
    sprint = score_points(sessions['sprint'], field)
    race = score_points(sessions['race'], field)
    table = round_data['standings'][0 if kind == 'drivers' else 1]['rows']
    if kind == 'teams':
        names = {row['name'].split(' – ')[0] for row in table}
        if not (sprint.keys() | race.keys()) <= names:
            raise ValueError('Unmatched constructor in sprint weekend')
    # Keep names with no previous standing only when their entry is in this sprint.
    values = {}
    for row in table:
        key = row['id']
        entry = key if kind == 'drivers' else row['name'].split(' – ')[0]
        if key not in previous and entry not in sprint:
            continue
        forward = previous.get(key, 0) + sprint.get(entry, 0)
        backward = row['points'] - race.get(entry, 0)
        if forward != backward:
            raise ValueError(f'Conflicting {kind} snapshot {year}/{round_data["number"]} {key}: {forward} vs {backward}')
        values[key] = forward
    return values


def convert(archive):
    rounds = archive['rounds']
    year = int(archive['season'])
    result = dict(series='F1', season=str(year), source=archive['sourceUrl'],
                  license=archive['license'], basis='published round-end standings',
                  rounds=[dict(id=f'f1:{year}:{r["number"]}', label=f'R{r["number"]} · {r["name"]}') for r in rounds],
                  tables=[])
    checkpoints = {}
    for index, kind in enumerate(('drivers', 'teams')):
        if not any(len(r['standings']) > index for r in rounds):
            continue
        snapshots = [by_id(r['standings'][index]['rows']) if len(r['standings']) > index else {} for r in rounds]
        names = {}
        for snapshot in reversed(snapshots):
            for key, row in snapshot.items():
                names.setdefault(key, row['name'])
        rows = [dict(id=k, name=name, values=[snap[k]['points'] if k in snap else None for snap in snapshots])
                for k, name in names.items()]
        result['tables'].append(dict(kind=kind, className='', rows=rows))
        for i, r in enumerate(rounds):
            prev = {k: v['points'] for k, v in snapshots[i-1].items()} if i else {}
            pts = sprint_checkpoint(r, prev, kind, year)
            if pts is not None:
                checkpoints.setdefault(f'R{r["number"]}', {})[kind] = pts
    if checkpoints:
        result['afterSprint'] = checkpoints
    return result


if __name__ == '__main__':
    OUT.mkdir(exist_ok=True)
    count = sprints = 0
    for source in sorted((RAW / 'racing-history').glob('f1-*.json')):
        season = convert(json.loads(source.read_bytes()))
        (OUT / source.name).write_text(json.dumps(season, ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf-8')
        count += len(season['rounds'])
        sprints += len(season.get('afterSprint', {}))
    print(f'{count} rounds and {sprints} sprint checkpoints')
