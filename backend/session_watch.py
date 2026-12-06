"""Record confirmed motorsport session changes for the GridWalk notification sender."""
import argparse
from contextlib import closing
import hashlib
import json
import logging
import math
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import time
from urllib.parse import unquote, urlsplit

SERIES = {'f1': 'F1', 'f2': 'F2', 'f3': 'F3', 'fe': 'FE', 'indycar': 'IndyCar', 'wec': 'WEC'}
START_AGE = 4 * 60
RESULT_AGE = 36 * 3600
LOG = logging.getLogger('gridwalk.sessions')


def database(root):
    root.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(root / 'session-watch.sqlite3', timeout=15)
    db.row_factory = sqlite3.Row
    db.executescript("""
        CREATE TABLE IF NOT EXISTS checkpoints (
            series TEXT PRIMARY KEY, generation INTEGER NOT NULL, state TEXT NOT NULL,
            failures INTEGER NOT NULL, next_poll REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS bulletin_replays (
            series TEXT, event TEXT, session TEXT, transition TEXT, source_at REAL, source TEXT, digest BLOB,
            PRIMARY KEY(series,event,session,transition,source_at,source,digest)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS bulletins (
            seq INTEGER PRIMARY KEY, series TEXT NOT NULL, event TEXT NOT NULL, session TEXT NOT NULL,
            kind TEXT NOT NULL, transition TEXT NOT NULL, revision INTEGER NOT NULL,
            observed_at REAL NOT NULL, source_at REAL NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL,
            source TEXT NOT NULL, classification TEXT NOT NULL,
            UNIQUE(series,event,session,transition,revision));
        CREATE INDEX IF NOT EXISTS bulletin_window ON bulletins(series,transition,source_at);
        CREATE TABLE IF NOT EXISTS timing_start_names (seq INTEGER PRIMARY KEY, name TEXT NOT NULL);
    """)
    return db


def nonempty(value):
    return isinstance(value, str) and bool(value.strip())


def result_summary(series, rows):
    if not isinstance(rows, list) or not rows:
        return None
    groups = {}
    for row in rows:
        if not isinstance(row, dict):
            return None
        rank = row.get('position')
        if type(rank) is not int or rank < 1:
            continue
        if not nonempty(row.get('name')):
            return None
        group = (row.get('className') or '') if series == 'wec' else ''
        groups.setdefault(group, []).append((rank, row['name']))
    if not groups:
        return None
    lines = []
    for group, finishers in sorted(groups.items()):
        finishers.sort(key=lambda item: item[0])
        if not group and finishers[0][0] != 1:
            return None
        if len({pos for pos, _ in finishers}) != len(finishers):
            return None
        names = '、'.join(name for _, name in finishers[:3])
        label = {1: '第一', 2: '前二', 3: '前三'}[min(len(finishers), 3)]
        lines.append(f'{group + " " if group else ""}{label}：{names}')
    return '。'.join(lines) + '。'


def fia_document_version(source):
    url=urlsplit(source)
    path=unquote(url.path).lower()
    if url.hostname!='www.fia.com' or '/decision-document/' not in path or 'classification' not in path:
        return None
    match=re.fullmatch(r'(.+?)(?:_(?:v|rev)?(\d+))?\.pdf',path)
    if not match:
        return None
    name=match[1]
    family=re.sub(r'(?<=_)(?:amended|revised|reissued)_','',name)
    return family, (family!=name,int(match[2] or 1))


def result_digest(title, body, rows):
    return hashlib.sha256(json.dumps([title,body,rows],sort_keys=True,ensure_ascii=False,separators=(',',':')).encode()).digest()


