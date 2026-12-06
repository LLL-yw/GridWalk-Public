const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const ctx = vm.createContext({});
for (const file of ['DriverDirectory', 'ProvisionalPoints']) {
  const src = readFileSync('entry/src/main/ets/domain/' + file + '.ets', 'utf8').replace(/^import .*;$/gm, '').replace(/\bexport /g, '');
  vm.runInContext(stripTypeScriptTypes(src), ctx);
}
const directory = vm.runInContext('DriverDirectory', ctx);
const project = vm.runInContext('projectSessions', ctx);
const rowsFrom = (series, year) => JSON.parse(readFileSync('entry/src/main/resources/rawfile/practice-archive/' + series + '-' + year + '.json'));
test('initials cannot swap across two different surnames in the junior classification', () => {
  for (const [left,right] of [['S. Montoya','M. Stenshorne'],['N. Tsolov','T. Nael'],
    ['T. Taponen','T. Tramnitz'],['B. Badoer','B. Benavides']]) {
    assert.equal(directory.sameDriverName(left,right),false,left+' / '+right);
  }
  assert.equal(directory.sameDriverName('R. Boschung *','Ralph Boschung'),true);
  assert.equal(directory.sameDriverName('J. Correa','Juan Manuel Correa'),true);
});
test('official historical spellings are equivalent for stats while standings retain their published name and ID', () => {
  for (const [left,right] of [['Serguey ZLOBIN','Sergey Zlobin'],['Martin PLOWMANN','Martin Plowman'],
    ['J. R. Hildebrand','JR Hildebrand'],['John Paul, Jr.','John Paul Jr.'],['Simon Pagenaud RY','Simon Pagenaud']]) {
    assert.equal(directory.sameDriverName(left,right),true,left);
    const standing={id:'official',name:right,position:1,points:25};
    const original=directory.build([standing],[])[0];
    const rows=directory.build([standing],[{name:left,team:'Team',number:'7'}]);
    assert.equal(directory.resolve(rows,'official'),rows[0]);
    assert.deepEqual(Array.from(rows,r=>[r.id,r.name,r.number]),[[original.id,right,'7']]);
  }
});
test('Qatar entry and classification identify one F2 driver before his first standings row', () => {
  const entriesOnly = rowsFrom('f2', 2026)['f2-2026-lusail'];
  assert.ok(entriesOnly.every(s => s.sessionKey === 'entries'));
  const driver = entriesOnly.flatMap(s => s.rows).find(r => r.drivers === 'Ugo Ugochukwu');
  const sheets = [...entriesOnly, {sessionKey:'qualifying', rows:[driver]}];
  const entries = sheets.flatMap(s => s.rows.map(r => ({name:r.drivers,team:r.team,ref:r.driverId})));
  const entrants = directory.build([], entries);
  const ugo = entrants.find(r => r.name === 'Ugo Ugochukwu');
  assert.ok(ugo);
  assert.equal(sheets.find(s => s.sessionKey === 'qualifying').rows[0].drivers, ugo.name);
  assert.equal(entrants.filter(r => r.name === ugo.name).length, 1);
  assert.equal(ugo.score, undefined);
  assert.equal(ugo.team, 'Van Amersfoort Racing');
  const official = directory.build([{id:'UGOUGO01',name:ugo.name,position:23,points:0}], entries, entrants);
  assert.equal(directory.resolve(official,ugo.id).score.points, 0);
  assert.equal(directory.resolve(official,'UGOUGO01').id, ugo.id);
});
test('ranked points, a grid penalty, race revision and a partial official weekend reconcile without doubling', () => {
  const a = {name:'One Racer',id:'ONE',points:15,position:1};
  const b = {name:'New Racer',team:'Another Team'};
  const sprint = {id:'13/sprint-race',round:13,label:'冲刺赛',awards:[{name:b.name,group:'',team:b.team,points:10}]};
  const pole = {id:'13/feature-race-pole',round:13,label:'主赛杆位',awards:[{name:a.name,group:'',team:'Team',points:2}]};
  const feature = {id:'13/feature-race',round:13,label:'主赛',awards:[{name:b.name,group:'',team:b.team,points:18}]};
  const load = (base,coverage,sessions,official) => {
    const rows = directory.build(official,[b]);
    project(rows,base,sessions,coverage);
    return rows;
  };
  const early = load(12,undefined,[sprint,sprint,pole],[a]);
  assert.equal(early[0].score.points,17);
  assert.equal(early[1].score.points,10);
  assert.ok(early[1].score.provisional);
  const corrected = load(12,undefined,[{...sprint,awards:[{...sprint.awards[0],points:8}]}],[a]);
  assert.equal(corrected[1].score.points,8);
  const ranked = [a,{...b,id:'NEW',points:10,position:2}];
  const partly = load(13,['13/sprint-race'],[sprint,pole,feature],ranked);
  assert.equal(partly[1].score.points,28);
  const final = load(13,['13/sprint-race','13/feature-race'],[sprint,pole,feature],ranked);
  assert.equal(final[1].score.points,10);
  assert.equal(final[0].score.provisional,undefined);
  assert.equal(a.points,15);
});
test('same-number replacements, ambiguous initials and WEC crews stay separate', () => {
  const roster = directory.build([], [
    {name:'John Smith',team:'Team'}, {name:'Jane Smith',team:'Team'}, {name:'J. Smith',team:'Team'},
    {name:'Sheldon van der Linde',group:'HYPERCAR'},{name:'van der Linde Sheldon',group:'HYPERCAR'},
    {name:'Sheldon van der Linde',group:'LMGT3'}
  ]);
  assert.equal(roster.length,4);
  assert.equal(directory.match(roster,'','J. Smith'),undefined);
  assert.notEqual(directory.match(roster,'HYPERCAR','Sheldon van der Linde').id,
    directory.match(roster,'LMGT3','Sheldon van der Linde').id);
});

test('both feeds refer to the same numbered feature races in Madrid', () => {
  const key = vm.runInContext('juniorSessionKey', ctx);
  assert.equal(key(9, 'feature-race-ii'), key(9, 'feature-race-2'));
  assert.equal(key(9, 'feature-race-i'), key(9, 'feature-race-1'));
  assert.notEqual(key(9, 'feature-race-1'), key(9, 'feature-race-2'));
});

test('a late older classification cannot undo a transfer or merge separately ranked names', () => {
  const roster = directory.build([{id:'a',name:'Alex Smith',points:8,position:1},
    {id:'b',name:'Alexander Smith',points:2,position:2}],[
    {name:'Alex Smith',team:'New',date:'2026-11-10'}, {name:'Alex Smith',team:'Old',date:'2026-05-11'}
  ]);
  assert.equal(roster.length,2);
  assert.equal(directory.resolve(roster,'a').team,'New');
  assert.equal(directory.resolve(roster,'b').score.points,2);
});
