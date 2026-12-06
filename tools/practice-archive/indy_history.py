"""Read Indianapolis 500 session results from archived timing reports. Retain the PDF page link."""
import datetime as dt
import json
import re
import subprocess
from pathlib import Path

from bs4 import BeautifulSoup
from collect import CACHE, OUT, archive, get, update_archive

INDEX = 'https://doctorindy.com/daily-trackside-report-archive-1967-2014/'
MODERN = re.compile(r'^\s*(\d+)\s+(\d+[A-Z]?)\s+(.+?)\s+([A-Z]/[A-Z](?:/[A-Z])?)\s+((?:\d\d:)?\d{2}\.\d+)\s+\d{3}\.\d+\s*(.*)$')
OLD = re.compile(r'^\s*(\d+)\s+(\d+[A-Z]?)\s+(.+?)\s+\d{2}\s+[A-Z]+/[A-Z]+/[A-Z]+\s+(\d+)\s+(\d{2}\.\d+)\s+\d{3}\.\d+\s*$')
ORLANDO = 'https://au.motorsport.com/indycar/news/irl-wdw-friday-pm-practice/1665073/'


def row(pos,num,driver,laps,time,team=''):
    if ', ' in driver and not re.search(r', (?:Jr\.?|Sr\.?)$',driver):
        last,first=driver.rsplit(', ',1)
        driver=first+' '+last
    return dict(position=pos,number=num,drivers=driver,team=team,group='',laps=laps,time=time,gap='')


def orlando(html):
    text = BeautifulSoup(html,'html.parser').select_one('pre').get_text()
    rows = []
    for line in text.splitlines():
        m = re.match(r'^\s*(\d+)\s+(\d+)\s+(\S.+?)\s{2,}(.+?)\s+(\d+)\s+(\d+\.\d+)\s+\d+\.\d+\s*$',line)
        if m:
            pos,number,driver,team,laps,time = m.groups()
            rows.append(row(pos,number,driver,laps,time,team))
    if [int(r['position']) for r in rows] != list(range(1,21)):
        raise ValueError('incomplete Orlando classification')
    return dict(label='Friday afternoon practice',date='1996-01-26',source=ORLANDO,rows=rows)


def page_result(text,year):
    lines = text.strip().splitlines()
    header = '\n'.join(lines[:10])
    if not re.search('practice',header,re.I) or re.search(r'newspapers\.com|combined|week.to.date|qualifying results|rookie orientation|time trials.{0,12}day',header,re.I):
        return
    date = re.search(r'\bMay\s*(\d{1,2})(?:th|st|nd|rd)?[,]?\s+'+str(year)+r'\b', header,re.I)
    if not date:
        return
    d = dt.date(int(year),5,int(date[1]))
    start = next((i for i,line in enumerate(lines[:18]) if re.search(r'\b(?:Driver|DRIVER)\b',line) and re.search('Time',line,re.I)),None)
    if start is None:
        return
    tablehead=lines[start]
    if 'QA Time' in tablehead:
        return
    rows=[]
    for line in lines[start+1:]:
        if not line.strip():
            continue
        m = MODERN.match(line)
        old = OLD.match(line)
        if m:
            pos,number,name,_,time,tail=m.groups()
            cols=tail.split()
            laps = cols[-1] if 'Total Laps' in tablehead and cols and cols[-1].isdigit() else ''
            if ' TL' in tablehead and cols and cols[0].isdigit():
                laps=cols[0]
            rows.append(row(pos,number,name,laps,time))
        elif old:
            pos,number,name,laps,time=old.groups()
            rows.append(row(pos,number,name,laps,time))
        elif re.match(r'^\s*\d+\s+\d+[A-Z]?\s+[A-Za-z]',line):
            # Do not publish a partial extract of a ranked table.
            return
        elif rows and not re.match(r'^\s*[-‐]+\s*$',line):
            break
    if len(rows)<2 or [int(r['position']) for r in rows] != list(range(1,len(rows)+1)):
        return
    match = re.search(r'Practice(?: Session)?\s+(\d+|Final)\b',header,re.I)
    label = ('Practice '+match[1]) if match else ('Morning practice' if 'Morning Practice' in header else 'Practice')
    return d.isoformat(),label,rows


def collect_year(year,url):
    pdf=CACHE/('ims-'+year+'.pdf')
    text=pdf.with_suffix('.txt')
    if not text.exists():
        pdf.write_bytes(get(url))
        subprocess.run(['pdftotext','-layout',str(pdf),str(text)],check=True)
    seen={}
    for i,page in enumerate(text.read_text('utf8',errors='replace').split('\f')):
        parsed=page_result(page,year)
        if parsed:
            day,label,rows=parsed
            key=(day,label)
            if key not in seen or len(rows)>len(seen[key]['rows']):
                seen[key]=dict(date=day,label=label,source=f'{url}#page={i+1}',rows=rows)
    return sorted(seen.values(),key=lambda s:(s['date'],s['label']))


