const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const spec = JSON.parse(fs.readFileSync('shared/season-window.json', 'utf8'));
const source = fs.readFileSync('entry/src/main/ets/domain/SeasonWindow.ets', 'utf8').replace(/^import .*;\r?$/gm, '');
const context = vm.createContext({});
vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
const SeasonWindow = vm.runInContext('SeasonWindow', context);

test('app and backend read the same first years and plus-one upper bound', () => {
  assert.equal(spec.upperOffset, 1);
  for (const series of ['F1', 'F2', 'F3']) {
    assert.equal(SeasonWindow.firstYear(series), spec.series[series].first);
  }
  const now = Date.parse('2026-11-19T00:00:00Z');
  assert.equal(SeasonWindow.lastYear(now), 2027);
  assert.equal(SeasonWindow.currentSeason(now), 2026);
  assert.equal(SeasonWindow.contains('F1', 2028, now), false);
  assert.equal(SeasonWindow.contains('F1', 2027, now), true);
  assert.equal(SeasonWindow.contains('F2', 2016, now), false);
  assert.equal(SeasonWindow.contains('F2', 2017, now), true);
  assert.equal(SeasonWindow.contains('F3', 2018, now), false);
  assert.equal(SeasonWindow.contains('F3', 2019, now), true);
  assert.match(SeasonWindow.predecessorNote('F2'), /GP2/);
  assert.match(SeasonWindow.predecessorNote('F3'), /GP3/);
  assert.equal(SeasonWindow.predecessorNote('F1'), '');
  const decades = SeasonWindow.decades(SeasonWindow.years('F1', now));
  assert.equal(decades[0], 2020);
  assert.equal(decades.at(-1), 1950);
  assert.deepEqual(Array.from(SeasonWindow.yearsInDecade('F1', 1950, now)), [1959, 1958, 1957, 1956, 1955, 1954, 1953, 1952, 1951, 1950]);
});
