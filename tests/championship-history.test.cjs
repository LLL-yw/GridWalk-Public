const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const directory = 'entry/src/main/resources/rawfile/racing-history';

test('each 2025 historical round offers its detailed classification until a revised archive supplies qualifying', async () => {
  const view = fs.readFileSync('entry/src/main/ets/components/ChampionshipHistoryView.ets', 'utf8');
  const methods = view.slice(view.indexOf('  private async loadResultFiles('), view.indexOf('  private previous('));
  const Page = vm.runInNewContext(stripTypeScriptTypes(`(class { ${methods} })`, { mode: 'strip' }));
  const page = new Page();
  Object.assign(page, { request: 1, calendarYear: '2025', standings: false });
  await page.loadResultFiles({ resourceManager: { getRawFileList(dir) {
    return fs.promises.readdir('entry/src/main/resources/rawfile/' + dir);
  } } }, '2025', 1);
  for (const round of load('2025').rounds) {
    const legacy = { ...round, sessions: round.sessions.filter(s => s.id !== 'qualifying') };
    assert.equal(page.tableChoices(legacy).at(-1).value, '排位与详细成绩');
    const updated = { ...round, sessions: [...legacy.sessions, { id: 'qualifying', title: '排位成绩', rows: [] }] };
    assert.equal(page.tableChoices(updated).at(-1).value, '排位成绩');
  }
});
const source = fs.readFileSync('entry/src/main/ets/domain/ChampionshipHistory.ets', 'utf8')
  .replace(/^import .*;\r?$/gm, '').replace(/\bexport\s+/g, '');
const history = vm.runInNewContext(`${stripTypeScriptTypes(source)}\nChampionshipHistory`);
const files = fs.readdirSync(directory);
const load = (season) => history.read(fs.readFileSync(`${directory}/f1-${season}.json`, 'utf8'), 'F1', season);

test('validated F1DB archive has all 77 seasons and their published result and standings rows', () => {
  const seasons = Array.from(history.seasons('F1', files));
  assert.equal(seasons[0], '2026');
  assert.equal(seasons.at(-1), '1950');
  assert.equal(seasons.length, 77);
  const all = seasons.flatMap(season => Array.from(load(season).rounds));
  assert.equal(all.length, 1170);
  assert.equal(all.flatMap(round => Array.from(round.sessions)).length, 4933);
  assert.equal(all.reduce((count, round) => count + round.sessions.reduce((n, session) => n + session.rows.length, 0), 0), 113582);
  assert.ok(load('2026').rounds.every(round => round.sessions.some(session => session.id === 'qualifying' && session.rows.length > 0)));
  assert.equal(all.reduce((count, round) => count + round.standings.reduce((n, table) => n + table.rows.length, 0), 0), 32405);
  assert.equal(load('1950').rounds[0].sessions[0].rows[0].id, 'nino-farina');
  assert.equal(load('2026').rounds.at(-1).date, '2026-11-22');
});

test('missing historic championship and shared constructor identities retain their original meaning', () => {
  assert.ok(load('1957').rounds.every(round => round.standings.length === 1));
  assert.equal(load('1958').rounds[0].standings.length, 2);
  const [first, second] = load('1960').rounds;
  const cooper = second.standings[1].rows.find(row => row.id === 'cooper:maserati');
  assert.match(cooper.name, /Maserati/);
  assert.equal(history.movement(cooper, first.standings[1]).position, -1);
  const a = { id: 'x', name: 'Test', position: '5', points: 1.5 };
  const prior = { title: 'Driver', rows: [{ ...a, position: '4', points: 2.75 }] };
  assert.equal(history.movement(a, prior).points, -1.25);
  assert.equal(history.movement({ ...a, id: 'other' }, prior).points, undefined);
});

test('resource discovery separates series and permits seasons spanning two calendar years', () => {
  const paths = ['racing-history/fe-2014-2015.json', 'fe-2014-2015.json', 'wec-2018-2019.json', 'fe-readme.json'];
  assert.deepEqual(Array.from(history.seasons('FE', paths)), ['2014-2015']);
  assert.deepEqual(Array.from(history.seasons('IndyCar', paths)), []);
  assert.throws(() => history.read(JSON.stringify(load('1950')), 'F2', '2017'), /历史赛季数据无效/);
});

