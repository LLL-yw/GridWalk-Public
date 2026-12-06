"""Share one official weekend practice table between both races of an IndyCar double-header."""
import datetime as dt
import json
import re

from collect import OUT, RAW, archive, write


def weekend_name(name):
    return re.sub(r'\s*[-–]?\s*Race\s*#?[12]\s*$', '', name, flags=re.I).strip().casefold()


def build():
    models=json.loads((RAW/'event-tracks/index.json').read_bytes())['events']
    events={e['id']:e for file in (RAW/'offline').glob('series-indycar-*.json')
            for e in json.loads(file.read_bytes())['events'] if len(e['id'].split(':'))==3 and e['date']}
    direct={k for p in OUT.glob('indycar-*.json') for k in json.loads(p.read_bytes())}
    aliases={}
    for key,event in events.items():
        if key in direct:
            continue
        date=dt.date.fromisoformat(event['date'])
        candidates=[]
        for other in direct:
            if other not in events or key.split(':')[1]!=other.split(':')[1]:
                continue
            neighbor=events[other]
            days=(date-dt.date.fromisoformat(neighbor['date'])).days
            explicit_pair=weekend_name(event['name'])==weekend_name(neighbor['name']) and event['name']!=neighbor['name']
            same_track=bool(models.get(key)) and models.get(key)==models.get(other)
            if days in (0,1,2) and (explicit_pair or same_track):
                candidates.append(other)
        if len(candidates)==1:
            aliases[key]=candidates[0]
    write(RAW/'practice-weekend-aliases.json',aliases)
    return aliases


if __name__=='__main__':
    print(len(build()),'double-header race entries')
