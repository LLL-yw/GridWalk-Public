"""Publish the current F2/F3 entry directory and official portraits atomically."""
import argparse
import base64
import concurrent.futures
import datetime as dt
import hashlib
import json
import logging
import os
from pathlib import Path
import re
import tempfile

from bs4 import BeautifulSoup
import requests


def parse_cards(page, series, year):
    cards = BeautifulSoup(page, 'html.parser')
    rows = []
    numbers = set()
    path = rf'/common/{series}/{year}/[a-z0-9_-]+/[a-z0-9_-]+/'
    for anchor in cards.select('a[href^="/en/drivers/"][data-uds-a7s-context]'):
        meta = json.loads(base64.b64decode(anchor['data-uds-a7s-context']))
        name, team = meta.get('driver_name'), meta.get('driver_team')
        if not name or not team:
            continue
        card = anchor.find_parent('div')
        tag = next((img for img in card.select('img[alt]') if re.fullmatch(r'\d{1,3}', img['alt'])
                    and re.search(path, img.get('src', ''))), None)
        if not tag:
            continue
        number = tag['alt']
        portrait = ''
        for img in card.select('img[src]'):
            match = re.fullmatch(r'https://res\.cloudinary\.com/prod-f2f3/(?:[^?#]*?/)?(v\d+' + path +
                                 r'[a-z0-9_-]+right\.webp)', img['src'])
            if match:
                # Omitting the CDN's fallback transformation makes a missing photo a real 404.
                crop = 'c_thumb,g_face,w_240,h_240,z_0.75,f_webp'
                portrait = f'https://res.cloudinary.com/prod-f2f3/{crop}/' + match[1]
        if number in numbers:
            raise ValueError('Duplicate race number')
        numbers.add(number)
        rows.append(dict(name=name, team=team, number=number, source=portrait))
    # Refuse incomplete HTML or a directory already changed to a different season.
    if len(rows) < (20 if series == 'f2' else 26) or len({r['name'] for r in rows}) != len(rows):
        raise ValueError('Incomplete official driver directory')
    return rows


def fetch_photo(row, old):
    url = row['source']
    if not url:
        return row
    try:
        response = requests.get(url, timeout=(5, 12))
        response.raise_for_status()
        image = response.content
        if image[:4] != b'RIFF' or image[8:12] != b'WEBP' or not 100 < len(image) <= 30000:
            raise ValueError('Unexpected portrait')
        row.update(hash=hashlib.sha256(image).hexdigest(), image=base64.b64encode(image).decode('ascii'))
    except (requests.RequestException, ValueError) as exc:
        logging.warning('%s: %s', row['name'], exc)
        if old and old.get('source') == url and old.get('image'):
            row.update(hash=old['hash'], image=old['image'])
    return row


def publish(series, year, root):
    source = f'https://www.fiaformula{series[1]}.com/en/drivers'
    response = requests.get(source, timeout=(7, 25))
    response.raise_for_status()
    rows = parse_cards(response.content, series, year)
    root.mkdir(parents=True, exist_ok=True)
    target = root / f'{series}-{year}.json'
    previous = json.loads(target.read_bytes())['drivers'] if target.exists() else []
    old = {r['name']: r for r in previous}
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as workers:
        rows = list(workers.map(lambda r: fetch_photo(r, old.get(r['name'])), rows))
    body = json.dumps(dict(series=series, year=year, source=source, drivers=rows), ensure_ascii=False,
                      separators=(',', ':')).encode()
    if len(body) > 1900000:
        raise ValueError('Directory too large')
    with tempfile.NamedTemporaryFile(dir=root, delete=False) as tmp:
        tmp.write(body)
    os.replace(tmp.name, target)
    print(series, year, len(rows), 'drivers,', sum(bool(r.get('image')) for r in rows), 'portraits')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('series', choices=['f2','f3'])
    args = parser.parse_args()
    publish(args.series, dt.datetime.now(dt.timezone.utc).year,
            Path(os.environ.get('GRIDWALK_DATA', '/var/lib/gridwalk-cache')) / 'rosters')
