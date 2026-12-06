"""Publish reviewed historical corrections through the existing event delta feed."""
import argparse
import hashlib
import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlsplit

from result_updates import SCOPE, encoded


def historical(scope):
    match = SCOPE.fullmatch(scope)
    return bool(match and int(match[3][-4:]) < datetime.now(timezone.utc).year)


def track_live(db, scope):
    """Remember scopes collected while current, so their validated data survives New Year."""
    match = SCOPE.fullmatch(scope)
    if not match or not int(match[3][:4]) <= datetime.now(timezone.utc).year <= int(match[3][-4:]):
        return
    key = 'live-archive:' + scope
    if not db.execute('SELECT 1 FROM state WHERE key=?', (key,)).fetchone():
        db.execute('INSERT OR IGNORE INTO state VALUES (?,1)', (key,))


def tracked(db, scope):
    return bool(db.execute('SELECT 1 FROM state WHERE key=?', ('live-archive:' + scope,)).fetchone())


def setup(db):
    db.execute("""CREATE TABLE IF NOT EXISTS archive_revisions
        (scope TEXT NOT NULL, event TEXT NOT NULL, body BLOB, source TEXT NOT NULL,
        revision TEXT NOT NULL, PRIMARY KEY(scope,event))""")


def published(db, scope):
    values, deleted = {}, []
    for key, body in db.execute('SELECT event,body FROM archive_revisions WHERE scope=? ORDER BY event', (scope,)):
        if body is None:
            deleted.append(key)
        else:
            values[key] = json.loads(body)
    return values, deleted


def revise(db, action, scope, key, source, expected, value=None):
    if not historical(scope) or not key or len(key) > 200 or key in ('@','constructor','__proto__','prototype'):
        raise ValueError('Invalid historical event')
    if urlsplit(source).scheme != 'https' or not urlsplit(source).hostname:
        raise ValueError('A published source URL is required')
    if action not in ('create','update','delete'):
        raise ValueError('Invalid action')
    body = None
    if action != 'delete':
        kind = scope.split('/')[0]
        if kind == 'practice':
            valid = isinstance(value,list) and value and all(isinstance(s,dict) and s.get('label') and s.get('rows') and s.get('source') for s in value)
        elif kind == 'series':
            valid = (isinstance(value,dict) and value.get('id') == key and value.get('date')
                     and any(isinstance(value.get(field),list) for field in ('classification','qualifyingClassification','raceSchedule')))
        else:
            valid = isinstance(value,dict) and str(value.get('number')) == key and value.get('date') and value.get('sessions') and all(s.get('rows') for s in value['sessions'])
        if not valid:
            raise ValueError('Incomplete or mismatched correction')
        body = encoded(value)
    db.execute('BEGIN IMMEDIATE')
    row = db.execute('SELECT revision FROM archive_revisions WHERE scope=? AND event=?',(scope,key)).fetchone()
    if (row[0] if row else '') != expected or (action == 'create' and row):
        raise ValueError('Revision conflict')
    revision = hashlib.sha256(body if body is not None else encoded(['withdrawn',key])).hexdigest()
    db.execute('INSERT OR REPLACE INTO archive_revisions VALUES (?,?,?,?,?)',(scope,key,body,source,revision))
    return revision


if __name__ == '__main__':
    from cache_database import database, DATA_ROOT
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['read','create','update','delete'])
    parser.add_argument('scope')
    parser.add_argument('event')
    parser.add_argument('--source')
    parser.add_argument('--expected',default='')
    parser.add_argument('--file',type=Path)
    args = parser.parse_args()
    with database(DATA_ROOT) as db:
        if args.action == 'read':
            row = db.execute('SELECT body,source,revision FROM archive_revisions WHERE scope=? AND event=?',(args.scope,args.event)).fetchone()
            print(json.dumps(dict(value=json.loads(row[0]) if row[0] else None,source=row[1],revision=row[2]) if row else None,ensure_ascii=False))
        else:
            print(revise(db,args.action,args.scope,args.event,args.source or '',args.expected,json.loads(args.file.read_bytes()) if args.file else None))
