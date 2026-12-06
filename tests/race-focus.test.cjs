const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const context = vm.createContext({});
for (const file of ['RaceSchedule', 'RaceFocus', 'SnapshotFreshness']) {
  const code = fs.readFileSync(`entry/src/main/ets/domain/${file}.ets`, 'utf8').replace(/^import .*;\r?$/gm, '');
  vm.runInContext(stripTypeScriptTypes(code, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
}
const { RaceFocus, RaceSchedule, SnapshotFreshness } = vm.runInContext('({RaceFocus,RaceSchedule,SnapshotFreshness})', context);
const race = (id, startAtUtc, sessions = [], date) => ({ id, startAtUtc, sessions, date });
const session = startAtUtc => ({ startAtUtc });
const current = race('current', '2026-11-08T17:00:00Z', [session('2026-11-06T14:00:00Z'), session('2026-11-07T17:00:00Z')]);
const next = race('next', '2026-11-15T17:00:00Z');
test('home retains current weekend during race start and allows explicit next-round browsing; widgets retain next-plan behavior', () => {
  const now = Date.parse('2026-11-08T18:00:00Z');
  const data = Object.freeze([Object.freeze(next), Object.freeze(current)]);
  const before = JSON.stringify(data);
  assert.equal(RaceFocus.select(data, now).selected.id, 'current');
  assert.equal(RaceFocus.select(data, now).label, '当前比赛周末');
  assert.equal(RaceFocus.select(data, now, true).selected.id, 'next');
  assert.equal(RaceSchedule.next(data, now).id, 'next');
  assert.equal(JSON.stringify(data), before);
});
test('practice and sprint days use the published first session; retention crosses UTC midnight but is bounded', () => {
  const data = [current, next];
  assert.equal(RaceFocus.select(data, Date.parse('2026-11-06T13:59:59Z')).current, undefined);
  assert.equal(RaceFocus.select(data, Date.parse('2026-11-06T14:00:00Z')).current.id, 'current');
  assert.equal(RaceFocus.select(data, Date.parse('2026-11-09T04:59:59Z')).current.id, 'current');
  assert.equal(RaceFocus.select(data, Date.parse('2026-11-09T05:00:00Z')).selected.id, 'next');
});
test('last race remains available during retention even when next is selected; ended/empty/undated calendars stay honest', () => {
  assert.equal(RaceFocus.select([current], Date.parse('2026-11-08T18:00:00Z'), true).selected.id, 'current');
  assert.equal(RaceFocus.select([current], Date.parse('2026-11-10T00:00:00Z')).selected, undefined);
  assert.equal(RaceFocus.select([], Date.now()).selected, undefined);
  const unknown = race('unknown', '', [], undefined);
  assert.equal(RaceFocus.select([unknown], Date.now()).selected.id, 'unknown');
  assert.equal(RaceFocus.select([unknown], Date.now()).label, '下一站');
});
test('date-only rounds retain a UTC calendar day without inventing event time; rescheduled source times control focus', () => {
  const pending = race('pending', '', [], '2026-11-08');
  const data = [pending, next];
  assert.equal(RaceFocus.select(data, Date.parse('2026-11-08T23:59:59Z')).current.id, 'pending');
  assert.equal(RaceFocus.select(data, Date.parse('2026-11-09T00:00:00Z')).selected.id, 'next');
  assert.equal(pending.startAtUtc, '');
  const moved = race('moved', '2026-11-09T17:00:00Z', [session('2026-11-06T14:00:00Z')]);
  assert.equal(RaceFocus.select([moved, next], Date.parse('2026-11-09T18:00:00Z')).current.id, 'moved');
});
test('freshness labels actual fetch age, 24-hour boundary, malformed and future clocks; demo never looks live', () => {
  const at = '2026-11-01T12:00:00Z'; const now = Date.parse(at);
  assert.equal(SnapshotFreshness.assess(at, now + 59000).label, '刚刚获取');
  assert.equal(SnapshotFreshness.assess(at, now + 3600000).label, '1 小时前获取');
  assert.equal(SnapshotFreshness.assess(at, now + 86400000 - 1).kind, 'recent');
  assert.equal(SnapshotFreshness.assess(at, now + 86400000).kind, 'stale');
  assert.equal(SnapshotFreshness.assess(at, now - 300001).kind, 'clock');
  assert.equal(SnapshotFreshness.assess('', now).kind, 'unknown');
  assert.equal(SnapshotFreshness.assess(at, now + 7 * 86400000, true).kind, 'demo');
});

test('a cancelled weekend is never featured as the current event', () => {
  const selection = RaceFocus.select([{ ...current, status: 'cancelled' }, next], Date.parse('2026-11-08T18:00:00Z'));
  assert.equal(selection.current, undefined);
  assert.equal(selection.selected.id, next.id);
});

test('a confirmed result ends the active weekend immediately, including a date-only round', () => {
  const now = Date.parse('2026-11-08T19:00:00Z');
  for (const finished of [current, race('pending', '', [], '2026-11-08')]) {
    const data = [{ ...finished, status: 'completed' }, next];
    assert.equal(RaceFocus.select(data, now).selected.id, next.id);
    assert.equal(RaceSchedule.next(data, now).id, next.id);
  }
});