def daily_summaries(year, url, full_dates):
    pdf = CACHE / f'ims-{year}-daily.pdf'
    text = pdf.with_suffix('.txt')
    if not text.exists():
        pdf.write_bytes(get(url))
        subprocess.run(['pdftotext','-layout',str(pdf),str(text)],check=True)
    sessions = []
    day = ''
    for page_no, page in enumerate(text.read_text('utf8',errors='replace').split('\f'),1):
        for line_no, line in enumerate(page.splitlines()):
            header = re.search(r'^\s*DAY\s+\d{1,2}\b.*?\bMAY\s+(\d{1,2})(?:st|nd|rd|th)?[,]?\s+'+year,line,re.I)
            if header:
                day = dt.date(int(year),5,int(header[1])).isoformat()
            if not day or day in full_dates or not re.fullmatch(r'\s*(?:TOP (?:10|TEN) DRIVERS OF THE DAY|FASTEST SPEEDS OF DAY)[:\s]*',line,re.I):
                continue
            rows = []
            for candidate in page.splitlines()[line_no+1:line_no+20]:
                m=re.match(r'^\s*(\d{1,2})[.)]?\s+(\d+[A-Z]?)\s+(.+?)\s{2,}(.+?)\s+(\d{3}\.\d{3})(?:\s*mph)?\s*$',candidate,re.I)
                if m:
                    pos,number,name,car,speed=m.groups()
                    r=row(pos,number,name,'','')
                    r['speedMph']=speed
                    rows.append(r)
                elif rows:
                    break
            if len(rows) not in (5,10) or [int(r['position']) for r in rows]!=list(range(1,len(rows)+1)):
                continue
            if not any(s['date']==day for s in sessions):
                sessions.append(dict(label='Daily practice speeds',scope='daily-leaders',date=day,source=f'{url}#page={page_no}',rows=rows))
    return sessions


def run():
    catalog=BeautifulSoup(get(INDEX),'html.parser')
    links={a.get_text(strip=True):a['href'] for a in catalog.select('a[href]') if a.get_text(strip=True).isdigit()
           and 1996<=int(a.get_text(strip=True))<=2009 and re.search(r'(?:speed|timing|scoring)reports',a['href'],re.I)}
    events=archive('indycar')
    daily={a.get_text(strip=True):a['href'] for a in catalog.select('a[href]') if a.get_text(strip=True).isdigit()
           and 1996<=int(a.get_text(strip=True))<=2009 and re.search(r'/'+a.get_text(strip=True)+r'\.pdf$',a['href'])}
    for y in sorted(links.keys() | daily.keys()):
        found=collect_year(y,links[y]) if y in links else []
        if y == '1997':
            # Verified against the scan, including the 644-lap printed total.
            source = Path(__file__).with_name('indianapolis-1997-05-22.txt')
            rows = [row(str(i), *line.split('|')) for i,line in enumerate(source.read_text().splitlines(),1)]
            assert len(rows)==32 and sum(int(r['laps']) for r in rows)==644
            found.append(dict(label='Daily practice',scope='daily',date='1997-05-22',source=links[y]+'#page=16',rows=rows))
        for sheet in json.loads(Path(__file__).with_name('indianapolis-timing-transcriptions.json').read_bytes()).get(y,[]):
            rows=[]
            for position,num,name,laps,lap,speed in sheet['entries']:
                assert abs(float(lap)*float(speed)-9000)<2
                r=row(position,num,name,laps,lap)
                r['speedMph']=speed
                rows.append(r)
            found.append(dict(label=sheet['label'],date=sheet['date'],source=links[y]+'#page='+str(sheet['page']),
                              scope='partial' if sheet['partial'] else 'session',rows=rows))
        if y in daily:
            found += daily_summaries(y,daily[y],{s['date'] for s in found})
            found.sort(key=lambda s:(s['date'],s['label']))
        matches=[k for k,e in events.items() if k.split(':')[1]==y and re.search(r'Indianap(?:o)?lis 500',e['name'],re.I)]
        if len(matches)!=1:
            raise ValueError((y,matches))
        data={matches[0]:found} if found else {}
        if y=='1996':
            key=next(k for k,e in events.items() if k.startswith('indycar:1996:') and 'Walt Disney' in e['name'])
            data[key]=[orlando(get(ORLANDO))]
        if data:
            update_archive(OUT/('indycar-'+y+'.json'), data)
        print(y,len(found),flush=True)


if __name__=='__main__':
    run()

