const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const source = fs.readFileSync('entry/src/main/ets/domain/FormulaPlacePoints.ets', 'utf8').replace(/\bexport /g, '');
const calculate = vm.runInNewContext(stripTypeScriptTypes(source) + '\nformulaPlacePoints;');
const base = 'entry/src/main/resources/rawfile/';

test('only finishing positions earn formula placement points; bonuses remain separate', () => {
  assert.equal(calculate('F1', 2026, 'sprint', '2'), 7);
  assert.equal(calculate('F2', 2026, 'sprint-race', '2'), 8);
  assert.equal(calculate('F3', 2026, 'sprint-race', '2'), 9);
  assert.equal(calculate('F2', 2026, 'feature-race-ii', 1), 25);
  assert.equal(calculate('F1', 2026, 'race', 8, '', undefined, 2), 3);
  assert.equal(calculate('F2', 2026, 'sprint-race', 8, '', undefined, 2), 0.5);
  assert.equal(calculate('F3', 2026, 'feature-race', 2, 'DSQ'), 0);
  assert.equal(calculate('F1', 2026, 'sprint-qualifying', 1), undefined);
  assert.equal(calculate('F1', 2003, 'race', 1), undefined);
  assert.equal(calculate('F3', 2026, 'sprint-race', 1, '', { shortened: true }), undefined);
  assert.equal(calculate('F1', 2026, 'race', 1, '', { completedLaps: 1 }), 0);
  assert.equal(calculate('F2', 2026, 'feature-race', 1, '', { completedLaps: 12, scheduledLaps: 35, greenLaps: 1 }), 0);
});

test('FIA distance thresholds select the appropriate per-session table', () => {
  for (const [laps, expected] of [[2, 6], [5, 13], [10, 19], [15, 25]]) {
    const distance = { completedLaps: laps, scheduledLaps: 20, greenLaps: 2 };
    assert.equal(calculate('F1', 2026, 'race', 1, '', distance), expected);
    assert.equal(calculate('F2', 2026, 'feature-race', 1, '', distance), expected);
    assert.equal(calculate('F1', 2026, 'sprint', 1, '', distance), laps < 10 ? 0 : 8);
  }
});

test('Melbourne 2026 F3 sprint without any points uses the seven of twenty lap classification', () => {
  const doc = JSON.parse(fs.readFileSync(base + 'offline/series-f3-2026.json'));
  const race = doc.events.find(e => e.id === 'f3:2026:melbourne:sprint-race');
  assert.equal(race.distance.completedLaps, 7);
  assert.equal(race.distance.scheduledLaps, 20);
  assert.ok(race.distanceSource.endsWith('.pdf'));
  for (const row of race.classification.filter(r => r.position > 0)) {
    const published = row.points ?? 0;
    delete row.points;
    assert.equal(calculate('F3', 2026, 'sprint-race', row.position, row.result, race.distance), published);
  }
});
