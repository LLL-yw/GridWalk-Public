const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const raw = require('../entry/src/main/resources/rawfile/offline/series-wec-2026.json');
const ctx = vm.createContext({});
const source = readFileSync('entry/src/main/ets/domain/WecPlacePoints.ets', 'utf8')
  .replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');
vm.runInContext(stripTypeScriptTypes(source), ctx);
const calculate = vm.runInContext('wecPlaceAwards', ctx);

function withoutPoints(round) {
  const event = structuredClone(raw.events.find(e => e.round === round));
  for (const row of event.classification) {
    delete row.driverPoints;
    delete row.points;
  }
  return event;
}

for (const [round, winner] of [[1,25],[3,50],[8,25]]) {
  test('WEC 2026 R' + round + ' computes both winning crews before any score is published', () => {
    const event = withoutPoints(round);
    const awards = calculate(event, 2026);
    for (const group of ['HYPERCAR','LMGT3']) {
      const first = event.classification.find(row => row.className === group && row.wecSeasonEntry);
      for (const name of first.drivers) {
        const award = awards.find(a => a.name === name && a.group === group);
        assert.equal(award?.points, winner, name);
        assert.equal(award.estimated, true);
      }
    }
    assert.ok(awards.length > 35);
    for (const guest of event.classification.filter(row => row.wecSeasonEntry === false || row.className === 'LMP2')) {
      assert.ok(!awards.some(a => guest.drivers.includes(a.name) && a.group === guest.className));
    }
  });
}

test('WEC only confirmed drivers in each car receive its class points and a correction replaces one driver', () => {
  const event = withoutPoints(8);
  const car = event.classification[0];
  car.wecEligibleDrivers = car.drivers.slice(0,2);
  car.driverPoints = [{name:car.drivers[0],points:0}];
  let awards = calculate(event, 2026);
  assert.equal(awards.find(a => a.name === car.drivers[0]).points, 0);
  assert.equal(awards.find(a => a.name === car.drivers[0]).estimated, undefined);
  assert.equal(awards.find(a => a.name === car.drivers[1]).points, 25);
  assert.equal(awards.find(a => a.name === car.drivers[2]), undefined);
  event.wecPointsFactor = undefined;
  awards = calculate(event, 2026);
  assert.equal(awards.length, 1);
});

test('unknown car eligibility holds only the affected class, explicit reduced points use the matching scale', () => {
  const event = withoutPoints(8);
  event.classification[0].wecSeasonEntry = undefined;
  event.wecRaceHours = 8;
  event.wecPointsFactor = .5;
  const awards = calculate(event, 2026);
  assert.ok(!awards.some(a => a.group === 'HYPERCAR'));
  assert.equal(awards.find(a => a.group === 'LMGT3').points,19);
  event.status = 'scheduled';
  assert.equal(calculate(event,2026).length,0);
});
