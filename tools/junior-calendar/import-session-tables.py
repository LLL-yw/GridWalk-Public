"""Import timed classifications linked by the season calendar, keeping split groups separate."""
import argparse
import json
import re
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo
from bs4 import BeautifulSoup

RAW = Path(__file__).resolve().parents[2] / 'entry/src/main/resources/rawfile'


def parse(link, file, weekend):
    soup = BeautifulSoup(file.read_bytes(), 'html.parser')
    tables = soup.select('table')
    details = {}
    for table in tables[1:]:
        for tr in table.select('tr'):
            cells = tr.find_all(['th','td'], recursive=False)
            if len(cells) == 2:
                details[cells[0].get_text(strip=True).rstrip(':')] = cells[1].get_text(' ', strip=True)
    year = weekend['id'].split(':')[1]
    assert details['Saison'] == year and details['Rennserie'] == 'Formel ' + weekend['id'][1]
    day = datetime.strptime(details['Datum'], '%d.%m.%Y').date()
    assert date.fromisoformat(weekend['startDate']) - timedelta(days=3) <= day <= date.fromisoformat(weekend['endDate'])
    local = datetime.fromisoformat(str(day) + 'T' + details['Ortszeit'].split()[0])
    start = local.replace(tzinfo=ZoneInfo(weekend['timeZone'])).astimezone(timezone.utc)
    headers = [c.get_text(strip=True) for c in tables[0].select('tr')[0].find_all('th')]
    rows = []
    for tr in tables[0].select('tr')[1:]:
        cells = [c.get_text(' ', strip=True) for c in tr.find_all('td', recursive=False)]
        if len(cells) != len(headers):
            continue
        row = dict(zip(headers, cells))
        if not row.get('Fahrer'):
            continue
        laps = re.match(r'\d+', row.get('Runden',''))
        rank = row['Pos'].rstrip('.')
        rows.append(dict(position=int(rank) if rank.isdecimal() else 0, drivers=[row['Fahrer']],
                         number=row['Nr'], team=row['Team'], className='', laps=int(laps[0]) if laps else None,
                         time=row['Zeit'], gap=row['Rückstand'], grid='', result='' if rank.isdecimal() else rank, points=0))
    assert len(rows) >= 5 and any(r['position'] == 1 for r in rows)
    group = {'Qualifying':'', '1. Qualifying':' 1', '2. Qualifying':' 2'}[link['label']]
    return dict(id='qualifying'+group.replace(' ','-'), label='排位赛'+group, startAtUtc=start.isoformat().replace('+00:00','Z'),
                localDate=str(day), classification=rows, sourceUrl=link['url'], circuit=details.get('Strecke',''))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('cache', type=Path)
    cache = parser.parse_args().cache
    seasons = json.loads((RAW / 'historical-weekends.json').read_text('utf8'))
    weekends = {r['id']:r for season in seasons.values() for r in season['rounds']}
    result = {key:{} for key in seasons}
    for link in json.loads((cache / 'manifest.json').read_text('utf8')):
        file = cache / link['url'].split('/')[-1]
        if not file.exists():
            continue
        key = link['round']
        record = parse(link, file, weekends[key])
        result['-'.join(key.split(':')[:2])].setdefault(key,[]).append(record)
    folder = RAW / 'historical-session-tables'
    folder.mkdir(exist_ok=True)
    for season, records in result.items():
        (folder / (season+'.json')).write_text(json.dumps(records,ensure_ascii=False,separators=(',',':'))+'\n',encoding='utf8')
