"""Build the offline Settings attribution browser from the same records as the app."""
import json
import re
from collections import defaultdict
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / 'entry/src/main/resources/rawfile'
groups = defaultdict(dict)


def add(group, label, url, credit=''):
    if not isinstance(url, str) or not url.startswith('https://'):
        return
    title = unquote(urlsplit(url).path.rstrip('/').split('/')[-1]).replace('_', ' ')
    key = url, credit
    groups[group].setdefault(key, dict(label=label + ' · ' + (title or urlsplit(url).netloc), url=url, credit=credit))


def walk(item, group, label, credit=''):
    if isinstance(item, list):
        for entry in item:
            walk(entry, group, label, credit)
    elif isinstance(item, dict):
        label = str(item.get('name') or item.get('title') or item.get('label') or label)
        credit = item.get('license') or credit
        for key, value in item.items():
            if key in ('classification','qualifyingClassification','drivers','teams') or key == 'rows' and isinstance(value,list) and not any(isinstance(r,dict) and ('source' in r or 'sourceUrl' in r) for r in value):
                continue
            if isinstance(value,str):
                add(group,label,value,credit)
            elif isinstance(value,(list,dict)):
                walk(value,group,label,credit)


def read(path):
    return json.loads(path.read_bytes())


def save(path,data):
    path.write_text(json.dumps(data,ensure_ascii=False,separators=(',',':'))+'\n',encoding='utf8')


# The same timing page can contain practice and both qualifying groups.
# Name it for its actual weekend so it can be found by venue in Settings.
round_names = {}
for calendar in list(read(RAW/'historical-weekends.json').values()) + read(ROOT/'tools/junior-calendar/calendar-source.json')['seasons']:
    round_names.update({r['id']:r['name'] for r in calendar['rounds']})
for path in sorted((RAW/'offline').glob('series-*.json')):
    round_names.update({e['id']:e['name'] for e in read(path)['events']})
name_source = (ROOT/'entry/src/main/ets/data/RoundNames.ets').read_text('utf8')
name_map = json.JSONDecoder().raw_decode(name_source.split('= ',1)[1])[0]
for folder in ('practice-archive','historical-session-tables'):
    for path in sorted((RAW/folder).glob('*.json')):
        series, season = path.stem.split('-',1)
        for event, tables in read(path).items():
            venue = round_names.get(event, event)
            venue = name_map.get(venue.lower(),venue)
            for table in tables:
                url = table.get('sourceUrl') or table.get('source')
                group = series.upper()+' '+season
                label = table.get('label','')
                if 'f1pedia.com/' in (url or ''):
                    label = '练习及排位成绩'
                elif 'practice' in label.lower():
                    label = re.sub('practice', '练习赛', label, flags=re.I)
                add(group, venue+' · '+label, url)

for folder in ['offline','racing-history']:
    for path in sorted((RAW/folder).glob('*.json')):
        group = re.search(r'(indycar|wec|fe|f[123])-(\d{4}(?:-\d{4})?)',path.stem)
        tag = group[1].upper()+' '+group[2] if group else 'F1'
        walk(read(path),tag,path.stem)
for name in ['regional-calendars','regional-season-standings','historical-weekends','f1-calendar-details']:
    for key,item in read(RAW/(name+'.json')).items():
        tag=re.sub(r'^([a-z0-9]+)-',lambda m:m[1].upper()+' ',key)
        walk(item,tag if not key.isdigit() else 'F1 '+key,key)
for s in read(ROOT/'tools/junior-calendar/calendar-source.json')['seasons']:
    walk(s,s['series']+' '+str(s['season']),s['series'])
index=read(RAW/'event-tracks/index.json')
for m in index['models'].values():
    add('赛道图',m['title'],m['url'],m['credit'])
    add('赛道图',m['title'],m.get('licenseUrl'),m['credit'])
for key,e in index['evidence'].items():
    for url in (e.get('source'),e.get('layoutSource')):
        add('赛道图',key,url)
for m in read(ROOT/'tools/media/team-marks.json'):
    for url in (m.get('page'),m.get('source')):
        add('车队图标',m['file'].removesuffix('.webp')+' '+m['period'],url)
