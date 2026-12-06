// Public Jolpica responses reduced to fields used by the app; no live HTTP in tests.
const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const {createLayer}=require('./helpers/junior-rdb.cjs');
const fixtures={race:require('./fixtures/f1-results/results-2025-24.json'),qualifying:require('./fixtures/f1-results/qualifying-2025-24.json'),sprint:require('./fixtures/f1-results/sprint-2025-21.json')};
const copy=value=>JSON.parse(JSON.stringify(value));
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
function layer(t){
 const l=createLayer();t.after(()=>l.close());
 vm.runInContext('class JolpicaNativeTransport {} const JOLPICA_TIMEOUT_MS=45000;',l.context);
 for(const file of ['domain/SeasonCatalog','domain/F1Results','data/F1ResultsParser','data/F1ResultsStore','data/F1ResultsRepository']){
  const source=fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),l.context);
 }
 return Object.assign(l,vm.runInContext('({F1Results,F1ResultsParser,F1ResultsStore,F1ResultsRepository})',l.context));
}
function body(kind='race'){return copy(fixtures[kind]);}
function parse(l,kind='race',value=body(kind),offset=0){return l.F1ResultsParser.parse(JSON.stringify(value),2025,kind==='sprint'?21:24,kind,offset);}
function snapshot(l,kind='race'){
 const p=parse(l,kind);const round=kind==='sprint'?21:24;
 return{season:2025,round,kind,raceName:p.raceName,circuitId:p.circuitId,date:p.date,
  fetchedAt:'2026-11-06T16:04:30.366Z',sourceUrl:l.F1Results.url(2025,round,kind),rows:p.rows};
}
const rawRows=(b,kind='race')=>b.MRData.RaceTable.Races[0][{race:'Results',qualifying:'QualifyingResults',sprint:'SprintResults'}[kind]];

test('every shipped race, sprint and qualifying file opens offline until replaced by a cached result', async t => {
  const l = layer(t);
  const { F1Results, F1ResultsRepository, F1ResultsStore } = l;
  l.context.util = { TextDecoder: class { decodeToString(bytes) { return bytes.toString('utf8'); } } };
  const repository = new F1ResultsRepository();
  await repository.initialize({ resourceManager: { getRawFileContent(name) {
    return fs.promises.readFile('entry/src/main/resources/rawfile/' + name);
  } } });
  const dir = 'entry/src/main/resources/rawfile/offline';
  const files = fs.readdirSync(dir).filter(file => /^result-\d+-\d+-(race|qualifying|sprint)\.json$/.test(file));
  assert.equal(files.filter(file => file.startsWith('result-2025-')).length, 54);
  for (const file of files) {
    const data = JSON.parse(fs.readFileSync(dir + '/' + file));
    assert.equal(F1Results.valid(data, true), true, file);
    assert.equal(file, `result-${data.season}-${data.round}-${data.kind}.json`);
    assert.equal((await repository.read(data.season, data.round, data.kind)).sourceUrl, data.sourceUrl, file);
    if (data.sourceUrl.startsWith('https://github.com/')) { assert.equal(F1Results.valid(data), false); }
  }
  const qualifying = JSON.parse(fs.readFileSync(dir + '/result-2025-1-qualifying.json'));
  assert.equal(qualifying.rows[0].q3, '1:15.096');
  assert.equal(F1Results.valid({ ...qualifying, sourceUrl: 'https://example.com/f1db' }, true), false);
  const corrected = snapshot(l);
  await F1ResultsStore.getInstance().save(corrected);
  assert.equal((await repository.read(2025, 24, 'race')).sourceUrl, corrected.sourceUrl);
});

test('real published race, qualifying and sprint envelopes preserve classifications and session points',t=>{
 const l=layer(t);
 for(const kind of ['race','qualifying','sprint']){
  const s=snapshot(l,kind);assert.equal(l.F1Results.valid(s),true);assert.equal(s.rows.length,20);
  assert.equal(s.rows[0].driverId,kind==='sprint'?'norris':'max_verstappen');assert.equal(s.rows[0].position,1);
  assert.equal(s.rows[0].points,kind==='qualifying'?undefined:kind==='race'?25:8);
 }
 const q=snapshot(l,'qualifying');assert.ok(q.rows[0].q3);assert.equal(q.rows.at(-1).q3,'');
 assert.equal(snapshot(l).circuitId,'yas_marina');assert.equal(snapshot(l,'sprint').circuitId,'interlagos');
});

