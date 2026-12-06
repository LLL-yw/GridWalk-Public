const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const { parser, render } = require('../tools/junior-standings/generate.cjs');
const source = require('../tools/junior-standings/standings-source.json');
const fixtures = {};
for (const series of ['F2', 'F3']) for (const kind of ['drivers', 'teams']) {
  fixtures[`${series}/${kind}`] = require(`./fixtures/junior-standings/${series.toLowerCase()}-${kind}.json`);
}
const clone = value => JSON.parse(JSON.stringify(value));
function page(series, kind, { year = 2026, rows = clone(fixtures[`${series}/${kind}`]) } = {}) {
  // Actual structured official rows, carried in the same Next.js script envelope.
  const payload = `0:${JSON.stringify({ c: ['', 'en', 'standings', String(year), kind + '?_rsc=test'] })}\n` +
    `1:${JSON.stringify({ standings: rows })}`;
  // Split inside a JSON string, as a streaming response may do.
  const chunks = [payload.slice(0, 137), payload.slice(137)];
  return `<img src="/common/${series.toLowerCase()}/${year}/logo">` +
    chunks.map(chunk => `<script>self.__next_f.push(${JSON.stringify([1, chunk])})</script>`).join('');
}
const P = parser();
test('a newly published junior season parses and persists independently of bundled years', async t => {
  const next = new Date().getUTCFullYear() + 1;
  const l = layer(t);
  await l.store.initialize({});
  const parsed = P.parse(page('F2','drivers',{year:next}), page('F2','teams',{year:next}), 'F2', next);
  await l.store.save(parsed);
  assert.equal((await l.store.read('F2', next)).round, parsed.round);
});
test('final FIA documents parse as a matched pair and retain all provenance', () => {
  for (const archive of require('../tools/junior-standings/archive-2025-source.json').snapshots) {
    const { drivers, teams, ...metadata } = archive;
    const driverPage = JSON.stringify({ ...metadata, kind: 'drivers', rows: drivers });
    const teamPage = { ...metadata, kind: 'teams', rows: teams };
    assert.deepEqual(clone(P.parse(driverPage, JSON.stringify(teamPage), archive.series, archive.season)), archive);
    assert.throws(() => P.parse(driverPage, JSON.stringify({ ...teamPage, round: 1 }), archive.series, archive.season));
    assert.throws(() => P.parse(driverPage, driverPage, archive.series, archive.season));
  }
});
function parse(series = 'F2', driverOptions, teamOptions) {
  return P.parse(page(series, 'drivers', driverOptions), page(series, 'teams', teamOptions), series, 2026, source.verifiedAt);
}

test('official complete tables preserve totals, full names, fractional points and published noncontiguous ranks', () => {
  const f2 = parse(); const f3 = parse('F3');
  assert.equal(f2.drivers.length, 23); assert.equal(f2.teams.length, 11); assert.equal(f2.round, 12);
  assert.equal(f2.drivers[0].name, 'Rafael Câmara'); assert.equal(f2.drivers[0].points, 207);
  assert.equal(f2.teams[0].points, 333);
  assert.equal(f3.drivers.length, 34); assert.equal(f3.teams.length, 10); assert.equal(f3.round, 9);
  assert.equal(f3.drivers.at(-1).position, 35, 'never renumber official gaps');
  const rows = clone(fixtures['F2/drivers']); rows[0].championshipPoints = 207.5;
  assert.equal(parse('F2', { rows }).drivers[0].points, 207.5);
});

test('wrong year, wrong series, unsupported request and empty historical page are rejected', () => {
  assert.throws(() => parse('F2', { year: 2025 }), /年份不匹配/);
  assert.throws(() => P.parse(page('F3', 'drivers'), page('F3', 'teams'), 'F2', 2026), /不匹配/);
  assert.throws(() => P.parse('', '', 'F1', 2026), /不支持/);
  assert.throws(() => parse('F2', { rows: [] }), /暂未提供/);
});