def record(db, series, update, now):
    at, transition, kind = update.get('at'), update.get('state'), update.get('kind')
    if (update.get('series') != series or kind not in ('race', 'practice', 'qualifying')
            or transition not in ('started', 'final') or type(at) not in (float, int) or not math.isfinite(at)
            or not all(nonempty(update.get(k)) for k in ('eventId', 'eventName', 'sessionId', 'sessionName', 'source'))
            or urlsplit(update['source']).scheme != 'https'):
        return False
    age = now - at
    if age < -60 or age > (START_AGE if transition == 'started' else RESULT_AGE):
        return False
    key = (series, update['eventId'], update['sessionId'])
    title = f"{SERIES[series]} {update['eventName']} · {update['sessionName']}"
    rows = update.get('classification') or []
    if transition == 'started':
        if db.execute('SELECT 1 FROM bulletins WHERE series=? AND event=? AND session=? LIMIT 1', key).fetchone():
            return False
        title += '开始了'
        body = ''
    else:
        brief = update.get('brief')
        if kind == 'qualifying' and isinstance(brief, dict) and nonempty(brief.get('title')):
            title = f"{SERIES[series]} {update['eventName']} · {brief['title']}"
            body = brief.get('body') or ''
        else:
            body = result_summary(series, rows)
            if not body:
                return False
            title += '成绩'
    previous = db.execute("""SELECT revision,source_at,title,body,source,classification FROM bulletins
        WHERE series=? AND event=? AND session=? AND transition=? ORDER BY revision DESC LIMIT 1""",
                          (*key, transition)).fetchone()
    revision = 1
    if previous:
        if previous['source_at'] > at:
            return False
        prior_doc=fia_document_version(previous['source'])
        document=fia_document_version(update['source'])
        if document and prior_doc and document[0]==prior_doc[0] and document[1]<prior_doc[1]:
            return False
        if at==previous['source_at']:
            stream=(*key,transition,at)
            digest=result_digest(title, body, rows)
            if db.execute('SELECT 1 FROM bulletin_replays WHERE series=? AND event=? AND session=? AND transition=? AND source_at=? AND source=? AND digest=?',
                          (*stream,update['source'],digest)).fetchone():
                return False
            # Older installations already have notification revisions. Include those
            # in the first collision check; equal-top-three updates had no revision.
            prior=db.execute('''SELECT title,body,classification FROM bulletins WHERE series=? AND event=? AND session=?
                                AND transition=? AND source_at=? AND source=?''',(*stream,update['source']))
            if any(result_digest(row['title'],row['body'],json.loads(row['classification']))==digest for row in prior):
                return False
            # Persist the version about to be superseded, including changes below
            # the podium which share an existing notification's title and body.
            db.execute('INSERT OR IGNORE INTO bulletin_replays VALUES (?,?,?,?,?,?,?)',
                       (*stream,previous['source'],result_digest(previous['title'],previous['body'],json.loads(previous['classification']))))
        if (previous['title'], previous['body']) == (title, body):
            db.execute("""UPDATE bulletins SET source_at=?,source=?,classification=?
                WHERE series=? AND event=? AND session=? AND transition=? AND revision=?""",
                       (at, update['source'], json.dumps(rows, ensure_ascii=False), *key, transition, previous['revision']))
            return False
        revision = previous['revision'] + 1
    inserted = db.execute("""INSERT INTO bulletins(series,event,session,kind,transition,revision,observed_at,source_at,
                  title,body,source,classification) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)""",
               (*key, kind, transition, revision, now, at, title, body, update['source'],
                json.dumps(rows, ensure_ascii=False)))
    if series in ('fe', 'wec') and transition == 'started' and nonempty(update.get('timingTitle')):
        db.execute('INSERT INTO timing_start_names VALUES (?,?)', (inserted.lastrowid, update['timingTitle']))
    return True


def collect(series, now, state):
    if series in ('f1', 'f2', 'f3'):
        from watch_formula import collect as source
    elif series in ('fe', 'wec'):
        from watch_alkamel import collect as source
    else:
        from watch_indycar import collect as source
    return source(series, now, state)


