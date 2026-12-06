"""Extract contemporary IRL practice tables and reconcile them to archived event IDs."""
import collections
import datetime
import json
import re
import unicodedata

from bs4 import BeautifulSoup
from collect import RAW, OUT, CACHE, archive, update_archive, write
from indy_history import row

ROOT = CACHE/'irl-news'
# Article venue names differ from sponsor names in the official event index.
VENUES = {
    'indianapolis':('indy 500','indy500','indianapolis','carb day'),
    'new hampshire':('loudon','new hampshire'), 'homestead':('homestead','miami'),
    'walt disney':('orlando','wdw','disney'), 'pikes peak':('pikes peak','colorado'),
    'chicagoland':('chicagoland','chicago','joliet'), 'texas motor':('texas','fort worth'),
    'world wide technology':('gateway','madison','st louis'), 'kentucky':('kentucky',),
    'auto club':('fontana','california speedway'), 'phoenix':('phoenix',),
    'atlanta':('atlanta',),'charlotte':('charlotte',),'dover':('dover',),
    'richmond':('richmond',),'motegi':('motegi','japan'),'wichita':('wichita',),
    'kansas':('kansas',),'las vegas':('las vegas',),'watkins glen':('watkins glen',),
    'nashville':('nashville',),'michigan':('michigan','brooklyn'),
    'infineon':('sonoma','infineon','sears point','sears-point'),'milwaukee':('milwaukee',),
    'iowa':('iowa',),'st petersburg':('st petersburg','st pete','saint petersburg'),
    'edmonton':('edmonton',),'belle isle':('detroit','belle isle'),'mid ohio':('mid ohio',),
    'nazareth':('nazareth',),'long beach':('long beach',),'toronto':('toronto',),
    'baltimore':('baltimore',),'surfers paradise':('surfers paradise','australia'),
}


def norm(s):
    return ' '.join(re.sub(r'[^a-z0-9]+',' ',unicodedata.normalize('NFKD',s).encode('ascii','ignore').decode().lower()).split())


def timing(raw):
    # Restore monospaced lines from legacy articles whose imported <pre> tag is literal text.
    body=BeautifulSoup(raw,'html.parser')
    texts=[b.get_text() for b in body.select('pre')]
    if not texts:
        block=body.select_one('.ms-article-content') or body.select_one('.article-body')
        if block:
            texts=[block.get_text()]
    for text in texts:
        lines=text.splitlines()
        marked=next((i for i,l in enumerate(lines) if re.search(r'\b(?:pos|rank)\.?\s+(?:car|no|num)',l,re.I) and 'driver' in l.lower()),None)
        rows=[]
        if marked is not None and marked+1<len(lines):
            header=lines[marked]
            spans=list(re.finditer(r'-{2,}',lines[marked+1]))
            for line in lines[marked+2:]:
                if not re.match(r'^\s*(?:\d+\.?|[-–])\s+\S+',line):
                    if rows:break
                    continue
                if len(spans)<4:
                    break
                bounds=[s.start() for s in spans]+[max(len(line),spans[-1].end())]
                fields=[line[a:b].strip() for a,b in zip(bounds,bounds[1:])]
                heads=[header[a:b].strip().lower() for a,b in zip(bounds,bounds[1:])]
                record={}
                for head, value in zip(heads,fields):
                    record.setdefault(head,value)
                pos=fields[0].strip('.');num=fields[1].lstrip('#');name=fields[2]
                name=re.sub(r'\s+\(R\)$','',name)
                time=record.get('time','')
                if not (pos.isdigit() or pos in ('-','–')) or not re.fullmatch(r'\d+[A-Z]?',num) or not re.fullmatch(r"(?:\d+[:'])?\d+\.\d+",time) or not re.search('[a-zA-Z]',name):
                    rows=[]
                    break
                add=row(pos,num,name,record.get('laps',''),time,record.get('team',''))
                add['gap']=record.get('to 1st','') if heads.count('to 1st')==1 else ''
                rows.append(add)
        if not rows:
            candidates=[line for line in lines if re.match(r'^\s*\d+[.)]?\s+\d',line)]
            head=' '.join(lines[:5]).lower()
            for line in candidates:
                # Recorded year / chassis / engine / tyre followed by the session totals.
                m=re.match(r'^\s*(\d+)\.?\s+(\d+T?)\s+(.+?)\s+\d{2}/\S+\s+(\d+)\s+([:\d.]+)\s+\d{2,3}\.\d+',line)
                if m:
                    pos,num,name,laps,tm=m.groups();rows.append(row(pos,num,name,laps,tm));continue
                # Official IRL printouts, including sheets with fastest lap and total laps.
                m=re.match(r'^\s*(\d+)\.?\s+(\d+T?)\s+(.+?)\s+([A-Z]/[A-Z](?:/[A-Z])?)\s+(\d+\s+)?((?:\d+:)?\d+\.\d+)\s+(.*)',line)
                if m:
                    pos,num,name,_,laps,tm,tail=m.groups()
                    last=tail.split()
                    lapval=(laps or '').strip()
                    if not lapval and ('total laps' in head or ('fast lap' in head and 'total' in head)) and last[-1].isdigit():
                        lapval=last[-1]
                    rows.append(row(pos,num,name,lapval,tm));continue
                # Compact position / car / driver / lap time / speed table.
                m=re.fullmatch(r'\s*(\d+)\.?\s+(\d+T?)\s+([A-Za-z][A-Za-z .,\'-]+?)\s+((?:\d+:)?\d+\.\d+)\s+(\d+\.\d+)\s*',line)
                if m:
                    pos,num,name,tm,speed=m.groups();entry=row(pos,num,name,'',tm);entry['speedMph']=speed
                    rows.append(entry);continue
                rows=[]
                break
                # Backup cars may carry a dash instead of a separate classified rank.
        driver_lines = [l for l in lines if re.match(r'^\s*(?:\d+[.)]?|[-–])\s+[#]?\d+[A-Za-z]?\s+',l)]
        ranked = [int(r['position']) for r in rows if r['position'].isdigit()]
        if len(rows)>=5 and len(rows)==len(driver_lines) and ranked==list(range(1,len(ranked)+1)):
            for r in rows:
                r['drivers'] = re.sub(r'\s*\(R\)$','',r['drivers'])
            return rows
    return []