for artifact in ('manifest.json','roster-2026.json','standings-marks.json'):
    walk(read(ROOT/'tools/media'/artifact),'人物与车队素材',artifact)
for artifact in ('indycar-engines.json','wec-le-mans-entrants.json','junior-calendar-dates.json'):
    walk(read(RAW/artifact),'参赛名单与赛历',artifact)
for name in ('RacingArchive','OfficialStartingGrid','JuniorStandingsSeed'):
    source=ROOT/('entry/src/main/ets/data/'+name+'.ets')
    for url in re.findall(r"""https://[^'"\s`]+""",source.read_text('utf8')):
        if '$' not in url: add('赛历及发车公告',name,url)
add('赛道图','墨西哥城 E-Prix 2027 · 官方观赛图','https://assets.ctfassets.net/eag9z2l5md8w/1e5CnpWmxqzzv0wO6M3ZQx/24a18f67c0aaad2346ade2f36b58b2bb/2027_Mexico_City_E-Prix_Spectator_Map.pdf__.pdf','Formula E · 依官方待认证路线绘制平面图')
add('数据与许可','F1DB','https://github.com/f1db/f1db','CC BY 4.0')
add('数据与许可','Jolpica','https://github.com/jolpica/jolpica-f1','CC BY-NC-SA 4.0')
add('数据与许可','Wikipedia 赛事文章','https://creativecommons.org/licenses/by-sa/4.0/','CC BY-SA 4.0 · 赛事资料已整理及翻译')
out=RAW/'source-library';out.mkdir(exist_ok=True)
catalog=[]
for i,key in enumerate(sorted(groups)):
    records=list(groups[key].values())
    name='sources-'+str(i)+'.json'
    save(out/name,records)
    catalog.append(dict(name=key,file=name,count=len(records)))
for path in sorted((RAW / 'points-trends').glob('*.json')):
    data = read(path)
    if not isinstance(data, dict) or 'tables' not in data:
        continue
    group = '逐站积分与冠军'
    label = str(data['series']).upper() + ' ' + str(data['season'])
    for table in data['tables']:
        add(group, label + ' ' + table['kind'], table.get('source') or data.get('source'), data.get('license', ''))
add('逐站积分与冠军','F1 2026 车手冠军','https://www.formula1.com/en/latest/article/antonelli-crowned-youngest-ever-f1-champion-as-verstappen-wins-eventful-mexico-city-grand-prix.xpMMeef0KmRURs9IDs3LH')
add('逐站积分与冠军','F1 2026 车队冠军','https://www.formula1.com/en/latest/article/rivals-congratulate-mercedes-on-2026-constructors-championship-after-sao-paulo-gp.5mQ3BkVs5HLP8LE8PduoWY')
add('逐站积分与冠军','IndyCar 2026 引擎制造商冠军','https://www.indycar.com/news/2026/08/08-30-honda-engine-title')
for season in read(ROOT/'tools/junior-standings/historical-season-tables.json'):
    label = season['series'] + ' ' + str(season['season'])
    for kind, key in [('车手','sourceUrl'), ('车队','teamSourceUrl')]:
        url = season.get(key)
        credit = 'Wikipedia · CC BY-SA 4.0' if url and 'wikipedia.org/' in url else 'FIA'
        add('逐站积分与冠军',label + ' ' + kind,url,credit)
records = list(groups['逐站积分与冠军'].values())
save(out/'standings-sources.json',records)
catalog.append(dict(name='逐站积分与冠军',file='standings-sources.json',count=len(records)))
portraits = []
for scope, drivers in read(ROOT/'tools/media/historical-portraits.json').items():
    series, season = scope.split('/')
    for driver in drivers.values():
        label = f"{series.upper()} {season} · {driver['name']}"
        for field, kind in [('source', '原图'), ('verifiedAgainst', '赛季核对')]:
            url = driver.get(field)
            if url:
                attribution = driver.get('credit') if field == 'source' else None
                portraits.append(dict(label=label, url=url, credit=f'{kind} · {attribution or urlsplit(url).netloc}'))
save(out/'portrait-sources.json', portraits)
catalog.append(dict(name='历史车手照片', file='portrait-sources.json', count=len(portraits)))
save(out/'index.json',catalog)
