"""Index wins and season-ending podiums from the bundled racing archives."""
import json
import unicodedata
from pathlib import Path

RAW = Path(__file__).resolve().parents[2] / 'entry/src/main/resources/rawfile'
DEST = RAW / 'competitor-history'

def identity(name):
    return ''.join(c for c in unicodedata.normalize('NFKD', name).lower() if c in 'abcdefghijklmnopqrstuvwxyz0123456789')

def build():
    DEST.mkdir(exist_ok=True)
    for series in ('f1', 'f2', 'f3', 'fe', 'wec'):
        records = {}
        def record(kind, name, group, season):
            key = '|'.join((kind, identity(name), group))
            return records.setdefault(key, {}).setdefault(season, [0,0])
        def winners(season, group, team, drivers):
            if team: record('teams', team, group, season)[0] += 1
            for name in set(drivers):
                if name: record('drivers', name, group, season)[0] += 1
        def podium(season, group, kind, rows):
            for row in rows:
                if str(row.get('position')) in ('1','2','3') and row.get('name'):
                    record(kind, row['name'], group, season)[1] = int(row['position'])
        files = (RAW/'racing-history').glob('f1-*.json') if series == 'f1' else (RAW/'offline').glob('series-'+series+'-*.json')
        for file in sorted(files):
            season = file.stem.split(series+'-',1)[1]
            data = json.loads(file.read_text('utf8'))
            if series == 'f1':
                rounds = data['rounds']
                for rd in rounds:
                    race = next((s for s in rd['sessions'] if s['id']=='race'), {})
                    first = [row for row in race.get('rows',[]) if str(row['position'])=='1']
                    for team in set(row['team'] for row in first):
                        winners(season, '', team, [row['name'] for row in first if row['team']==team])
                if rounds:
                    for table in rounds[-1].get('standings',[]):
                        if table['title'] in ('车手','车队'):
                            podium(season, '', 'drivers' if table['title']=='车手' else 'teams', table['rows'])
            else:
                for ev in data['events']:
                    if ev.get('status')!='completed': continue
                    for row in ev.get('classification',[]):
                        if str(row.get('position'))=='1':
                            winners(season,row.get('className',''),row.get('team',''),row.get('drivers',[]))
                for table in data.get('standings',[]):
                    podium(season,table.get('className',''),table['table'],table['rows'])
        (DEST/(series+'.json')).write_text(json.dumps(records,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n','utf8')

if __name__ == '__main__':
    build()