def driver_tokens(name):
    return tuple(t for t in norm(name).split() if t not in ('jr','sr','ii','iii'))


def matches_name(left,right):
    if not left or not right:
        return False
    if left==right or left==right[::-1]:
        return True
    if len(left)==1:
        return left[0]==right[-1]
    for a,b in ((left[0],left[-1]),(left[-1],left[0])):
        if b==right[-1] and (a==right[0] or len(a)==1 and right[0].startswith(a)):
            return True
    return False


def car(value):
    return str(value).upper().rstrip('T').lstrip('0') or '0'


def same_report(old, incoming):
    def fingerprint(sheet):
        return [(r['number'], r['time'].lstrip('0:').rstrip('0')) for r in sheet['rows']]
    rows = fingerprint(incoming)
    return sum(bool(lap) for _, lap in rows) >= 3 and rows == fingerprint(old)


def parse():
    events=archive('indycar');tracks=json.loads((RAW/'event-tracks/index.json').read_bytes())
    base={}
    for key,e in events.items():
        if not e['date'] or int(key.split(':')[1])>=2010:continue
        title=tracks['models'].get(tracks['events'].get(key,''),{}).get('title','')
        base[key]=norm(re.sub(r'(?<=[a-z])(?=[A-Z])',' ',title)+' '+e['name'])
    rosters={k:[(car(r['number']),driver_tokens(n)) for r in events[k]['classification']
                for n in r.get('drivers',[])] for k in base}
    collected=collections.defaultdict(lambda:collections.defaultdict(list))
    issues=[]
    for y,m,title,url in json.loads((ROOT/'index.json').read_bytes()):
        f=ROOT/(url.split('/')[-2]+'.html')
        if not f.exists():
            issues.append((url,'unavailable'))
            continue
        if re.search(r'qualifying|qualifications?|race results|test day', title, re.I):
            continue
        t=norm(title)
        codes=[c for c,aliases in VENUES.items() if any((' '+a+' ') in (' '+t+' ') for a in aliases)]
        if len(codes)!=1:continue
        venue=[k for k,v in base.items() if (' '+codes[0]+' ') in (' '+v+' ')]
        candidates=[k for k in venue if k.split(':')[1]==str(y)]
        if len(candidates)>1:
            candidates=[k for k in candidates if abs(int(events[k]['date'][5:7])-m)<=1]
        if len(candidates)!=1:continue
        eid=candidates[0]
        rows=timing(f.read_bytes())
        if not rows:continue
        field={(car(r['number']),driver_tokens(r['drivers'])) for r in rows}
        def score(key):
            return sum(any(n==num and matches_name(name,other) for n,other in rosters[key])
                       for num,name in field)
        shared=score(eid)
        if shared<max(3,len(field)*.42) or any(score(k)>shared+2 for k in venue if k!=eid):
            issues.append((url,'could not corroborate field'))
            continue
        # Do not infer session dates from the republished article's timestamp.
        label=re.sub(r'^IRL:\s*','',title,flags=re.I)
        label=re.sub(r'\s+(?:times|speeds|results)\s*$','',label,flags=re.I)
        date_in_title = re.search(r'(?<!\d)((?:19|20)\d{2})-(\d{2})-(\d{2})(?!\d)',title)
        day = ''
        if date_in_title and int(date_in_title[1])==y:
            proposed = datetime.date(*map(int,date_in_title.groups()))
            race_day = datetime.date.fromisoformat(events[eid]['date'])
            if 0 <= (race_day-proposed).days <= (26 if codes[0]=='indianapolis' else 5):
                day = proposed.isoformat()
        session=dict(label=label,date=day,source=url,rows=rows)
        collected[str(y)][eid].append(session)
    for year, items in collected.items():
        update_archive(OUT/f'indycar-{year}.json', items, duplicate=same_report)
    write(CACHE/'indy-press-unresolved.json',issues)
    print('corroborated',sum(len(ss) for v in collected.values() for ss in v.values()),'reports',flush=True)


if __name__=='__main__':
    parse()
