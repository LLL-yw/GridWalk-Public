"""Published per-driver race positions from Wikipedia season result tables."""
from html.parser import HTMLParser
import re
import unicodedata
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import Request, urlopen

from junior_calendar_dates import calendar_round, catalog
from series_official import meeting

SESSIONS = {'FR': 'feature-race', 'FR1': 'feature-race-1', 'FR2': 'feature-race-2',
            'SR': 'sprint-race', 'SR1': 'sprint-race-1', 'SR2': 'sprint-race-2',
            'R1': 'race-1', 'R2': 'race-2', 'R3': 'race-3'}
STATUSES = {'ret': 'DNF', 'dnf': 'DNF', 'dns': 'DNS', 'dnq': 'DNQ',
            'nc': 'NC', 'dsq': 'DSQ', 'ex': 'DSQ', 'wd': 'WD'}
VENUES = {
    'BHR': r'bahrain|sakhir', 'JDH': r'jeddah|saudi', 'ALB': r'melbourne|albert park|australian',
    'IMO': r'imola|emilia romagna', 'MCO': r'monaco|monte carlo', 'MON': r'monaco|monte carlo',
    'CAT': r'barcelona|catalunya|españa|spain|spanish', 'RBR': r'spielberg|steiermark|red bull|austria|österreich',
    'SIL': r'silverstone|great britain|british|70th anniversary', 'HUN': r'hungary|hungaroring|budapest|magyar',
    'SPA': r'spa.francorchamps|belgium|belgian', 'MNZ': r'monza|grand prix of italy|italian',
    'LEC': r'castellet|paul ricard|grand prix de france', 'BAK': r'baku|azerbaijan',
    'SOC': r'sochi|russia', 'MUG': r'mugello|tuscany', 'YMC': r'yas|abu dhabi',
    'LUS': r'lusail|qatar', 'ZAN': r'zandvoort|dutch', 'JER': r'jerez',
    'MAD': r'madrid|madring', 'MIA': r'miami', 'MTL': r'montr[eé]al|canada',
}


class Table(HTMLParser):
    def __init__(self, html):
        super().__init__(convert_charrefs=True)
        self.rows = []
        self.row = None
        self.cell = None
        self.sup = 0
        self.feed(html)

    def handle_starttag(self, tag, attrs):
        if tag == 'tr':
            self.row = []
        elif tag in ('th', 'td') and self.row is not None:
            attrs = dict(attrs)
            self.cell = [[], int(attrs.get('colspan') or 1), attrs.get('title') or '']
        elif tag == 'sup':
            self.sup += 1
        elif tag == 'a' and self.cell is not None:
            self.cell[2] = dict(attrs).get('title') or self.cell[2]

    def handle_endtag(self, tag):
        if tag == 'sup':
            self.sup = max(0, self.sup - 1)
        elif tag in ('th', 'td') and self.cell is not None and self.row is not None:
            words, span, title = self.cell
            self.row.append((' '.join(''.join(words).split()), span, title))
            self.cell = None
        elif tag == 'tr' and self.row is not None:
            self.rows.append(self.row)
            self.row = None

    def handle_data(self, data):
        if self.cell is not None and not self.sup:
            self.cell[0].append(data)


def race_matrix(html, series, year, article):
    for raw in re.findall(r'<table\b[^>]*class="[^"]*wikitable[^"]*"[^>]*>.*?</table>', html, re.S | re.I):
        rows = Table(raw).rows
        if len(rows) < 10 or len(rows[0]) < 4 or rows[0][1][0].lower() not in ('driver', 'driver name'):
            continue
        rounds = [(i, heading[0], heading[2] or heading[0]) for i, heading in enumerate(rows[0][2:-1], 1)
                  for _ in range(heading[1])]
        single_race = series == 'indycar'
        sessions = ['race'] * len(rounds) if single_race else [
            SESSIONS.get(cell[0].upper().replace(' ', '')) for cell in rows[1]]
        if not sessions or any(session is None for session in sessions):
            continue
        if len(rounds) != len(sessions):
            continue
        events = []
        for column, (round_no, circuit_code, circuit) in enumerate(rounds):
            session = sessions[column]
            label = session.replace('-', ' ').title()
            classification = []
            cancelled = 0
            for driver in rows[1 if single_race else 2:]:
                if len(driver) < 3:
                    continue
                name = driver[1][0]
                cells = [cell[0] for cell in driver[2:] for _ in range(cell[1])]
                if not name or len(cells) < len(sessions) + 1:
                    continue
                cell = cells[column].strip(' †‡*')
                cancelled += cell.upper() == 'C'
                rank = re.fullmatch(r'([1-9]\d?)\s*[A-Za-z]?', cell)
                result = STATUSES.get(cell.lower())
                if rank or result:
                    classification.append({'position': int(rank[1]) if rank else 0, 'drivers': [name],
                                           'team': '', 'number': '', 'result': result or 'classified'})
            minimum = 16 if series == 'f2' else 20
            status = 'cancelled' if not classification and cancelled >= minimum else 'completed'
            classification.sort(key=lambda row: row['position'] or 100)
            ranks = [row['position'] for row in classification if row['position']]
            # A dead heat repeats a position and skips the corresponding next place.
            overlaps = any(rank < index for index, rank in enumerate(ranks, 1)
                           if index == 1 or rank != ranks[index - 2])
            if status == 'completed' and (len(classification) < minimum or not ranks
                    or ranks[0] != 1 or overlaps):
                continue
            name = circuit.removeprefix(f'{year} ') if single_race else f'{circuit} · {label}'
            events.append({'id': f'{series}:{year}:wiki:{circuit_code}:{session}',
                           'round': round_no, 'name': name, 'circuit': circuit,
                           'date': '', 'status': status, 'source': article,
                           'sessions': [{'id': session, 'label': label, 'status': status}],
                           'classification': classification})
        if events:
            data = meeting(series, year, events, [], article, 'data: Wikipedia (CC BY-SA 4.0)',
                           'published-race-positions', '旧场次来自 Wikipedia 赛季成绩表，保留逐位名次和未完赛状态。')
            data.update(license='CC BY-SA 4.0', article=article)
            return data
    raise ValueError('Wikipedia season has no supported race matrix')


