"""Season bounds shared with entry/src/main/ets/domain/SeasonWindow.ets.

The JSON file is the source of truth. Keep the ArkTS constants in lockstep;
tests/season-window.test.cjs fails if they diverge.
"""
import json
from pathlib import Path
import time

_PATH = Path(__file__).with_name('season-window.json')
if not _PATH.is_file():
    _PATH = Path(__file__).resolve().parents[1] / 'shared' / 'season-window.json'
SPEC = json.loads(_PATH.read_text(encoding='utf-8'))


def first_year(series):
    return int(SPEC['series'][series.upper()]['first'])


def last_year(now=None):
    stamp = time.time() if now is None else now
    return time.gmtime(stamp).tm_year + int(SPEC['upperOffset'])


def allowed(series, year, now=None):
    try:
        value = int(year)
    except (TypeError, ValueError):
        return False
    return first_year(series) <= value <= last_year(now)
