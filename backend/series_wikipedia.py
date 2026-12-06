"""Championship tables from English Wikipedia season articles.

Article text is CC BY-SA 4.0. Callers must keep the attribution and the article link.
"""
from season_window import last_year

import json
import re
import time
from urllib.parse import quote
from urllib.request import Request, urlopen

USER_AGENT = 'GridWalk/0.1 (https://github.com/LLL-yw/HarF1; free app; wikipedia standings)'
API = 'https://en.wikipedia.org/w/api.php'


def seasons(series, now=None):
    """Picker entries. A span is one season; a calendar year is one season."""
    last = last_year(now)
    if series == 'wec':
        items = [_item(str(year), f'{year} FIA World Endurance Championship') for year in range(2012, 2018)]
        items.append(_item('2018-2019', '2018–19 FIA World Endurance Championship'))
        items.append(_item('2019-2020', '2019–20 FIA World Endurance Championship'))
        items.extend(_item(str(year), f'{year} FIA World Endurance Championship') for year in range(2021, last + 1))
        return items
    if series == 'fe':
        items = []
        for end in range(2015, last + 1):
            start = end - 1
            kind = 'World Championship' if end >= 2021 else 'Championship'
            number = end - 2014
            items.append({'key': f'season-{number}', 'number': number, 'label': f'{start}-{end}',
                          'title': f'{start}–{str(end)[-2:]} Formula E {kind}'})
        return items
    if series == 'indycar':
        return [_item(str(year), f'{year} IndyCar Series') for year in range(1996, last + 1)]
    return []


def lookup(series, key, now=None):
    for item in seasons(series, now):
        if str(key) in (item['key'], item['label']):
            return item
    return None


def titles_for(series, year):
    item = lookup(series, year)
    if item:
        return [item['title']]
    if series == 'fe':
        return []
    # A bare year inside a span still finds that article, so 2018 and 2020 are not separate seasons.
    text = str(year)
    if text.isdigit():
        for item in seasons(series):
            if '-' in item['label'] and text in item['label'].split('-'):
                return [item['title']]
    return []


def _item(key, title):
    return {'key': key, 'label': key, 'title': title}


def article_url(title):
    return 'https://en.wikipedia.org/wiki/' + quote(title.replace(' ', '_'), safe='_–')


_last_fetch = 0.0


def fetch_wikitext(title, opener=None):
    global _last_fetch
    if opener is None:
        wait = 0.4 - (time.monotonic() - _last_fetch)
        if wait > 0:
            time.sleep(wait)
        _last_fetch = time.monotonic()
    url = API + f'?action=parse&page={quote(title)}&prop=wikitext&format=json&redirects=1'
    request = Request(url, headers={'User-Agent': USER_AGENT, 'Accept': 'application/json'})
    open_url = opener or urlopen
    with open_url(request, timeout=12) as response:
        payload = json.loads(response.read(2_000_000).decode('utf-8'))
    if 'error' in payload:
        raise ValueError(payload['error'].get('code') or 'wikipedia')
    return payload['parse']['wikitext']['*'], payload['parse']['title']


def standings_from_wikitext(wikitext):
    headings = list(re.finditer(r'^(={2,6})\s*(.+?)\s*\1\s*$', wikitext, re.M))
    tables = []
    for index, heading in enumerate(headings):
        title = _plain(heading.group(2))
        if not _wanted(title):
            continue
        end = headings[index + 1].start() if index + 1 < len(headings) else len(wikitext)
        rows = _rows(wikitext[heading.end():end])
        if not rows:
            continue
        tables.append({'table': _table_kind(title), 'className': _class_name(title), 'rows': rows})
    return tables


def _wanted(title):
    text = title.lower()
    if not any(word in text for word in ('championship', 'trophy')):
        return False
    return any(word in text for word in ('driver', 'manufacturer', 'team', 'gt', 'lmp', 'hypercar', 'lmgt'))


def _table_kind(title):
    text = title.lower()
    if 'driver' in text:
        return 'drivers'
    if 'manufacturer' in text:
        return 'manufacturers'
    if 'team' in text:
        return 'teams'
    if 'hypercar world endurance championship' in text or 'lmp1 championship' in text:
        return 'manufacturers'
    return 'drivers'


def _class_name(title):
    text = title.lower()
    for label, needle in (
        ('Hypercar', 'hypercar'), ('LMGT3', 'lmgt3'), ('LMGT3', 'gt3'),
        ('LMP1', 'lmp1'), ('LMP2 Pro/Am', 'lmp2 pro/am'), ('LMP2', 'lmp2'),
        ('LMGTE Pro', 'gte pro'), ('LMGTE Pro', 'lmgte pro'),
        ('LMGTE Am', 'gte am'), ('LMGTE Am', 'lmgte am'),
        ('GTE', 'gte'), ('GTE', 'gt world'),
    ):
        if needle in text:
            return label
    if re.search(r'\blmp\b', text):
        return 'LMP'
    return ''


def _rows(section):
    rows = []
    for chunk in re.split(r'\n\|-', section):
        position = _first_number(chunk)
        if position is None:
            continue
        links = [_plain(name) for name in re.findall(r'\[\[(?:[^\[\]|]*\|)?([^\[\]]+)\]\]', chunk)]
        links = [name for name in links if name and 'flag' not in name.lower()]
        if not links:
            continue
        points = _last_number(chunk)
        rows.append({
            'position': position,
            'name': links[0],
            'team': links[1] if len(links) > 1 else '',
            'points': points if points is not None else 0,
            'detail': '',
        })
    return rows


