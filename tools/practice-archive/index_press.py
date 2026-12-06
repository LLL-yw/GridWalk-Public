"""Cache public IRL news-archive indexes for the period before the official JSON practice feed."""
import concurrent.futures
import datetime
import re

import requests
from bs4 import BeautifulSoup
from collect import CACHE, archive, write

DIRECTORY = CACHE/'irl-news'
ORIGIN = 'https://au.motorsport.com'


def fetch(url,path):
    if path.exists():
        return True
    for attempt in range(2):
        try:
            response=requests.get(url,timeout=(7,20))
            if response.status_code in (403,404):
                return False
            response.raise_for_status()
            path.write_bytes(response.content)
            return True
        except requests.RequestException:
            if attempt:
                return False


def month(pair):
    year,number=pair
    path=DIRECTORY/f'{year}-{number:02}.html'
    if not fetch(f'{ORIGIN}/indycar/news/archive/{year}/{number:02}/',path):
        return []
    soup=BeautifulSoup(path.read_bytes(),'html.parser')
    reports=[]
    for a in soup.select('.ms-items-widget a[href][title]'):
        title=a['title']
        if re.search(r'practice|warm.?up',title,re.I) and not re.search(
                r'CHAMP.?CAR|CART|IPS:|Lights|\btests?\b|report|quotes|notes|daily|leading|paces|tops|fastest|summary|combined',title,re.I):
            reports.append([year,number,title,ORIGIN+a['href']])
    return reports


def run():
    DIRECTORY.mkdir(exist_ok=True)
    months=set()
    for event in archive('indycar').values():
        if event['date'] and int(event['date'][:4])<2010:
            day=datetime.date.fromisoformat(event['date'])
            months.add((day.year,day.month))
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        index=[r for batch in pool.map(month,sorted(months)) for r in batch]
        write(DIRECTORY/'index.json',index)
        urls=sorted({r[3] for r in index})
        results=list(pool.map(lambda url:fetch(url,DIRECTORY/(url.split('/')[-2]+'.html')),urls))
    print(sum(results),'of',len(urls),'reports readable')


if __name__=='__main__':
    run()
