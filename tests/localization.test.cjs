'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const catalog = require('../tools/circuits/catalog.cjs');
const calendars = require('../tools/circuits/calendar-coverage.json');
const junior = require('../tools/junior-calendar/calendar-source.json');
const media = require('../tools/media/manifest.json');

const context = vm.createContext({ $r: name => name });
for (const filename of ['common/F1Names.ets', 'data/JolpicaParser.ets', 'data/RaceTitleArtwork.ets']) {
  let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
  source = source.replace(/^import .*;\r?$/gm, '');
  source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename }).replace(/\bexport\s+/g, '');
  vm.runInContext(source, context, { filename });
}
const { F1Names, JolpicaParser } = vm.runInContext('({ F1Names, JolpicaParser })', context);
const raceTitleArtwork = vm.runInContext('raceTitleArtwork', context);

test('Chinese display labels cover familiar drivers, teams and geographically stable rounds', () => {
  assert.equal(F1Names.driver('norris', 'Lando Norris'), '诺里斯');
  assert.equal(F1Names.driver('piastri', 'Oscar Piastri', 'zh'), '皮亚斯特里');
  assert.equal(F1Names.driver('tsunoda', 'Yuki Tsunoda'), '角田裕毅');
  assert.equal(F1Names.team('mclaren', 'McLaren'), 'McLaren');
  assert.equal(F1Names.team('mercedes', 'Mercedes'), 'Mercedes');
  assert.equal(F1Names.race('catalunya', 'Spanish Grand Prix'), '巴塞罗那站');
  assert.equal(F1Names.race('catalunya', 'Barcelona Grand Prix'), '巴塞罗那站');
  assert.equal(F1Names.race('madring', 'Spanish Grand Prix'), '马德里站');
  assert.equal(F1Names.country('americas', 'USA'), '美国');
  assert.equal(F1Names.circuit('americas', 'Circuit of the Americas'), '美洲赛道');
});

test('original mode returns the exact supplied text, including punctuation and empty strings', () => {
  for (const [method, id] of [['driver', 'norris'], ['team', 'mclaren'], ['race', 'monaco'],
    ['country', 'baku'], ['circuit', 'shanghai']]) {
    for (const value of ['  Source – original 名称  ', '', 'McLaren / Ferrari']) {
      assert.equal(F1Names[method](id, value, 'original'), value);
    }
  }
});

test('unknown and missing IDs preserve source names instead of guessing from familiar words', () => {
  assert.equal(F1Names.driver('new-driver', 'Lando Norris'), 'Lando Norris');
  assert.equal(F1Names.team('', 'McLaren / Ferrari'), 'McLaren / Ferrari');
  assert.equal(F1Names.team('unlisted-team', 'Ferrari'), 'Ferrari');
  for (const id of [undefined, '', 'new-circuit', 'Suzuka']) {
    assert.equal(F1Names.race(id, 'Japanese Grand Prix'), 'Japanese Grand Prix');
    assert.equal(F1Names.country(id, 'Japan'), 'Japan');
    assert.equal(F1Names.circuit(id, 'Suzuka Circuit'), 'Suzuka Circuit');
  }
});

test('explicit aliases resolve within their entity while similar names and other entity IDs stay isolated', () => {
  assert.equal(F1Names.driver('verstappen', 'Max Verstappen'), F1Names.driver('max_verstappen', 'Max Verstappen'));
  assert.equal(F1Names.team('rb', 'RB F1 Team'), 'RB F1 Team');
  assert.equal(F1Names.team('ferrari','法拉利'), 'Ferrari');
  assert.equal(F1Names.team('ferrari','Scuderia Ferrari Marlboro'), 'Scuderia Ferrari Marlboro');
  assert.notEqual(F1Names.team('rb', 'RB'), F1Names.team('red_bull', 'Red Bull Racing'));
  assert.equal(F1Names.driver('mclaren', 'McLaren'), 'McLaren');
  assert.equal(F1Names.team('norris', 'Lando Norris'), 'Lando Norris');
  assert.equal(F1Names.race('red_bull', 'Red Bull Ring'), 'Red Bull Ring');
  assert.equal(F1Names.driver('Norris', 'Lando Norris'), 'Lando Norris');
  assert.equal(F1Names.driver('jos_verstappen', 'Jos Verstappen'), 'Jos Verstappen');
  for (const entry of catalog) {
    for (const alias of entry.aliases) {
      for (const method of ['race', 'country', 'circuit']) {
        assert.equal(F1Names[method](alias, 'source'), F1Names[method](entry.id, 'source'), `${method}: ${alias}`);
      }
    }
  }
});