def awaiting_unscheduled_result(db, series, now, signals=None):
    starts = db.execute("""SELECT s.*, n.name AS raw_name FROM bulletins s
        LEFT JOIN timing_start_names n ON n.seq=s.seq
        WHERE s.series=? AND s.transition='started' AND s.source_at>=?
        AND NOT EXISTS (SELECT 1 FROM bulletins f WHERE f.series=s.series AND f.event=s.event
            AND f.session=s.session AND f.transition='final')""", (series, now-RESULT_AGE)).fetchall()
    if signals and series in ('f2','f3'):
        starts=[s for s in starts if (signals.get(s['event']+'/'+s['session'].replace('free-practice','practice').replace('qualifying-group-','qualifying-'),{}).get('phase')
                                     not in ('delayed','cancelled','official'))]
    if not starts or series not in ('fe', 'wec'):
        return bool(starts)
    from watch_alkamel_live import resolved_starts
    finals = db.execute("""SELECT event,kind,source,source_at FROM bulletins
        WHERE series=? AND transition='final' AND source_at>=?""", (series, now-RESULT_AGE))
    return len(resolved_starts(series, starts, finals)) < len(starts)


def collect_formula_result(root, series, identity, signal, now):
    import cache_database
    event, session = identity.split('/')
    year, number = map(int,event.split('-'))
    # Automatic and manual watchers can overlap while reading the same public source.
    # Reserve one attempt for this specific race/session before making any remote call.
    with cache_database.database(root) as cache:
        key=f'formula-result:{series}:{identity}'
        until=now+150
        claimed=cache.execute('''INSERT INTO state VALUES (?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value
                               WHERE state.value<=?''',(key,until,now)).rowcount
    if not claimed:
        return False
    try:
        if series=='f1':
            from collect_f1 import collect_event
            return collect_event(year,number,session,signal['phase']=='official')
        base=Path(__file__).resolve().parent
        script=base/'practice/current.py'
        if not script.is_file():
            script=base.parent/'tools/practice-archive/current.py'
        env={**os.environ,'GRIDWALK_DATA':str(root),'GRIDWALK_BACKEND':str(base),
             'GRIDWALK_PRACTICE_CACHE':str(root/'practice-sources'),'GRIDWALK_PRACTICE_CACHE_SECONDS':'30'}
        result=subprocess.run([sys.executable,str(script),series,'--year',str(year),'--event',event,'--session',session],
                              env=env,timeout=100,check=False)
        if result.returncode not in (0,3):
            raise RuntimeError(f'{series} targeted collector exited with {result.returncode}')
        return result.returncode==0
    finally:
        with cache_database.database(root) as cache:
            cache.execute('UPDATE state SET value=? WHERE key=? AND value=?',(time.time()+30,key,until))


def follow_finished(series, signals, now, fetch):
    pending=[(signal.get('next',0),key,signal) for key,signal in signals.items()
             if signal['phase'] in ('finished','official') and not signal.get('published') and 0<=now-signal['at']<RESULT_AGE]
    if pending:
        due,key,signal=min(pending,key=lambda row:(row[0],row[1]))
        if due<=now:
            try:
                signal['published']=fetch(series,key,signal,now)
            except (OSError,ValueError,RuntimeError,sqlite3.Error,subprocess.SubprocessError) as err:
                LOG.warning('%s result %s: %s',series,key,err)
            # Once the FIA bulletin exists, details can catch up with a slower retry.
            delay=300 if signal['phase']=='official' or now-signal['at']>7200 else 120 if now-signal['at']>900 else 30
            signal['next']=now+delay
    return min((max(now+20,s['next']) for _,_,s in pending if not s.get('published')),default=None)


