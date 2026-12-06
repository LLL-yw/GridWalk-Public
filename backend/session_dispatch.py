"""Run each existing bulletin collector when its persisted cursor is due."""
import logging
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import time
from contextlib import closing

from session_watch import SERIES, database

LOG = logging.getLogger('gridwalk.sessions')
WORKER_TIMEOUT = 230


def deadlines(db):
    cursors = dict(db.execute('SELECT series,next_poll FROM checkpoints'))
    return {series: min(cursors.get(k, 0) for k in (
        (series, series + '/live') if series in ('fe', 'wec') else (series,)))
        for series in SERIES}


def run(root):
    workers = {}
    retry = {}
    with closing(database(root)) as db:
        while True:
            now = time.time()
            for series, (process, started) in list(workers.items()):
                code = process.poll()
                if code is None:
                    if time.monotonic() - started > WORKER_TIMEOUT:
                        process.kill()
                    continue
                del workers[series]
                if code:
                    LOG.warning('%s bulletin collector exited with status %s', series, code)
                # Independent streams already record their own failures and retry delays.
                retry[series] = now + (5 if code else 1)
            try:
                planned = deadlines(db)
            except sqlite3.OperationalError:
                LOG.exception('Could not read session checkpoints')
                time.sleep(5)
                continue
            queue = sorted((max(at, retry.get(series, 0)), series) for series, at in planned.items()
                           if series not in workers)
            for at, series in queue:
                if at > now:
                    break
                process = subprocess.Popen([sys.executable, str(Path(__file__).with_name('session_watch.py')), series])
                workers[series] = process, time.monotonic()
            pending = [at for at, series in queue if series not in workers]
            wait = min(pending, default=now + 30) - now
            time.sleep(max(1, min(3 if workers else 30, wait)))


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO)
    run(Path(os.getenv('GRIDWALK_DATA', '/var/lib/gridwalk-cache')))
