"""Extract dated schedule rows and explicitly dated layout captions from circuit archives."""
import argparse
import concurrent.futures
import hashlib
import json
import re
from pathlib import Path
from urllib.parse import quote, unquote
import requests
from bs4 import BeautifulSoup, SoupStrainer
from importlib import import_module

race=import_module('collect-race-diagrams')

def main():
    ap=argparse.ArgumentParser();ap.add_argument('cache',type=Path);ap.add_argument('--proxy');args=ap.parse_args()
    folder=args.cache/'venues';folder.mkdir(exist_ok=True)
    def fetch(title):
        url='https://en.wikipedia.org/wiki/'+quote(title.replace(' ','_'),safe='()_-')
        r=requests.get(url,proxies={'https':args.proxy} if args.proxy else None,timeout=(10,30),
                       headers={'User-Agent':'GridWalk race-diagram archive/1.0 (https://github.com/LLL-yw/HarF1)'})
        r.raise_for_status()
        return BeautifulSoup(r.content,'lxml',parse_only=SoupStrainer(['table','figure']))
    def calendar(k):
        series,season=k.split('-',1)
        soup=fetch(race.season_title(series,season))
        years={int(season[:4]),int(season[-4:])}
        if k=='indycar-1997':years.add(1996)
        events=[]
        for t in soup.select('table.wikitable'):
            rows=t.find_all('tr')
            if not rows:continue
            headers=[c.get_text(' ',strip=True).lower().strip('.') for c in rows[0].find_all(['th','td'],recursive=False)]
            circuit=next((i for i,c in enumerate(headers) if c in ['track','circuit','venue']),None)
            day=next((i for i,c in enumerate(headers) if c in ['date','dates','race date']),None)
            if circuit is None or day is None:continue
            carry={}
            for row in rows[1:]:
                cells={i:td for i,(td,left) in carry.items()}
                carry={i:(td,left-1) for i,(td,left) in carry.items() if left>1}
                i=0
                for td in row.find_all(['td','th'],recursive=False):
                    while i in cells:i+=1
                    cells[i]=td
                    count=int(td.get('rowspan',1))
                    if count>1:carry[i]=(td,count-1)
                    i+=int(td.get('colspan',1))
                if day not in cells or circuit not in cells:continue
                date_text=re.sub(r'\[[^]]+\]','',cells[day].get_text(' ',strip=True))
                dates=race.date_values(date_text)
                if not dates:
                    dates=sorted({d for y in years for d in race.date_values(date_text+' '+str(y))})
                track=cells[circuit]
                links=[unquote(a['href'].split('/wiki/')[-1]).split('#')[0] for a in track.select('a[href]') if '/wiki/' in a['href'] and not a['href'].endswith('.svg')]
                if dates and links:
                    events.append({'dates':dates,'track':links[-1],'label':track.get_text(' ',strip=True),'seasonPage':race.season_title(series,season)})
            if events:break
        return events
    def venue(title):
        soup=fetch(title)
        images=[]
        for img in soup.select('figure img, table.infobox img'):
            name=unquote(img.get('resource','').split('File:')[-1]).replace('_',' ')
            if not name.lower().endswith(('.svg','.png')) or int(img.get('width',0) or 0)<90:continue
            fig=img.find_parent('figure')
            if fig and fig.find('figcaption'):cap=fig.find('figcaption').get_text(' ',strip=True)
            else:
                cell=img.find_parent(['td','th']);cap=cell.get_text(' ',strip=True) if cell else ''
            images.append({'file':name,'caption':cap})
        return images
    groups={};tracks={}
    def collect(pool,jobs,target,fn,kind):
        futures={}
        for key in jobs:
            file=folder/(hashlib.sha256(key.encode()).hexdigest()+'.'+kind+'.json')
            futures[pool.submit(race.cache_json,file,lambda k=key:fn(k))]=key
        for future in concurrent.futures.as_completed(futures):
            try:target[futures[future]]=future.result()
            except Exception as e:print(str(e)[:130],flush=True)
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        collect(pool,[p.name.split('.links')[0] for p in args.cache.glob('*.links.json')],groups,calendar,'schedule')
        collect(pool,sorted({r['track'] for rows in groups.values() for r in rows}),tracks,venue,'track')
    for name,value in [('schedules',groups),('venues',tracks)]:
        (args.cache/(name+'.json')).write_text(json.dumps(value,ensure_ascii=False,indent=1),'utf8')
    print('Schedule rows',sum(map(len,groups.values())),'venues',len(tracks))
if __name__=='__main__':main()
