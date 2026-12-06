const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const raw = 'entry/src/main/resources/rawfile/offline/';
const directory = fs.readFileSync('entry/src/main/ets/domain/DriverDirectory.ets','utf8').replace(/\bexport /g,'');
const arch = fs.readFileSync('entry/src/main/ets/forms/F1ArchiveStats.ets','utf8').replace(/^import .*;$/gm,'').replace(/\bexport /g,'');
const code = fs.readFileSync('entry/src/main/ets/forms/TeamRaceTotals.ets','utf8').replace(/^import .*;$/gm,'').replace('export class','class');
async function totals(races, team, through, season=2026, live=[], fields={}) {
  const loadF1SeasonResults = async (_,year,network,show) => show({rounds:races.map((race,i)=>race.sessions ? race : ({number:i+1,sessions:[{id:'race',rows:race.rows.map(r=>({...r,team:r.teamName||r.teamId, name:r.name||'Unknown',id:r.driverId||''}))}]}))});
  const ctx = vm.createContext({ F1ResultsStore: {getInstance:()=>({initialize:async()=>{}, classifiedSessions:async()=>live})}, loadF1SeasonResults, util: { TextDecoder: class { decodeToString(bytes) { return bytes.toString(); } } } });
  const helper = vm.runInContext(stripTypeScriptTypes(directory+'\n'+arch+'\n'+code)+'; TeamRaceTotals',ctx);
  const view = {entityId:team, resultSeason:season, resultThrough:through,...fields};
  await helper.fill({ resourceManager: { getRawFileContent: key => fs.readFileSync(raw+'../'+key) } },view);
  return view;
}
test('team poster counts full grand prix finishes and awarded poles through the standings round',async () => {
  const standings = JSON.parse(fs.readFileSync(raw+'home-2026.json'));
  const races = Array.from({length:standings.standingsRound},(_,i)=>JSON.parse(fs.readFileSync(raw+'result-2026-'+(i+1)+'-race.json')));
  const rows = races.flatMap(r=>r.rows).filter(r=>r.teamId==='ferrari'||r.teamName==='Ferrari');
  const view = await totals(races,'ferrari',races.length);
  assert.ok(view.podiums >= standings.teams.find(t=>t.id==='ferrari').wins);
  assert.equal(view.podiums,rows.filter(r=>[1,2,3].includes(r.position)).length);
  assert.equal(view.pointsFinishes, races.filter(r=>r.rows.some(d=>d.teamName==='Ferrari' && d.points>0)).length);
  assert.equal(view.poles,1); // The other seven front-row starts were P2.
  const partial = await totals(races,'ferrari',22);
  assert.equal(partial.poles,1);
  assert.equal(partial.podiums,view.podiums);
  assert.equal((await totals(races,'ferrari',1)).podiums,view.podiums);
  const noGrid = [{rows:[1,2,3].map(position=>({teamId:'x',position}))}];
  const incomplete = await totals(noGrid,'x',1);
  assert.equal(incomplete.podiums,3); assert.equal(incomplete.poles,0);
});


test('2022 Sao Paulo credits Haas for Magnussen’s awarded pole, even with Russell on grid P1', async () => {
  const before = await totals([], 'haas', 20, 2022);
  const after = await totals([], 'haas', 21, 2022);
  assert.equal(after.poles - before.poles, 1);
});

test('a race visible only in the F1 live result cache counts before the season archive and points table update', async () => {
  const saved = {round:1, date:'2026-03-08', kind:'race', raceName:'Australia',
    rows:[{driverId:'russell',name:'George Russell',teamName:'Mercedes',position:1},
      {driverId:'antonelli',name:'Kimi Antonelli',teamName:'Mercedes',position:2},
      {driverId:'leclerc',name:'Charles Leclerc',teamName:'Ferrari',position:3}]};
  assert.equal((await totals([], 'mercedes', 0, 2026, [saved])).podiums,2);
});

test('a contemporary F1 qualifying leader counts before an official pole list exists', async () => {
  const qualifying = {kind:'qualifying',round:1,date:'2030-03-10',raceName:'Australia',rows:[
    {driverId:'a',name:'Alice One',teamName:'Ferrari',position:1},
    {driverId:'b',name:'Bob Two',teamName:'McLaren',position:2}]};
  assert.equal((await totals([], 'ferrari',0,2030,[qualifying])).poles,1);
  const revised={...qualifying,rows:qualifying.rows.map(r=>({...r,position:3-r.position}))};
  assert.equal((await totals([], 'ferrari',0,2030,[revised])).poles,0);
});


test('F1 driver counts Q3 as soon as a qualifying sheet arrives, including before the opening race', async () => {
  const driver = {kind:'driver', resultDriverId:'a', resultDriverName:'Alice One'};
  const qualifying = {round:1,date:'2030-03-10',kind:'qualifying',raceName:'Round one',rows:[
    {driverId:'a',name:'Alice One',teamName:'Ferrari',position:2,q3:'1:22.345'},
    {driverId:'b',name:'Bob Two',teamName:'McLaren',position:1,q3:'1:21.987'}]};
  const view = await totals([], 'a', 0, 2030, [qualifying], driver);
  assert.equal(view.q3Count,1);
  assert.equal(view.poles,0);
  assert.equal(view.podiums,undefined);
});

