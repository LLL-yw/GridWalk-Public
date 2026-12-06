from functools import lru_cache
import json
from pathlib import Path

from fe_sessions import apply_classification_appeal, apply_scores, fe_driver_key


@lru_cache(maxsize=2)
def catalog(filename):
    path = Path(__file__).with_name(filename)
    return json.loads(path.read_text(encoding='utf-8'))


def add_race_points(body):
    meeting = json.loads(body)
    archives = catalog('fe-race-points.json')
    sessions = catalog('fe-session-results.json')
    changed = False
    for event in meeting['events']:
        if apply_classification_appeal(event):
            changed = True
        session = sessions.get(event['id'])
        if session and session['date'] == event.get('date') and event.get('status') == 'completed':
            if not event.get('scheduledLaps') and session.get('scheduledLaps'):
                event.update(scheduledLaps=session['scheduledLaps'], gridSource=session['gridSource'])
                changed = True
            if not event.get('manufacturerPoints') and session.get('manufacturerPoints'):
                event.update(manufacturerPoints=session['manufacturerPoints'],
                             manufacturerPointsSource=session['manufacturerPointsSource'])
                changed = True
            final = session.get('manufacturerStandings')
            if final:
                tables = meeting.setdefault('standings', [])
                current = next((table for table in tables if table.get('table') == 'manufacturers'), None)
                if current is None:
                    if tables:
                        tables.append(final)
                        changed = True
                elif not current.get('throughEventId') and (
                    {(r['name'].casefold(), r['points']) for r in current['rows']} ==
                    {(r['name'].casefold(), r['points']) for r in final['rows']}
                ):
                    current['throughEventId'] = final['throughEventId']
                    changed = True
            if not event.get('qualifyingClassification') and 'qualifyingClassification' in session:
                event['qualifyingClassification'] = [dict(row) for row in session['qualifyingClassification']]
                event['qualifyingSource'] = session['qualifyingSource']
                changed = True
            if apply_scores(event, session['scores'], archived=True):
                event['pointsSource'] = session['pointsSource']
                changed = True
        archived = archives.get(event['id'])
        if not archived or event.get('status') != 'completed' or archived['date'] != event.get('date'):
            continue
        added = False
        for result in event.get('classification', []):
            record = archived['cars'].get(result.get('number'))
            names = result.get('drivers', [])
            if record and names and result.get('points') is None and fe_driver_key(names[0]) == record[0]:
                result['points'] = record[1]
                added = True
        if added:
            event['pointsSource'] = archived['source']
            changed = True
    if changed and isinstance(meeting.get('gap'), str):
        meeting['gap'] = meeting['gap'].replace(' 逐场积分为官方正赛发分，排位和最快圈奖励另计。', '')
    return json.dumps(meeting, ensure_ascii=False, separators=(',', ':')).encode() if changed else body
