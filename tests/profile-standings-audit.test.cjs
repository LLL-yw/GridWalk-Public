const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const { stripTypeScriptTypes } = require('node:module');

const ets = 'entry/src/main/ets';
const assets = 'entry/src/main/resources/rawfile';
const read = file => fs.readFileSync(file, 'utf8');
const json = file => JSON.parse(read(path.join(assets, file)));
const sources = ['DriverDirectory', 'WecManufacturerPoints', 'WecAffiliation', 'ProfileRelations']
  .map(name => read(`${ets}/domain/${name}.ets`).replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, ''));
const { DriverDirectory, profileRelation, wecTeamEntry } = vm.runInNewContext(
  stripTypeScriptTypes(sources.join('\n')) + '\n;({DriverDirectory,profileRelation,wecTeamEntry})');
const junior = JSON.parse(read(ets + '/data/JuniorStandingsSeed.ets')
  .split('const SEEDS: JuniorStandingsSnapshot[] = ')[1].split(';')[0]);
const regional = json('regional-season-standings.json');
const engineRefs = json('f1-profile-entries.json');

function seasonRecords(series, label, data) {
  if (series === 'F1') {
    const lastTable = title => data.rounds.flatMap(r => r.standings)
      .filter(t => t.title === title && t.rows.length).at(-1)?.rows || [];
    const entries = data.rounds.flatMap(round => (round.sessions.find(s => s.id === 'race')?.rows || []).map(row => ({
      ...row, ref: engineRefs[label]?.[[round.number, row.id, row.number].join('/')]
    })));
    return { drivers: lastTable('车手'), teams: lastTable('车队'), entries };
  }
  const entries = data.events.flatMap(e => e.classification.flatMap(row => row.drivers.map(name => ({
    name, number: row.number, team: row.team, group: series === 'WEC' ? row.className : ''
  }))));
  const seed = junior.find(s => s.series === series && String(s.season) === label);
  if (seed) return { drivers: seed.drivers, teams: seed.teams, entries };
  const drivers = [], teams = [];
  for (const table of regional[series.toLowerCase() + ':' + label] || data.standings || []) {
    for (const row of table.rows) {
      const record = { ...row, group: table.className, kind: table.table };
      if (table.table === 'drivers') drivers.push(record);
      else teams.push(series === 'WEC' && table.table === 'teams' ? wecTeamEntry(table.className, row) : record);
    }
  }
  return { drivers, teams, entries };
}

for (const series of ['F1', 'F2', 'F3', 'FE', 'WEC']) {
  test(series + ' profile links retain the published positions and points across the bundled seasons', () => {
    const folder = series === 'F1' ? 'racing-history' : 'offline';
    const prefix = (series === 'F1' ? '' : 'series-') + series.toLowerCase() + '-';
    let teamLinks = 0, driverLinks = 0;
    for (const filename of fs.readdirSync(path.join(assets, folder))) {
      if (!filename.startsWith(prefix) || !/\d\.json$/.test(filename)) continue;
      const label = filename.slice(prefix.length, -5), year = Number(label.slice(-4));
      const { teams, drivers, entries } = seasonRecords(series, label, json(folder + '/' + filename));
      if (!drivers.length && !teams.length) continue;
      const ranked = drivers.map((r, i) => ({ ...r, id: r.id || String(i), position: Number(r.position) || 0,
        positionLabel: /^\d+$/.test(String(r.position)) ? undefined : r.position }));
      const roster = DriverDirectory.build(ranked, []);
      const board = teams.map((r, i) => ({ ...r, id: r.id || String(i), kind: r.kind || 'teams',
        group: r.group || '', position: Number(r.position) || 0 }));
      const seen = new Set();
      for (const entry of entries) {
        const key = JSON.stringify([entry.name, entry.team, entry.ref, entry.number, entry.group]);
        if (seen.has(key)) continue;
        seen.add(key);
        const group = entry.group || '', number = entry.number || '';
        const team = profileRelation(series, 'drivers', group, { name: entry.team, number, teamRef: entry.ref }, roster, board, year);
        if (team && !team.pending) {
          teamLinks++;
          assert.ok(board.some(r => r.id === team.id && r.points === team.points && r.position === team.position), label + key);
        } else if (series !== 'WEC' && year >= 2024 && entry.team) {
          assert.fail('Missing classified team for ' + label + key);
        }
        const driver = profileRelation(series, 'teams', group, { name: entry.name, number }, roster, board, year);
        if (driver && !driver.pending) {
          driverLinks++;
          assert.ok(ranked.some(r => r.name === driver.name && r.points === driver.points &&
            r.position === driver.position && r.positionLabel === driver.positionLabel), label + key);
        }
      }
    }
    assert.ok(teamLinks >= 250 && driverLinks >= 300, 'Both directions must exercise the archived classifications');
  });
}

