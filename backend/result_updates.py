"""Read-only per-event sync protocol and a local importer for published practice sheets."""
import argparse
import hashlib
import json
from pathlib import Path
import re
from urllib.parse import urlsplit

SCOPE = re.compile(r'(series|practice|history)/(f1|f2|f3|wec|indycar|fe)/(\d{4}(?:-\d{4})?)')


def encoded(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'), allow_nan=False).encode()


def parts(kind, doc):
    if kind == 'practice':
        return doc
    field, identity = ('rounds', 'number') if kind == 'history' else ('events', 'id')
    rows = {str(row[identity]): row for row in doc[field]}
    if len(rows) != len(doc[field]):
        raise ValueError('Duplicate event')
    rows['@'] = {'fields': {k: v for k, v in doc.items() if k != field}, 'order': list(rows)}
    return rows


def changes(items, known, withdrawn=(), reviewed=()):
    if not isinstance(known, dict) or len(known) > 600 or not all(
            len(k) <= 200 and isinstance(v, str) and re.fullmatch('[0-9a-f]{64}', v) for k, v in known.items()):
        raise ValueError('Invalid version map')
    result = []
    withdrawn = set(withdrawn)
    if '@' in withdrawn or not all(isinstance(key, str) and key for key in withdrawn):
        raise ValueError('Invalid withdrawal')
    for key in sorted(withdrawn):
        replacement = key in reviewed
        version = hashlib.sha256(encoded(['reviewed-withdrawal' if replacement else 'withdrawn', key])).hexdigest()
        if (replacement or key in known) and known.get(key) != version:
            change = {'key': key, 'version': version, 'deleted': True}
            if replacement:
                change['reviewed'] = True
            result.append(change)
    for key, value in items.items():
        if key in withdrawn:
            continue
        raw = encoded(value)
        # A client may already know the ordinary hash after retaining older rows.
        replacement = key in reviewed
        version = hashlib.sha256(b'reviewed\x00' + raw if replacement else raw).hexdigest()
        if known.get(key) != version:
            change = {'key': key, 'version': version, 'value': value}
            if replacement:
                change['reviewed'] = True
            result.append(change)
    return result


def setup(db):
    db.execute('CREATE TABLE IF NOT EXISTS practice_results (scope TEXT, event TEXT, body BLOB NOT NULL, PRIMARY KEY(scope,event))')


def import_practice(db, series, label, events):
    from junior_race_pdf import complete_document, newer, revision, preserve_driver_keys
    scope = f'practice/{series}/{label}'
    if not SCOPE.fullmatch(scope) or not isinstance(events, dict) or not events:
        raise ValueError('Invalid practice season')
    if not db.in_transaction:
        db.execute('BEGIN IMMEDIATE')
    db.execute('''CREATE TABLE IF NOT EXISTS incomplete_sheets
        (scope TEXT, event TEXT, session TEXT, reason TEXT, PRIMARY KEY(scope,event,session))''')
    changed = 0
    for key, sheets in events.items():
        junior_id = series in ('f2','f3') and key.startswith(f'{series}-{label}-')
        if not (junior_id or key.startswith(f'{series}:{label}:')) or not isinstance(sheets, list) or not sheets:
            raise ValueError('Invalid practice event')
        old = db.execute('SELECT body FROM practice_results WHERE scope=? AND event=?', (scope,key)).fetchone()
        def identity(s):
            if s.get('sessionKey'):
                return s['sessionKey']
            if series == 'wec' and re.match(r'Qualifying|Hyperpole', s.get('label',''), re.I):
                return re.sub(r'[^a-z0-9]+', '-', s['label'].lower()).strip('-')
            if junior_id:
                return 'practice'
            return s['source']
        combined = {identity(s):s for s in json.loads(old[0])} if old else {}
        seen = set()
        for sheet in sheets:
            url = sheet['source']
            session = identity(sheet)
            if (not isinstance(session, str) or not session or session in seen
                    or not isinstance(url,str) or not url.startswith('https://')
                    or not sheet.get('label') or not isinstance(sheet.get('rows'),list) or not sheet['rows']):
                raise ValueError('Invalid practice sheet')
            if not all(isinstance(row, dict) and all(isinstance(row.get(name), str)
                       for name in ('position','number','drivers','team','group','time','laps','gap'))
                       and (row['drivers'] or row['team']) for row in sheet['rows']):
                raise ValueError('Invalid practice classification')
            seen.add(session)
            previous = combined.get(session)
            current_revision = revision(sheet, series, label, key) if junior_id else None
            prior_revision = revision(previous, series, label, key) if junior_id else None
            if junior_id and 'fiaDocument' in sheet and (not current_revision or not current_revision[0] or not complete_document(sheet,series)):
                db.execute('INSERT OR REPLACE INTO incomplete_sheets VALUES (?,?,?,?)',(scope,key,session,'incomplete-fia-document'))
                continue
            if prior_revision and (not current_revision or not newer(current_revision, prior_revision)):
                continue
            if (previous and previous.get('classificationStatus') == 'final'
                    and (sheet.get('classificationStatus') == 'provisional' or junior_id and not sheet.get('classificationStatus'))):
                continue
            if junior_id and previous and urlsplit(url).hostname == 'f1pedia.com' and (
                    urlsplit(previous['source']).hostname in ('api.fia.com', f'www.fiaformula{series[1]}.com')):
                continue
            if previous and not (current_revision and current_revision[0]):
                reason = ''
                if len(sheet['rows']) < len(previous['rows']) and not (previous.get('classificationStatus') == 'provisional' and sheet.get('classificationStatus') == 'final'):
                    reason = 'shorter-classification'
                indexed = {(str(row.get('number') or ''),row.get('drivers')):row for row in previous['rows']}
                for row in sheet['rows']:
                    prior = indexed.get((str(row.get('number') or ''),row.get('drivers')))
                    if prior and any(prior.get(field) and not row.get(field) for field in ('time','laps','position')):
                        reason = 'missing-classification-fields'
                if reason:
                    db.execute('INSERT OR REPLACE INTO incomplete_sheets VALUES (?,?,?,?)',(scope,key,session,reason))
                    continue
            if current_revision and current_revision[0] and previous:
                sheet = preserve_driver_keys(sheet, previous)
            if (junior_id and previous and previous != sheet and
                    previous.get('classificationStatus') == sheet.get('classificationStatus') == 'final'):
                # Keep displaced official tables, and resist cached replays without an FIA revision.
                db.execute('''CREATE TABLE IF NOT EXISTS junior_official_history
                    (scope TEXT,event TEXT,session TEXT,version TEXT,body BLOB NOT NULL,
                     PRIMARY KEY(scope,event,session,version))''')
                if not current_revision and db.execute('''SELECT 1 FROM junior_official_history
                        WHERE scope=? AND event=? AND session=? AND version=?''',
                        (scope,key,session,hashlib.sha256(encoded(sheet)).hexdigest())).fetchone():
                    continue
                body = encoded(previous)
                db.execute('INSERT OR IGNORE INTO junior_official_history VALUES (?,?,?,?,?)',
                           (scope,key,session,hashlib.sha256(body).hexdigest(),body))
            db.execute('DELETE FROM incomplete_sheets WHERE scope=? AND event=? AND session=?',(scope,key,session))
            combined[session] = sheet
        changed += db.execute('''INSERT INTO practice_results VALUES (?,?,?) ON CONFLICT(scope,event)
            DO UPDATE SET body=excluded.body WHERE practice_results.body!=excluded.body''',
            (scope,key,encoded(list(combined.values())))).rowcount
    return changed


if __name__ == '__main__':
    from cache_database import DATA_ROOT, database
    parser = argparse.ArgumentParser(description='Import published practice results into SQLite')
    parser.add_argument('series', choices=['f2','f3','fe','wec','indycar'])
    parser.add_argument('season')
    parser.add_argument('file', type=Path)
    args = parser.parse_args()
    with database(DATA_ROOT) as db:
        print(import_practice(db,args.series,args.season,json.loads(args.file.read_bytes())), 'events changed')
