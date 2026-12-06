const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const path=require('node:path');const vm=require('node:vm');const crypto=require('node:crypto');
const {stripTypeScriptTypes}=require('node:module');const source=require('../tools/junior-standings/standings-source.json');const {augmentReviewed}=require('../tools/junior-standings/generate.cjs');
const clone=x=>JSON.parse(JSON.stringify(x));const context=vm.createContext({});
for(const file of ['domain/SeasonWindow.ets','domain/JuniorStandings.ets','data/JuniorStandingsParser.ets','domain/JuniorComparison.ets']){
 const text=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');vm.runInContext(stripTypeScriptTypes(text,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
}
const {JuniorComparison:C,JuniorStandings:S,JuniorStandingsParser:P}=vm.runInContext('({JuniorComparison,JuniorStandings,JuniorStandingsParser})',context);
function page(series,kind,rows=require('./fixtures/junior-standings/'+series.toLowerCase()+'-'+kind+'.json')){
 const payload=JSON.stringify({c:['','en','standings','2026',kind],standings:rows});
 return '<img src="/'+series.toLowerCase()+'/"><script>self.__next_f.push('+JSON.stringify([1,payload])+')</script>';
}

test('comparison preserves manual IDs, repairs missing choices and swaps sides rather than comparing one object to itself',()=>{
 const rows=source.snapshots[0].drivers;const a=rows[1].id,b=rows[3].id;
 const ids=C.select(rows,a,b);assert.equal(ids.leftId,a);assert.equal(ids.rightId,b);
 const swapped=C.choose(rows,a,b,true,b);assert.equal(swapped.leftId,b);assert.equal(swapped.rightId,a);
 const mirrored=C.choose(rows,a,b,false,a);assert.equal(mirrored.leftId,b);assert.equal(mirrored.rightId,a);
 assert.notEqual(C.select(rows,'missing','missing').leftId,C.select(rows,'missing','missing').rightId);
 assert.equal(C.select([],a,b).leftId,'');assert.equal(C.select([rows[0]],a,b).rightId,'');
});
test('reviewed per-round series reproduce official totals without changing source arrays',()=>{
 for(const snapshot of source.snapshots)for(const kind of ['drivers','teams']){
  const [a,b]=snapshot[kind];const original=JSON.stringify([a,b]);const trend=C.trend(a,b);
  assert.equal(trend.length,snapshot.round);assert.equal(trend.at(-1).left,a.points);assert.equal(trend.at(-1).right,b.points);
  assert.equal(trend.every((p,i)=>p.round===i+1&&(i===0||p.left>=trend[i-1].left)),true);assert.equal(JSON.stringify([a,b]),original);
 }
});
test('missing, invalid or nonmatching per-round data cannot produce an invented trend',()=>{
 const [a,b]=clone(source.snapshots[0].drivers);const legacy={...a};delete legacy.roundPoints;
 assert.equal(C.trend(legacy,b).length,0);assert.equal(C.trend(undefined,b).length,0);
 for(const roundPoints of [[-1,2],[NaN,0],[1],[1,2],Array(21).fill(0)])assert.equal(C.trend({...a,roundPoints},b).length,0);
 const halves={...a,points:0.3,roundPoints:[0.1,0.2]};const other={...b,points:0.6,roundPoints:[0.2,0.4]};
 assert.equal(C.trend(halves,other).at(-1).left,0.3);
});
test('chart coordinates remain finite and bounded for zero, sparse, fractional and large totals at different sizes',()=>{
 for(const width of [120,320,720])for(const height of [80,180,300])for(const points of [[0,0],[0,0.5,1],[0,100,500]]){
  const data=C.coordinates(points,width,height,Math.max(...points));assert.equal(data.length,points.length);
  assert.equal(data.every(p=>Number.isFinite(p.x)&&Number.isFinite(p.y)&&p.x>=0&&p.x<=width&&p.y>=0&&p.y<=height),true);
  assert.ok(data.at(-1).x>data[0].x);assert.ok(data.at(-1).y<=data[0].y);
 }
 for(const args of [[[0,1],NaN,180,1],[[0,1],119,180,1],[[0,-1],320,180,1],[[0,2],320,180,1],[[1],320,180,1]])assert.equal(C.coordinates(...args).length,0);
});
test('official parser includes verified per-round sums but keeps a corrected official total when trend columns no longer reconcile',()=>{
 for(const series of ['F2','F3']){
  const parsed=P.parse(page(series,'drivers'),page(series,'teams'),series,2026,source.verifiedAt);
  assert.equal(parsed.drivers.every(row=>row.roundPoints.length===parsed.round),true);assert.equal(S.valid(parsed,series,2026),true);
 }
 const rows=clone(require('./fixtures/junior-standings/f2-drivers.json'));rows[0].championshipPoints++;
 const corrected=P.parse(page('F2','drivers',rows),page('F2','teams'),'F2',2026,source.verifiedAt);
 assert.equal(corrected.drivers[0].points,208);assert.equal(corrected.drivers[0].roundPoints,undefined);assert.equal(S.valid(corrected,'F2',2026),true);
});
test('cached optional round facts are validated while legacy snapshots remain supported',()=>{
 const snapshot=clone(source.snapshots[0]);assert.equal(S.valid(snapshot,'F2',2026),true);
 snapshot.drivers[0].roundPoints[0]++;assert.equal(S.valid(snapshot,'F2',2026),false);
 delete snapshot.drivers[0].roundPoints;assert.equal(S.valid(snapshot,'F2',2026),true);
 snapshot.drivers[0].roundPoints=[0];assert.equal(S.valid(snapshot,'F2',2026),false);
});
test('reviewed augmentation verifies original page hashes and preserves original fetch/verification timestamps and totals',t=>{
 const root=path.resolve('.cache/junior-round-import-tests');fs.mkdirSync(root,{recursive:true});const dir=fs.mkdtempSync(path.join(root,'case-'));const files=[];
 t.after(()=>{for(const file of files)fs.rmSync(file);fs.rmdirSync(dir);});
 const reviewed=clone(source);reviewed.pages=[];
 for(const snapshot of reviewed.snapshots){for(const kind of ['drivers','teams']){
  const html=page(snapshot.series,kind);const file=path.join(dir,snapshot.series.toLowerCase()+'-2026-'+kind+'.html');fs.writeFileSync(file,html);files.push(file);
  reviewed.pages.push({url:`https://www.fiaformula${snapshot.series.slice(1)}.com/en/standings/2026/${kind}`,sha256:crypto.createHash('sha256').update(html).digest('hex')});
 }for(const row of snapshot.drivers.concat(snapshot.teams))delete row.roundPoints;}
 const result=augmentReviewed(reviewed,dir);assert.equal(result.verifiedAt,reviewed.verifiedAt);
 for(let i=0;i<result.snapshots.length;i++){assert.equal(result.snapshots[i].fetchedAt,reviewed.snapshots[i].fetchedAt);assert.equal(result.snapshots[i].round,reviewed.snapshots[i].round);}
 const mismatch=clone(reviewed);mismatch.pages[0].sha256='0'.repeat(64);assert.throws(()=>augmentReviewed(mismatch,dir),/hash does not match/);
 const changed=clone(reviewed);changed.snapshots[0].drivers[0].points++;assert.throws(()=>augmentReviewed(changed,dir),/totals\/identity changed/);
});