def fetch(series, year):
    titles = ([f'{year}_IndyCar_Series'] if series == 'indycar' else
              [f'{year}_{prefix}Formula_{series[-1]}_Championship' for prefix in ('FIA_', '')])
    for candidate in titles:
        title = quote(candidate)
        article = f'https://en.wikipedia.org/wiki/{title}'
        mirror = f'https://newikis.com/en/{title}'
        try:
            with urlopen(Request(mirror, headers={'User-Agent': 'GridWalk/1.0 historical race results'}),
                         timeout=12) as source:
                html = source.read(1_500_001)
            if len(html) > 1_500_000:
                raise ValueError('Oversized Wikipedia article')
            return race_matrix(html.decode('utf-8'), series, year, article)
        except HTTPError as error:
            if error.code != 404:
                raise
    raise ValueError('Wikipedia season article unavailable')


def results_signature(event):
    return {row['position']: re.sub(r'[^a-z]', '', unicodedata.normalize(
        'NFKD', row['drivers'][0].strip(' *†‡').casefold()).split()[-1])
            for row in event['classification'] if row['position'] > 0 and row.get('drivers')
            and row['drivers'][0].strip(' *†‡')}


def matching_score(left, right):
    if not left.get(1) or left.get(1) != right.get(1):
        return 0
    podium = sum(left.get(rank) == right.get(rank) and rank in left for rank in (2, 3))
    if not podium:
        return 0
    exact = sum(name == right.get(rank) for rank, name in left.items() if name)
    return exact + 3 * podium if exact >= 5 else 0


def same_junior_session(event, race):
    code = event['id'].split(':')[-2]
    venue = VENUES.get(code.rstrip('123'))
    # A reconciled table can retain the Wikipedia display name and the FIA venue ID.
    parts = race['id'].split(':')
    slug = parts[2] if len(parts) == 4 and parts[:2] == event['id'].split(':')[:2] else ''
    if not venue or not (re.search(venue, race['name'], re.I) or re.fullmatch(venue, slug, re.I)):
        return False
    source_session = race['sessions'][0]['id'].replace('races-', 'race-')
    source_session = re.sub(r'-(ii|i)$', lambda match: '-' + str(len(match[1])), source_session)
    target_session = event['sessions'][0]['id']
    if event['id'].startswith('f2:2021:'):
        numbered = {'sprint-race-1': 'race-1', 'sprint-race-2': 'race-2', 'feature-race': 'race-3'}
        return source_session in (target_session, numbered.get(target_session))
    return source_session == target_session or (
        target_session, source_session) in (('feature-race', 'race-1'), ('sprint-race', 'race-2'))


def merge(official, wiki):
    """Match the finishing order before counting a historical table as a separate race."""
    season = catalog().get(f"{official['series']}-{official.get('label')}")
    rounds = season['rounds'] if season else []
    round_by_id = {event['id']: calendar_round(event, rounds)
                   for event in official['events'] + wiki['events']} if rounds else {}

    def score(event, race):
        expected = round_by_id.get(event['id'])
        actual = round_by_id.get(race['id'])
        if expected and actual and expected != actual:
            return 0
        exact = matching_score(results_signature(event), results_signature(race))
        if official['series'] == 'indycar':
            return exact
        if same_junior_session(event, race):
            return 100 + exact
        return exact

    official_events = official['events']
    wiki_events = wiki['events']
    scores = [(score(event, race), j, i) for j, event in enumerate(wiki_events)
              for i, race in enumerate(official_events)]
    matches = {}
    used = set()
    for confidence, j, i in sorted(scores, reverse=True):
        if confidence and j not in matches and i not in used:
            matches[j] = i
            used.add(i)

    known = [race for i, race in enumerate(official_events) if i not in used]
    results = []
    for j, event in enumerate(wiki_events):
        if j in matches:
            race = official_events[matches[j]]
            official_winner = results_signature(race).get(1)
            wiki_winner = results_signature(event).get(1)
            # A same-venue table with a different winner can be a superseded classification.
            result = race if official_winner == wiki_winner else {**event, 'id': race['id']}
            results.append({**result, 'round': event['round']})
        elif event['id'].startswith('indycar:'):
            def key(name):
                return re.sub(r'[^a-z0-9]', '', unicodedata.normalize('NFKD', name.casefold()))

            name = key(event['name'])
            missing = [race for race in known if not race['classification'] and
                       (key(race['name']) in name or name in key(race['name']))]
            if len(missing) == 1:
                race = missing[0]
                known.remove(race)
                results.append({**race, 'round': event['round'], 'status': 'completed',
                                'source': event['source'], 'sessions': event['sessions'],
                                'classification': event['classification']})
            else:
                results.append(event)
        else:
            results.append(event)
    results.extend(race for race in known if not any(
        score(event, race) >= 100 for event in wiki_events))
    if any(event.get('source') == wiki['article'] for event in results):
        official['article'] = wiki['article']
        official['attribution'] += '; data: Wikipedia (CC BY-SA 4.0)'
        official['gap'] += ' 部分旧场次由 Wikipedia 赛季成绩表补足。'
    official['events'] = sorted(results, key=lambda event: event['round'])
    return official
