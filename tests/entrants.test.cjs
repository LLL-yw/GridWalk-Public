const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function load() {
  const context = vm.createContext({});
  for (const file of ['domain/F1Models.ets', 'domain/Entrants.ets']) {
    const source = fs.readFileSync('entry/src/main/ets/' + file, 'utf8').replace(/^import .*;\r?$/gm, '');
    vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
  }
  return vm.runInContext('Entrants', context);
}

test('a driver can change teams and numbers, and a team can field more than two drivers', () => {
  const Entrants = load();
  const rows = [
    { round: 1, driverId: 'driver_a', name: 'A', code: 'AAA', teamId: 'team_one', teamName: 'One', number: '1' },
    { round: 1, driverId: 'driver_b', name: 'B', code: 'BBB', teamId: 'team_one', teamName: 'One', number: '2' },
    { round: 2, driverId: 'driver_c', name: 'C', code: 'CCC', teamId: 'team_one', teamName: 'One', number: '63' },
    { round: 3, driverId: 'driver_a', name: 'A', code: 'AAA', teamId: 'team_two', teamName: 'Two', number: '81' },
    { round: 4, driverId: 'driver_d', name: 'D', code: 'DDD', teamId: 'team_two', teamName: 'Two', number: '4' }
  ];
  const entrants = Entrants.fromRounds(rows);
  const moved = entrants.find(item => item.driverId === 'driver_a');
  assert.deepEqual([...moved.spells.map(spell => spell.teamId)], ['team_one', 'team_two']);
  assert.deepEqual([...moved.numbers], ['1', '81']);
  assert.deepEqual([...Entrants.roster(entrants, 'team_one')], ['driver_a', 'driver_b', 'driver_c']);
  assert.equal(entrants.some(item => item.driverId === 'driver_d'), true);
  const stayed = Entrants.follow('driver_a', entrants);
  assert.equal(stayed.present, true);
  assert.equal(stayed.teamId, 'team_two');
  const gone = Entrants.follow('driver_z', entrants);
  assert.equal(gone.present, false);
  assert.equal(gone.driverId, 'driver_z');
  assert.match(gone.hint, /仍保留/);
  assert.equal(Entrants.follow('', entrants).driverId, '');
});
