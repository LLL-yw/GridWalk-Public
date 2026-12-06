const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const season = require('../entry/src/main/resources/rawfile/offline/series-indycar-2026.json');
const archive = require('../backend/indycar_checked_points.json').manufacturerAwards['2026'];
const source = fs.readFileSync('entry/src/main/ets/domain/IndyManufacturerPoints.ets', 'utf8');
const calculate = vm.runInNewContext(stripTypeScriptTypes(source.replace(/^import .*;\r?$/gm, '')
  .replace(/\bexport\s+/g, ''), { mode: 'strip' }) + '\nindyManufacturerAwards');
const opener = season.events.find(e => e.id === 'indycar:2026:5515');
const amounts = (event, year = 2026) => Object.fromEntries(calculate(event, year).map(r => [r.name, r.points]));

test('2026 St Petersburg engine points use the four eligible race entries and actual combined qualifications', () => {
  const event = { ...opener, indyEnginePlaces: undefined, classification: opener.classification.map(r => ({ ...r, points: 0 })) };
  assert.deepEqual(amounts(event), { Honda: 87, Chevrolet: 76 });
  assert.ok(calculate(event, 2026).every(r => !r.partial));
  assert.deepEqual(amounts({ ...event, indyPoleNumber: undefined }), { Honda: 87, Chevrolet: 75 });
  assert.deepEqual(amounts({ ...event, status: 'scheduled' }), {});
  assert.deepEqual(amounts({ ...event, name: 'All-Star Race' }), {});
  assert.deepEqual(amounts(event, 2011), {});
});

test('unknown eligibility leaves a lower bound; disqualified engines surrender places but never winner bonuses', () => {
  const event = { ...opener, indyEnginePlaces: undefined, classification: opener.classification.slice(0, 4).map(r => ({ ...r })) };
  delete event.classification[0].indyEngineEligible;
  assert.deepEqual(amounts(event), { Honda: 32, Chevrolet: 76 });
  assert.ok(calculate(event, 2026).every(a => a.partial));
  event.classification[0].indyEngineEligible = false;
  assert.deepEqual(amounts(event), { Honda: 35, Chevrolet: 91 });
  event.classification[1].indyEngineEligible = false;
  assert.deepEqual(amounts(event), { Honda: 40, Chevrolet: 50 });
});

test('all 18 rounds replay against the recorded season and preserve the unresolved Indy 500 bonus', () => {
  const board = season.standings.find(t => t.table === 'manufacturers');
  assert.equal(board.throughEventId, archive.eventIds.at(-1));
  for (const [i, id] of archive.eventIds.entries()) {
    const event = season.events.find(e => e.id === id);
    assert.equal(event.round, i + 1);
    const awards = amounts(event);
    for (const maker of archive.rows) {
      const expected = i === 6 && maker.name === 'Honda' ? 87 : maker.awards[i];
      assert.equal(awards[maker.name], expected, id + ' ' + maker.name);
    }
  }
  assert.deepEqual(board.rows.map(r => r.points), [1571,1216]);
  const indy = season.events.find(e => e.id === archive.eventIds[6]);
  assert.deepEqual(amounts({ ...indy, indyMileageAwards: [{ name: 'Honda', points: 50 }] }), { Honda: 137, Chevrolet: 75 });
  const eligible = { ...indy.classification[0], indyEngineEligible: true, engineManufacturer: 'Honda' };
  assert.deepEqual(amounts({ ...indy, indyDayOneLeaderNumber: eligible.number, classification: [eligible, ...indy.classification.slice(1)],
    indyMileageAwards: [{ name: 'Honda', points: 50 }] }), { Honda: 138, Chevrolet: 75 });
});
