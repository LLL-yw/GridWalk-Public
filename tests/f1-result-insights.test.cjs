// One-session arithmetic from actual published envelopes; no live timing or full-season inference.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const context=vm.createContext({});
for(const file of ['domain/SeasonWindow','domain/SeasonCatalog','domain/F1Results','data/F1ResultsParser','domain/F1ResultInsights']){
 const source=fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
}
const {F1ResultInsights:I,F1ResultsParser:P,F1Results:R}=vm.runInContext('({F1ResultInsights,F1ResultsParser,F1Results})',context);
const race=P.parse(JSON.stringify(require('./fixtures/f1-results/results-2025-24.json')),2025,24,'race',0).rows;
const qualifying=P.parse(JSON.stringify(require('./fixtures/f1-results/qualifying-2025-24.json')),2025,24,'qualifying',0).rows;
const row=(id,rows=race)=>rows.find(r=>r.driverId===id);
const copy=value=>JSON.parse(JSON.stringify(value));

test('favorite defaults to the teammate from the actual session constructor while manual choices survive refresh',()=>{
 let s=I.select(race,'','','norris');assert.equal(s.leftId,'norris');assert.equal(s.rightId,'piastri');
 s=I.select(race,'max_verstappen','norris','piastri');assert.equal(s.leftId,'max_verstappen');assert.equal(s.rightId,'norris');
 const rows=[{driverId:'known',teamId:'team'},{driverId:'unknown-a',teamId:''},{driverId:'unknown-b',teamId:''}];
 s=I.select(rows,'unknown-a','');assert.equal(s.rightId,'known','unknown constructors must not be treated as teammates');
});

test('choosing the other side swaps distinct IDs and missing or single-driver snapshots repair safely',()=>{
 let s=I.choose(race,'norris','piastri',true,'piastri');assert.equal(s.leftId,'piastri');assert.equal(s.rightId,'norris');
 s=I.choose(race,'norris','piastri',false,'norris');assert.equal(s.leftId,'piastri');assert.equal(s.rightId,'norris');
 s=I.choose(race,'norris','piastri',true,'unknown');assert.equal(s.leftId,'norris');
 s=I.select([row('norris')],'piastri','piastri');assert.equal(s.leftId,'norris');assert.equal(s.rightId,'');
 s=I.select([],'norris','piastri');assert.equal(s.leftId,'');assert.equal(s.rightId,'');
});

test('published qualifying times compare in exact milliseconds within the last shared phase',()=>{
 const a=copy(row('norris',qualifying)),b=copy(row('piastri',qualifying));
 let delta=I.qualifying(a,b);assert.equal(delta.phase,'Q3');assert.equal(delta.milliseconds,-29);
 a.q3='';delta=I.qualifying(a,b);assert.equal(delta.phase,'Q2');assert.equal(delta.milliseconds,-217);
 a.q2='';delta=I.qualifying(a,b);assert.equal(delta.phase,'Q1');assert.equal(delta.milliseconds,573);
 a.q1='';assert.equal(I.qualifying(a,b),undefined);assert.equal(I.qualifying(b,b),undefined);
 assert.equal(I.qualifying(undefined,b),undefined);
});

test('qualifying comparison rejects zero, ambiguous, annotated, non-finite and malformed laps without guessing precision',()=>{
 assert.equal(I.lapMillis('1:22.207'),82207);assert.equal(I.lapMillis('59.999'),59999);
 for(const value of ['0:00.000','00.000','1:60.000','1:2.123','1:22.2','1:22.2071','1:22.207*',' 1:22.207','-1:22.207','10:00.000',undefined]){
  assert.equal(I.lapMillis(value),undefined,String(value));
 }
 const a=copy(row('norris',qualifying)),b=copy(row('piastri',qualifying));a.q3='1:60.000';
 assert.equal(I.qualifying(a,b).phase,'Q2');
 a.q3=b.q3;assert.equal(I.qualifying(a,b).milliseconds,0);
});

test('classification and grid changes preserve R or D and never invent pit-lane positions or overtakes',()=>{
 assert.equal(I.gridChange(row('piastri')),1);assert.equal(I.gridChange(row('norris')),-1);
 const base=copy(row('norris'));
 for(const change of [{positionText:'R'},{positionText:'D'},{grid:0},{grid:undefined},{position:undefined},{grid:2.5}]){
  assert.equal(I.gridChange({...base,...change}),undefined);
 }
 assert.equal(I.classification({...base,positionText:'R'}),'R');assert.equal(I.classification({...base,position:undefined,positionText:''}),'—');
 assert.equal(I.classification(undefined),'—');
});

test('a cache with conflicting numeric classification labels fails validation rather than exposing contradictory comparisons',()=>{
 const snapshot={season:2025,round:24,kind:'race',raceName:'Abu Dhabi Grand Prix',circuitId:'yas_marina',date:'2025-12-07',
  fetchedAt:'2026-11-06T16:04:30.366Z',sourceUrl:R.url(2025,24,'race'),rows:copy(race)};
 assert.equal(R.valid(snapshot),true);snapshot.rows[0].positionText='2';assert.equal(R.valid(snapshot),false);
 snapshot.rows[0].positionText='R';assert.equal(R.valid(snapshot),true);
});