test('optional classification and constructor stay unknown, while source status remains explicit',t=>{
 const l=layer(t);const b=body('qualifying');const row=rawRows(b,'qualifying')[0];
 delete row.position;delete row.Constructor;row.positionText='';row.points='999';
 const p=parse(l,'qualifying',b);assert.equal(p.rows[0].position,undefined);assert.equal(p.rows[0].teamId,'');
 assert.equal(p.rows[0].points,undefined);assert.equal(l.F1Results.status('Engine'),'Engine');
 assert.equal(l.F1Results.status('+2 Laps'),'落后 2 圈');assert.equal(l.F1Results.status('Disqualified'),'取消资格');
});

test('wrong series, season, round, page metadata and impossible dates reject incomplete source responses',t=>{
 const l=layer(t);
 for(const change of [b=>b.MRData.series='f2',b=>b.MRData.RaceTable.season='2026',
  b=>b.MRData.RaceTable.Races[0].round='23',b=>b.MRData.offset='1',b=>b.MRData.total='19',
  b=>b.MRData.RaceTable.Races[0].date='2025-02-30',b=>rawRows(b)[0].points='NaN',
  b=>rawRows(b)[0].status='Finished\nextra',b=>rawRows(b)[0].Driver.driverId='../other']){
  const b=body();change(b);assert.throws(()=>parse(l,'race',b));
 }
 assert.throws(()=>l.F1ResultsParser.parse('{}',2027,1,'race',0));
 const s=snapshot(l);s.rows[1].driverId=s.rows[0].driverId;assert.equal(l.F1Results.valid(s),false);
 const p=snapshot(l);p.rows[1].position=p.rows[0].position;assert.equal(l.F1Results.valid(p),false);
 for(const change of [s=>s.raceName=' ',s=>s.raceName='Race\nExtra',s=>s.rows[0].name='Driver\rX',
  s=>s.rows[0].teamName='',s=>s.date='2026-12-07']){
  const s=snapshot(l);change(s);assert.equal(l.F1Results.valid(s),false);
 }
});

test('database partitions season, round and session without changing championship or widget tables',async t=>{
 const l=layer(t);const store=l.F1ResultsStore.getInstance();await store.initialize({});
 l.database.exec("CREATE TABLE WIDGET_CONFIG (PAYLOAD TEXT); INSERT INTO WIDGET_CONFIG VALUES ('keep'); CREATE TABLE SNAPSHOT (PAYLOAD TEXT); INSERT INTO SNAPSHOT VALUES ('totals')");
 for(const kind of ['race','qualifying','sprint'])await store.save(snapshot(l,kind));
 const next={...snapshot(l),season:2026,date:'2026-12-07',sourceUrl:l.F1Results.url(2026,24,'race')};await store.save(next);
 assert.equal((await store.read(2025,24,'race')).rows[0].points,25);
 assert.equal((await store.read(2025,24,'qualifying')).rows[0].points,undefined);
 assert.equal((await store.read(2026,24,'race')).season,2026);assert.equal(await store.read(2025,23,'race'),undefined);
 assert.equal(l.database.prepare('SELECT PAYLOAD FROM WIDGET_CONFIG').get().PAYLOAD,'keep');
 assert.equal(l.database.prepare('SELECT PAYLOAD FROM SNAPSHOT').get().PAYLOAD,'totals');
 assert.equal(l.state.results,l.state.closedResults);
});

test('failed commits keep the previous result, queued writes copy intent and fresh processes restore it',async t=>{
 const l=layer(t);const store=l.F1ResultsStore.getInstance();await store.initialize({});await store.save(snapshot(l));
 l.state.commitError=Error('disk unavailable');const corrected=snapshot(l);corrected.rows[0].points=24;
 await assert.rejects(store.save(corrected),/disk unavailable/);assert.equal((await store.read(2025,24,'race')).rows[0].points,25);
 const save=store.save(corrected);corrected.rows[0].points=23;await save;
 assert.equal((await store.read(2025,24,'race')).rows[0].points,24);assert.equal(l.state.rollbacks,1);
 const second=l.runtime().context;
 for(const file of ['domain/SeasonCatalog','domain/F1Results','data/F1ResultsStore']){
  const s=fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(s,{mode:'strip'}).replace(/\bexport\s+/g,''),second);
 }
 const restored=vm.runInContext('F1ResultsStore.getInstance()',second);await restored.initialize({});
 assert.equal((await restored.read(2025,24,'race')).rows[0].points,24);
});

test('open failures can retry and corrupt cache payloads are ignored with cursors closed',async t=>{
 const l=layer(t);const store=l.F1ResultsStore.getInstance();l.state.schemaError=Error('schema locked');
 await assert.rejects(store.initialize({}),/schema locked/);assert.equal(l.state.closes,1);
 await store.initialize({});await store.save(snapshot(l));
 l.database.prepare('UPDATE F1_SESSION_RESULTS SET PAYLOAD=?').run('{broken');
 assert.equal(await store.read(2025,24,'race'),undefined);assert.equal(l.state.results,l.state.closedResults);
});

