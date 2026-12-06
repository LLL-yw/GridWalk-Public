const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const root = path.join(__dirname, '..');
const raw = path.join(root, 'entry/src/main/resources/rawfile');
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const context = vm.createContext({});
for (const file of ['data/RoundNames', 'domain/RaceCountry']) {
  const source = fs.readFileSync(path.join(root, 'entry/src/main/ets', file + '.ets'), 'utf8')
    .replace(/^import .*;\r?$/gm, '');
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
}
const { raceCountryCode, raceCountryFlag } = vm.runInContext('({ raceCountryCode, raceCountryFlag })', context);

test('F1 locates identically titled or translated races by their dated venues', () => {
  const cases = [
    ['F1:1953:8', '瑞士大奖赛', 'Circuit Bremgarten', 'CH'],
    ['F1:1982:14', '瑞士大奖赛', 'Dijon-Prenois', 'FR'],
    ['F1:1982:round:14', '瑞士大奖赛', '', 'FR'],
    ['F1:2005:4', 'San Marino Grand Prix', '', 'IT'],
    ['F1:1993:3', 'European Grand Prix', '', 'GB'],
    ['F1:1997:17', 'European Grand Prix', '', 'ES'],
    ['F1:2005:7', 'European Grand Prix', '', 'DE'],
    ['F1:2016:8', '欧洲大奖赛', '', 'AZ'],
    ['F1:1998:15', 'Luxembourg Grand Prix', '', 'DE'],
    ['F1:1962:9', 'South Africa', 'East London', 'ZA']
  ];
  for (const [id, title, circuit, expected] of cases) {
    assert.equal(raceCountryCode(id, title, circuit), expected, id);
  }
});

test('regional hosts distinguish event sponsors, same-name cities, and historical territories', () => {
  for (const [id, title, circuit, expected] of [
    ['fe:2018-2019:11', 'Swiss E-Prix', '', 'CH'],
    ['fe:2016-2017:1', 'Hong Kong', '', 'HK'],
    ['wec:2027:calendar:孤星勒芒 · 奥斯汀', 'Lone Star Le Mans', '', 'US'],
    ['wec:2013:03_LE MANS', '24 Heures du Mans', '', 'FR'],
    ['indycar:2024:5456:heat-1', '$1 Million Challenge', '', 'US'],
    ['indycar:2024:5456', '$1 Million Challenge', '', 'US'],
    ['indycar:2010:event', 'Cafes do Brasil Indy 300', '', 'US'],
    ['indycar:2010:event', 'São Paulo Indy 300', '', 'BR'],
    ['fe:2026:demo', 'Santiago', '', 'CL']
  ]) {
    assert.equal(raceCountryCode(id, title, circuit), expected, title);
  }
  assert.equal(raceCountryCode('', 'Unknown', '', 'United Kingdom'), 'GB');
  assert.equal(raceCountryFlag('', 'Unknown', '', 'NZ'), '🇳🇿');
  assert.equal(raceCountryFlag('', 'Unknown', '', 'ZZ'), '');
  assert.equal(raceCountryFlag('', '欧洲大奖赛', ''), '');
});

test('every recorded F1, junior and regional race calendar resolves to a host', () => {
  const covered = new Set();
  function check(series, id, title, circuit = '', country = '') {
    const code = raceCountryCode(id, title, circuit, country);
    assert.match(code, /^[A-Z]{2}$/, id + ' ' + title);
    covered.add(series.toLowerCase());
  }
  for (const [year, rounds] of Object.entries(read(path.join(raw, 'f1-calendar-details.json')))) {
    for (const r of Object.values(rounds)) check('f1', 'F1:' + year + ':' + r.number, r.name, r.circuit);
  }
  const juniors = [...Object.values(read(path.join(raw, 'historical-weekends.json'))),
    ...read(path.join(root, 'tools/junior-calendar/calendar-source.json')).seasons];
  for (const season of juniors) {
    for (const r of season.rounds) {
      check(season.series, season.series.toUpperCase() + ':' + season.season + ':round:' + r.round,
        r.name, r.circuit, r.country);
    }
  }
  const offline = path.join(raw, 'offline');
  for (const name of fs.readdirSync(offline).filter(name => /^series-.*\.json$/.test(name))) {
    const season = read(path.join(offline, name));
    for (const r of season.events) check(season.series, r.id, r.name, r.circuit, r.country);
  }
  for (const season of Object.values(read(path.join(raw, 'regional-calendars.json')))) {
    for (const r of season.events) check(season.series, r.id, r.name, r.circuit, r.country);
  }
  assert.deepEqual([...covered].sort(), ['f1', 'f2', 'f3', 'fe', 'indycar', 'wec']);
});
