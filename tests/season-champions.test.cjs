const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const source = name => fs.readFileSync('entry/src/main/ets/' + name + '.ets', 'utf8')
  .replace(/^import .*;$/gm, '').replace(/\bexport /g, '');
const { title, crew, label } = vm.runInNewContext(stripTypeScriptTypes(
  source('data/SeasonTitles') + source('domain/ChampionTitle') +
  '\n({ title: championTitle, crew: sharedTitleCrew, label: titleCrewLabel })', { mode: 'strip' }));
const row = (id, points, position = 1) => ({ name: id, id, position, points });

test('WEC hero groups only complete confirmed car crews, including historical seasons', () => {
  const archive = require('../entry/src/main/resources/rawfile/regional-season-standings.json');
  for (const [year, group, expected] of [
    ['2015', '', 3], ['2014', '', 2], ['2024', 'LMGT3', 3], ['2026', 'HYPERCAR', 3], ['2026', 'LMGT3', 0]
  ]) {
    const key = ['WEC', year, 'drivers', group].join('|');
    const table = archive['wec:' + year].find(t => t.table === 'drivers' && t.className === group);
    const rows = table.rows.map(r => row(r.name, r.points, r.position));
    assert.equal(crew(key, 0, rows).length, expected);
    if (expected) {
      assert.match(label(key), /^#\d+ · .+/);
      assert.equal(crew(key, 0, rows.slice(1)).length, 0);
      assert.equal(crew(key, 0, [rows[0], ...rows.slice(0, expected - 1)]).length, 0);
      assert.equal(crew(key, 0, rows.map(r => ({ ...r, points: r.points - 1 }))).length, 0);
    }
  }
});

test('F1 titles respect each clinching round, contender identity, and demo visibility', () => {
  assert.equal(title('F1|2026|drivers|', 18, row('antonelli', 335)), '');
  assert.equal(title('F1|2026|drivers|', 19, row('antonelli', 350)), 'Drivers’ Champion');
  assert.equal(title('F1|2026|teams|', 19, row('Mercedes', 630)), '');
  assert.equal(title('F1|2026|teams|', 20, row('Mercedes', 652)), 'Constructors’ Champion');
  assert.equal(title('F1|2026|teams|', 21, row('Ferrari', 670)), '');
  assert.equal(title('', 21, row('antonelli', 402)), '');
  assert.equal(title('F2|2026|drivers|', 12, row('Rafael Câmara', 207)), '');
});

test('WEC co-champions share the badge only on the matching published final table', () => {
  for (const name of ['Buemi Sébastien', 'Hartley Brendon', 'Hirakawa Ryō']) {
    assert.equal(title('WEC|2026|drivers|HYPERCAR', 0, row(name, 115)), 'Drivers’ Champion');
    assert.equal(title('WEC|2026|drivers|HYPERCAR', 0, row(name, 114)), '');
    assert.equal(title('WEC|2026|drivers|LMGT3', 0, row(name, 115)), '');
  }
  assert.equal(title('WEC|2026|manufacturers|HYPERCAR', 0, row('TOYOTA', 215)), 'Manufacturers’ Champion');
  assert.equal(title('F3|2026|teams|', 9, row('Campos Racing', 334)), 'Teams’ Champion');
  assert.equal(title('IndyCar|2026|manufacturers|', 0, row('Honda', 1571)), 'Manufacturers’ Champion');
});
