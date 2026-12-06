"""Manufacturer classification evidence from FIA's race matrix and Al Kamel's final Hyperpole."""
from datetime import date
from decimal import Decimal, InvalidOperation
from http.client import HTTPException
import logging
import re
import subprocess
import time
from urllib.parse import quote

from bs4 import BeautifulSoup
from wec_place_evidence import manifest_urls

# FIA column headers are country codes. Confirm both encoded WEC round and track;
# the two Italian events in 2026 have distinct round numbers.
COUNTRIES = {'IMOLA':'ITA', 'SPA FRANCORCHAMPS':'BEL', 'LE MANS':'FRA', 'SAO PAULO':'BRA',
             'CIRCUIT OF THE AMERICAS':'USA', 'FUJI SPEEDWAY':'JPN', 'BARCELONA-CATALUNYA':'ESP',
             'AUTODROMO NAZIONALE DI MONZA':'ITA', 'LUSAIL INTERNATIONAL CIRCUIT':'QAT',
             'LOSAIL':'QAT', 'BAHRAIN INTERNATIONAL CIRCUIT':'BRN'}
_cache = {}


def attach_matrix(html, year, events, standings):
    if not re.fullmatch(r'\d{4}', str(year)) or int(year) < 2022:
        return
    ranking = next((t for t in standings if t['table'] == 'manufacturers' and t['className'] == 'HYPERCAR'), None)
    if not ranking:
        return
    table = next((t for t in BeautifulSoup(html, 'html.parser').select('table') if t.select_one('th.table-head') and
                  re.fullmatch(str(year) + r' FIA Hypercar World Endurance Manufacturers[’\'] Championship',
                               t.select_one('th.table-head').get_text(' ', strip=True), re.I)), None)
    if table is None:
        return
    headers = [h.get_text(strip=True) for h in table.select('th.country-code')]
    current = {r['name']: Decimal(str(r['points'])) for r in ranking['rows']}
    matrix = {}
    for row in table.select('tr.competitor'):
        title = row.select_one('td .name')
        if not title:
            return
        maker = title.get_text(strip=True)
        cells = row.select('td.pts')
        if len(cells) != len(headers) or maker not in current or maker in matrix:
            return
        values = []
        for cell in cells:
            base = cell.select_one('.pt_base')
            raw = base.get_text(strip=True) if base else cell.get_text(strip=True)
            try:
                points = Decimal(raw.replace(',', '.')) if raw else None
            except InvalidOperation:
                return
            if points is not None and not points.is_finite():
                return
            values.append(points)
        if sum(x for x in values if x is not None) != current[maker]:
            return
        matrix[maker] = values
    if current.keys() != matrix.keys() or not matrix:
        return
    matched = {}
    for event in events:
        match = re.fullmatch(r'wec:' + str(year) + r':(\d{2})_(.+)', event['id'])
        if not match or event['status'] != 'completed':
            continue
        index = int(match[1]) - 1
        if index < 0 or index >= len(headers) or index + 1 != event['round'] or index in matched:
            return
        if COUNTRIES.get(match[2]) != headers[index]:
            continue
        matched[index] = event
    last = -1
    for i in range(len(headers)):
        if not any(row[i] for row in matrix.values()) and (i not in matched or matched[i].get('wecPointsFactor') != 0):
            continue  # Empty or prefilled zero columns do not prove that a race was scored.
        if i != last + 1 or i not in matched:
            return
        last = i
    for i, event in matched.items():
        event['manufacturerPoints'] = [
            {'name': maker, 'group': 'HYPERCAR', 'points': float(row[i])}
            for maker, row in matrix.items() if i <= last and row[i] is not None
        ]
        event['manufacturerPointsSource'] = f'https://www.fia.com/events/world-endurance-championship/season-{year}/standings'
    if last >= 0 and all(row[i] is not None for row in matrix.values() for i in range(last + 1)):
        ranking['throughEventId'] = matched[last]['id']


def pole_order(text):
    if not re.search(r'^\s*Hyperpole(?: 2)? HYPERCAR\s*$', text[:550], re.M | re.I) or not re.search(
            r'^\s*Final Classification\s*$', text[:550], re.M | re.I):
        return []
    ranked = re.findall(r'^\s*(\d{1,2})\s+(\d{1,3})\s+[^\n]*?\bHYPERCAR\s+[^\n]*?\d:\d{2}\.\d{3}\b', text, re.M)
    if not ranked or [int(pos) for pos, _ in ranked] != list(range(1, len(ranked) + 1)):
        return []
    numbers = [number for _,number in ranked]
    return numbers if len(set(numbers)) == len(numbers) else []


def attach_recent_pole(events, manifest, year, read, now=None):
    if str(year) not in ('2025', '2026') or not events:
        return
    e = max(events, key=lambda r: r['date'])
    try:
        if not e['classification'] or not 0 <= ((now or date.today()) - date.fromisoformat(e['date'])).days <= 7:
            return
        venue = '/' + e['id'].split(':')[-1] + '/'
        session = r'Hyperpole(?: 2)? HYPERCAR'
        path_re = re.compile(r'/\d+_FIA WEC/\d{12}_(' + session + r')/03_Classification_\1(?:[ _]Final)?\.PDF$', re.I)
        paths = sorted({p for p in manifest_urls(manifest) if venue in p and path_re.search(p)},
                       key=lambda p: (not re.search(r'[ _]Final\.PDF$', p, re.I), p))
        if not paths:
            return
        url = 'https://files.alkamelcloud.com/' + quote(paths[0],safe='/%')
        cached = _cache.get(url)
        if cached and time.monotonic() - cached[0] < 240:
            order = cached[1]
        else:
            data = read(url,'application/pdf')
            if not data.startswith(b'%PDF') or len(data) > 4000000:
                return
            text = subprocess.run(['pdftotext','-f','1','-l','1','-layout','-','-'],input=data,capture_output=True,
                                  check=True,timeout=4).stdout.decode()
            order = pole_order(text)
            _cache.clear()
            _cache[url] = (time.monotonic(),order)
        if order:
            e.update(wecHyperpoleOrder=order, wecHyperpoleSource=url)
    except (ValueError, OSError, KeyError, HTTPException, subprocess.SubprocessError) as err:
        logging.info('WEC manufacturer pole evidence pending for %s: %s',e['id'],err)

