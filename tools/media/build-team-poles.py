"""Build the widget's awarded-pole index from the F1DB split JSON release (CC BY 4.0)."""
import argparse
import json
from collections import defaultdict
from pathlib import Path
from zipfile import ZipFile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('f1db_zip', type=Path)
args = parser.parse_args()
with ZipFile(args.f1db_zip) as archive:
    rows = json.loads(archive.read('f1db-races-race-results.json'))
awards = defaultdict(lambda: defaultdict(set))
for row in rows:
    teams = awards[row['year']][row['round']]
    if row['polePosition'] is True:
        teams.add(row['constructorId'])
# A missing or ambiguous award stays unknown; array index zero is round one.
seasons = {
    year: [next(iter(rounds[n])) if len(rounds.get(n, ())) == 1 else None
           for n in range(1, max(rounds) + 1)]
    for year, rounds in sorted(awards.items())
}
out = Path(__file__).resolve().parents[2] / 'entry/src/main/resources/rawfile/f1-awarded-poles.json'
out.write_text(json.dumps(seasons, separators=(',', ':')) + '\n', encoding='utf8')