def poll(db, series, now, source=collect, checkpoint=None, schedule=None, followup=None, read_schedule=None):
    checkpoint = checkpoint or series
    with db:
        db.execute("INSERT OR IGNORE INTO checkpoints VALUES (?,0,'{}',0,0)", (checkpoint,))
    current = db.execute('SELECT * FROM checkpoints WHERE series=?', (checkpoint,)).fetchone()
    if current['next_poll'] > now:
        return 0
    state = json.loads(current['state'])
    state.pop('pollAfter', None)
    prior_signals={k:(v['phase'],v['at'],v.get('published')) for k,v in state.get('formulaSignals',{}).items()}
    try:
        updates = list(source(series, now, state))
        signals=state.get('formulaSignals',{})
        next_result=follow_finished(series,signals,now,followup) if followup and signals else None
        if read_schedule and prior_signals!={k:(v['phase'],v['at'],v.get('published')) for k,v in signals.items()}:
            schedule=read_schedule(signals)
        next_poll = max(now + 20, float(state.pop('pollAfter', now + 30)))
        with db:
            # Claim this generation before examining new results. A manual or
            # concurrent poll may already have advanced it while we fetched.
            claim = db.execute("""UPDATE checkpoints SET generation=generation+1
                WHERE series=? AND generation=?""", (checkpoint, current['generation']))
            if not claim.rowcount:
                return 0
            count = sum(record(db, series, update, now) for update in updates)
            if schedule is not None:
                from session_cadence import next_delay, open_sessions
                if not open_sessions(schedule, now):
                    idle = 900
                    if not any(now-RESULT_AGE <= at <= now for at,_ in schedule):
                        if awaiting_unscheduled_result(db, series, now, signals):
                            idle = 30
                    elif any(u.get('state') == 'started' and now-START_AGE <= u.get('at',0) <= now+10 for u in updates):
                        idle = 30
                    if any(s['phase']=='delayed' and now-s['at']<RESULT_AGE for s in signals.values()):
                        idle=min(idle,120)
                    next_poll = now + next_delay(schedule, now, idle, 30)
            if next_result is not None:
                next_poll=min(next_poll,next_result)
            db.execute('UPDATE checkpoints SET state=?,failures=0,next_poll=? WHERE series=?',
                       (json.dumps(state), next_poll, checkpoint))
            return count
    except Exception:
        with db:
            delay = min(1800, 30 * 2 ** min(current['failures'], 6))
            db.execute("""UPDATE checkpoints SET failures=failures+1,generation=generation+1,next_poll=?
                WHERE series=? AND generation=?""", (now + delay, checkpoint, current['generation']))
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('series', choices=SERIES)
    parser.add_argument('--recent', action='store_true', help='show the last 20 stored bulletins')
    args = parser.parse_args()
    root = Path(os.getenv('GRIDWALK_DATA', '/var/lib/gridwalk-cache'))
    with closing(database(root)) as db:
        if args.recent:
            for row in db.execute('SELECT seq,transition,revision,title,body FROM bulletins WHERE series=? ORDER BY seq DESC LIMIT 20', (args.series,)):
                print(json.dumps(dict(row), ensure_ascii=False))
        else:
            streams = [(args.series, collect)]
            if args.series in ('fe', 'wec'):
                from watch_alkamel_live import collect as live_starts
                streams.insert(0, (args.series + '/live', live_starts))
            count, failed = 0, False
            import cache_database
            from session_cadence import slots_for
            year = time.gmtime().tm_year
            sampled = time.time()
            def read_schedule(signals=None):
                # FE seasons span two calendar years. The previous season can
                # still have an open session just after midnight on New Year's Day.
                years = [year]
                if args.series == 'fe':
                    years.append(year+1)
                if time.gmtime(sampled).tm_yday <= 2:
                    years.append(year-1)
                with cache_database.database(root) as cached:
                    return [slot for end in years for slot in slots_for(cached,root,args.series,end,sampled,signals=signals)]
            schedule=read_schedule()
            for checkpoint, source in streams:
                try:
                    followup=(lambda series,key,signal,now:collect_formula_result(root,series,key,signal,now)) if args.series in ('f1','f2','f3') else None
                    count += poll(db, args.series, time.time(), source, checkpoint, schedule,followup,read_schedule if followup else None)
                except Exception:
                    LOG.exception('Session source failed: %s', checkpoint)
                    failed = True
            if count:
                LOG.info('Recorded %s %s session bulletins', count, args.series)
            if failed:
                raise SystemExit(1)


if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO)
    main()
