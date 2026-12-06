const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function load(filename, context = vm.createContext({ console })) {
  const source = fs.readFileSync(`entry/src/main/ets/data/${filename}.ets`, 'utf8');
  const script = stripTypeScriptTypes(source.replace(/^import .*;\r?$/gm, ''), { mode: 'strip' });
  return vm.runInContext(script.replace(/\bexport\s+/g, '') + `\n${filename}`, context);
}

test('upcoming calendars preserve announced round counts and the Formula E November revision', () => {
  const archive = load('RacingArchive');
  for (const [series, total] of Object.entries({ F1: 24, F2: 14, F3: 10, WEC: 9, FE: 21, IndyCar: 17 })) {
    const rounds = archive.upcoming(series);
    assert.equal(rounds.length, total);
    assert.ok(rounds.every((row, index) => row.round === index + 1 && row.winners.length === 0));
    if (series !== 'F1') {
      const published = require('../backend/published-calendars.json')[series.toLowerCase() + '/2027'];
      assert.equal(published.source, rounds[0].source);
      assert.deepEqual(published.rounds, Array.from(rounds, r => [r.name, ...r.dates.split(' – ')]));
    }
  }
  const fe = archive.upcoming('FE');
  assert.equal(fe[0].dates, '2027-01-16');
  assert.equal(fe[4].dates, '2027-04-03');
  assert.equal(fe[5].dates, '2027-04-16');
  assert.equal(archive.upcoming('F1')[5].dates, '2027-04-30 – 2027-05-02');
  assert.equal(archive.previous('FE')[0].dates, '2025-12-06');
  assert.match(archive.previous('FE')[10].source, /round=11-sanya-fenghuang-international-apt/);
  assert.match(archive.previous('WEC')[7].classification[2], /#51/);
  assert.equal(archive.previous('IndyCar')[15].dates, '2026-08-29 – 2026-08-30');
  assert.equal(archive.juniorWinners('F2', 2026, 12).length, 3);
  assert.equal(archive.juniorWinners('F2', 2026, 13).length, 0);
  assert.equal(archive.juniorWinners('F3', 2025, 9).length, 0);
  assert.equal(archive.notStarted(fe[0].dates, Date.parse('2026-11-15T00:00:00Z')), true);
  assert.equal(archive.notStarted(fe[0].dates, Date.parse('2027-01-17T00:00:00Z')), false);
  assert.deepEqual(Array.from(archive.f1CalendarYears(Date.parse('2029-01-01T00:00:00Z'))), [2027, 2028, 2029, 2030]);
  assert.deepEqual(Array.from(archive.f1CalendarYears(Date.parse('2026-11-19T00:00:00Z'))), [2027]);
});

test('calendar-only updates preserve other seasons and retain last valid rows after failures', async () => {
  const stored = new Map();
  const revisions = new Map();
  let writeFails = false;
  let calls = 0;
  let races = [];
  let closedQueries = 0;
  const database = {
    async executeSql(sql) {
      assert.match(sql, /^CREATE TABLE/);
    },
    async createTransaction() {
      const pending = [];
      return {
        async execute(sql, values) {
          if (sql.includes('REVISION')) { pending.push(() => revisions.set(values[0], values[2])); }
          else {
            if (writeFails) throw Error('write failed');
            pending.push(() => stored.set(values[0], values[1]));
          }
        },
        async commit() { pending.forEach(apply => apply()); },
        async rollback() { pending.length = 0; }
      };
    },
    async querySql(sql, [year]) {
      return { goToFirstRow: () => stored.has(year), getString: () => stored.get(year), close() { closedQueries++; } };
    }
  };
  const context = vm.createContext({
    console,
    relationalStore: { getRdbStore: async () => database, SecurityLevel: { S1: 1 } },
    JolpicaDataSource: class { async loadCalendar() { calls++; return races; } }
  });
  const archive = load('F1CalendarArchive', context);
  const race = (year, name) => ({ season: year, round: 1, name, date: `${year}-03-14`, startAtUtc: '', sessions: [] });
  races = [race(2027, 'Old schedule')];
  await Promise.all([archive.refresh({}, 2027), archive.refresh({}, 2027)]);
  assert.equal(calls, 1);
  races = [race(2028, 'New season')];
  await archive.refresh({}, 2028);
  races = [];
  await assert.rejects(archive.refresh({}, 2027), /不完整/);
  writeFails = true;
  races = [race(2027, 'Revised schedule')];
  await assert.rejects(archive.refresh({}, 2027), /write failed/);
  assert.equal((await archive.read({}, 2027)).races[0].name, 'Old schedule');
  assert.equal((await archive.read({}, 2028)).races[0].name, 'New season');
  assert.equal(revisions.size, 0);
  writeFails = false;
  await archive.refresh({}, 2027);
  assert.equal((await archive.read({}, 2027)).races[0].name, 'Revised schedule');
  assert.equal(JSON.parse(revisions.get(2027)).races[0].name, 'Old schedule');
  assert.equal(closedQueries, 7);
});
