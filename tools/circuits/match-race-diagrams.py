"""Associate published single-race maps or year-qualified venue diagrams with exact event IDs."""
import argparse
import json
import re
from collections import defaultdict
from pathlib import Path
from urllib.parse import quote
from reviewed_layouts import reviewed

def read(p):return json.loads(p.read_text('utf8'))
def wiki(title):return 'https://en.wikipedia.org/wiki/'+quote(title.replace(' ','_'),safe='-_()')
def diagram(file):
    return not re.search(r'logo|wordmark|(?:location|locator) map|^flag |signature|checkered.flag|marker|coat of arms|no image|pictogram| relief |^usa |^map of [a-z]+ (?:state|country)|symbol support',file,re.I)

def venue_choice(track, year, event, layouts):
    available=set()
    for image in layouts.get(track,[]):
        file,cap=image['file'],image['caption']
        if not diagram(file) or re.search('motorcycle|moto.?gp|kart|nascar road|proposed|short course|demolished|infield course',cap,re.I):continue
        intervals=re.findall(r'\b((?:19|20)\d\d)\s*[-−–—]\s*((?:19|20)\d\d|present|today|current|to date)',cap,re.I)
        if not any(int(a)<=year<=(int(b) if b.isdigit() else 9999) for a,b in intervals):continue
        if 'Indianapolis_Motor_Speedway' in track:
            oval='500' in event['name']
            if bool(re.search('oval',cap,re.I))!=oval:continue
        available.add(file)
    return next(iter(available)) if len(available)==1 else None

def main():
    ap=argparse.ArgumentParser();ap.add_argument('cache',type=Path);ap.add_argument('offline',type=Path);args=ap.parse_args()
    cache=args.cache
    reports=read(cache/'evidence.json');seasons=read(cache/'seasons.json')
    schedules=read(cache/'schedules.json');layouts=read(cache/'venues.json')
    matches={};missing=[]
    for p in sorted(args.offline.glob('series-*.json')):
        _,series,season=p.stem.split('-',2)
        if series not in ['fe','wec','indycar']:continue
        group=series+':'+season
        articles=defaultdict(set)
        for title in seasons.get(group,[]):
            for box in reports.get(title,[]):
                for day in box['dates']:
                    for f in box['files']:
                        if diagram(f):articles[day].add((f,title))
        for r in read(p)['events']:
            day=r.get('date','')[:10];key=r['id']
            if ':calendar:' in key and r.get('status') in ('scheduled','cancelled'):
                missing.append([key,r['name'],day]);continue
            manual=reviewed(r,series,int(day[:4] or season[:4]))
            if manual:
                matches[key]=manual
                continue
            if not day:
                missing.append([key,r['name'],day]);continue
            candidates=articles[day]
            if len({f for f,_ in candidates})==1:
                file,title=sorted(candidates)[0]
                matches[key]={'file':file,'source':wiki(title),'date':day,'race':r['name'],'series':series}
                continue
            rows=[entry for entry in schedules.get(series+'-'+season,[]) if day in entry['dates']]
            if len({b['track'] for b in rows})==1:
                row=rows[0]
                f=venue_choice(row['track'],int(day[:4]),r,layouts)
                if f:
                    matches[key]={'file':f,'source':wiki(row['seasonPage']),'layoutSource':wiki(row['track']),
                                  'date':day,'race':r['name'],'series':series}
                    continue
            missing.append([key,r['name'],day])
    (cache/'matches.json').write_text(json.dumps(matches,ensure_ascii=False,indent=1),'utf8')
    (cache/'unmatched.json').write_text(json.dumps(missing,ensure_ascii=False,indent=1),'utf8')
    from collections import Counter
    print(Counter(e['series'] for e in matches.values()),'unmatched',len(missing))
if __name__=='__main__':main()
