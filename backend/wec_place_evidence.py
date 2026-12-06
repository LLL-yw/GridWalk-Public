"""Eligibility for provisional driver points, independently of championship tables."""
import csv
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from http.client import HTTPException
import io
import logging
import re
import subprocess
import time
from urllib.parse import quote

from wec_race_points import driver_key

_recent = {}


def manifest_urls(node):
    if isinstance(node, list):
        for child in node:
            yield from manifest_urls(child)
    elif isinstance(node, dict):
        if isinstance(node.get('url'), str):
            yield node['url']
        for child in node.values():
            if isinstance(child, (dict, list)):
                yield from manifest_urls(child)


def season_grid(html, year):
    from bs4 import BeautifulSoup
    entries = set()
    for card in BeautifulSoup(html, 'html.parser').select('.card-team'):
        link = card.find('a', href=re.compile(rf'^/en/car/{year}/\d+$'))
        group = next((s.upper() for s in card.stripped_strings if s.upper() in ('HYPERCAR', 'LMGT3')), None)
        if not link or not group:
            return set()
        key = (group, link['href'].rsplit('/', 1)[1])
        if key in entries:
            return set()
        entries.add(key)
    return entries if {group for group, _ in entries} == {'HYPERCAR', 'LMGT3'} else set()


def seconds(clock):
    if not re.fullmatch(r"(?:\d{1,2}:)?\d{1,2}[:']\d{2}(?:\.\d+)?", clock):
        return 0
    total = 0.
    for part in clock.replace("'", ':').split(':'):
        total = total * 60 + float(part)
    return total


def race_hours(header):
    # Only the heading on page one; ignore earlier classifications embedded in the report.
    title = header.lower().split('best lap', 1)[0][:700]
    if not re.search(r'^\s*(?:(?:final|provisional)\s+)?classification\s*$', title, re.M):
        return None
    if re.search(r'24\s*(?:heures|hours?)\s+(?:du|of)\s+le?\s?mans|24\s*(?:heures|hours?)\s+du\s+mans', title):
        return 24
    length = re.search(r'\b(6|8|10)\s*(?:hours?|heures)\b', title)
    if length:
        return int(length[1])
    if re.search(r'\b1812\s*km\b', title):
        return 10
    if 'lone star le mans' in title:
        return 6
    return None


def lap_evidence(text):
    counts, quickest, seen, finishers = {}, {}, set(), set()
    reader = csv.DictReader(io.StringIO(text.lstrip('\ufeff')), delimiter=';')
    reader.fieldnames = [name.strip() for name in reader.fieldnames or []]
    for r in reader:
        number, lap = r['NUMBER'].strip(), r['LAP_NUMBER'].strip()
        if not lap.isdigit() or (number, lap) in seen:
            continue
        seen.add((number, lap))
        if r['FLAG_AT_FL'].strip() == 'FF':
            finishers.add(number)
        if (r['FLAG_AT_FL'].strip() != 'GF' or r['CROSSING_FINISH_LINE_IN_PIT'].strip() or
                r['PIT_TIME'].strip() or int(lap) <= 1):
            continue
        duration = seconds(r['LAP_TIME'].strip())
        # Credit each clean lap at the car's quickest clean lap, so waiting
        # time on a slower lap cannot raise a driver's eligibility.
        key = number, driver_key(r['DRIVER_NAME'])
        if 30 <= duration <= 300:
            counts[key] = counts.get(key, 0) + 1
            quickest[number] = min(duration, quickest.get(number, duration))
    times = {key: n * quickest[key[0]] for key, n in counts.items()}
    return times, finishers


def classify_evidence(event, year, header, grid, laps):
    hours = race_hours(header)
    if not hours or not grid or not event['classification'] or (hours == 24 and year > 2026):
        return
    leader = event['classification'][0]
    elapsed = seconds(leader.get('gap', ''))
    times, finishers = laps
    if leader['position'] != 1 or leader['result'].lower() != 'classified':
        return
    # The classification can quote the race director/stewards' award even
    # when a suspension ended the race before the chequered flag. A clock
    # alone does not establish the number of laps outside FCY and Safety Car.
    notice = ' '.join(header.lower().split())
    if re.search(r'\bhalf (?:championship )?points (?:are |will be |were )?awarded (?:for|in) (?:this|the) race\b', notice):
        factor = .5
    elif re.search(r'\bno (?:championship )?points (?:are |will be |were )?awarded (?:for|in) (?:this|the) race\b', notice):
        factor = 0
    elif leader['number'] in finishers and elapsed > hours * 3600 * .75:
        factor = 1
    else:
        return
    event.update(wecRaceHours=hours, wecPointsFactor=factor)
    for row in event['classification']:
        key = row['className'].upper(), row['number']
        if key[0] not in ('HYPERCAR', 'LMGT3'):
            continue
        row['wecSeasonEntry'] = key in grid
        if row['wecSeasonEntry']:
            threshold = 3600 if hours == 24 else 2700
            row['wecEligibleDrivers'] = [name for name in row['drivers'] if
                                         times.get((row['number'], driver_key(name)), 0) >= threshold]


def enrich_latest(events, paths, manifest, year, read, now=None):
    # Fetch at most one event per season refresh. The normal season HTTP/cache
    # TTL controls polling. Old archives and off-season requests cost no extra I/O.
    if not events or str(year) not in ('2025', '2026', '2027'):
        return
    latest = max(events, key=lambda e: e['date'])
    try:
        age = ((now or date.today()) - date.fromisoformat(latest['date'])).days
        if age < 0 or age > 7 or not latest['classification']:
            return
        path = next(p for p in paths if p.split('/')[3] == latest['id'].split(':')[-1])
        key = (year, path, latest['classification'][0].get('gap'))
        stored = _recent.get(key)
        if stored and time.monotonic() - stored[0] < 240:
            classify_evidence(latest, int(year), *stored[1:])
            return
        prefix = path.rsplit('/', 1)[0]

        siblings = [p for p in manifest_urls(manifest) if p.startswith(prefix + '/')]
        title = re.sub(r'[ _]final$', '', path[:-4], flags=re.I)
        report = next(p for p in siblings if re.fullmatch(re.escape(title) + r'(?:[ _]Final)?\.PDF', p, re.I))
        analysis = next(p for p in siblings if re.fullmatch(r'\d+_Analysis_Race.*\.csv', p.rsplit('/',1)[-1], re.I))
        host = 'https://files.alkamelcloud.com/'
        pdf = read(host + quote(report, safe='/%'), 'application/pdf')
        header = subprocess.run(['pdftotext','-f','1','-l','4','-layout','-','-'],input=pdf,
                                capture_output=True, check=True, timeout=6).stdout.decode('utf-8')
        if not race_hours(header):
            return
        with ThreadPoolExecutor(max_workers=2) as pool:
            lap_job = pool.submit(read, host + quote(analysis, safe='/%'), 'text/csv')
            grid = season_grid(read(f'https://www.fiawec.com/en/car/{year}', 'text/html'), year)
            lap_bytes = lap_job.result()
        if grid:
            try:
                lap_text = lap_bytes.decode('utf-8-sig')
            except UnicodeDecodeError:
                lap_text = lap_bytes.decode('cp1252')
            laps = lap_evidence(lap_text)
            _recent.clear()
            _recent[key] = time.monotonic(), header, grid, laps
            classify_evidence(latest, int(year), header, grid, laps)
    except (OSError, HTTPException, ValueError, IndexError, KeyError, StopIteration, csv.Error, subprocess.SubprocessError) as err:
        logging.info('WEC scoring evidence pending for %s: %s', latest['id'], err)
