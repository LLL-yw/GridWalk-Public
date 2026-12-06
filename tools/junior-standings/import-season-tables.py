"""Import classified driver and team totals from saved historical championship articles."""
import argparse
import json
import re
from pathlib import Path
from bs4 import BeautifulSoup

ROOT = Path(__file__).resolve().parents[2]


def rows(table, series, year, kind):
    result = []
    for tr in table.find_all('tr'):
        cells = tr.find_all(['td', 'th'], recursive=False)
        if len(cells) < 4 or cells[0].name != 'th':
            continue
        for note in tr.select('sup.reference'):
            note.decompose()
        rank = cells[0].get_text(strip=True)
        if not rank.isdecimal():
            continue
        name = cells[1].get_text(' ', strip=True)
        points = cells[-1].get_text(strip=True)
        if not re.fullmatch(r'\d+(\.\d+)?', points):
            raise ValueError((year, name, points))
        result.append(dict(id=f'{series}-{year}-{kind}-{rank}', name=name, position=int(rank),
                           points=float(points), color='#84909F', code=''))
    assert result and [r['position'] for r in result] == list(range(1, len(result) + 1))
    assert all(a['points'] >= b['points'] for a, b in zip(result, result[1:]))
    return result


if __name__ == '__main__':
    args = argparse.ArgumentParser()
    args.add_argument('articles', type=Path)
    args.add_argument('--verified', required=True)
    options = args.parse_args()
    calendars = json.loads((ROOT / 'entry/src/main/resources/rawfile/historical-weekends.json').read_text('utf8'))
    snapshots = []
    for key, calendar in calendars.items():
        series, year = key.split('-')
        html = (options.articles / (key + '-wiki.html')).read_bytes()
        soup = BeautifulSoup(html, 'html.parser')
        article = soup.select_one('link[rel=canonical]')['href'].split('/')[-1]
        assert article.startswith(year + '_') and 'Formula_' + series[-1] in article
        url = 'https://en.wikipedia.org/wiki/' + article
        snapshot = dict(series=series.upper(), season=int(year), round=len(calendar['rounds']),
                        fetchedAt=options.verified, verifiedAt=options.verified,
                        sourceType='championship-season-table', sourceUrl=url, teamSourceUrl=url)
        for table in soup.select('table.wikitable'):
            headings = table.find('tr').get_text(' ', strip=True).split()
            if 'Points' in headings and headings[1:2] in (['Driver'], ['Team']):
                kind = 'drivers' if headings[1] == 'Driver' else 'teams'
                snapshot[kind] = rows(table, series, year, kind)
        if key == 'f2-2017':
            # The season article omits four ART team points. The FIA final classification
            # records 226, also the sum of all race awards across its two cars.
            art = next(row for row in snapshot['teams'] if row['name'] == 'ART Grand Prix')
            art['points'] = 226.0
            snapshot['teamSourceUrl'] = 'https://www.fia.com/sites/default/files/2017_20_uae_f2_r2_timing_teamschampionship_v01.pdf'
        assert len(snapshot['drivers']) >= 20 and len(snapshot['teams']) >= 9
        snapshots.append(snapshot)
    output = Path(__file__).with_name('historical-season-tables.json')
    output.write_text(json.dumps(snapshots, ensure_ascii=False, separators=(',', ':'))+'\n', encoding='utf8')