test('all observed 2025/2026 portraits, logos and calendars have labels matching the circuit catalog', () => {
  for (const asset of media.assets) {
    if (asset.kind === 'team') { assert.equal(F1Names.team(asset.id, asset.id),asset.id); continue; }
    const label = F1Names[asset.kind](asset.id, 'untranslated');
    assert.match(label, /\p{Script=Han}/u, `${asset.kind}: ${asset.id}`);
  }
  const requiredCircuitIds = new Set([
    ...calendars.calendars.flatMap(calendar => calendar.circuitIds),
    ...junior.seasons.flatMap(season => season.rounds.map(round => round.circuitId))
  ]);
  for (const entry of catalog) {
    assert.equal(F1Names.circuit(entry.id, 'untranslated'), entry.name, entry.id);
    requiredCircuitIds.add(entry.id);
  }
  for (const id of requiredCircuitIds) {
    for (const method of ['race', 'country', 'circuit']) {
      assert.match(F1Names[method](id, 'untranslated'), /\p{Script=Han}/u, `${method}: ${id}`);
    }
  }
});

test('display translations preserve parsed source identity, original names and multi-team assignments', () => {
  const body = JSON.stringify({ MRData: {
    series: 'f1', limit: '100', offset: '0', total: '1',
    StandingsTable: { season: '2026', StandingsLists: [{ season: '2026', round: '17', DriverStandings: [{
      position: '1', points: '201', wins: '3', Driver: {
        driverId: 'norris', givenName: 'Lando', familyName: 'Norris', code: 'NOR'
      }, Constructors: [{ constructorId: 'mclaren', name: 'McLaren' }, { constructorId: 'ferrari', name: 'Ferrari' }]
    }] }] }
  } });
  const page = JolpicaParser.driverPage(body, 2026, 0, 17);
  const before = JSON.stringify(page);
  const driver = page.drivers[0];
  assert.equal(F1Names.driver(driver.id, driver.name), '诺里斯');
  assert.equal(F1Names.driver(driver.id, driver.name, 'original'), 'Lando Norris');
  assert.equal(F1Names.team(driver.teamId, driver.teamName), 'McLaren / Ferrari');
  assert.equal(driver.id, 'norris');
  assert.equal(driver.teamId, '');
  assert.equal(driver.code, 'NOR');
  assert.equal(JSON.stringify(page), before);
});

test('cover uses place names while calendar and source labels retain their event names', () => {
  for (const [event, place] of [
    ['Las Vegas Grand Prix', 'Las Vegas'], ['Miami Grand Prix', 'Miami'],
    ['Japanese Grand Prix', 'Japan'], ['Australian Grand Prix', 'Australia'],
    ['Abu Dhabi Grand Prix', 'Abu Dhabi'], ['Bahrain Grand Prix in Malaysia', 'Bahrain in Malaysia'],
    ['Formula 1 Qatar Airways Qatar Grand Prix 2026', 'Qatar'],
    ['Formula 1 Etihad Airways Abu Dhabi Grand Prix 2026', 'Abu Dhabi'],
    ["Formula 1 Pirelli Gran Premio d'Italia 2026", 'Italia'],
    ['Indianapolis 500', 'Indianapolis 500']
  ]) {
    assert.equal(F1Names.coverPlace(event), place);
    assert.equal(F1Names.race(undefined, event, 'original'), event);
  }
});

test('homepage place names resolve to packaged Northwell outlines for both snapshot and published event titles', () => {
  const resources = path.join(__dirname, '../entry/src/main/resources');
  const offline = path.join(resources, 'rawfile/offline');
  const calendar = JSON.parse(fs.readFileSync(path.join(resources, 'rawfile/f1-calendar-details.json')));
  const snapshots = fs.readdirSync(offline).filter(file => /^home-\d{4}\.json$/.test(file));
  assert.ok(snapshots.length > 0);
  for (const file of snapshots) {
    const snapshot = JSON.parse(fs.readFileSync(path.join(offline, file)));
    for (const race of [...snapshot.races, ...Object.values(calendar[snapshot.season] || {})]) {
      const place = F1Names.coverPlace(race.name, race.country);
      const resource = raceTitleArtwork(place);
      assert.match(resource || '', /^app\.media\.cover_place_\w+$/, race.name);
      const svg = fs.readFileSync(path.join(resources, 'base/media', resource.slice('app.media.'.length) + '.svg'), 'utf8');
      assert.match(svg, /<path fill="#26170F" d="M[^"]+Z"/);
      assert.doesNotMatch(svg, /<text|<image|<rect|font-family|href=/);
    }
  }
  assert.equal(raceTitleArtwork('Qatar'), 'app.media.cover_place_qatar');
  assert.equal(raceTitleArtwork('New City'), undefined);
});
