"""Season meetings for FE, IndyCar, and WEC.

Official public results are preferred. Wikidata CC0 is the fallback when the
official source is disabled or fails. See series_official.official_enabled.
"""
import json
import logging
import time
from urllib.parse import urlencode
from urllib.request import Request, urlopen

import race_wikipedia
from season_window import allowed as year_allowed
from season_rankings import archived_standings, fetch_fia_standings
from series_junior import CHAMPIONSHIPS as JUNIOR, fetch as fetch_junior
from series_official import build as build_official, official_enabled
from series_wikipedia import article_url, build_fe_meeting, fetch_wikitext, lookup, standings_from_wikitext, titles_for

LOG = logging.getLogger('gridwalk')

COMPETITIONS = {
    'fe': 'wd:Q319565',
    'indycar': 'wd:Q832052',
    'wec': 'wd:Q945048',
}
FIRST_YEAR = {'fe': 2014, 'indycar': 1996, 'wec': 2012}
GAP = '官方结果暂时不可用，当前只显示 Wikidata 里已填写的日期、赛道和冠军。'


def allowed(series, year, now=None):
    if series in JUNIOR:
        return year_allowed(series, year, now)
    return lookup(series, year, now) is not None


def _label(binding, name):
    value = binding.get(name) or {}
    text = value.get('value', '')
    return text if isinstance(text, str) else ''


def _id(binding):
    uri = _label(binding, 'race')
    if '/entity/Q' in uri:
        return uri.rsplit('/', 1)[-1]
    return ''


def _date(binding):
    raw = _label(binding, 'date')
    return raw[:10] if len(raw) >= 10 and raw[4] == '-' else ''


def _end_year(year):
    return int(str(year).split('-')[-1])


def normalize(payload, series, year, now=None):
    """Turn a Wikidata SPARQL JSON document into one season meeting."""
    if series not in COMPETITIONS or not allowed(series, year, now):
        raise ValueError('Unsupported season')
    bindings = (((payload or {}).get('results') or {}).get('bindings') or [])
    if not isinstance(bindings, list):
        raise ValueError('Invalid source')
    stamp = time.time() if now is None else now
    today = time.strftime('%Y-%m-%d', time.gmtime(stamp))
    grouped = {}
    order = []
    for binding in bindings:
        if not isinstance(binding, dict):
            continue
        identity = _id(binding) or _label(binding, 'raceLabel')
        if not identity:
            continue
        if identity not in grouped:
            grouped[identity] = {
                'id': f'{series}:{year}:{identity}',
                'name': _label(binding, 'raceLabel') or identity,
                'circuit': _label(binding, 'circuitLabel'),
                'date': _date(binding),
                'cancelled': _label(binding, 'cancelled') == 'true',
                'rows': {},
            }
            order.append(identity)
        event = grouped[identity]
        if not event['circuit']:
            event['circuit'] = _label(binding, 'circuitLabel')
        if not event['date']:
            event['date'] = _date(binding)
        winner = _label(binding, 'winnerLabel')
        if not winner:
            continue
        class_name = _label(binding, 'classLabel')
        row = event['rows'].setdefault(class_name, {'className': class_name, 'drivers': []})
        if winner not in row['drivers']:
            row['drivers'].append(winner)
    events = []
    for index, identity in enumerate(order, start=1):
        event = grouped[identity]
        status = 'cancelled' if event['cancelled'] else (
            'completed' if event['date'] and event['date'] < today else 'scheduled')
        classification = []
        for row in event['rows'].values():
            classification.append({
                'position': 1,
                'drivers': row['drivers'],
                'team': '',
                'className': row['className'],
                'number': '',
                'laps': None,
                'gap': '',
                'points': None,
                'grid': '',
                'result': 'winner',
            })
        events.append({
            'id': event['id'],
            'name': event['name'],
            'circuit': event['circuit'],
            'round': index,
            'date': event['date'],
            'status': status,
            'sessions': [{'id': 'race', 'label': '正赛', 'status': status}],
            'classification': classification,
        })
    return {
        'series': series,
        'season': _end_year(year),
        'label': str(year),
        'source': 'https://query.wikidata.org/sparql',
        'license': 'CC0',
        'attribution': 'data: Wikidata (CC0)',
        'coverage': 'dates-and-recorded-winners',
        'gap': GAP,
        'events': events,
        'standings': [],
    }


def query(series, year):
    competition = COMPETITIONS[series]
    text = str(year)
    if series == 'fe':
        season = lookup('fe', year)
        if season is None:
            raise ValueError('Unsupported Formula E season')
        scope = f'?article schema:isPartOf <https://en.wikipedia.org/> ; schema:name "{season["title"]}"@en ; schema:about ?season .'
    elif '-' in text:
        start, end = text.split('-', 1)
        scope = f'FILTER(YEAR(?date) = {int(start)} || YEAR(?date) = {int(end)})'
    else:
        scope = f'FILTER(YEAR(?date) = {int(text)})'
    return f'''
SELECT ?race ?raceLabel ?date ?winnerLabel ?circuitLabel ?classLabel WHERE {{
  ?season wdt:P3450 {competition} .
  ?race wdt:P361 ?season ; wdt:P585 ?date .
  {scope}
  OPTIONAL {{ ?race wdt:P1346 ?winner }}
  OPTIONAL {{
    ?race p:P1346 ?statement .
    ?statement ps:P1346 ?classWinner .
    OPTIONAL {{ ?statement pq:P642 ?class }}
  }}
  OPTIONAL {{ ?race wdt:P276 ?circuit }}
  SERVICE wikibase:label {{ bd:serviceParam wikibase:language "en". }}
}} LIMIT 80
'''.strip()


