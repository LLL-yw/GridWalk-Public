const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const context = vm.createContext({});
let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/domain/RaceSchedule.ets'), 'utf8');
source = source.replace(/^import .*;\r?$/gm, '');
source = stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, '');
vm.runInContext(source, context);
const RaceSchedule = vm.runInContext('RaceSchedule', context);
const now = Date.parse('2026-10-14T12:00:00Z');
const race = (id, round, time, date) => ({ id, round, startAtUtc: time, date });

test('future date-only race is eligible and never gets an invented midnight start', () => {
  const pending = race('pending', 18, '', '2026-10-14');
  const later = race('later', 19, '2026-10-21T12:00:00Z', '2026-10-21');
  assert.equal(RaceSchedule.next([later, pending], now), pending);
  assert.equal(pending.startAtUtc, '');
});

test('past calendar dates are excluded but legacy undated races stay unknown', () => {
  const past = race('past-date', 17, '', '2026-10-13');
  assert.equal(RaceSchedule.next([past], now), undefined);
  const undated = race('legacy', 18, '', undefined);
  assert.equal(RaceSchedule.next([past, undated], now), undated);
});

test('published chronology wins over unknown dates without sorting or mutating the cache', () => {
  const later = Object.freeze(race('later', 19, '2026-10-21T12:00:00Z', '2026-10-21'));
  const next = Object.freeze(race('next', 18, '2026-10-20T12:00:00Z', '2026-10-20'));
  const undated = Object.freeze(race('unknown', 20, '', undefined));
  const data = Object.freeze([later, undated, next]);
  const before = JSON.stringify(data);
  assert.equal(RaceSchedule.next(data, now), next);
  assert.equal(JSON.stringify(data), before);
  assert.equal(RaceSchedule.next([next], Date.parse(next.startAtUtc)), next);
});

test('date-only eligibility uses UTC calendar boundary while countdown remains unpublished', () => {
  const pending = race('tomorrow', 18, '', '2026-10-15');
  assert.equal(RaceSchedule.next([pending], Date.parse('2026-10-14T23:59:59Z')), pending);
  assert.equal(RaceSchedule.next([pending], Date.parse('2026-10-16T00:00:00Z')), undefined);
  assert.equal(pending.startAtUtc, '');
});
