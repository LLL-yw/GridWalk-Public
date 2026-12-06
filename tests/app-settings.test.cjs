// Actual AppSettings SQL and immutable readers; SDK adapters are not device evidence.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const {createLayer}=require('./helpers/junior-rdb.cjs');
function layer(t){const l=createLayer();t.after(()=>l.close());
 const source=fs.readFileSync('entry/src/main/ets/data/AppSettings.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),l.context);
 const C=vm.runInContext('AppSettings',l.context);return{...l,store:new C(),create:()=>new C()};}
function record(l,id='active'){const row=l.database.prepare('SELECT PAYLOAD FROM APP_SETTINGS WHERE ID=?').get(id);return row?Object.fromEntries(JSON.parse(row.PAYLOAD).map(e=>[e.key,e.value])):undefined;}

test('atomic scalar modifications merge the latest shared list even when a caller holds an old read snapshot',async t=>{
 const l=layer(t);await l.store.save({},'calendarKeys','["base"]');const old=await l.store.open({});
 const other=l.create();await other.modify({},'calendarKeys',raw=>JSON.stringify(JSON.parse(raw).concat('new page')),'[]');
 const result=await l.store.modify({},'calendarKeys',raw=>JSON.stringify(JSON.parse(raw).concat('old editor')),'[]');
 assert.deepEqual(JSON.parse(result),['base','new page','old editor']);assert.equal(record(l).calendarKeys,result);
 assert.equal(await old.get('calendarKeys',''),'["base"]');assert.equal(l.state.results,l.state.closedResults);
});

test('invalid or throwing modifications roll back active and previous and do not poison later updates',async t=>{
 const l=layer(t);await l.store.save({},'count',1);await l.store.save({},'other',false);const active=record(l),backup=record(l,'previous');
 for(const transform of [()=>{throw Error('transform failed');},()=>[],()=>Infinity,()=> 'x'.repeat(600001)]){
  await assert.rejects(l.store.modify({},'count',transform,0));assert.deepEqual(record(l),active);assert.deepEqual(record(l,'previous'),backup);
 }
 assert.equal(await l.store.modify({},'count',value=>value+1,0),2);assert.equal(record(l).other,false);
});

test('busy modification retries against rolled-back state and publishes only the successfully committed scalar',async t=>{
 const l=layer(t);await l.store.save({},'count',0);let calls=0;
 l.state.commitError=Object.assign(Error('busy commit'),{code:14800024});
 assert.equal(await l.store.modify({},'count',value=>{calls++;return value+1;},0),1);
 assert.equal(calls,2);assert.equal(record(l).count,1);assert.equal(record(l,'previous').count,0);assert.equal(l.state.rollbacks,1);
});

test('settings migration retains original scalar choices, empty/false/zero and old namespace without flushing it',async t=>{
 const l=layer(t);l.settingsLegacy.set('dataSelection','remote:2025');l.settingsLegacy.set('dark',false);l.settingsLegacy.set('zero',0);l.settingsLegacy.set('timeZone','');
 l.settingsLegacy.set('unrelatedArray',[1,2]);const snapshot=await l.store.open({});
 assert.equal(await snapshot.get('dark',true),false);assert.equal(await snapshot.get('zero',9),0);assert.equal(await snapshot.get('timeZone','UTC'),'');
 assert.equal(await snapshot.get('missing','default'),'default');assert.equal(snapshot.recovered,false);
 assert.deepEqual(record(l),{dataSelection:'remote:2025',dark:false,zero:0,timeZone:''});assert.equal(l.settingsLegacy.get('dataSelection'),'remote:2025');
 await l.store.save({},'dataSelection','remote:2026');assert.equal(record(l).dataSelection,'remote:2026');assert.equal(l.settingsLegacy.get('dataSelection'),'remote:2025');
});
test('concurrent reads coalesce and initialization failures can retry without restarting the page',async t=>{
 const l=layer(t);l.state.openError=Error('temporary open error');
 const operations=await Promise.allSettled([l.store.open({}),l.store.open({})]);assert.equal(operations.every(r=>r.status==='rejected'),true);assert.equal(l.state.opens,1);
 await l.store.save({},'appearanceMode','system');assert.equal(l.state.opens,2);assert.equal(record(l).appearanceMode,'system');
 assert.equal(await (await l.store.open({})).get('appearanceMode',''),'system');
});
test('concurrent page choices retain invocation order and merge fields transactionally',async t=>{
 const l=layer(t);const other=l.create();await Promise.all([
  l.store.save({},'gripMode','left'),other.save({},'gripMode','right'),l.store.save({},'dark',false),other.save({},'zero',0),l.store.save({},'timeZone','')]);
 assert.deepEqual(record(l),{gripMode:'right',dark:false,zero:0,timeZone:''});
 assert.equal(l.state.results,l.state.closedResults);assert.equal(l.state.opens,1);
});
test('opened read snapshots stay immutable while a later save or another page changes preferences',async t=>{
 const l=layer(t);await l.store.save({},'driver','norris');const before=await l.store.open({});
 await l.create().save({},'driver','piastri');assert.equal(await before.get('driver',''),'norris');assert.equal(await (await l.store.open({})).get('driver',''),'piastri');
});
test('failed writes or commits preserve the active/backup pair and allow a subsequent unrelated save',async t=>{
 const l=layer(t);await l.store.save({},'dataSelection','remote:2025');await l.store.save({},'gripMode','left');
 const active=record(l);const backup=record(l,'previous');
 for(const fault of ['writeError','commitError','second-write']){
  if(fault==='second-write')l.state.writeNth=2;else l.state[fault]=Error('injected '+fault);
  await assert.rejects(l.store.save({},'dataSelection','remote:2026'),/injected/);
  assert.deepEqual(record(l),active);assert.deepEqual(record(l,'previous'),backup);
 }
 await l.create().save({},'juniorSeason',2026);assert.equal(record(l).dataSelection,'remote:2025');assert.equal(record(l).juniorSeason,2026);
});

test('failed first migration preserves the old choices and retries without partial active rows',async t=>{
 const l=layer(t);l.settingsLegacy.set('dataSelection','remote:2025');l.state.commitError=Error('migration failed');
 await assert.rejects(l.store.open({}),/migration failed/);assert.equal(record(l),undefined);
 assert.equal(l.settingsLegacy.get('dataSelection'),'remote:2025');
 const snapshot=await l.store.open({});assert.equal(await snapshot.get('dataSelection',''),'remote:2025');
 assert.equal(l.state.results,l.state.closedResults);
});
test('a bad active record falls back explicitly to the previous record and a new save repairs it',async t=>{
 const l=layer(t);await l.store.save({},'dataSelection','remote:2025');await l.store.save({},'gripMode','left');
 l.database.prepare('UPDATE APP_SETTINGS SET PAYLOAD=? WHERE ID=?').run('{broken','active');
 l.state.legacyError=Error('old preferences must not be read again');
 const restored=await l.store.open({});assert.equal(restored.recovered,true);assert.equal(await restored.get('dataSelection',''),'remote:2025');assert.match(l.store.status,/恢复/);
 await l.store.save({},'gripMode','right');assert.deepEqual(record(l),{dataSelection:'remote:2025',gripMode:'right'});
 assert.equal((await l.store.open({})).recovered,false);
});
test('unreadable or doubly corrupt storage is never silently replaced by stale legacy settings',async t=>{
 const l=layer(t);await l.store.save({},'dataSelection','remote:2026');await l.store.save({},'gripMode','right');const saved=record(l);
 l.state.readError=Error('native read unavailable');await assert.rejects(l.store.open({}),/native read unavailable/);assert.deepEqual(record(l),saved);
 l.database.prepare('UPDATE APP_SETTINGS SET PAYLOAD=?').run('null');
 await assert.rejects(l.store.open({}),/损坏/);await assert.rejects(l.store.save({},'driver','norris'),/损坏/);
 assert.equal(l.database.prepare('SELECT PAYLOAD FROM APP_SETTINGS WHERE ID=?').get('active').PAYLOAD,'null');
});
test('other SQLite connections see old committed choices while the next active/backup transaction is held',async t=>{
 const l=layer(t);await l.store.save({},'gripMode','left');let release;let entered;const gate=new Promise(r=>release=r);const waiting=new Promise(r=>entered=r);
 l.state.beforeCommit=async()=>{entered();await gate;};const saving=l.store.save({},'gripMode','right');await waiting;
 try{const raw=l.reader.prepare('SELECT PAYLOAD FROM APP_SETTINGS WHERE ID=?').get('active').PAYLOAD;assert.equal(JSON.parse(raw).find(e=>e.key==='gripMode').value,'left');}
 finally{release();}await saving;assert.equal(record(l).gripMode,'right');
});
test('busy saves retry boundedly and invalid values cannot trigger a write',async t=>{
 const l=layer(t);await l.store.open({});l.state.beginError=Object.assign(Error('busy'),{code:14800024});await l.store.save({},'driver','norris');
 const count=l.state.writes;for(const [key,value] of [['bad/key','x'],['driver',NaN],['driver','x'.repeat(600001)],['constructor','x']]){
  await assert.rejects(l.store.save({},key,value),/无效/);
 }
 assert.equal(l.state.writes,count);assert.equal(record(l).driver,'norris');
});


test('selecting an F1 favorite atomically retires only the corresponding cross-series preference', async t => {
  const db = layer(t);
  await db.store.save({}, 'supportedTeam', 'IndyCar · Honda');
  await db.store.save({}, 'supportedDriver', 'FE · Driver');
  const before = record(db);
  db.state.commitError = Error('storage busy');
  await assert.rejects(db.store.save({}, 'driver', 'piastri', 'supportedDriver'));
  assert.deepEqual(record(db), before);
  await db.store.save({}, 'driver', 'piastri', 'supportedDriver');
  assert.deepEqual(record(db), {supportedTeam:'IndyCar · Honda',driver:'piastri'});
  assert.deepEqual(record(db, 'previous'), before);
});
