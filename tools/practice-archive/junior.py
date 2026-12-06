"""Import the public practice tab from each junior weekend and match its calendar dates."""
import concurrent.futures
import datetime as dt
import json
import re
from zoneinfo import ZoneInfo

from bs4 import BeautifulSoup
from collect import CACHE, RAW, ROOT, OUT, get


def practice_page(html, session_pattern=r'practice'):
    soup = BeautifulSoup(html, 'html.parser')
    parts = {}
    tabs = []
    for script in soup.select('script'):
        text = script.string or ''
        if not text.startswith('self.__next_f.push('):
            continue
        packet = json.loads(text[len('self.__next_f.push('):-1])
        if len(packet)<2 or not isinstance(packet[1],str):
            continue
        for line in packet[1].splitlines():
            key, sep, content = line.partition(':')
            if not sep or not content.startswith('['):
                continue
            try:
                node = json.loads(content)
            except ValueError:
                continue
            parts[key] = node
            if '"tabs"' in content:
                pending = [node]
                while pending:
                    item = pending.pop()
                    if isinstance(item, dict):
                        if isinstance(item.get('tabs'), list):
                            tabs.extend(t for t in item['tabs'] if isinstance(t, dict) and 'content' in t)
                        pending.extend(item.values())
                    elif isinstance(item, list):
                        pending.extend(item)

    def resolve(x):
        if isinstance(x,str) and re.fullmatch(r'\$L[0-9a-f]+', x):
            return parts[x[2:]]
        return x

    def nodes(x, tag):
        x = resolve(x)
        if not isinstance(x,list) or not x:
            return
        if x[0]=='$' and len(x)>3:
            if x[1]==tag:
                yield x
            else:
                yield from nodes(x[3].get('children'),tag)
        else:
            for item in x:
                yield from nodes(item,tag)

    def words(x):
        x = resolve(x)
        if isinstance(x, list):
            if x and x[0]=='$':
                yield from words(x[3].get('children'))
            else:
                for item in x:
                    yield from words(item)
        elif isinstance(x,(str,int,float)) and str(x) not in ('—','-','$undefined'):
            yield str(x)

    sessions = []
    for tab in tabs:
        if not re.search(session_pattern,tab.get('label',''),re.I):
            continue
        rows = []
        for tr in nodes(tab['content'],'tr'):
            cells = [list(words(cell)) for cell in nodes(tr,'td')]
            if len(cells)<7:
                continue
            values = [' '.join(cell) for cell in cells]
            if not cells[2]:
                raise ValueError('missing driver')
            rows.append(dict(position=values[0],number=values[1],drivers=cells[2][-1],team=values[3],group='',
                             laps=values[4],time=values[6] or (values[5] if ':' in values[5] else ''),
                             gap=values[5] if values[5].startswith('+') else ''))
        if rows:
            sessions.append((tab['label'],rows))
    event = next(json.loads(x.string) for x in soup.select('script[type="application/ld+json"]') if x.string and '"SportsEvent"' in x.string)
    return event['startDate'][:10], sessions


def calendars():
    data = json.loads((RAW/'historical-weekends.json').read_bytes())
    for season in json.loads((ROOT/'tools/junior-calendar/calendar-source.json').read_bytes())['seasons']:
        if season['season']==2025:
            data[season['series'].lower()+'-2025'] = season
    return data


def run(key,season):
    series,year = key.split('-')
    rounds = season['rounds']
    outcomes = {}
    for no in range(1,max(r['round'] for r in rounds)+1):
        url = f'https://f1pedia.com/en/{series}/{year}/{no}'
        try:
            day,sessions = practice_page(get(url))
            start = dt.date.fromisoformat(day)
            matched = [r for r in rounds if r.get('startDate') and r.get('endDate') and
                       dt.date.fromisoformat(r['startDate'])-dt.timedelta(days=3)<=start<=dt.date.fromisoformat(r['endDate'])]
            if len(matched)!=1 or not sessions:
                print(key,no,day,'unmatched or no practice',flush=True)
                continue
            rid = matched[0]['id']
            if rid in outcomes:
                raise ValueError('duplicate round')
            times = [s['startAtUtc'] for s in matched[0]['sessions'] if s['id']=='practice' and s.get('startAtUtc')]
            local_day = ''
            if len(times)==1 and len(sessions)==1 and matched[0].get('timeZone'):
                local_day = dt.datetime.fromisoformat(times[0].replace('Z','+00:00')).astimezone(ZoneInfo(matched[0]['timeZone'])).date().isoformat()
            outcomes[rid] = [dict(label=label,date=local_day,source=url,rows=rows) for label,rows in sessions]
        except Exception as err:
            print(key,no,str(err),flush=True)
    if outcomes:
        from collect import update_archive
        update_archive(OUT/(key+'.json'), outcomes)
    print(key,len(outcomes),'weekends imported',flush=True)


if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(5) as pool:
        list(pool.map(lambda item: run(*item),calendars().items()))