test('rejects incomplete or mixed-round tables including same-round missing sessions', () => {
  const teams = clone(fixtures['F2/teams']);
  for (const row of teams) row.points[11] = [null, null, null];
  assert.throws(() => parse('F2', undefined, { rows: teams }), /进度不同/);
  const partial = clone(fixtures['F2/teams']);
  for (const row of partial) row.points[11][2] = null;
  assert.throws(() => parse('F2', undefined, { rows: partial }), /进度不同/);
  const one = clone(fixtures['F2/drivers']); one[1].points[11][2] = null;
  assert.throws(() => parse('F2', { rows: one }), /完整更新/);
});

test('mid-season arrivals and departures can miss entire rounds without changing published ranks', () => {
  const rows = clone(fixtures['F2/drivers']);
  const clear = sessions => sessions.map(() => null);
  rows[0].points[0] = clear(rows[0].points[0]);
  const newcomer = rows.at(-1);
  newcomer.driverReference = 'reserve-driver';
  newcomer.points = newcomer.points.map((sessions, i) => i < 11 ? clear(sessions) : sessions);
  rows[1].points[11] = clear(rows[1].points[11]);
  const result = parse('F2', { rows });
  assert.equal(result.round, 12);
  assert.equal(result.drivers.at(-1).id, 'reserve-driver');
  assert.equal(result.drivers.at(-1).roundPoints, undefined);
  assert.equal(result.drivers[1].roundPoints, undefined);
});

test('rejects duplicate IDs, wrong ordering, missing identity and malformed numeric totals', () => {
  for (const change of [rows => { rows[1].driverReference = rows[0].driverReference; },
    rows => { rows[1].displayPosition = '1'; }, rows => { rows[0].championshipPoints = -1; },
    rows => { rows[0].championshipPoints = '207'; }, rows => { rows[0].driverFirstName = ''; },
    rows => { rows[0].driverFirstName = true; }, rows => { rows[0].driverLastName = {}; },
    rows => { rows[0].points[0] = [false, 18]; }]) {
    const rows = clone(fixtures['F2/drivers']); change(rows);
    assert.throws(() => parse('F2', { rows }));
  }
});

test('bundled seeds exactly match reviewed source and return independently mutable values', () => {
  const generated = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/data/JuniorStandingsSeed.ets'), 'utf8');
  assert.equal(generated, render(source));
  for (const series of ['F2', 'F3']) {
    assert.deepEqual(JSON.parse(JSON.stringify(parse(series))), source.snapshots.find(item => item.series === series));
  }
});


const {createLayer}=require('./helpers/junior-rdb.cjs');
function snapshot(series='F2'){
 const value=clone(source.snapshots.find(item=>item.series===series));
 // These storage-fault fixtures also represent older caches without optional trends.
 for(const row of value.drivers.concat(value.teams))delete row.roundPoints;
 return value;
}
function transport(){const calls=[];return{calls,async get(url,deadline){calls.push({url,deadline});
 return page(url.includes('formula2')?'F2':'F3',url.endsWith('drivers')?'drivers':'teams');}};}
function layer(t,options){const value=createLayer(options);t.after(()=>value.close());return value;}