def fetch(series, year, now=None, opener=None):
    if not allowed(series, year, now):
        raise ValueError('Unsupported season')
    fe_season = lookup('fe', year, now) if series == 'fe' else None
    if fe_season:
        year = fe_season['label']
    if series in JUNIOR:
        try:
            official = fetch_junior(series, year)
        except (ValueError, OSError):
            official = None
        if int(year) <= time.gmtime(time.time() if now is None else now).tm_year:
            try:
                wiki = race_wikipedia.fetch(series, year)
                official = race_wikipedia.merge(official, wiki) if official else wiki
            except (ValueError, OSError) as error:
                LOG.warning('Wikipedia %s %s unavailable: %s', series, year, error)
        if official is None:
            raise ValueError('No published junior race classifications found')
        return json.dumps(official, ensure_ascii=False).encode('utf-8')
    meeting = None
    if official_enabled(series):
        try:
            meeting = build_official(series, year, opener=opener)
        except Exception as error:
            LOG.warning('Official %s %s failed, using Wikidata: %s', series, year, error)
    if series == 'fe' and (meeting is None or not any(event.get('classification') or event.get('qualifyingClassification') for event in meeting.get('events') or [])):
        try:
            wiki = build_fe_meeting(year, opener)
            if wiki['events'] or meeting is None and wiki['standings']:
                meeting = wiki
        except Exception as error:
            LOG.warning('Wikipedia Formula E %s failed: %s', year, error)
            if meeting is not None and not meeting.get('events'):
                meeting = None
    if meeting is None:
        url = 'https://query.wikidata.org/sparql?' + urlencode({'query': query(series, year)})
        request = Request(url, headers={
            'Accept': 'application/sparql-results+json',
            'User-Agent': 'GridWalk/0.1 (https://github.com/LLL-yw/HarF1; CC0 race facts)',
        })
        open_url = opener or urlopen
        with open_url(request, timeout=8) as response:
            payload = json.loads(response.read(1_000_000).decode('utf-8'))
        meeting = normalize(payload, series, year, now)
    if (series == 'indycar' and int(year) < time.gmtime(time.time() if now is None else now).tm_year
            and any(not event['classification'] and not any(
                        marker in event['name'].lower() for marker in ('test', 'million challenge'))
                    for event in meeting['events'])):
        try:
            wiki = race_wikipedia.fetch(series, year)
            meeting = race_wikipedia.merge(meeting, wiki)
        except (ValueError, OSError) as error:
            LOG.info('IndyCar Wikipedia %s unavailable: %s', year, error)
    if series in ('fe', 'wec') and official_enabled(series) and not meeting.get('standings'):
        meeting['standings'] = archived_standings(series, year)
        live_wec = series == 'wec' and str(year) == str(time.gmtime(time.time() if now is None else now).tm_year)
        if not meeting['standings'] or live_wec:
            try:
                tables = (fetch_fia_standings(series, year, opener, events=meeting['events']) if series == 'wec'
                          else fetch_fia_standings(series, year, opener))
                if tables:
                    refreshed = {(t['table'], t['className']) for t in tables}
                    meeting['standings'] = tables + [t for t in meeting['standings']
                                                     if (t['table'], t['className']) not in refreshed]
            except (OSError, ValueError) as error:
                LOG.info('FIA standings for %s %s unavailable: %s', series, year, error)
    if not meeting.get('standings'):
        _attach_wikipedia(meeting, series, year, opener)
    if fe_season:
        manufacturer_table = meeting.pop('feManufacturerStandings', None)
        if manufacturer_table:
            meeting['standings'] = [table for table in meeting['standings'] if table['table'] != 'manufacturers']
            meeting['standings'].append(manufacturer_table)
        meeting['seasonNumber'] = fe_season['number']
    return json.dumps(meeting, ensure_ascii=False).encode('utf-8')


def _attach_wikipedia(meeting, series, year, opener):
    if series != 'wec' and meeting.get('standings'):
        return
    for title in titles_for(series, year):
        try:
            wikitext, resolved = fetch_wikitext(title, opener)
        except Exception as error:
            LOG.info('Wikipedia %s unavailable: %s', title, error)
            continue
        tables = standings_from_wikitext(wikitext)
        if series == 'fe' and resolved != title:
            continue
        if not tables:
            continue
        meeting['standings'] = tables
        meeting['article'] = article_url(resolved)
        credit = 'data: Wikipedia (CC BY-SA)'
        current = meeting.get('attribution') or ''
        meeting['attribution'] = credit if not current or current.startswith('data: Wikidata') else current + '; ' + credit
        if series == 'wec':
            if meeting['source'].startswith('https://files.alkamelcloud.com/'):
                meeting['gap'] = '分站成绩来自 Al Kamel 最新公布的正赛分类。积分榜来自英文维基赛季条目，文字授权为 CC BY-SA 4.0。'
        return
