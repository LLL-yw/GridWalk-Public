const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const context=vm.createContext({});
vm.runInContext(stripTypeScriptTypes(fs.readFileSync('entry/src/main/ets/domain/SnapshotFreshness.ets','utf8'),{mode:'strip'}).replace(/\bexport\s+/g,''),context);
const F=vm.runInContext('SnapshotFreshness',context);const now=Date.parse('2026-11-06T00:00:00Z');
const iso=age=>new Date(now-age).toISOString();
test('foreground freshness shares a five minute retry budget across stale, invalid and future cache times',()=>{
 for(const fetched of [iso(3600000),iso(-3600000),'invalid']){
  assert.equal(F.needsRefresh(fetched,now,0),true);
  for(const last of [now,now-299999,now+4999])assert.equal(F.needsRefresh(fetched,now,last),false);
  assert.equal(F.needsRefresh(fetched,now,now-300000),true);
 }
 for(const age of [-300000,0,299999])assert.equal(F.needsRefresh(iso(age),now,0),false);
 assert.equal(F.needsRefresh(iso(300000),now,0),true);
 assert.equal(F.needsRefresh(iso(999999),NaN,0),false);
});
test('backward clock correction permits one recovery, then the new attempt throttles further retries',()=>{
 const future=iso(-3600000);const previousAttempt=now+3600000;
 assert.equal(F.assess(future,now).kind,'clock');
 assert.equal(F.needsRefresh(future,now,previousAttempt),true);
 assert.equal(F.needsRefresh(future,now,now),false);
 assert.equal(F.needsRefresh(iso(1000),now,previousAttempt),false);
 assert.equal(F.needsRefresh(iso(3600000),now,NaN),true);
});