test('shared store adds its own table without touching existing F1 snapshots or card configurations',async t=>{
 const l=layer(t);l.database.exec("CREATE TABLE WIDGET_CONFIG (FORM_ID TEXT PRIMARY KEY, PAYLOAD TEXT);INSERT INTO WIDGET_CONFIG VALUES ('old','keep')");
 await Promise.all([l.store.initialize({}),l.store.initialize({})]);assert.equal(l.state.opens,1);
 await l.store.save(snapshot());assert.equal((await l.store.read('F2',2026)).drivers[0].points,207);
 assert.equal(await l.store.read('F3',2026),undefined);assert.equal(await l.store.read('F2',2025),undefined);
 assert.equal(l.database.prepare('SELECT PAYLOAD FROM WIDGET_CONFIG').get().PAYLOAD,'keep');
 assert.equal(l.state.results,l.state.closedResults);
});
test('legacy migration is read-only, validated, retryable and cannot overwrite a newer shared snapshot',async t=>{
 const l=layer(t);await l.store.initialize({});const legacy=snapshot();l.legacy.set('F2_2026',JSON.stringify(legacy));
 l.state.legacyError=Error('temporarily unavailable');await assert.rejects(l.store.migrateLegacy({},'F2',2026),/unavailable/);
 await l.store.migrateLegacy({},'F2',2026);assert.equal((await l.store.read('F2',2026)).fetchedAt,legacy.fetchedAt);
 const newer={...snapshot(),round:13};await l.store.save(newer);const restarted=l.runtime().JuniorStandingsStore.getInstance();
 await restarted.initialize({});await restarted.migrateLegacy({},'F2',2026);
 assert.equal((await restarted.read('F2',2026)).round,13);assert.equal(l.legacy.get('F2_2026'),JSON.stringify(legacy));
 const bad=l.runtime().JuniorStandingsStore.getInstance();l.legacy.set('F3_2026',JSON.stringify(snapshot()));
 await bad.initialize({});await bad.migrateLegacy({},'F3',2026);assert.equal(await bad.read('F3',2026),undefined);
});
test('same-round migration chooses the later fetch, while normal same-round corrections can survive clock changes',async t=>{
 const l=layer(t);await l.store.initialize({});const current=snapshot();await l.store.save(current);
 await l.store.save({...current,fetchedAt:'2026-01-01T00:00:00Z'},true);
 assert.equal((await l.store.read('F2',2026)).fetchedAt,current.fetchedAt);
 const correction={...current,fetchedAt:'2026-01-01T00:00:00Z'};correction.drivers[0].points=208;
 await l.store.save(correction);assert.equal((await l.store.read('F2',2026)).drivers[0].points,208);
});
test('failed write or commit rolls back both tables in the payload, closes results and permits a clean retry',async t=>{
 const l=layer(t);await l.store.initialize({});const before=snapshot();await l.store.save(before);
 for(const fault of ['writeError','commitError','readError']){
  l.state[fault]=Error('injected '+fault);const next={...snapshot(),round:13};
  await assert.rejects(l.store.save(next),/injected/);assert.equal((await l.store.read('F2',2026)).round,12);
 }
 assert.equal(l.state.rollbacks,3);assert.equal(l.state.results,l.state.closedResults);
 await l.store.save({...snapshot(),round:13});assert.equal((await l.store.read('F2',2026)).round,13);
 await assert.rejects(l.store.save(snapshot()),/较早站次/);
});
test('another SQLite connection cannot see an uncommitted junior payload',async t=>{
 const l=layer(t);await l.store.initialize({});await l.store.save(snapshot());
 let release;let entered;const waiting=new Promise(resolve=>entered=resolve);const gate=new Promise(resolve=>release=resolve);
 l.state.beforeCommit=async()=>{entered();await gate;};const save=l.store.save({...snapshot(),round:13});await waiting;
 try{assert.equal(JSON.parse(l.reader.prepare('SELECT PAYLOAD FROM JUNIOR_STANDINGS WHERE SERIES=?').get('F2').PAYLOAD).round,12);}
 finally{release();}await save;
 assert.equal(JSON.parse(l.reader.prepare('SELECT PAYLOAD FROM JUNIOR_STANDINGS WHERE SERIES=?').get('F2').PAYLOAD).round,13);
});
test('busy transactions retry boundedly and snapshot intent is copied before asynchronous work',async t=>{
 const l=layer(t);await l.store.initialize({});l.state.beginError=Object.assign(Error('busy'),{code:14800024});
 const intent=snapshot();const saving=l.store.save(intent);intent.drivers[0].points=999;await saving;
 assert.equal((await l.store.read('F2',2026)).drivers[0].points,207);
 l.state.beginError=Object.assign(Error('disk error'),{code:14800028});await assert.rejects(l.store.save(snapshot()),/disk error/);
});
test('initialization failures close partial handles and can retry without an App restart',async t=>{
 const l=layer(t);l.state.schemaError=Error('schema failure');await assert.rejects(l.store.initialize({}),/schema failure/);
 assert.equal(l.state.closes,1);await l.store.initialize({});assert.equal(l.state.opens,2);
});
test('corrupt shared records are ignored and can be replaced only by a valid correctly keyed snapshot',async t=>{
 const l=layer(t);await l.store.initialize({});l.database.prepare('INSERT INTO JUNIOR_STANDINGS VALUES (?,?,?)').run('F2',2026,'{bad');
 assert.equal(await l.store.read('F2',2026),undefined);await l.store.save(snapshot());
 const one=await l.store.read('F2',2026);one.drivers[0].points=0;assert.equal((await l.store.read('F2',2026)).drivers[0].points,207);
 await assert.rejects(l.store.save({...snapshot(),season:2027}),/无效/);
 await assert.rejects(l.store.save(l.JuniorStandingsSeed.get('F2',2025)),/只读/);
});
test('repository coalesces HTTP and publishes only a committed snapshot shared with a fresh process runtime',async t=>{
 const net=transport();const l=layer(t,{transport:net});await l.repository.initialize({});
 const [a,b]=await Promise.all([l.repository.refresh('F2',2026),l.repository.refresh('F2',2026)]);
 assert.equal(net.calls.length,2);assert.equal(l.state.writes,1);a.drivers[0].points=0;assert.equal(b.drivers[0].points,207);
 const restored=l.runtime().JuniorStandingsStore.getInstance();await restored.initialize({});assert.equal((await restored.read('F2',2026)).drivers[0].points,207);
});
test('repository keeps old data after network, parsing or transaction failure and never writes legacy preferences',async t=>{
 const net=transport();const l=layer(t,{transport:net});await l.repository.initialize({});await l.store.save(snapshot());
 l.state.commitError=Error('commit failed');await assert.rejects(l.repository.refresh('F2',2026),/commit failed/);
 assert.equal((await l.repository.read('F2',2026)).fetchedAt,source.snapshots[0].fetchedAt);
 assert.equal(l.legacy.size,0);await l.repository.refresh('F2',2026);assert.equal(net.calls.length,4);
});
test('readable higher rounds outrank seeds even after clock correction, and lower official rounds cannot overwrite them',async t=>{
 const l=layer(t,{transport:transport()});await l.repository.initialize({});
 await l.store.save({...snapshot(),round:13,fetchedAt:'2026-01-01T00:00:00Z'});
 assert.equal((await l.repository.read('F2',2026)).round,13);
 await assert.rejects(l.repository.refresh('F2',2026),/较早站次/);
 l.state.readError=Error('read failed');assert.equal((await l.repository.read('F2',2026)).round,12);assert.match(l.repository.cacheMessage,/随包/);
 l.state.readError=Error('cannot verify');await assert.rejects(l.repository.refresh('F2',2026),/cannot verify/);
 assert.equal((await l.store.read('F2',2026)).round,13);
});
test('storage recovery can retry before network; immutable final archives remain offline when RDB is unavailable',async t=>{
 const net=transport();const l=layer(t,{transport:net});l.state.openError=Error('unavailable');await assert.rejects(l.repository.initialize({}),/unavailable/);
 assert.equal((await l.repository.read('F2',2025)).drivers[0].points,211);
 await assert.rejects(l.repository.refresh('F2',2025),/年终档案/);assert.equal(net.calls.length,0);
 l.state.legacyError=Error('old cache unavailable');await assert.rejects(l.repository.refresh('F2',2026),/old cache unavailable/);assert.equal(net.calls.length,0);
 await l.repository.refresh('F2',2026);assert.equal(net.calls.length,2);
});
