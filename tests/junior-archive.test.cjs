const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const {stripTypeScriptTypes}=require('node:module');
const source=require('../tools/junior-standings/archive-2025-source.json');
const {parseTotals}=require('../tools/junior-standings/import-archive.cjs');
function runtime(t){
 let network=0;
 const layer=require('./helpers/junior-rdb.cjs').createLayer({transport:{async get(){network++;throw Error('unexpected network')}}});
 t.after(()=>layer.close());return{...layer,saved:layer.legacy,network:()=>network};
}
test('official 2025 final archives preserve all published ranks and matching driver/team total sums',t=>{
 const {JuniorStandings:S}=runtime(t);
 for(const snapshot of source.snapshots){
  assert.equal(S.valid(snapshot,snapshot.series,2025),true);
  assert.equal(S.isArchive(snapshot),true);
  const f2=snapshot.series==='F2';
  assert.equal(snapshot.drivers.length,f2?27:37); assert.equal(snapshot.teams.length,f2?11:10);
  assert.equal(snapshot.drivers[0].points,f2?211:166); assert.equal(snapshot.teams[0].points,f2?316:314);
  const sum=rows=>rows.reduce((n,r)=>n+r.points,0);
  assert.equal(sum(snapshot.drivers),sum(snapshot.teams));
  assert.match(snapshot.drivers.find(r=>r.name.includes('INTHRAPHUVASAK')).name,/^T\. INTHRAPHUVASAK$/);
  assert.equal(S.valid({...snapshot,teamSourceUrl:'https://example.com/other.pdf'},snapshot.series,2025),false);
  assert.equal(S.valid({...snapshot,round:1},snapshot.series,2025),false);
  assert.equal(S.valid({...snapshot,season:2026},snapshot.series,2026),false);
 }
 assert.equal(source.documents.length,4);
 for(const doc of source.documents)assert.match(doc.sha256,/^[a-f0-9]{64}$/);
});
test('archival reads are offline, immutable and immune to a newer partial web-cache record',async t=>{
 const layer=runtime(t); await layer.repository.initialize({});
 const snapshot=source.snapshots[0];
 layer.saved.set('F2_2025',JSON.stringify({...snapshot,sourceType:undefined,sourceUrl:'https://www.fiaformula2.com/en/standings/2025/drivers',round:1,fetchedAt:'2099-01-01T00:00:00Z'}));
 const first=await layer.repository.read('F2',2025);
 assert.equal(first.round,14); assert.equal(first.drivers[0].points,211);
 first.drivers[0].points=0;
 assert.equal((await layer.repository.read('F2',2025)).drivers[0].points,211);
 await assert.rejects(layer.repository.refresh('F2',2025),/年终档案/);
 assert.equal(layer.network(),0);
 assert.equal((await layer.repository.read('F2',2026)).drivers[0].points,207);
});
test('PDF totals import retains wrapped names and rejects missing rows or unexpected lines',()=>{
 const text='PAGE 1\nDRIVER TOTAL\n1 A. TEST 8\nT.\n2 0\nINTHRAPHUVASAK\n© footer\nignored';
 assert.deepEqual(parseTotals(text),[{position:1,name:'A. TEST',points:8},{position:2,name:'T. INTHRAPHUVASAK',points:0}]);
 assert.throws(()=>parseTotals(text.replace('2 0','3 0')),/order/);
 assert.throws(()=>parseTotals(text.replace('INTHRAPHUVASAK','Unknown 8')));
 assert.throws(()=>parseTotals('PAGE 1\nDRIVER TOTAL\nT.\n1 0'));
});
