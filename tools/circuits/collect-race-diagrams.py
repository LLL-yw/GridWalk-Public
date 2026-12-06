"""Collect article and file evidence from dated race reports, including individual double-header infoboxes."""
import argparse
import concurrent.futures
import hashlib
import json
import re
import time
from datetime import datetime
from pathlib import Path
from urllib.parse import quote, unquote

import requests
from bs4 import BeautifulSoup, SoupStrainer


def date_values(text):
    text=' '.join(re.sub(r'\(\d{1,2}-\d{1,2}\)','',text).split()).replace(' ,',',')
    result = set(re.findall(r'\b(?:19|20)\d\d-\d\d-\d\d\b', text))
    for pattern, formats in [(r'\d{1,2} [A-Za-z]{3,9},? (?:19|20)\d\d', ['%d %B %Y','%d %b %Y']),
                             (r'[A-Za-z]{3,9} \d{1,2},? (?:19|20)\d\d', ['%B %d %Y','%b %d %Y'])]:
        for value in re.findall(pattern,text):
            for fmt in formats:
                try: result.add(datetime.strptime(value.replace(',',''),fmt).date().isoformat())
                except ValueError: pass
    return sorted(result)


def season_title(series, year):
    a,b=year[:4],year[-4:]
    short=a+'–'+b[-2:]
    if series=='wec': return (a if a==b else short)+' FIA World Endurance Championship'
    if series=='fe': return short+(' Formula E World Championship' if int(b)>=2021 else ' Formula E Championship')
    if b=='1996': return '1996 Indy Racing League'
    if b=='1997': return '1996–97 Indy Racing League'
    if int(b)<=2002: return b+' Indy Racing League'
    return b+' IndyCar Series'


def cache_json(path,fn):
    if path.exists(): return json.loads(path.read_text('utf8'))
    value=fn()
    path.write_text(json.dumps(value,ensure_ascii=False),'utf8')
    return value


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('offline',type=Path);ap.add_argument('cache',type=Path)
    ap.add_argument('--proxy')
    args=ap.parse_args();args.cache.mkdir(exist_ok=True,parents=True)
    proxies={'https':args.proxy} if args.proxy else None
    def tables(title, figures=False):
        url='https://en.wikipedia.org/wiki/'+quote(title.replace(' ','_'),safe='()_-')
        for attempt in range(3):
            r=requests.get(url,proxies=proxies,timeout=(10,35),headers={'User-Agent':'GridWalk race-diagram archive/1.0 (https://github.com/LLL-yw/HarF1)'})
            if r.status_code in (429,503):
                time.sleep(max(3,int(r.headers.get('Retry-After','5'))) if r.headers.get('Retry-After','5').isdigit() else 10)
                continue
            r.raise_for_status()
            return BeautifulSoup(r.content,'lxml',parse_only=SoupStrainer(['table','figure','p'] if figures else 'table'))
        raise ValueError('Rate limited '+title)
    def process_season(job):
        series,season=job
        title=season_title(series,season)
        def extract():
            soup=tables(title)
            years={season[:4],season[-4:]}
            if season=='1997': years.add('1996')
            links=set()
            for a in soup.select('table.wikitable a[href]'):
                dest=unquote(a['href'].split('/wiki/')[-1]).split('#')[0]
                if not re.match(r'^(?:'+ '|'.join(years)+r')_', dest): continue
                if re.search(r'(_Grand_Prix|_Prix|_ePrix|_E-Prix|_Hours_|_Indy|_\d{2,4}\b|_Race|_Classic|_Doubleheader|_Freedom|_Weekend|_Challenge|_Salute|_Showdown|_Round|_Detroit)',dest,re.I):
                    if not re.search(r'(?:Lights|NXT|Series_season|Formula_One|FIA_Formula_[23]|NASCAR|GT_World|Daytona_500)',dest,re.I): links.add(dest)
            return sorted(links)
        return cache_json(args.cache/f'{series}-{season}.links.json',extract)
    def process_race(title):
        def extract():
            soup=tables(title,True)
            boxes=[]
            for box in soup.select('table.infobox'):
                dates=[]
                for tr in box.find_all('tr'):
                    head=tr.find('th')
                    if head and head.get_text(' ',strip=True).lower() in ('date','dates','race date'):
                        dates=date_values(tr.get_text(' ',strip=True))
                images=[]
                for img in box.select('img'):
                    filename=unquote(img.get('resource','').split('File:')[-1]).replace('_',' ')
                    if int(img.get('width',0) or 0)<95 or not filename.lower().endswith(('.svg','.png')): continue
                    if re.search(r'(?:logo|flag of|wordmark|podium|coat of arms|signature|nascar cup)',filename,re.I):continue
                    images.append(filename)
                if dates and images: boxes.append({'dates':dates,'files':images})
            if not boxes:
                first=next((p for p in soup.select('p') if len(p.get_text(' ',strip=True))>75 and not p.find_parent('table')),None)
                dates=date_values(first.get_text(' ',strip=True)) if first else []
                for figure in soup.select('figure')[:3]:
                    img=figure.find('img')
                    if not img:continue
                    file=unquote(img.get('resource','').split('File:')[-1]).replace('_',' ')
                    if dates and re.search(r'circuit|track|layout|speedway|francorchamps|raceway',file,re.I) and file.lower().endswith(('.png','.svg')):
                        boxes.append({'dates':dates,'files':[file]});break
            return boxes
        file=args.cache/(hashlib.sha256(title.encode()).hexdigest()+'.race.json')
        if file.exists() and not json.loads(file.read_text('utf8')):
            improved=cache_json(file.with_suffix('.extra.json'),extract)
            if improved:file.write_text(json.dumps(improved,ensure_ascii=False),'utf8')
            return improved
        return cache_json(file,extract)
    jobs=[]
    for series in ['fe','indycar','wec']:
        jobs += [(series,p.stem[len('series-'+series+'-'):]) for p in args.offline.glob('series-'+series+'-*.json')]
    output={};errors={}
    with concurrent.futures.ThreadPoolExecutor(5) as pool:
        futures={pool.submit(process_season,job):job for job in jobs}
        for f in concurrent.futures.as_completed(futures):
            try:output[':'.join(futures[f])]=f.result()
            except Exception as e:errors[str(futures[f])]=str(e)
        titles=sorted({t for group in output.values() for t in group})
        print('Season pages',len(output),'race reports',len(titles),flush=True)
        evidence={}
        futures={pool.submit(process_race,t):t for t in titles}
        for f in concurrent.futures.as_completed(futures):
            try:evidence[futures[f]]=f.result()
            except Exception as e:errors[futures[f]]=str(e)
    for name,data in [('seasons',output),('evidence',evidence),('errors',errors)]:
        (args.cache/(name+'.json')).write_text(json.dumps(data,ensure_ascii=False,indent=1),'utf8')
    print('Dated reports with files',sum(bool(x) for x in evidence.values()),'failures',len(errors))

if __name__=='__main__': main()
