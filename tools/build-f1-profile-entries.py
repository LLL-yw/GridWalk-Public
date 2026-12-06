"""Build the small F1DB index needed when one chassis raced multiple engines in a season."""
import argparse
from collections import defaultdict
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def generate(archive):
    rows = json.loads(archive.read('f1db-races-race-results.json'))
    combinations = defaultdict(set)
    for row in rows:
        combinations[row['year'], row['constructorId']].add(row['engineManufacturerId'])
    seasons = defaultdict(dict)
    for r in rows:
        year, constructor, engine = r['year'], r['constructorId'], r['engineManufacturerId']
        if year < 1958 or not engine or len(combinations[year, constructor]) < 2:
            continue
        key = f"{r['round']}/{r['driverId']}/{r['driverNumber']}"
        value = f'{constructor}:{engine}'
        if key in seasons[year] and seasons[year][key] != value:
            raise ValueError(f'Conflicting entry for {year}/{key}')
        seasons[year][key] = value
    return dict(seasons)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('--sha256', required=True)
    parser.add_argument('--output', type=Path, default=ROOT/'entry/src/main/resources/rawfile/f1-profile-entries.json')
    args = parser.parse_args()
    spec = importlib.util.spec_from_file_location('f1_history', ROOT/'tools/import-f1-history.py')
    importer = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(importer)
    with importer.pack_zip(args.archive, args.sha256) as archive:
        args.output.write_text(json.dumps(generate(archive), separators=(',', ':'), sort_keys=True) + '\n', encoding='utf-8')
