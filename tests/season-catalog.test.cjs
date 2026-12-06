// Coverage metadata is checked against the real bundled calendars and standings,
// not the date of this test run. It does not prove native UI or remote freshness.
const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
function runtime(){
 const context=vm.createContext({});
 for(const file of ['domain/SeasonWindow.ets','domain/SeasonCatalog.ets','domain/JuniorStandings.ets','data/JuniorCalendar.ets','data/JuniorStandingsSeed.ets']){
  const source=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 return vm.runInContext('({SeasonCatalog,JuniorCalendar,JuniorStandings,JuniorStandingsSeed})',context);
}
test('all historical junior seasons expose matching schedules and championship tables',()=>{
 const now=Date.parse('2026-11-19T00:00:00Z');
 const {SeasonCatalog:C,JuniorCalendar:Calendar,JuniorStandings:S,JuniorStandingsSeed:Seed}=runtime();
 for(const series of ['F2','F3']){
  for(const year of [2026,2025]){
   const record=C.get(series,year,now);const calendar=Calendar.getSeason(series,year);const standings=Seed.get(series,year);
   assert.equal(record.availability,'bundled');
   assert.ok(calendar.rounds.length>0);assert.equal(calendar.rounds.every(r=>r.sessions.length>=3),true);
   assert.equal(S.valid(standings,series,year),true);
   assert.equal(record.calendar,calendar.timingKind==='fia-timetable-archive'?'historical-plan':'published-plan');
   assert.equal(record.standings,S.isArchive(standings)?'fia-archive':'official-web');
  }
  const first=series==='F2'?2017:2019;
  const history=JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/historical-weekends.json'));
  for(let year=first;year<2025;year++){
   const record=C.get(series,year,now);
   assert.equal(record.availability,'bundled');
   assert.equal(record.standings,'season-archive');
   assert.ok(history[series.toLowerCase()+'-'+year].rounds.length);
   assert.ok(S.valid(Seed.get(series,year),series,year),series+' '+year);
  }
  assert.equal(C.get(series,first-1,now),undefined);
 }
 const f1=C.years('F1','scoreCard',now);
 assert.equal(f1[0],2027);assert.equal(f1.at(-1),1950);
});
test('the shared window accepts every in-range season and rejects the year after current+1',()=>{
 const now=Date.parse('2026-11-19T00:00:00Z');
 const {SeasonCatalog:C}=runtime();
 const record=C.get('F2',2026,now);record.scoreCard=false;record.year=2027;
 assert.equal(C.get('F2',2026,now).scoreCard,true);
 assert.equal(C.get('F1',1950,now).calendar,'remote');
 assert.equal(C.get('F1',2024,now).standings,'jolpica');
 assert.equal(C.get('F1',2027,now).availability,'remote');
 for(const year of [1949,2028,NaN,Infinity,2026.5])assert.equal(C.get('F1',year,now),undefined);
 for(const raw of ['remote:2028','remote:2026extra','remote:02026','demo:2025','current',''])assert.equal(C.f1Selection(raw,true,now),undefined);
 for(const raw of ['demo:2026','remote:2026','remote:2024','remote:1950','remote:2027']){
  const parsed=C.f1Selection(raw,true,now);assert.equal(`${parsed.mode}:${parsed.season}`,raw);
 }
 const choices=C.f1Selections(true,now);
 assert.equal(`${choices[0].mode}:${choices[0].season}`,'demo:2026');
 assert.equal(choices[1].season,2027);assert.equal(choices.at(-1).season,1950);
 choices[0].season=1999;assert.equal(C.f1Selections(true,now)[0].season,2026);
});
