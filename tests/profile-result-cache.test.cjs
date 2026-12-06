const fs = require('node:fs');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const {stripTypeScriptTypes} = require('node:module');
const src = fs.readFileSync('entry/src/main/ets/components/CompetitorRecord.ets','utf8');
const harness = src.slice(src.indexOf('interface Finisher'),src.indexOf('  build()')).replace(/@Component\s+export struct /,'class ')
  .replace(/@(State|Prop|StorageProp|Watch)(?:\([^)]*\))?\s*/g,'') + '}';
const raw = p => JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/' + p));
const relations = fs.readFileSync('entry/src/main/ets/domain/ProfileRelations.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/\bexport /g,'');
const directory = fs.readFileSync('entry/src/main/ets/domain/DriverDirectory.ets','utf8').replace(/\bexport /g,'');
const loadDomain = name => fs.readFileSync('entry/src/main/ets/domain/'+name+'.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/\bexport /g,'');
const wecDomain = loadDomain('WecManufacturerPoints')+'\n'+loadDomain('WecAffiliation');
function setup(series, name, kind, group='') {
  const saved=new Map();
  let fail=false, gate;
  const globals={
    SeasonDrivers:{cachedRoster:async()=>{if(gate)await gate;if(series==='WEC')return wecRoster;return {drivers:[{id:'Guest',name:'Guest',aliases:[],team:'Invicta Racing',number:'99',group:'',score:{position:12,points:3}}],
      teams:[{kind:'teams',id:'invicta',name:'Invicta Racing',group:'',position:2,points:100}]}}},
    SeriesMeetingCache:{read:async(c,k)=>saved.get(k),save:async(c,k,v)=>saved.set(k,v)},
    loadSeriesMeeting:async(c,series,year,current,show)=>{
      if (!['F2','F3','FE','IndyCar','WEC'].includes(series)) throw Error('unknown series');
      show(JSON.parse(await c.resourceManager.getRawFileContent('offline/series-'+series.toLowerCase()+'-'+year+'.json')));
    },
    util:{TextDecoder:class {decodeToString(bytes){return Buffer.from(bytes).toString('utf8')}}},roundName:x=>x
  };
  const [Type,entry,drivers,affiliation]=vm.runInNewContext(stripTypeScriptTypes(directory+'\n'+wecDomain+'\n'+relations+'\n'+harness)+'\n[CompetitorRecord,wecTeamEntry,DriverDirectory,wecAffiliation]',globals);
  const driverTable = 'offline/series-'+series.toLowerCase()+'-2026.json';
  const table=raw(driverTable);
  const archive=series==='WEC' ? raw('regional-season-standings.json') : {};
  const boards = y => (archive['wec:'+y] || []).flatMap(t=>t.rows.map(r=>t.table==='teams' ? entry(t.className,r) :
    ({...r,id:JSON.stringify([t.table,t.className,r.name]),group:t.className,kind:t.table})));
  const rows=boards(2026);
  const wecRoster={drivers: drivers.build(rows.filter(r=>r.kind==='drivers'), table.events.flatMap(e=>e.classification.flatMap(r=>
    r.drivers.map(name=>({name,number:r.number,team:r.team,group:r.className,date:e.date}))))), teams:rows.filter(r=>r.kind==='manufacturers'),
    wecEntries:rows.filter(r=>r.kind==='teams')};
  const ui=()=>{const page=new Type();Object.assign(page,{active:true,series,season:'2026',name,kind,group,
    getUIContext:()=>({getHostContext:()=>({resourceManager:{getRawFileContent:async p=>{
      if(fail||p!==driverTable)throw Error('unavailable'); return Buffer.from(JSON.stringify(table));
    }}})})});return page};
  return {ui,saved,table,wecRoster,boards,affiliation,fail:()=>{fail=true},hold:()=>{let release;gate=new Promise(r=>release=r);return release}};
}
test('F2 profile restores SQLite before computing and retains the last good roster after failure',async()=>{
  const f=setup('F2','Invicta Racing','teams');
  const first=f.ui(); await first.load();assert.ok(first.members.length>=2);assert.ok(first.entries>0);
  const driver=first.members.find(m=>m.name==='Guest').link;
  assert.deepEqual([driver.kind,driver.position,driver.points],['drivers',12,3]);
  first.seeds=[{...driver,position:20,points:0}];
  await first.load();
  assert.deepEqual([first.members.find(m=>m.name==='Guest').link.position,first.members.find(m=>m.name==='Guest').link.points],[12,3]);
  const detail=f.ui();Object.assign(detail,{name:driver.name,kind:driver.kind});await detail.load();
  assert.equal(detail.members.find(m=>m.name==='Invicta Racing').link.position,2);
  const before=JSON.stringify(first.members);const value=[...f.saved.values()][0];
  const release=f.hold();const reopened=f.ui();const pending=reopened.load();
  await new Promise(r=>setImmediate(r));assert.equal(JSON.stringify(reopened.members),before);assert.equal(reopened.loading,false);
  f.fail();release();await pending;
  assert.equal(JSON.stringify(reopened.members),before);assert.equal([...f.saved.values()][0],value);
});
test('WEC factory roster includes each car crew, accepts a subsequent corrected result and keeps other factories out',async()=>{
  const f=setup('WEC','TOYOTA','manufacturers','HYPERCAR');
  const page=f.ui();await page.load();assert.ok(page.members.length>=6);
  assert.ok(page.members.every(d=>['7','8'].includes(d.number)));
  const crew=f.table.events[0].classification.find(d=>d.team==='Toyota Racing');
  crew.drivers.push('Newly Confirmed');await page.load();
  assert.ok(page.members.some(m=>m.name==='Newly Confirmed'));assert.match([...f.saved.values()][0].body,/Newly Confirmed/);
});
test('IndyCar profiles read recorded finishes offline and keep unranked entrants separate from engine standings', async () => {
  const f=setup('IndyCar','Scott McLaughlin','drivers');
  const driver=f.ui();
  await driver.load();
  assert.ok(driver.entries > 0);
  assert.ok(driver.members.some(m => m.name === 'Team Penske'));
  const entrant=f.ui();
  Object.assign(entrant,{name:'Team Penske',kind:'teams'});
  await entrant.load();
  assert.ok(entrant.members.some(m => m.name === 'Scott McLaughlin'));
  assert.equal(entrant.members.find(m => m.name === 'Scott McLaughlin').link,undefined);
  const classified=f.table.events.flatMap(event => event.classification);
  const engineName=classified.find(r => r.engineManufacturer).engineManufacturer;
  const engine=f.ui();
  Object.assign(engine,{name:engineName,kind:'manufacturers'});
  await engine.load();
  assert.equal(engine.entries,classified.filter(r => r.engineManufacturer === engineName).length);
});

test('IndyCar season directory exposes entrants and engine suppliers independently using bundled names', async () => {
  const text=fs.readFileSync('entry/src/main/ets/components/SeasonTeams.ets','utf8');
  const methods=text.slice(text.indexOf('  private async load()'),text.indexOf('  private closeProfile()'));
  const Runtime=vm.runInNewContext(stripTypeScriptTypes('(class {'+methods+'})'),{
    util:{TextDecoder:class {decodeToString(bytes){return bytes.toString()}}}
  });
  const page=new Runtime();
  Object.assign(page,{series:'IndyCar',season:'2026',revision:0,closeProfile(){},getUIContext:()=>({
    getHostContext:()=>({resourceManager:{getRawFileContent:file=>fs.promises.readFile('entry/src/main/resources/rawfile/'+file)}})
  })});
  await page.load();
  assert.deepEqual(Array.from(page.teams),raw('season-teams.json')['indycar/2026']);
  assert.deepEqual(Array.from(page.engines),raw('indycar-engines.json')['2026'].names);
  page.season='1996';
  await page.load();
  assert.deepEqual(Array.from(page.engines),raw('indycar-engines.json')['1996'].names);
  assert.ok(page.teams.length > page.engines.length);
});

test('WEC driver detail uses the same classified row as the team or manufacturer board',async()=>{
  const f=setup('WEC','','drivers');
  for(const [car,entrant,category] of [['33','TF Sport','LMGT3'],['69','Team WRT','LMGT3'],['32','Team WRT','LMGT3'],['8','Toyota Racing','HYPERCAR']]){
    const crew=f.table.events.flatMap(e=>e.classification).find(r=>r.team.toLowerCase()===entrant.toLowerCase() && r.number===car);
    const page=f.ui();Object.assign(page,{name:crew.drivers[0],group:category});await page.load();
    const member=page.members.find(m=>m.number===car && m.name.toLowerCase()===entrant.toLowerCase());
    const expected=car==='8'?f.wecRoster.teams.find(r=>r.name==='TOYOTA'):f.wecRoster.wecEntries.find(r=>r.number===car);
    assert.deepEqual([member.link.id,member.link.position,member.link.points],[expected.id,expected.position,expected.points]);
    const reverse=f.ui();Object.assign(reverse,{kind:member.link.kind,name:member.link.name,group:category,entryNumber:member.link.number||''});
    await reverse.load();assert.ok(reverse.members.length);
    if(car!=='8')assert.ok(reverse.members.every(m=>m.number===car),'sister crews must stay separate');
  }
  const maker=f.wecRoster.teams.find(r=>r.name==='TOYOTA');Object.assign(maker,{provisional:true,points:0});
  assert.equal(f.affiliation(2026,'Toyota Racing','8','Hypercar',f.wecRoster.teams),maker);
  assert.equal(f.affiliation(2026,'AF Corse','83','Hypercar',f.boards(2026)),undefined);
  assert.equal(f.affiliation(2026,'Team WRT','','LMGT3',f.boards(2026)),undefined);
  assert.equal(f.affiliation(2025,'AF Corse','83','Hypercar',f.boards(2025)).kind,'teams');
  for(const [y,team,car,group,rank] of [['2024','Hertz Team JOTA','12','Hypercar',1],['2024','Hertz Team JOTA','38','Hypercar',2],
    ['2018-2019','Jackie Chan DC Racing','38','LMP2',2],['2022','Toyota Gazoo Racing','8','Hypercar',1],['2017','Porsche LMP Team','1','LMP1',1]]){
    assert.equal(f.affiliation(Number(y.slice(-4)),team,car,group,f.boards(y)).position,rank);
  }
});
