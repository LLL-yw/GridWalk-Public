const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function load(files) {
  const context = vm.createContext({});
  for (const file of files) {
    const source = fs.readFileSync('entry/src/main/ets/' + file, 'utf8').replace(/^import .*;\r?$/gm, '');
    vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
  }
  return context;
}

function race(round, circuit, date, start) {
  return { id: `2026-${round}`, season: 2026, round, name: circuit, country: 'X', circuit, circuitId: circuit,
    date, startAtUtc: start, sessions: [{ id: 'race', label: '正赛', type: 'race', startAtUtc: start }] };
}

test('postpone, cancel, add and renumber keep the circuit identity', () => {
  const context = load(['domain/F1Models.ets', 'domain/CalendarRevision.ets']);
  const CalendarRevision = vm.runInContext('CalendarRevision', context);
  const now = Date.parse('2026-06-01T00:00:00Z');
  const previous = [race(1, 'albert_park', '2026-03-16', '2026-03-16T04:00:00Z'), race(2, 'shanghai', '2026-03-23', '2026-03-23T07:00:00Z')];
  const next = [
    race(1, 'albert_park', '2026-03-30', '2026-03-30T04:00:00Z'),
    race(3, 'suzuka', '2026-09-06', '2026-09-06T05:00:00Z')
  ];
  const plan = CalendarRevision.apply(previous, next, now);
  assert.equal(plan.races[0].status, 'rescheduled');
  assert.equal(plan.actions[0].action, 'update');
  assert.equal(plan.actions[0].identity, '2026:albert_park');
  assert.equal(plan.races.find(item => item.circuitId === 'suzuka').status, 'scheduled');
  assert.equal(plan.actions.find(item => item.identity === '2026:suzuka').action, 'add');
  const cancelled = plan.races.find(item => item.circuitId === 'shanghai');
  assert.equal(cancelled.status, 'cancelled');
  assert.equal(plan.actions.find(item => item.identity === '2026:shanghai').action, 'cancel');
  const renumbered = CalendarRevision.apply([race(4, 'monaco', '2026-06-07', '2026-06-07T13:00:00Z')],
    [race(5, 'monaco', '2026-06-07', '2026-06-07T13:00:00Z')], now);
  assert.equal(renumbered.actions[0].action, 'update');
  assert.equal(renumbered.actions[0].previousRound, 4);
  assert.equal(renumbered.actions[0].round, 5);
});

test('an exported calendar keeps the circuit UID when the round changes and cancels a dropped session', () => {
  const context = load(['domain/CalendarReminder.ets', 'domain/WeekendCalendar.ets']);
  const WeekendCalendar = vm.runInContext('WeekendCalendar', context);
  const now = Date.parse('2026-03-01T00:00:00Z');
  const source = { series: 'F1', season: 2026, round: 5, weekendId: '2026-5', circuitId: 'monaco', name: '摩纳哥',
    circuit: 'Monaco', dates: '', demo: false, historical: false, provenance: 'fixture', notes: [],
    sessions: [
      { id: 'race', label: '正赛', startAtUtc: '2026-06-07T13:00:00Z' },
      { id: 'sprint', label: '冲刺赛', startAtUtc: '2026-06-06T13:00:00Z', cancelled: true }
    ] };
  const file = WeekendCalendar.build(source, now);
  assert.match(file.content, /UID:f1\.2026\.monaco\.race@harf1\.local/);
  assert.match(file.content, /UID:f1\.2026\.monaco\.sprint@harf1\.local/);
  assert.match(file.content, /STATUS:CANCELLED/);
  assert.equal(file.events, 2);
  source.round = 9; source.weekendId = '2026-9';
  const moved = WeekendCalendar.build(source, now);
  assert.match(moved.content, /UID:f1\.2026\.monaco\.race@harf1\.local/);
});