test('multiple repository instances coalesce one fetch and return independent mutable copies',async t=>{
 const l=layer(t);const entered=deferred(),gate=deferred();let calls=0;let url;
 const transport={async get(u,deadline){calls++;url=u;assert.ok(deadline>Date.now());entered.resolve();await gate.promise;return JSON.stringify(body());}};
 const a=new l.F1ResultsRepository(transport),b=new l.F1ResultsRepository(transport);
 await a.initialize({});await b.initialize({});const first=a.refresh(2025,24,'race','yas_marina');await entered.promise;
 const second=b.refresh(2025,24,'race','yas_marina');gate.resolve();const [x,y]=await Promise.all([first,second]);
 assert.equal(calls,1);assert.match(url,/\/2025\/24\/results\.json\?limit=100&offset=0$/);
 x.rows[0].points=999;assert.equal(y.rows[0].points,25);assert.equal((await a.read(2025,24,'race')).rows[0].points,25);
 assert.equal(await a.read(2025,24,'race','interlagos'),undefined);
});

test('empty unpublished responses never replace cached results or advance their freshness',async t=>{
 const l=layer(t);const empty=body();empty.MRData.total='0';empty.MRData.RaceTable.Races=[];
 const r=new l.F1ResultsRepository({async get(){return JSON.stringify(empty);}});await r.initialize({});
 assert.equal(await r.refresh(2025,24,'race'),undefined);
 const before=snapshot(l);await l.F1ResultsStore.getInstance().save(before);
 await assert.rejects(r.refresh(2025,24,'race'),/保留原记录/);
 assert.equal((await r.read(2025,24,'race')).fetchedAt,before.fetchedAt);
});

test('an empty refresh on a fresh install preserves a packaged F1 session', async t => {
  const l = layer(t);
  l.context.util = { TextDecoder: class { decodeToString(bytes) { return bytes.toString('utf8'); } } };
  const empty = body();
  empty.MRData.total = '0';
  empty.MRData.RaceTable.Races = [];
  const repo = new l.F1ResultsRepository({ async get() { return JSON.stringify(empty); } });
  await repo.initialize({ resourceManager: { getRawFileContent(name) {
    return fs.promises.readFile('entry/src/main/resources/rawfile/' + name);
  } } });
  const before = await repo.read(2025, 24, 'race');
  assert.ok(before.rows.length);
  await assert.rejects(repo.refresh(2025, 24, 'race', before.circuitId), /保留原记录/);
  assert.equal((await repo.read(2025, 24, 'race')).rows.length, before.rows.length);
});

test('all pages share a deadline and metadata; partial or changing pages never replace complete cache',async t=>{
 const l=layer(t);let invalid=false;const calls=[];
 const r=new l.F1ResultsRepository({async get(url,deadline){calls.push({url,deadline});
  const offset=Number(new URL(url).searchParams.get('offset'));const b=body();b.MRData.offset=String(offset);b.MRData.limit='10';
  b.MRData.RaceTable.Races[0].Results=rawRows(b).slice(offset,offset+10);
  if(invalid&&offset===10)b.MRData.RaceTable.Races[0].raceName='changed';return JSON.stringify(b);
 }});await r.initialize({});const good=await r.refresh(2025,24,'race');
 assert.equal(good.rows.length,20);assert.equal(calls[0].deadline,calls[1].deadline);assert.match(calls[1].url,/offset=10$/);
 invalid=true;await assert.rejects(r.refresh(2025,24,'race'),/已变化/);
 assert.equal((await r.read(2025,24,'race')).fetchedAt,good.fetchedAt);
});

test('circuit mismatch, malformed identity and storage failure cannot publish a new snapshot',async t=>{
 const l=layer(t);let response=body();let calls=0;
 const r=new l.F1ResultsRepository({async get(){calls++;return JSON.stringify(response);}});await r.initialize({});
 await assert.rejects(r.refresh(1949,24,'race'));assert.equal(calls,0);
 await assert.rejects(r.refresh(2025,24,'race','interlagos'),/赛道资料/);
 response=body();rawRows(response)[1].Driver.driverId=rawRows(response)[0].Driver.driverId;
 await assert.rejects(r.refresh(2025,24,'race'),/完整性/);assert.equal(await r.read(2025,24,'race'),undefined);
 response=body();l.state.commitError=Error('disk full');await assert.rejects(r.refresh(2025,24,'race'),/disk full/);
 assert.equal(await r.read(2025,24,'race'),undefined);assert.equal((await r.refresh(2025,24,'race')).rows.length,20);
});
