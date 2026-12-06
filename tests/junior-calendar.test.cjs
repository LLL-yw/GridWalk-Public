const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const source = require('../tools/junior-calendar/calendar-source.json');
const { render } = require('../tools/junior-calendar/generate.cjs');
const { extract, extractTimetable } = require('../tools/junior-calendar/fetch-sessions.cjs');
const root = path.resolve(__dirname, '..');
const context = vm.createContext({});
const actual = fs.readFileSync(path.join(root, 'entry/src/main/ets/data/JuniorCalendar.ets'), 'utf8');
vm.runInContext(stripTypeScriptTypes(actual.replace(/^import .*;\r?$/gm, ''), { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
const Calendar = vm.runInContext('JuniorCalendar', context);
function get(series, year) { return Calendar.getSeason(series, year); }

test('all four verified seasons retain distinct official round counts and dates', () => {
  for (const [series, year, count] of [['F2', 2025, 14], ['F3', 2025, 10], ['F2', 2026, 14], ['F3', 2026, 9]]) {
    const season = get(series, year);
    assert.equal(season.rounds.length, count);
    assert.equal(season.series, series);
    assert.equal(season.season, year);
    assert.equal(season.verifiedAt, year === 2026 ? '2026-11-27' : '2026-11-06');
    assert.deepEqual(Array.from(season.rounds, round => round.round), Array.from({ length: count }, (_, index) => index + 1));
  }
  assert.equal(get('F2', 2025).rounds[0].startDate, '2025-03-14');
  assert.equal(get('F2', 2026).rounds[0].startDate, '2026-03-06');
  assert.equal(get('F3', 2025).rounds.at(-1).circuitId, 'monza');
  assert.equal(get('F3', 2026).rounds.at(-1).circuitId, 'madring');
});

test('2026 changes override stale inaugural calendar announcements', () => {
  const f2 = get('F2', 2026).rounds;
  assert.deepEqual(Array.from(f2.slice(1, 3), round => round.circuitId), ['miami', 'villeneuve']);
  assert.equal(f2.some(round => ['bahrain', 'jeddah'].includes(round.circuitId)), false);
  assert.equal(get('F3', 2026).rounds.some(round => round.circuitId === 'bahrain'), false);
  const baku = f2.find(round => round.circuitId === 'baku');
  assert.equal(baku.startDate, '2026-09-24');
  assert.equal(baku.endDate, '2026-09-26', 'Baku runs Thursday to Saturday, not the usual Friday to Sunday');
});

test('every round is chronological, has valid local dates, official provenance and exact circuit coverage', () => {
  const maps = fs.readFileSync(path.join(root, 'entry/src/main/ets/data/CircuitCatalog.ets'), 'utf8');
  const ids = new Set([...maps.matchAll(/\{ id: '([^']+)'/g)].map(match => match[1]));
  const allIds = new Set();
  for (const season of source.seasons) {
    let previousEnd = '';
    for (const round of season.rounds) {
      assert.ok(ids.has(round.circuitId), `${round.id} must use an exact existing circuit ID`);
      assert.equal(allIds.has(round.id), false);
      allIds.add(round.id);
      assert.ok(round.startDate > previousEnd);
      for (const date of [round.startDate, round.endDate]) {
        assert.match(date, new RegExp(`^${season.season}-\\d{2}-\\d{2}$`));
        assert.equal(new Date(date).toISOString().slice(0, 10), date);
      }
      assert.ok(round.startDate <= round.endDate);
      assert.ok(Date.parse(round.endDate) - Date.parse(round.startDate) <= 3 * 86400000);
      assert.equal(new URL(round.sourceUrl).host, season.season === 2025 ? 'www.fia.com' :
        season.series === 'F2' ? 'www.fiaformula2.com' : 'www.fiaformula3.com');
      previousEnd = round.endDate;
    }
  }
});

test('all 23 current-season rounds include 99 verified UTC starts independent of the archive', () => {
  const detailed = source.seasons.filter(season => season.season === 2026).flatMap(season => season.rounds);
  assert.equal(detailed.length, 23);
  assert.equal(detailed.reduce((sum, round) => sum + round.sessions.length, 0), 99);
  for (const round of detailed) {
    const expected = ['f2-2026-baku', 'f3-2026-madrid'].includes(round.id) ? 6 :
      round.id.endsWith('-monte-carlo') || round.id === 'f3-2026-monza' ? 5 : 4;
    assert.equal(round.sessions.length, expected, round.id);
    assert.equal(new Set(round.sessions.map(session => session.id)).size, expected);
    assert.ok(round.timeZone);
    for (const session of round.sessions) {
      assert.match(session.startAtUtc, /Z$/);
      assert.equal(new Date(session.startAtUtc).toISOString(), session.startAtUtc);
      const parts = Object.fromEntries(new Intl.DateTimeFormat('en-GB', {timeZone: round.timeZone,
        year:'numeric', month:'2-digit', day:'2-digit'}).formatToParts(new Date(session.startAtUtc)).map(p=>[p.type,p.value]));
      const localDate = `${parts.year}-${parts.month}-${parts.day}`;
      assert.ok(localDate >= round.startDate && localDate <= round.endDate, `${round.id}: circuit date, not UTC date`);
    }
  }
  assert.equal(detailed.find(r => r.id === 'f2-2026-baku').sessions[0].startAtUtc, '2026-09-24T06:00:00.000Z');
  assert.equal(detailed.find(r => r.id === 'f3-2026-madrid').sessions[0].startAtUtc, '2026-09-11T07:55:00.000Z');
  assert.equal(get('F2', 2026).rounds[0].sessions[0].startAtUtc, '2026-03-05T23:00:00.000Z');
});

test('2025 historical plans retain 99 original-year starts, grouped qualifying, revisions and official abnormal-session notes', () => {
  const f2=get('F2',2025);const f3=get('F3',2025);
  assert.equal(f2.timingKind,'fia-timetable-archive');assert.equal(f3.timingKind,'fia-timetable-archive');
  assert.equal(f2.rounds.reduce((n,r)=>n+r.sessions.length,0),57);
  assert.equal(f3.rounds.reduce((n,r)=>n+r.sessions.length,0),42);
  assert.equal(f2.rounds[0].sessions[0].startAtUtc,'2025-03-13T23:00:00.000Z');
  assert.equal(f2.rounds[0].sessions.at(-1).cancelled,true);
  assert.match(f2.rounds[0].sessions.at(-1).note,/取消/);
  const monaco=f3.rounds.find(r=>r.circuitId==='monaco');
  assert.equal(monaco.sessions[0].startAtUtc,'2025-05-22T11:10:00.000Z');
  assert.deepEqual(Array.from(monaco.sessions.slice(1,3),s=>s.id),['qualifying-a','qualifying-b']);
  const spa=f3.rounds.find(r=>r.circuitId==='spa');
  assert.equal(spa.sessions[0].startAtUtc,'2025-07-25T12:00:00.000Z');
  assert.equal(spa.sessions[1].startAtUtc,'2025-07-25T17:10:00.000Z');
  assert.match(spa.sessions.at(-1).note,/红旗后未恢复/);
  assert.equal(spa.sessions.at(-1).cancelled,undefined,'retain classification semantics instead of inventing a cancellation');
  assert.deepEqual(Array.from(f3.rounds.at(-1).sessions.slice(1,3),s=>s.startAtUtc),
    ['2025-09-05T13:00:00.000Z','2025-09-05T13:20:00.000Z']);
  f2.rounds[0].sessions.at(-1).note='changed';f2.rounds[0].sessions.at(-1).cancelled=false;
  assert.equal(get('F2',2025).rounds[0].sessions.at(-1).cancelled,true);
  assert.match(get('F2',2025).rounds[0].sessions.at(-1).note,/取消/);
});

test('reads are fully independent at season, round and session depth', () => {
  const first = get('F3', 2026);
  const last = first.rounds.at(-1);
  last.sessions[0].label = 'mutated';
  last.startDate = '2026-01-01';
  first.rounds.pop();
  first.sourceUrl = 'mutated';
  const again = get('F3', 2026);
  assert.equal(again.rounds.length, 9);
  assert.equal(again.rounds.at(-1).sessions[0].label, '练习赛');
  assert.equal(again.rounds.at(-1).startDate, '2026-09-11');
  assert.match(again.sourceUrl, /^https:\/\//);
  assert.equal(get('F2', 2026).rounds.length, 14);
});

test('unknown series and years stay unavailable instead of borrowing another calendar', () => {
  assert.equal(get('F2', 2024), undefined);
  assert.equal(get('F3', 2027), undefined);
  assert.equal(get('F1', 2026), undefined);
  assert.equal(get('F2', Number.NaN), undefined);
});

test('generated ArkTS matches reviewed local data without fetching on app launch', () => {
  assert.equal(actual, render());
  assert.doesNotMatch(actual, /http\.createHttp|fetch\(|Jolpica|setInterval\(/);
});

function timetableHtml({ offset = '+02:00', utc = '2026-09-11T07:55:00.000Z', startDate = '2026-09-11' } = {}) {
  const round = get('F3', 2026).rounds.at(-1);
  const session = { session: 'Practice', shortName: 'Practice', startTime: '2026-09-11T09:55:00',
    gmtOffset: offset, timezone: 'Europe/Madrid' };
  const jsonLd = { '@type': 'SportsEvent', '@id': round.sourceUrl, startDate, endDate: round.endDate,
    subEvent: [{ '@id': `${round.sourceUrl}#Practice`, startDate: utc }] };
  return { round, html: `<script type="application/ld+json">${JSON.stringify(jsonLd)}</script>` +
    `<script>self.__next_f.push(${JSON.stringify([1, JSON.stringify({ sessions: [session] })])})</script>` };
}

test('retrieval rejects date changes, missing track offset and mislabeled JSON-LD timezone', () => {
  const valid = timetableHtml();
  assert.equal(extract(valid.html, valid.round)[0].startAtUtc, '2026-09-11T07:55:00.000Z');
  for (const options of [{ offset: '' }, { utc: '2026-09-11T09:55:00.000Z' }, { startDate: '2026-09-10' }]) {
    const invalid = timetableHtml(options);
    assert.throws(() => extract(invalid.html, invalid.round));
  }
});

const specialFixtures = require('./fixtures/junior-calendar-special.json');
function specialHtml(fixture) {
  const event = { '@type': 'SportsEvent', '@id': fixture.sourceUrl, startDate: fixture.startDate,
    endDate: fixture.endDate, subEvent: fixture.events };
  return `<script type="application/ld+json">${JSON.stringify(event)}</script>` +
    `<script>self.__next_f.push(${JSON.stringify([1, JSON.stringify({sessions: fixture.sessions})])})</script>`;
}

test('different sessions with the same placeholder start cannot verify each other', () => {
  const fixture = JSON.parse(JSON.stringify(specialFixtures[0]));
  fixture.sessions[2].startTime = fixture.sessions[1].startTime;
  fixture.events[2].startDate = fixture.events[1].startDate;
  const round = get('F2', 2026).rounds.find(r => r.id === fixture.id);
  assert.throws(() => extract(specialHtml(fixture), round), /Conflicting session starts/);
});

test('official grouped qualifying fixtures retain both groups and Thursday Monaco practice', () => {
  for (const fixture of specialFixtures) {
    const round = source.seasons.flatMap(s=>s.rounds).find(r=>r.id === fixture.id);
    const result = extractTimetable(specialHtml(fixture), round);
    assert.equal(result.sessions.length, 5);
    assert.equal(result.timeZone, round.timeZone);
    assert.deepEqual(result.sessions.slice(1,3).map(s=>s.id), ['qualifying-a','qualifying-b']);
    assert.deepEqual(result.sessions.slice(1,3).map(s=>s.label), ['排位赛 A 组','排位赛 B 组']);
    if (fixture.id.endsWith('-monte-carlo')) {
      assert.equal(result.sessions[0].startAtUtc.slice(0,10), '2026-06-04');
      const unreviewed = {...round}; delete unreviewed.publishedEventStartDate;
      assert.throws(()=>extract(specialHtml(fixture), unreviewed), /weekend dates differ/);
    }
  }
});
test('timezone validation rejects matching-but-wrong offset and UTC, missing zone and unknown session labels', () => {
  const round = get('F2',2026).rounds.find(r=>r.id === 'f2-2026-monte-carlo');
  const changed = JSON.parse(JSON.stringify(specialFixtures[0]));
  changed.sessions[0].gmtOffset = '+01:00';
  changed.events[0].startDate = '2026-06-04T14:00:00.000Z';
  assert.throws(()=>extract(specialHtml(changed),round), /timezone, offset/);
  for (const alter of [f=>delete f.sessions[0].timezone, f=>f.sessions[0].shortName='New format',
    f=>f.sessions[0].timezone='Invalid/Zone', f=>f.startDate='2026-06-06']) {
    const invalid=JSON.parse(JSON.stringify(specialFixtures[0])); alter(invalid);
    assert.throws(()=>extract(specialHtml(invalid),round));
  }
});