def _plain(value):
    text = re.sub(r"'{2,}", '', value)
    return re.sub(r'\s+', ' ', text).strip()


def _numbers(chunk):
    return [int(item) for item in re.findall(r'!\s*(\d+)\b', chunk)]


def _first_number(chunk):
    found = _numbers(chunk)
    return found[0] if found else None


def _last_number(chunk):
    found = _numbers(chunk)
    if len(found) >= 2:
        return found[-1]
    return None


def eprix_titles(wikitext):
    found = []
    for match in re.finditer(r'\[\[([^\[\]|#]+)(?:\|[^\[\]]*)?\]\]', wikitext):
        title = match.group(1).strip()
        if 'eprix' not in title.lower() or title in found:
            continue
        found.append(title)
    return found


def parse_fe_race(wikitext):
    match = re.search(r'=== Race ===\s*(.*?)(?:\n=== |\n== |\Z)', wikitext, re.S)
    body = match.group(1) if match else ''
    rows = []
    for chunk in re.split(r'\n\|-', body):
        position = re.search(r'!\s*(?:scope="row"\s*\|)?\s*(\d+)', chunk)
        if position is None:
            continue
        cells = re.split(r'\n\|', chunk)
        if len(cells) < 6:
            continue
        driver = _cell(cells[2]) if len(cells) > 2 else ''
        if not driver:
            continue
        points_text = _cell(cells[7]) if len(cells) > 7 else ''
        points = re.fullmatch(r'(\d+)(?:\.(\d+))?', points_text.strip())
        rows.append({
            'position': int(position.group(1)),
            'number': _cell(cells[1]),
            'drivers': [driver],
            'team': _cell(cells[3]) if len(cells) > 3 else '',
            'className': '',
            'laps': _int_cell(cells[4]) if len(cells) > 4 else None,
            'gap': _cell(cells[5]) if len(cells) > 5 else '',
            'grid': _cell(cells[6]) if len(cells) > 6 else '',
            'points': (float(points[0]) if points[2] else int(points[1])) if points else None,
            'result': _cell(cells[5]) if len(cells) > 5 else 'finished',
        })
    return rows


def build_fe_meeting(key, opener=None):
    item = lookup('fe', key)
    if item is None:
        raise ValueError('Formula E season missing')
    season_text, title = fetch_wikitext(item['title'], opener)
    if title != item['title']:
        raise ValueError('Unexpected Formula E season article')
    key = item['label']  # Existing race IDs also identify the verified grid and points archives.
    # A season article can mention earlier ePrix in prose and calendar-change notes.
    calendar = re.search(r'^==\s*(?:race |season )?calendar\s*==\s*$([\s\S]*?)(?=^==[^=]|\Z)',
                         season_text, re.I | re.M)
    table = re.search(r'^\{\|[^\n]*wikitable.*?^\|\}', calendar[1], re.S | re.M) if calendar else None
    events = []
    calendar_text = re.sub(r'<ref\b[^>]*?/>|<ref\b[^>]*>.*?</ref>|<!--.*?-->', '', table[0], flags=re.S | re.I) if table else ''
    titles = [name for name in eprix_titles(calendar_text) if name.split(' ', 1)[0] in key.split('-')]
    for index, race_title in enumerate(titles[:80], start=1):
        scheduled = None
        try:
            race_text, resolved = fetch_wikitext(race_title, opener)
            rows = parse_fe_race(race_text) if resolved == race_title else []
            if rows:
                scheduled = re.search(r'^\|\s*scheduled_laps\s*=\s*(\d{1,3})\s*$', race_text, re.I | re.M)
            name = resolved
        except Exception:
            rows = []
            name = race_title
        events.append({
            'id': f'fe:{key}:{index}',
            'name': name,
            'circuit': name,
            'round': index,
            **({'scheduledLaps': int(scheduled[1])} if scheduled else {}),
            'date': '',
            'status': 'completed' if rows else 'scheduled',
            'sessions': [{'id': 'race', 'label': '正赛', 'status': 'completed' if rows else 'scheduled'}],
            'classification': rows,
        })
    return {
        'series': 'fe',
        'season': int(str(key).split('-')[-1]),
        'label': item['label'],
        'source': article_url(title),
        'license': 'CC BY-SA 4.0',
        'attribution': 'data: Wikipedia (CC BY-SA)',
        'article': article_url(title),
        'coverage': 'wikipedia-race-classification-and-standings',
        'gap': 'Pulselive 主机名目前无法解析。分站名次和积分榜来自英文维基，文字授权为 CC BY-SA 4.0。',
        'events': events,
        'standings': standings_from_wikitext(season_text),
    }


def _cell(value):
    value = re.sub(
        r'^(?:(?:align|style|rowspan|colspan|data-sort-value)\s*=\s*(?:"[^"]*"|\'[^\']*\'|[^\s|]+)\s*\|\s*)+',
        '', value.strip(), flags=re.I)
    text = re.sub(r'\[\[(?:[^\[\]|]*\|)?([^\[\]]+)\]\]', r'\1', value)
    text = re.sub(r'\{\{[^}]*\}\}', ' ', text)
    text = re.sub(r'<[^>]+>', ' ', text)
    text = re.sub(r"'+", '', text)
    text = re.sub(r'\{\{Ref\|[^}]*\}\}', '', text)
    return re.sub(r'\s+', ' ', text).strip(' |')


def _int_cell(value):
    match = re.search(r'\d+', _cell(value).replace(',', ''))
    return int(match.group(0)) if match else None
