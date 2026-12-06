const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const src = fs.readFileSync('entry/src/main/ets/domain/RegionalPlacePoints.ets', 'utf8')
  .replace(/^import .*;\r?$/gm, '').replace(/export /g, '');
const points = vm.runInNewContext(stripTypeScriptTypes(src) + '\nregionalPlaceAwards');
function season(name) {
  return JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-' + name + '.json', 'utf8'));
}
function removeAwards(event) {
  const stripped = structuredClone(event);
  for (const r of stripped.classification) {
    r.points = 0;
    r.pointsPublished = false;
    for (const key of ['roundPoints','polePoints','duelPoints','fastestLapPoints','otherPoints']) delete r[key];
  }
  return stripped;
}

test('all seventeen 2025–26 FE races score classified places from the original grid distance before any points exist', () => {
  const events = season('fe-2025-2026').events;
  for (const event of events) {
    const stripped = removeAwards(event);
    const awards = points('FE', 2026, stripped);
    assert.equal(awards.length, event.classification.length, event.name);
    assert.equal(awards[0].points, 25);
    assert.equal(awards[1].points, 18);
    assert.equal(awards[10].points, 0);
  }
  const london = removeAwards(events.at(-1));
  const second = london.classification[1];
  for (const [revised, expected] of [[{polePoints:3},21], [{roundPoints:19},19], [{roundPoints:0},0]]) {
    Object.assign(second, revised);
    assert.equal(points('FE', 2026, london)[1].points, expected);
  }
});

test('FE short races require distance and green-flag evidence; places outside the points can be resolved early', () => {
  const race = removeAwards(season('fe-2025-2026').events.at(-1));
  race.classification[0].laps = 10;
  assert.equal(points('FE', 2026, race).some(r => r.name === race.classification[0].drivers[0]), false);
  race.greenFlagLaps = 2;
  assert.equal(points('FE', 2026, race)[0].points, 12.5);
  race.greenFlagLaps = 1;
  assert.equal(points('FE', 2026, race)[0].points, 0);
  race.greenFlagLaps = 3;
  race.classification[0].laps = 27;
  assert.equal(points('FE', 2026, race)[0].points, 25);
});

test('FE seasons outside the rule window still use published base points or the official round total', () => {
  const race = removeAwards(season('fe-2025-2026').events.at(-1));
  race.classification[0].pointsPublished = true;
  race.classification[0].points = 12.5;
  race.classification[1].roundPoints = 0;
  assert.deepEqual(Array.from(points('FE', 2020, race), r => r.points), [12.5, 0]);
});

test('IndyCar scores the printed finishing order including retirements, excluding exhibition, DNS and invented positions', () => {
  const monterey = season('indycar-2026').events.find(e => e.name.includes('Monterey'));
  const event = removeAwards(monterey);
  const awards = points('IndyCar', 2026, event);
  assert.equal(awards.length, event.classification.length);
  assert.deepEqual(Array.from(awards, r => r.points).slice(0, 12), [50,40,35,32,30,28,26,24,22,20,19,18]);
  assert.equal(awards.at(-1).points, 5);
  event.classification[0].pointsPublished = true;
  event.classification[0].points = 54;
  assert.equal(points('IndyCar', 2026, event)[0].points, 54);
  event.classification[0].points = 0;
  assert.equal(points('IndyCar', 2026, event)[0].points, 0);
  event.classification[2].result = 'Did not start';
  event.classification[4].positionText = '—';
  assert.equal(points('IndyCar', 2026, event).length, awards.length - 2);
  event.name += '（非积分）';
  assert.equal(points('IndyCar', 2026, event).length, 0);
});