test('every classified F1 round has a matching local circuit and race date, including the 2002 calendar', () => {
  const calendars = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/f1-calendar-details.json', 'utf8'));
  for (const season of history.seasons('F1', files)) {
    for (const round of load(season).rounds) {
      const detail = calendars[season][round.number];
      assert.equal(detail.number, round.number);
      assert.ok(detail.name.trim());
      assert.equal(detail.date, round.date, `${season}/${round.number}`);
      assert.ok(detail.circuit.trim());
      assert.equal(detail.sessions.find(s => s.title === '正赛').start.slice(0, 10), round.date);
      for (const session of detail.sessions) {
        assert.match(session.start, /^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}:00Z)?$/);
      }
    }
  }
  const rounds = Object.values(calendars['2002']);
  assert.equal(rounds.length, 17);
  assert.equal(rounds[0].circuit, 'Albert Park Circuit');
  assert.deepEqual(rounds[0].sessions, [{ title: '正赛', start: '2002-03-03' }]);
  assert.match(rounds[16].circuit, /Suzuka/);
  assert.equal(rounds[16].date, '2002-10-13');
  const classified = new Set(load('2026').rounds.map(round => round.number));
  const remaining = Object.values(calendars['2026']).filter(round => !classified.has(round.number));
  assert.deepEqual(remaining.map(round => round.number), [22, 23]);
  assert.match(remaining.at(-1).name, /Abu Dhabi/);
});

test('historical start times follow the source-local calendar and summer-time rules in force at that race', () => {
  const data=JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/f1-calendar-details.json'));
  const session=(year,round,name)=>data[year][round].sessions.find(s=>s.title===name);
  for (const [year,round,expected] of [[1950,1,'1950-05-13T14:00:00Z'],[2005,1,'2005-03-06T03:00:00Z'],
      [2005,9,'2005-06-19T18:00:00Z'],[2006,10,'2006-07-02T17:00:00Z'],[2009,17,'2009-11-01T13:00:00Z']]) {
    const race=session(year,round,'正赛');
    assert.equal(race.start,expected);
    assert.match(race.source,/^https:\/\/(?:corp\.formula1|toyotagazooracing)\.com\//);
  }
  assert.equal(session(2005,1,'第一节练习').start,'2005-03-04T00:00:00Z');
  assert.equal(session(2005,1,'第二节排位').start,'2005-03-05T23:00:00Z');
  assert.equal(session(2007,5,'第一节练习').start,'2007-05-24T08:00:00Z');
  for (const year of [2005,2006,2007,2008,2009]) for (const round of Object.values(data[year])) {
    const sourced=round.sessions.filter(s=>s.source?.includes('toyotagazooracing.com/'));
    assert.ok(sourced.length>=3,year+'/'+round.number);
    assert.deepEqual(sourced.map(s=>s.start),sourced.map(s=>s.start).sort());
  }
});

test('practice classifications stay separate on sprint weekends and preserve a session with no timed laps', () => {
  const rounds = load('2026').rounds;
  const practice = round => Array.from(round.sessions).filter(session => session.id.startsWith('free-practice-'));
  const china = practice(rounds.find(round => round.number === 2));
  assert.deepEqual(china.map(session => session.id), ['free-practice-1']);
  const vegas = rounds.find(round => round.number === 21);
  assert.match(vegas.practiceNotes['free-practice-1'], /无人做出计时圈/);
  const timed = practice(vegas);
  assert.deepEqual(timed.map(session => session.rows.length), [22, 22]);
  assert.deepEqual(timed.map(session => session.rows[0].time), ['1:47.272', '1:34.041']);
});

test('the 2007–2026 F1 calendar retains whole weekends, cross-midnight starts and announced changes', () => {
  const data = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/f1-calendar-details.json'));
  for (let year = 2007; year <= 2026; year++) {
    for (const round of Object.values(data[year])) {
      // Imola in 2020 ran a two-day programme with just one practice session.
      assert.ok(round.sessions.length >= (year === 2020 && round.number === 13 ? 3 : 5), year + '/' + round.number);
      const starts = round.sessions.map(s => s.start);
      assert.ok(starts.every(start => /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:00Z$/.test(start)));
      assert.deepEqual([...new Set(starts)].sort(), starts);
    }
  }
  const start = (year, round, title) => data[year][round].sessions.find(s => s.title === title)?.start;
  assert.equal(start(2010, 6, '练习赛 1'), '2010-05-13T08:00:00Z');
  assert.equal(start(2010, 16, '排位赛'), '2010-10-10T01:00:00Z');
  assert.equal(start(2013, 1, '排位赛续赛（Q2、Q3）'), '2013-03-17T00:00:00Z');
  assert.equal(start(2015, 16, '练习赛 2（取消）'), '2015-10-23T19:00:00Z');
  assert.equal(start(2017, 2, '练习赛 2（取消）'), '2017-04-07T06:00:00Z');
  assert.equal(start(2019, 17, '排位赛'), '2019-10-13T01:00:00Z');
  assert.equal(start(2023, 21, '练习赛 2'), '2023-11-17T10:30:00Z');
});