test('a missing round retains positive F1 wins, points finishes and Q3 appearances from available sheets', async () => {
  const race = {round:2,date:'2030-03-17',kind:'race',raceName:'Round two',rows:[
    {driverId:'a',name:'Alice One',teamName:'Ferrari',position:1,points:25},
    {driverId:'b',name:'Bob Two',teamName:'McLaren',position:2,points:18},
    {driverId:'c',name:'Chris Three',teamName:'Williams',position:3,points:15}]};
  const qualifying = {...race,kind:'qualifying',rows:race.rows.map(row=>({...row,q3:'1:20.543'}))};
  const driver = {kind:'driver',resultDriverId:'a',resultDriverName:'Alice One'};
  const result = await totals([], 'a', 2, 2030, [race,qualifying], driver);
  assert.equal(result.podiums,1);
  assert.equal(result.wins,1);
  assert.equal(result.pointsFinishes,1);
  assert.equal(result.q3Count,1);
});

test('shared F1 cars credit each driver and count each car once for its constructor', async () => {
  const french = JSON.parse(fs.readFileSync(raw+'../racing-history/f1-1951.json')).rounds.find(r=>r.number===4);
  const rows = french.sessions.find(s=>s.id==='race').rows.map(r=>({...r,teamName:r.team,driverId:r.id}));
  for (const name of ['Luigi Fagioli','Juan Manuel Fangio']) {
    const view = await totals([{rows}],name,1,1951,[],{kind:'driver',resultDriverName:name});
    assert.deepEqual([view.wins,view.podiums],[1,1],name);
  }
  const alfa = await totals([{rows}],'Alfa Romeo',1,1951);
  const ferrari = await totals([{rows}],'Ferrari',1,1951);
  assert.deepEqual([alfa.wins,alfa.podiums,ferrari.podiums],[1,1,2]);
});

test('a vacant official finishing place leaves the winner and third place intact', async () => {
  const opener = JSON.parse(fs.readFileSync(raw+'../racing-history/f1-1983.json')).rounds[0];
  const rows = opener.sessions.find(s=>s.id==='race').rows.map(r=>({...r,teamName:r.team,driverId:r.id}));
  const winner = await totals([{rows}],'Brabham',1,1983);
  const third = await totals([{rows}],'McLaren',1,1983);
  assert.deepEqual([winner.wins,winner.podiums,third.podiums],[1,1,1]);
});

test('the season standings and classifications identify the same drivers across source spellings', async () => {
  const {drivers} = JSON.parse(fs.readFileSync(raw+'home-2026.json'));
  const {rounds} = JSON.parse(fs.readFileSync(raw+'../racing-history/f1-2026.json'));
  const awards = JSON.parse(fs.readFileSync(raw+'../f1-awarded-driver-poles.json'))['2026'];
  for (const driver of drivers) {
    const race = rounds.flatMap(r=>r.sessions.find(s=>s.id==='race').rows.filter(row=>row.number===driver.number));
    if (!race.length) continue;
    const view = await totals(rounds,driver.id,rounds.length,2026,[],{kind:'driver',resultDriverId:driver.id,resultDriverName:driver.name});
    const qualifying = rounds.flatMap(r=>r.sessions.find(s=>s.id==='qualifying')?.rows || []).filter(r=>r.number===driver.number);
    const expected = [race.filter(r=>Number(r.position)===1).length,race.filter(r=>Number(r.position)>0 && Number(r.position)<=3).length,
      race.filter(r=>r.points>0).length,qualifying.filter(r=>r.q3 && /\d:\d/.test(r.q3)).length,
      awards.slice(0,rounds.length).filter(name=>race.some(r=>r.name===name)).length];
    assert.deepEqual([view.wins,view.podiums,view.pointsFinishes,view.q3Count,view.poles].map(v=>v??0),expected,driver.name);
  }
});

test('ambiguous initials do not earn another driver’s finish and shared entries retain all their places', async () => {
  const rows = [
    {id:'michael',name:'Michael Schumacher',position:'1',team:'A',points:10},
    {id:'mick',name:'Mick Schumacher',position:'2',team:'B',points:6},
    {id:'michael',name:'Michael Schumacher',position:'3',team:'A',points:4}
  ];
  const rounds = [{number:1,sessions:[{id:'race',rows}]}];
  const ambiguous = await totals(rounds,'unknown',1,1950,[],{kind:'driver',resultDriverName:'M Schumacher'});
  assert.equal(ambiguous.podiums,undefined);
  const known = await totals(rounds,'michael',1,1950,[],{kind:'driver',resultDriverName:'M Schumacher'});
  assert.deepEqual([known.podiums,known.wins,known.pointsFinishes],[2,1,1]);
});