test('different engines, a changed entrant name and provisional standings keep their exact board identity', () => {
  const load = (series, label, file) => seasonRecords(series, label, json(file)).teams.map(r => ({...r, kind:'teams', group:''}));
  const constructors = load('F1','1967','racing-history/f1-1967.json');
  const find = (series, year, name, board, ref) => profileRelation(series, 'drivers', '', {name, number:'', teamRef:ref}, [], board, year);
  assert.ok(find('F1',1967,'Lotus',constructors).pending);
  for (const id of ['lotus:ford','lotus:brm']) {
    assert.ok(Object.values(engineRefs['1967']).includes(id));
    assert.equal(find('F1',1967,'Lotus',constructors,id), constructors.find(r => r.id === id));
  }
  const juniors = load('F2','2024','offline/series-f2-2024.json');
  const aix = juniors.find(r => r.name.includes('AIX Racing (4'));
  assert.equal(find('F2',2024,'PHM AIX Racing',juniors), aix);
  assert.equal(find('F2',2024,'AIX Racing',juniors), aix);
  const provisional = {...aix, provisional:true, position:3, points:0};
  assert.equal(find('F2',2024,'AIX Racing',[provisional]), provisional);
});

test('past teams share a driver’s championship total and a lower-scoring reserve never inherits it', () => {
  const scores = [{id:'p',name:'Driver A',group:'',position:2,points:13.5}];
  const entries = [{name:'Driver A',team:'Old Team',date:'2024-01-10'},
    {name:'Driver A',team:'New Team',date:'2024-06-20'}, {name:'Reserve',team:'New Team'}];
  const roster = DriverDirectory.build(scores,entries,[],true);
  assert.deepEqual(Array.from(roster[0].affiliations),['Old Team','New Team']);
  const member = name => profileRelation('FE','teams','',{name,number:''},roster,[],2024);
  assert.deepEqual([member('Driver A').position,member('Driver A').points],[2,13.5]);
  assert.ok(member('Reserve').pending);
});

test('both directions preserve the F1 championship’s exclusion labels', () => {
  const results = year => seasonRecords('F1', String(year), json('racing-history/f1-' + year + '.json'));
  const schumacher = results(1997).drivers.find(r => r.position === 'DSQ');
  const roster = DriverDirectory.build([{...schumacher, position:0, positionLabel:schumacher.position}], []);
  const driver = profileRelation('F1','teams','',{name:schumacher.name,number:''},roster,[],1997);
  assert.deepEqual([driver.positionLabel,driver.points,driver.pending],['DSQ',schumacher.points,false]);
  const constructors = results(2007).teams.map(r => ({...r, kind:'teams', group:'',
    positionLabel: r.position === 'EX' ? 'EX' : undefined, position:Number(r.position) || 0}));
  const mclaren = profileRelation('F1','drivers','',{name:'McLaren',number:''},[],constructors,2007);
  assert.equal(mclaren.positionLabel, 'EX');
  assert.equal(mclaren.points, constructors.find(r=>r.positionLabel==='EX').points);
});
