"""Join exact F1DB race layouts, junior support weekends and reviewed race-report diagrams."""
import argparse
import json
import re
import unicodedata
import xml.etree.ElementTree as ET
from datetime import date
from pathlib import Path
from zipfile import ZipFile

ROOT=Path(__file__).resolve().parents[2]
RAW=ROOT/'entry/src/main/resources/rawfile'
OUT=RAW/'event-tracks'
F1_REV='9dbbb9f67dc5fa3d499061efb56d24aa4f1e261d'
def read(p): return json.loads(p.read_text('utf8'))
def save(p,value): p.write_text(json.dumps(value,ensure_ascii=False,separators=(',',':'))+'\n','utf8')
def plain(text):
    return ''.join(c for c in unicodedata.normalize('NFKD',text.lower()) if not unicodedata.combining(c)).strip()

JUNIOR_NAMES={
    'albert_park':'melbourne','red_bull_ring':'spielberg','villeneuve':'montreal','spa':'spa-francorchamps',
    'yas_marina':'yas-marina','losail':'lusail','Barcelona':'catalunya','Sakhir':'bahrain',
    'Sakhir Outer Circuit':'bahrain','Bahrain':'bahrain','Paul Ricard':'paul-ricard',
    'Sochi':'sirius','Jerez':'jerez','Yas Marina':'yas-marina'}

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('release',type=Path);ap.add_argument('svg',type=Path);ap.add_argument('offline',type=Path)
    ap.add_argument('geometry',type=Path);ap.add_argument('--regional',type=Path)
    args=ap.parse_args();OUT.mkdir(exist_ok=True)
    colors=read(ROOT/'tools/circuits/venue-colors.json')
    with ZipFile(args.release) as db:
        races=json.loads(db.read('f1db-races.json'))
        layouts = {layout['id']: layout for layout in json.loads(db.read('f1db-circuits-layouts.json'))}
        circuits={c['id']:c for c in json.loads(db.read('f1db-circuits.json'))}
    events={}; credits={};geometry={};proof={};missing=[];aliases={}
    continuous_paths=read(Path(__file__).with_name('reviewed-f1-paths.json'))
    for r in races:
        cid=r['circuitId']; layout=r['circuitLayoutId']; key='f1-'+layout
        events[f"F1:{r['year']}:{r['round']}"]=key
        if key in credits:continue
        circuit=circuits[cid]; country=colors['countries'][circuit['countryId']]
        fallback=country if isinstance(country,list) else colors['venues'][country]
        face,rim=colors['venues'].get(colors['circuitAliases'].get(cid,cid),fallback)
        src=ET.parse(args.svg/(layout+'.svg')).getroot()
        paths=src.findall('{http://www.w3.org/2000/svg}path')
        if len(paths)!=1:raise ValueError(layout)
        geometry[key]={'d':continuous_paths.get(layout,paths[0].attrib['d']),'face':face,'rim':rim}
        if paths[0].get('transform'):geometry[key]['transform']=paths[0].get('transform')
        credits[key]={'title':circuit['fullName']+' · '+layout,
            'url':f'https://github.com/f1db/f1db/blob/{F1_REV}/src/assets/circuits/black/{layout}.svg',
            'credit':'Jules Roy / F1DB · CC BY 4.0 · 依据原线路制作立体图'}
    calendars={}
    def junior_round(series,year,number,venue,start,end,slug,source):
        cid=JUNIOR_NAMES.get(venue,plain(venue.split(' (')[0]))
        candidates=[r for r in races if r['circuitId']==cid and r['year']==year and
                    abs((date.fromisoformat(r['date'])-date.fromisoformat(end)).days)<=3]
        layout=candidates[0]['circuitLayoutId'] if len(candidates)==1 else ''
        # Jerez was a stand-alone F2 round on the 4.428 km GP layout in 2017.
        if (year,cid)==(2017,'jerez'): layout='jerez-2'
        if not layout: return
        key='f1-'+layout
        assert key in credits
        events[f'{series}:{year}:round:{number}']=key
        events[slug]=key
        if source:
            proof[slug]=proof[f'{series}:{year}:round:{number}']={'source':source}
        calendars.setdefault((series,year),[]).append((start,end,slug.split(':')[-1].lower(),cid,source,key))
    for s in read(ROOT/'tools/junior-calendar/calendar-source.json')['seasons']:
        for r in s['rounds']:
            junior_round(s['series'],s['season'],r['round'],r['circuitId'],r['startDate'],r['endDate'],r['id'],r.get('sourceUrl') or s['sourceUrl'])
    for s in read(RAW/'junior-calendar-dates.json').values():
        for r in s['events']:
            junior_round(s['series'].upper(),s['season'],r['round'],r['name'],r['weekendStartDate'],r['weekendEndDate'],r['id'],s['calendarSource'])
    regional=read(args.regional) if args.regional else {}
    geometry.update(regional.get('geometry',{}));credits.update(regional.get('models',{}))
    events.update(regional.get('events',{}));proof.update(regional.get('evidence',{}))
    for path in sorted(args.offline.glob('series-*.json')):
        s=read(path);series=s['series'].upper(); season=path.stem.split('-',2)[2]
        for r in s['events']:
            rid=r['id']
            if rid not in events and series in ('F2','F3'):
                weekends=calendars.get((series,int(season)),[])
                day=r.get('date','')[:10]
                candidates=[row for row in weekends if day and row[0]<=day<=row[1]]
                if not candidates:
                    tokens=rid.lower().split(':')
                    candidates=[row for row in weekends if row[2] in tokens or row[3] in tokens]
                if not candidates:
                    common={'australia':'melbourne','grand prix of australia':'melbourne','albert park':'melbourne',
                        'barcelona':'catalunya','barcelona-catalunya':'catalunya','belgium':'spa-francorchamps','budapest':'hungaroring',
                        'monte-carlo':'monaco','monte carlo':'monaco','sakhir':'bahrain','united arab emirates':'yas-marina',
                        'united kingdom':'silverstone','madrid':'madring','spain':'madring' if season=='2026' else 'catalunya'}
                    name=plain(r['name'].split(' · ')[0])
                    candidates=[row for row in weekends if row[3]==common.get(name,name)]
                if len(candidates)==1:
                    events[rid]=candidates[0][-1]
                    proof[rid]={'source':candidates[0][-2]}
            if rid not in events:
                missing.append([series,season,rid,r['name'],r.get('date','')])
            elif r.get('date') and r.get('name'):
                alias=f"{series.lower()}:{season}:{r['date'][:10]}:{r['name'].strip().lower()}"
                aliases[alias]=rid if alias not in aliases or aliases[alias]==rid else ''
    shared = read(Path(__file__).with_name('shared-wec-layouts.json'))
    for event, original in list(events.items()):
        if event.startswith('wec:') and original in shared:
            events[event], proof[event]['layoutSource'] = shared[original]
    for original in shared:
        if original not in events.values():
            credits.pop(original, None)
            geometry.pop(original, None)
    assert set(events.values()) <= credits.keys()
    assert geometry.keys() == credits.keys()
    for key, credit in credits.items():
        credit['face'] = '#' + geometry[key]['face']
        credit['rim'] = '#' + geometry[key]['rim']
        layout = layouts.get(key.removeprefix('f1-'), {})
        for field in ('length', 'turns'):
            if layout.get(field):
                credit[field] = layout[field]
    save(OUT/'index.json',{'events':events,'models':credits,'evidence':proof,'aliases':{k:v for k,v in aliases.items() if v}})
    save(args.geometry,geometry)
    save(args.geometry.with_name('event-evidence.json'),proof)
    save(args.geometry.with_name('unresolved-events.json'),missing)
    print('Layouts',len(geometry),'F1 rounds',len(races),'event keys',len(events),'unresolved entries',len(missing))

if __name__=='__main__': main()
