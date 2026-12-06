const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { stripTypeScriptTypes } = require('node:module');
const vm = require('node:vm');
const season = require('../entry/src/main/resources/rawfile/offline/series-wec-2026.json');
const previous = require('../entry/src/main/resources/rawfile/offline/series-wec-2025.json');
const context = vm.createContext({});
for (const name of ['WecPlacePoints', 'WecManufacturerPoints']) {
  const source = readFileSync('entry/src/main/ets/domain/' + name + '.ets', 'utf8')
    .replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');
  vm.runInContext(stripTypeScriptTypes(source), context);
}
const calculate = vm.runInContext('wecManufacturerAwards', context);

function withoutPublishedPoints(event) {
  const copy = structuredClone(event);
  delete copy.manufacturerPoints;
  for (const row of copy.classification) {
    delete row.driverPoints;
    delete row.points;
  }
  return copy;
}

for (const event of season.events) {
  test('WEC manufacturer standings replay against FIA, 2026 round ' + event.round, () => {
    const actual = calculate(withoutPublishedPoints(event), 2026);
    assert.equal(actual.length, 8);
    for (const expected of event.manufacturerPoints) {
      const award = actual.find(a => a.name === expected.name && a.group === expected.group);
      assert.equal(award?.points, expected.points, expected.name);
      // No final Hyperpole classification in the Fuji manifest. The base score is still available.
      assert.equal(award.partial, event.round === 6);
    }
    assert.ok(actual.every(a => a.group === 'HYPERCAR'));
  });
}

test('official cells reconcile to every manufacturer total and through-event in 2025 and 2026', () => {
  for (const data of [previous, season]) {
    const board = data.standings.find(t => t.table === 'manufacturers');
    assert.equal(board.throughEventId, data.events.at(-1).id);
    for (const row of board.rows) {
      const total = data.events.reduce((sum, e) => sum + e.manufacturerPoints.find(r => r.name === row.name).points, 0);
      assert.equal(total, row.points, row.name);
    }
  }
});

test('a full-season Team Cup pole has no manufacturer point; a guest pole passes to a season car', () => {
  const event = withoutPublishedPoints(season.events[2]);
  event.wecHyperpoleOrder = ['83', '15'];
  const privateer = calculate(event, 2026);
  assert.equal(privateer.find(a => a.name === 'BMW').points, 36);
  assert.equal(privateer.find(a => a.name === 'FERRARI').points, 20);
  assert.ok(privateer.every(a => !a.partial));
  event.wecHyperpoleOrder = ['101', '15'];
  const guest = calculate(event, 2026);
  assert.equal(guest.find(a => a.name === 'BMW').points, 37);
  const cadillac = event.classification.find(r => r.number === '101');
  delete cadillac.wecSeasonEntry;
  const unknown = calculate(event, 2026);
  assert.equal(unknown.find(a => a.name === 'BMW').points, 36);
  assert.ok(unknown.every(a => a.partial));
});

test('pole, interrupted races and incomplete classifications can be proven independently', () => {
  const event = withoutPublishedPoints(season.events.at(-1));
  delete event.wecPointsFactor;
  let actual = calculate(event, 2026);
  assert.equal(actual.length, 1);
  assert.equal(actual[0].name, 'FERRARI');
  assert.equal(actual[0].points, 1);
  assert.equal(actual[0].partial, true);
  event.wecPointsFactor = .5;
  actual = calculate(event, 2026);
  assert.equal(actual.find(a => a.name === 'FERRARI').points, 10.5);
  event.wecPointsFactor = 1;
  event.classification[1].positionText = '—';
  actual = calculate(event, 2026);
  assert.equal(actual.find(a => a.name === 'CADILLAC').points, 25);
  assert.equal(actual.find(a => a.name === 'CADILLAC').partial, true);
  assert.equal(actual.find(a => a.name === 'ALPINE'), undefined);
  assert.equal(calculate(event, 2024).length, 0);
  event.status = 'scheduled';
  assert.equal(calculate(event, 2026).length, 0);
});
