const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const source = ['RegionalPlacePoints', 'FeManufacturerPoints'].map(file =>
  fs.readFileSync('entry/src/main/ets/domain/' + file + '.ets', 'utf8')
    .replace(/^import .*;\r?$/gm, '').replace(/export /g, '')).join('\n');
const project = vm.runInNewContext(stripTypeScriptTypes(source) + '\nfeManufacturerAwards');
const raw = 'entry/src/main/resources/rawfile/';
function season(year) {
  return JSON.parse(fs.readFileSync(raw + 'offline/series-fe-' + (year - 1) + '-' + year + '.json'));
}
function result(event, retainBonus = false) {
  const stripped = structuredClone(event);
  delete stripped.manufacturerPoints;
  if (!retainBonus) { delete stripped.qualifyingClassification; }
  for (const r of stripped.classification) {
    delete r.points;
    delete r.pointsPublished;
    delete r.roundPoints;
    if (!retainBonus) {
      delete r.polePoints;
      delete r.fastestLapPoints;
    }
  }
  return stripped;
}

for (const year of [2024, 2025, 2026]) {
  test('every FE manufacturer matches published race increments in season ending ' + year, () => {
    const meeting = season(year);
    const archive = JSON.parse(fs.readFileSync(raw + 'points-trends/fe-' + (year - 1) + '-' + year + '.json'));
    const { rows } = archive.tables.find(table => table.kind === 'manufacturers');
    for (const [i, event] of meeting.events.entries()) {
      const awards = project(result(event, year === 2024), year);
      for (const row of rows) {
        const expected = row.values[i] - (i ? row.values[i - 1] : 0);
        const award = awards.find(a => a.name.toLowerCase() === row.name.toLowerCase());
        const message = year + ' ' + event.name + ' R' + event.round + ' ' + row.name;
        assert.ok(award, message);
        assert.equal(award.points, expected, message);
        if (event.manufacturerPoints) {
          assert.equal(event.manufacturerPoints.find(a => a.name === award.name).points, expected, message);
        }
      }
    }
    assert.equal(meeting.standings.find(t => t.table === 'manufacturers').throughEventId, meeting.events.at(-1).id);
  });
}

test('an unknown customer preserves only proven higher positions and gets no invented powertrain', () => {
  const event = result(season(2026).events[0]);
  event.classification[2].team = 'Unregistered';
  const awards = project(event, 2026);
  assert.equal(awards.reduce((sum, a) => sum + a.points, 0), 25 + 18);
  assert.ok(awards.every(a => a.partial));
  event.classification[1].position = 1;
  assert.equal(project(event, 2026).length, 0);
});

test('S10 missing bonuses gives confirmed base points immediately; S13 changes Andretti powertrain', () => {
  const trophy = result(season(2024).events[0]);
  const awards = project(trophy, 2024);
  assert.ok(awards.every(a => a.partial));
  assert.equal(awards.find(a => a.name === 'PORSCHE').points, 27);
  const gen4 = result(season(2026).events[0]);
  gen4.classification = gen4.classification.slice(0, 3);
  for (const [i, team] of ['Andretti Formula E', 'Opel GSE Formula E Team', 'Fortescue Zero Racing'].entries()) {
    gen4.classification[i].team = team;
  }
  assert.deepEqual(Array.from(project(gen4, 2027), a => [a.name, a.points]),
    [['NISSAN',25], ['STELLANTIS',18], ['JAGUAR',15]]);
  assert.equal(project(gen4, 2023).length, 0);
  gen4.sessions = [{id:'qualifying', status:'completed'}];
  assert.equal(project(gen4, 2027).length, 0);
});

test('FE reduced points require evidence for green laps and race distance', () => {
  const event = result(season(2026).events[0]);
  event.classification[0].laps = 5;
  assert.equal(project(event, 2026).length, 0);
  event.greenFlagLaps = 2;
  const half = project(event, 2026);
  assert.equal(half.reduce((sum, a) => sum + a.points, 0), 50);
});


test('an explicitly unclassified car printed with a dash does not hide a confirmed manufacturer zero', () => {
  const event = result(season(2026).events.find(e => e.round === 11));
  for (const row of event.classification) {
    if (row.result.toLowerCase() === 'not classified') { row.positionText = '—'; }
  }
  assert.ok(event.classification.some(r => r.positionText === '—'));
  const awards = project(event, 2026);
  assert.equal(awards.find(a => a.name === 'NISSAN').points, 0);
  assert.ok(awards.every(a => !a.partial));
});
