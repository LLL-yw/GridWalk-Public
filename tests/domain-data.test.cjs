// Pure data-layer behavior checks. This does not compile ArkTS or emulate ArkData.
// Node 24 strips the TypeScript subset used by these .ets modules; the SDK APIs
// are represented by a small transaction-aware in-memory test double.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

class ResultSet {
  constructor(rows, columns) { this.rows = rows; this.columns = columns; this.index = -1; this.closed = false; }
  goToFirstRow() { this.index = 0; return this.rows.length > 0; }
  goToNextRow() { this.index += 1; return this.index < this.rows.length; }
  getColumnIndex(column) { return this.columns.indexOf(column); }
  getString(index) { return String(this.rows[this.index][this.columns[index]]); }
  getLong(index) { return Number(this.rows[this.index][this.columns[index]]); }
  close() { this.closed = true; }
}

function loadDataLayer(sharedState, debug = true) {
  const state = sharedState ?? { opens: 0, committedWrites: 0, rollbackCount: 0, nextWriteError: undefined, failExecuteAt: 0,
    nextCommitError: undefined, failOpen: false, snapshot: new Map(), forms: new Map(), displayPreferences: new Map(), schemas: [], results: [] };
  state.widgetSeries ??= new Map();
  const database = {
    async executeSql(sql) { assert.match(sql, /^CREATE TABLE IF NOT EXISTS /); state.schemas.push(sql); },
    async close() {},
    async querySql(sql, args = []) {
      let result;
      if (sql.includes('SEASON_SNAPSHOT')) {
        const payload = state.snapshot.get(args[0]);
        result = new ResultSet(payload === undefined ? [] : [{ PAYLOAD: payload }], ['PAYLOAD']);
      } else if (sql.includes('DISPLAY_PREFERENCES')) {
        const payload = state.displayPreferences.get(args[0]);
        result = new ResultSet(payload === undefined ? [] : [{ PAYLOAD: payload }], ['PAYLOAD']);
      } else if (sql.includes('WIDGET_CONFIG')) {
        const rows = /WHERE (?:W\.)?FORM_ID/.test(sql) ?
          (state.forms.has(args[0]) ? [state.forms.get(args[0])] : []) : Array.from(state.forms.values());
        result = new ResultSet(rows.map(row=>({...row,SERIES:state.widgetSeries.get(row.FORM_ID)??'F1'})),
          ['FORM_ID', 'KIND', 'ENTITY_ID', 'SEASON', 'THEME', 'SERIES']);
      } else {
        assert.fail(`Unexpected query: ${sql}`);
      }
      state.results.push(result);
      return result;
    },
    async createTransaction() {
      const actions = [];
      let executeCount = 0;
      return {
        async execute(sql, args) {
          executeCount += 1;
          if (state.failExecuteAt === executeCount) {
            state.failExecuteAt = 0;
            throw Object.assign(new Error('Second snapshot row failed'), { code: 14800028 });
          }
          if (state.nextWriteError !== undefined) {
            const error = state.nextWriteError;
            state.nextWriteError = undefined;
            throw error;
          }
          if (sql.includes('SEASON_SNAPSHOT')) {
            const onlyIfMissing = sql.startsWith('INSERT OR IGNORE');
            actions.push(() => {
              if (!onlyIfMissing || !state.snapshot.has(args[0])) state.snapshot.set(args[0], args[1]);
            });
          } else if (sql.includes('DISPLAY_PREFERENCES')) {
            actions.push(() => state.displayPreferences.set(args[0], args[1]));
          } else if (sql.includes('WIDGET_SERIES')) {
            const onlyIfMissing=sql.startsWith('INSERT OR IGNORE');
            actions.push(()=>{
              if(sql.startsWith('DELETE'))state.widgetSeries.delete(args[0]);
              else if(sql.includes('SELECT FORM_ID')){
                if(state.forms.has(args[0])&&!state.widgetSeries.has(args[0]))state.widgetSeries.set(args[0],'F1');
              }
              else if(!onlyIfMissing||!state.widgetSeries.has(args[0]))state.widgetSeries.set(args[0],args[1]);
            });
          } else if (sql.startsWith('DELETE')) {
            actions.push(() => state.forms.delete(args[0]));
          } else {
            const row = { FORM_ID: args[0], KIND: args[1], ENTITY_ID: args[2], SEASON: args[3], THEME: args[4] };
            const onlyIfMissing = sql.startsWith('INSERT OR IGNORE');
            actions.push(() => {
              if (!onlyIfMissing || !state.forms.has(args[0])) state.forms.set(args[0], row);
            });
          }
        },
        async commit() {
          assert.ok(actions.length > 0);
          if (state.nextCommitError !== undefined) {
            const error = state.nextCommitError;
            state.nextCommitError = undefined;
            throw error;
          }
          actions.forEach(apply => apply());
          state.committedWrites += 1;
        },
        async rollback() { actions.length = 0; state.rollbackCount += 1; }
      };
    }
  };
  const relationalStore = {
    SecurityLevel: { S1: 1 },
    async getRdbStore() {
      state.opens += 1;
      if (state.failOpen) throw Object.assign(new Error('Open failed'), { code: 14800028 });
      return database;
    }
  };
  const context = vm.createContext({ DEBUG: debug, console: { info() {}, warn() {}, error() {} }, relationalStore, setTimeout,
    util: { TextDecoder: class { decodeToString(bytes) { return Buffer.from(bytes).toString('utf8'); } } } });
  for (const filename of ['domain/SeasonWindow.ets', 'domain/F1Models.ets', 'domain/DisplayPreferences.ets', 'data/MockData.ets', 'data/ReleaseSeason.ets', 'data/F1Store.ets', 'data/F1Repository.ets']) {
    let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
    source = source.replace(/^import .*;\r?$/gm, '');
    source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename });
    source = source.replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
    vm.runInContext(source, context, { filename });
  }
  const layer = vm.runInContext('({ F1Repository, F1Store, createDemoSnapshot, isValidSnapshot, isValidWidgetConfig })', context);
  return { ...layer, state };
}

function realSeason(year = 2026) {
  return JSON.parse(fs.readFileSync(path.join(__dirname, '../entry/src/main/resources/rawfile/offline/home-' + year + '.json')));
}

test('release cold start and a previous demo install can show the packaged season without replacing any local cache', async () => {
  const root = path.join(__dirname, '../entry/src/main/resources/rawfile');
  const resourceManager = { getRawFileContent(file) { return fs.promises.readFile(path.join(root, file)); } };
  const development = loadDataLayer();
  const previousSeason = JSON.parse(fs.readFileSync(path.join(root, 'offline/home-2025.json')));
  assert.equal(development.isValidSnapshot(previousSeason), true);
  assert.equal(previousSeason.races.length, 24);
  await development.F1Store.getInstance().initialize({});
  await development.F1Store.getInstance().saveSnapshot(development.createDemoSnapshot());
  for (const state of [undefined, development.state]) {
    const layer = loadDataLayer(state, false);
    const repository = layer.F1Repository.getInstance();
    const before = layer.state.committedWrites;
    await repository.initialize({ resourceManager });
    const snapshot = repository.getCachedSnapshot();
    assert.equal(snapshot.isDemo, false);
    assert.ok(snapshot.races.length && snapshot.teams.length && snapshot.drivers.length);
    assert.equal(snapshot.fetchedAt, JSON.parse(fs.readFileSync(path.join(root, 'offline/home-2026.json'))).fetchedAt);
    assert.equal(layer.state.committedWrites, before);
    const store = layer.F1Store.getInstance();
    assert.equal(await store.readSnapshot(1995), undefined);
    const fresh = { ...snapshot, source: 'cached server response' };
    await store.saveSnapshot(fresh);
    assert.equal((await store.readSnapshot(2026)).source, fresh.source);
  }
});

test('release repository leaves demo rows untouched until a successful real refresh', async () => {
  const development = loadDataLayer();
  await development.F1Store.getInstance().initialize({});
  await development.F1Store.getInstance().saveSnapshot(development.createDemoSnapshot());
  const layer = loadDataLayer(development.state, false);
  const repository = layer.F1Repository.getInstance();
  const real = { ...layer.createDemoSnapshot(), isDemo: false, source: 'verified test feed' };
  let calls = 0;
  repository.registerRemoteSource({ async loadSnapshot() { calls++; return real; } });
  assert.throws(() => repository.setMode('demo', 2026), /requires real/);
  await repository.initialize({});
  assert.equal(repository.getCachedSnapshot().races.length, 0);
  assert.equal(calls, 0);
  const store = layer.F1Store.getInstance();
  assert.equal(await store.readSnapshot(2026), undefined);
  assert.equal(JSON.parse(layer.state.snapshot.get("season:2026")).isDemo, true);
  await repository.refresh();
  assert.equal(calls, 1);
  assert.equal((await store.readSnapshot(2026)).source, real.source);
});

test('initialization is shared, retries after failure, and closes read cursors', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  layer.state.failOpen = true;
  await assert.rejects(store.initialize({}), /Open failed/);
  layer.state.failOpen = false;
  await Promise.all([store.initialize({}), store.initialize({}), store.initialize({})]);
  assert.equal(layer.state.opens, 2);
  const repository = layer.F1Repository.getInstance();
  await Promise.all([repository.initialize({}), repository.initialize({})]);
  await repository.initialize({});
  assert.equal(layer.state.opens, 2);
  assert.equal(layer.state.committedWrites, 0);
  assert.ok(layer.state.results.every(result => result.closed));
});

test('legacy widgets default to F1 while junior series persist independently across store instances',async()=>{
  const layer=loadDataLayer();const store=layer.F1Store.getInstance();await store.initialize({});
  layer.state.forms.set('old',{FORM_ID:'old',KIND:'driver',ENTITY_ID:'norris',SEASON:2026,THEME:'dark'});
  const legacy=await store.readWidgetConfig('old');assert.equal(legacy.series,undefined);
  layer.state.forms.set('time',{FORM_ID:'time',KIND:'sessions',ENTITY_ID:'',SEASON:2025,THEME:'light'});
  await store.ensureWidgetConfig({formId:'time',kind:'sessions',entityId:'',season:2026,theme:'dark',series:'F3'});
  const legacyTime=await store.readWidgetConfig('time');assert.equal(legacyTime.series,undefined);
  assert.equal(legacyTime.season,2025);assert.equal(legacyTime.theme,'light');
  const junior={formId:'junior',kind:'sessions',entityId:'',season:2026,theme:'system',series:'F2'};
  await store.saveWidgetConfig(junior);
  const extension=loadDataLayer(layer.state).F1Store.getInstance();await extension.initialize({});
  assert.equal(JSON.stringify(await extension.readWidgetConfig('junior')),JSON.stringify(junior));
  assert.equal(JSON.stringify(await extension.readWidgetConfig('old')),JSON.stringify(legacy));
  await extension.ensureWidgetConfig({...junior,series:undefined,theme:'light',season:2025});
  assert.equal(JSON.stringify(await store.readWidgetConfig('junior')),JSON.stringify(junior));
  assert.equal((await store.listWidgetConfigs()).length,3);
  layer.state.widgetSeries.set('junior','F4');
  assert.equal(await store.readWidgetConfig('junior'),undefined);
  assert.equal((await store.listWidgetConfigs()).length,2);
  assert.ok(layer.state.results.every(result=>result.closed));
});

test('series metadata writes and deletion are atomic with the existing card configuration',async()=>{
  const layer=loadDataLayer();const store=layer.F1Store.getInstance();await store.initialize({});
  const choice={formId:'900',kind:'sessions',entityId:'',season:2026,theme:'dark',series:'F2'};
  await store.saveWidgetConfig(choice);
  layer.state.failExecuteAt=2;
  await assert.rejects(store.saveWidgetConfig({...choice,series:'F3',theme:'light'}));
  assert.equal(JSON.stringify(await store.readWidgetConfig('900')),JSON.stringify(choice));
  layer.state.failExecuteAt=2;await assert.rejects(store.deleteWidgetConfig('900'));
  assert.equal(JSON.stringify(await store.readWidgetConfig('900')),JSON.stringify(choice));
  await store.deleteWidgetConfig('900');assert.equal(await store.readWidgetConfig('900'),undefined);
  assert.equal(layer.state.widgetSeries.has('900'),false);
  assert.equal(layer.isValidWidgetConfig({...choice,kind:'driver',entityId:'f2-driver'}),true);
  assert.equal(layer.isValidWidgetConfig({...choice,kind:'team',entityId:'f2-team'}),true);
  assert.equal(layer.isValidWidgetConfig({...choice,kind:'race'}),true);
  for(const config of [{...choice,kind:'driver',entityId:''},{...choice,series:'F4'},
    {...choice,season:1900},{...choice,entityId:'fixed'}])assert.equal(layer.isValidWidgetConfig(config),false);
});

test('first startup performs no fixture writes; real refresh retries a failed transaction', async () => {
  const layer = loadDataLayer();
  const repo = layer.F1Repository.getInstance();
  await Promise.all([repo.initialize({}), repo.initialize({})]);
  assert.equal(layer.state.committedWrites, 0);
  assert.deepEqual(Array.from(repo.getCachedSnapshot().races), []);
  repo.registerRemoteSource({async loadSnapshot(){return realSeason();}});
  layer.state.nextWriteError = new Error('First cache write failed');
  await assert.rejects(repo.refresh(), /First cache write failed/);
  assert.equal(layer.state.rollbackCount, 1);
  assert.equal(layer.state.snapshot.size, 0);
  await repo.refresh();
  assert.equal((await layer.F1Store.getInstance().readSnapshot()).source, realSeason().source);
  assert.equal(layer.state.committedWrites, 1);
});

test('refresh requests merge and returned views cannot mutate the cached snapshot', async () => {
  const layer = loadDataLayer();
  const repository = layer.F1Repository.getInstance();
  await repository.initialize({});
  let requests = 0;
  repository.registerRemoteSource({async loadSnapshot(){requests++;return realSeason();}});
  const [first, second] = await Promise.all([repository.refresh(), repository.refresh()]);
  assert.equal(requests, 1);
  assert.equal(second.version, first.version);
  assert.equal(layer.state.committedWrites, 1);
  first.drivers[0].points = -1;
  first.races.splice(0);
  assert.ok(repository.getCachedSnapshot().drivers[0].points >= 0);
  assert.ok(repository.getCachedSnapshot().races.length > 0);
});

test('failed refresh preserves source, timestamp, and previous snapshot', async () => {
  const layer = loadDataLayer();
  const repository = layer.F1Repository.getInstance();
  await repository.initialize({});
  const original = JSON.stringify(repository.getCachedSnapshot());
  repository.registerRemoteSource({async loadSnapshot(){return realSeason();}});
  layer.state.nextWriteError = Object.assign(new Error('Storage full'), { code: 14800028 });
  await assert.rejects(repository.refresh(), /Storage full/);
  assert.equal(JSON.stringify(repository.getCachedSnapshot()), original);
  assert.equal(layer.state.rollbackCount, 1);
  repository.registerRemoteSource({ async loadSnapshot() { throw new Error('Network unavailable'); } });
  repository.setMode('remote', 2026);
  await assert.rejects(repository.refresh(), /Network unavailable/);
  assert.equal(JSON.stringify(repository.getCachedSnapshot()), original);
});

test('both build modes restore real cache without networking and reject explicit demo selection', async () => {
  for (const debug of [true, false]) {
    const layer = loadDataLayer(undefined, debug);
    const store = layer.F1Store.getInstance();
    await store.initialize({});
    await store.saveSnapshot(realSeason());
    const repo = layer.F1Repository.getInstance();
    await repo.initialize({});
    assert.equal(repo.getMode(), 'remote');
    assert.equal((await repo.getSnapshot()).fetchedAt, realSeason().fetchedAt);
    assert.throws(() => repo.setMode('demo', 2026), /real/);
  }
});

test('remote adapter returning a different season is rejected without replacing the cache', async () => {
  const layer = loadDataLayer();
  const repository = layer.F1Repository.getInstance();
  const original = JSON.stringify(repository.getCachedSnapshot());
  const wrong = layer.createDemoSnapshot();
  wrong.season = 2025;
  wrong.isDemo = false;
  wrong.races.forEach(race => race.season = 2025);
  repository.registerRemoteSource({ async loadSnapshot() { return wrong; } });
  repository.setMode('remote', 2026);
  await assert.rejects(repository.refresh(), /unexpected/);
  assert.equal(JSON.stringify(repository.getCachedSnapshot()), original);
});

test('explicit persisted remote choice restores its cache without overwriting it with demo', async () => {
  const layer = loadDataLayer();
  const live = layer.createDemoSnapshot();
  live.isDemo = false;
  live.source = 'Jolpica fixture';
  live.standingsRound = 6;
  await layer.F1Store.getInstance().initialize({});
  await layer.F1Store.getInstance().saveSnapshot(live);
  const writes = layer.state.committedWrites;
  const repository = layer.F1Repository.getInstance();
  repository.registerRemoteSource({ async loadSnapshot() { throw new Error('Offline'); } });
  repository.setMode('remote', 2026);
  await repository.initialize({});
  assert.equal(layer.state.committedWrites, writes);
  assert.equal((await repository.getSnapshot()).standingsRound, 6);
  await assert.rejects(repository.refresh(), /Offline/);
  assert.equal(repository.getCachedSnapshot().source, live.source);
});

test('offline startup restores the selected annual archive even when the active row belongs to another season',async()=>{
  const layer=loadDataLayer();const store=layer.F1Store.getInstance();await store.initialize({});
  const previous=layer.createDemoSnapshot();previous.isDemo=false;previous.season=2025;previous.source='Selected 2025 cache';
  previous.drivers[0].points=77;
  previous.races.forEach(r=>{r.season=2025; r.startAtUtc=r.startAtUtc.replace(/^2026/,'2025');
    if(r.date)r.date=r.date.replace(/^2026/,'2025'); r.sessions.forEach(s=>s.startAtUtc=s.startAtUtc.replace(/^2026/,'2025'));});
  await store.saveSnapshot(previous);
  const active=layer.createDemoSnapshot();active.isDemo=false;active.source='Active 2026 cache';
  await store.saveSnapshot(active);
  const writes=layer.state.committedWrites;let calls=0;
  const repository=layer.F1Repository.getInstance();
  repository.registerRemoteSource({async loadSnapshot(){calls++;throw Error('offline')}});
  repository.setMode('remote',2025);await repository.initialize({});
  const restored=await repository.getSnapshot();
  assert.equal(restored.season,2025);assert.equal(restored.source,'Selected 2025 cache');
  assert.equal(restored.drivers[0].points,77);assert.equal(calls,0);
  assert.equal((await store.readSnapshot()).season,2026);
  assert.equal(layer.state.committedWrites,writes);
});

test('failed source switches preserve source selection and persisted scores in both directions', async () => {
  const layer = loadDataLayer();
  const repository = layer.F1Repository.getInstance();
  await repository.initialize({});
  const demo = JSON.stringify(repository.getCachedSnapshot());
  repository.registerRemoteSource({ async loadSnapshot() { throw new Error('Offline'); } });
  await assert.rejects(repository.selectSource('remote', 2026), /Offline/);
  assert.equal(repository.getMode(), 'remote');
  assert.equal(JSON.stringify(repository.getCachedSnapshot()), demo);
  const live = layer.createDemoSnapshot();
  live.isDemo = false;
  live.source = 'Live fixture';
  repository.registerRemoteSource({ async loadSnapshot() { return live; } });
  await repository.selectSource('remote', 2026);
  const prior = JSON.stringify(repository.getCachedSnapshot());
  layer.state.nextWriteError = new Error('Storage full');
  await assert.rejects(repository.selectSource('remote', 2026), /Storage full/);
  assert.equal(repository.getMode(), 'remote');
  assert.equal(JSON.stringify(repository.getCachedSnapshot()), prior);
  assert.equal(layer.state.snapshot.get('active'), prior);
});

test('round and circuit IDs are validated while old snapshots remain compatible', () => {
  const layer = loadDataLayer();
  const data = layer.createDemoSnapshot();
  assert.equal(layer.isValidSnapshot(data), true);
  data.standingsRound = 5;
  data.races[0].circuitId = 'shanghai';
  assert.equal(layer.isValidSnapshot(data), true);
  data.standingsRound = -1;
  assert.equal(layer.isValidSnapshot(data), false);
  data.standingsRound = 5;
  data.races[0].circuitId = '';
  assert.equal(layer.isValidSnapshot(data), false);
});

test('season history restores an older card snapshot without changing the active App season', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const season2026 = realSeason();
  season2026.isDemo = false;
  season2026.source = 'Jolpica 2026 fixture';
  season2026.standingsRound = 17;
  await store.saveSnapshot(season2026);
  const season2025 = layer.createDemoSnapshot();
  season2025.season = 2025;
  season2025.races.forEach(race => race.season = 2025);
  season2025.isDemo = false;
  season2025.source = 'Jolpica 2025 fixture';
  season2025.standingsRound = 24;
  season2025.drivers[0].points = 423;
  await store.saveSnapshot(season2025);
  const before = Array.from(layer.state.snapshot.entries());
  const history = await store.readSnapshot(2026);
  assert.equal(history.season, 2026);
  assert.equal(history.standingsRound, 17);
  assert.equal(history.source, season2026.source);
  assert.equal((await store.readSnapshot()).season, 2025);
  assert.equal((await store.readSnapshot(2025)).drivers[0].points, 423);
  assert.equal(await store.readSnapshot(2024), undefined);
  assert.deepEqual(Array.from(layer.state.snapshot.entries()), before);
  assert.equal(layer.state.committedWrites, 2, 'each dual-row save commits once');
  assert.ok(layer.state.results.every(result => result.closed));
});

test('annual write failure rolls back staged active and history changes together, then permits a retry', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const old2026 = realSeason();
  await store.saveSnapshot(old2026);
  const old2025 = realSeason();
  old2025.season = 2025;
  old2025.races.forEach(race => race.season = 2025);
  await store.saveSnapshot(old2025);
  const before = Array.from(layer.state.snapshot.entries());
  const next2026 = realSeason();
  next2026.version = old2026.version + 1;
  next2026.drivers[0].points = 100;
  layer.state.failExecuteAt = 3;
  await assert.rejects(store.saveSnapshot(next2026), /Second snapshot row failed/);
  assert.deepEqual(Array.from(layer.state.snapshot.entries()), before, 'a staged active write must not escape rollback');
  assert.equal(layer.state.committedWrites, 2);
  assert.equal(layer.state.rollbackCount, 1);
  assert.equal((await store.readSnapshot()).season, 2025);
  assert.equal((await store.readSnapshot(2026)).drivers[0].points, old2026.drivers[0].points);
  await store.saveSnapshot(next2026);
  assert.equal(layer.state.committedWrites, 3);
  assert.equal((await store.readSnapshot()).drivers[0].points, 100);
  assert.equal((await store.readSnapshot(2026)).drivers[0].points, 100);
  assert.equal(JSON.stringify(await store.readSnapshot(2025)), JSON.stringify(old2025));
});

test('legacy active-only cache falls back only for a matching year and remains unchanged', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const legacy = realSeason();
  const payload = JSON.stringify(legacy);
  layer.state.snapshot.set('active', payload);
  assert.equal(JSON.stringify(await store.readSnapshot()), payload);
  assert.equal(JSON.stringify(await store.readSnapshot(2026)), payload);
  assert.equal(await store.readSnapshot(2025), undefined);
  assert.equal(layer.state.snapshot.size, 1);
  assert.equal(layer.state.snapshot.get('active'), payload);
  assert.equal(layer.state.committedWrites, 0);
  await assert.rejects(store.readSnapshot(NaN), /valid/);
  assert.ok(layer.state.results.every(result => result.closed));
});

test('first switch archives a legacy active-only year without replacing a newer annual snapshot', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const old = layer.createDemoSnapshot();
  old.isDemo = false; old.source = 'Legacy 2026'; old.standingsRound = 17;
  layer.state.snapshot.set('active', JSON.stringify(old));
  const next = { ...old, season: 2025, source: '2025 fixture', standingsRound: 24,
    races: old.races.map(race => ({ ...race, season: 2025 })) };
  await store.saveSnapshot(next);
  assert.equal((await store.readSnapshot(2026)).standingsRound, 17);
  assert.equal((await store.readSnapshot()).season, 2025);
  const newer = { ...old, standingsRound: 18, version: 2 };
  layer.state.snapshot.set('season:2026', JSON.stringify(newer));
  layer.state.snapshot.set('active', JSON.stringify(old));
  await store.saveSnapshot(next);
  assert.equal((await store.readSnapshot(2026)).standingsRound, 18);
  assert.equal((await store.readSnapshot()).season, 2025);
});

test('widget defaults never overwrite explicit choices; large IDs remain strings', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const largeId = '9223372036854775807';
  const choice = { formId: largeId, kind: 'driver', entityId: 'leclerc', season: 2026, theme: 'dark' };
  const defaults = { ...choice, entityId: 'norris', theme: 'system' };
  await Promise.all([store.saveWidgetConfig(choice), store.ensureWidgetConfig(defaults)]);
  const restored = await store.readWidgetConfig(largeId);
  assert.equal(restored.formId, largeId);
  assert.equal(restored.entityId, 'leclerc');
  assert.equal(restored.theme, 'dark');
  await store.saveWidgetConfig({ ...choice, formId: '8', kind: 'race', entityId: '' });
  assert.equal((await store.listWidgetConfigs()).length, 2);
  await store.deleteWidgetConfig('8');
  assert.equal((await store.listWidgetConfigs()).length, 1);
  assert.equal((await store.readWidgetConfig(largeId)).entityId, 'leclerc');
  assert.ok(layer.state.results.every(result => result.closed));
});

test('next-weekend timetable config persists and rejects a pinned entity', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const choice = { formId: '700', kind: 'sessions', entityId: '', season: 2026, theme: 'dark' };
  await store.saveWidgetConfig(choice);
  assert.equal((await store.readWidgetConfig('700')).kind, 'sessions');
  assert.equal((await store.readWidgetConfig('700')).entityId, '');
  assert.equal(layer.isValidWidgetConfig({ ...choice, entityId: 'fixed-race' }), false);
  await assert.rejects(store.saveWidgetConfig({ ...choice, entityId: 'fixed-race' }));
  assert.equal((await store.readWidgetConfig('700')).entityId, '');
});

test('a short cross-process lock retries and releases the failed transaction', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  layer.state.nextWriteError = Object.assign(new Error('Database locked'), { code: 14800024 });
  await store.saveWidgetConfig({ formId: '99', kind: 'team', entityId: 'ferrari', season: 2026, theme: 'light' });
  assert.equal((await store.readWidgetConfig('99')).entityId, 'ferrari');
  assert.equal(layer.state.rollbackCount, 1);
  assert.equal(layer.state.committedWrites, 1);
});

test('display preferences persist independently and returned objects cannot alter the stored choices', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  assert.equal(await store.readDisplayPreferences(), undefined);
  const choice = { nameStyle: 'original', timeZone: 'America/New_York' };
  await store.saveDisplayPreferences(choice);
  choice.nameStyle = 'zh';
  const restored = await store.readDisplayPreferences();
  assert.equal(restored.nameStyle, 'original');
  assert.equal(restored.timeZone, 'America/New_York');
  restored.timeZone = 'UTC';
  assert.equal((await store.readDisplayPreferences()).timeZone, 'America/New_York');
  assert.equal(layer.state.displayPreferences.size, 1);
  assert.ok(layer.state.displayPreferences.has('display'));
  assert.ok(layer.state.schemas.some(sql => /CREATE TABLE IF NOT EXISTS DISPLAY_PREFERENCES/.test(sql)));
  assert.ok(layer.state.results.every(result => result.closed));
});

test('display preferences normalize unknown choices on both reading and writing', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  layer.state.displayPreferences.set('display', JSON.stringify({ nameStyle: 'obsolete', timeZone: 'Mars/Olympus' }));
  const normalizedRead = await store.readDisplayPreferences();
  assert.equal(normalizedRead.nameStyle, 'zh');
  assert.equal(normalizedRead.timeZone, '');
  await store.saveDisplayPreferences({ nameStyle: 'obsolete', timeZone: 'Mars/Olympus' });
  assert.deepEqual(JSON.parse(layer.state.displayPreferences.get('display')), { nameStyle: 'zh', timeZone: '' });
  await store.saveDisplayPreferences({ nameStyle: 'original', timeZone: 'Asia/Tokyo' });
  assert.equal((await store.readDisplayPreferences()).timeZone, 'Asia/Tokyo');
});

test('malformed display preference payloads allow legacy fallback without breaking initialization', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const malformed = ['{', 'null', '[]', '42', '"legacy"', '{}',
    '{"nameStyle":"zh"}', '{"nameStyle":7,"timeZone":"UTC"}', '{"nameStyle":"zh","timeZone":null}'];
  for (const payload of malformed) {
    layer.state.displayPreferences.set('display', payload);
    assert.equal(await store.readDisplayPreferences(), undefined, payload);
    assert.equal(layer.state.displayPreferences.get('display'), payload, 'reads must not overwrite legacy fallback state');
  }
  await layer.F1Repository.getInstance().initialize({});
  assert.equal(await store.readSnapshot(), undefined);
  assert.ok(layer.state.results.every(result => result.closed));
  const before = layer.state.displayPreferences.get('display');
  await assert.rejects(store.saveDisplayPreferences({ nameStyle: 'zh', timeZone: 8 }), /invalid display preferences/);
  assert.equal(layer.state.displayPreferences.get('display'), before);
});

test('independent App and form stores observe every committed display change without an in-memory cache', async () => {
  const app = loadDataLayer();
  const appStore = app.F1Store.getInstance();
  await appStore.initialize({});
  await appStore.saveDisplayPreferences({ nameStyle: 'zh', timeZone: 'Asia/Shanghai' });
  const form = loadDataLayer(app.state);
  const formStore = form.F1Store.getInstance();
  await formStore.initialize({});
  assert.notEqual(appStore, formStore);
  assert.equal((await formStore.readDisplayPreferences()).timeZone, 'Asia/Shanghai');
  await appStore.saveDisplayPreferences({ nameStyle: 'original', timeZone: 'Europe/London' });
  assert.equal((await formStore.readDisplayPreferences()).nameStyle, 'original');
  assert.equal((await formStore.readDisplayPreferences()).timeZone, 'Europe/London');
  await formStore.saveDisplayPreferences({ nameStyle: 'zh', timeZone: 'UTC' });
  assert.equal((await appStore.readDisplayPreferences()).timeZone, 'UTC');
  assert.equal(app.state.opens, 2);
  assert.ok(app.state.results.every(result => result.closed));
});

test('failed display preference commits retain the old value and do not block later queued saves', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  await store.saveDisplayPreferences({ nameStyle: 'zh', timeZone: 'Asia/Shanghai' });
  const before = layer.state.displayPreferences.get('display');
  layer.state.nextCommitError = Object.assign(new Error('Preference commit failed'), { code: 14800028 });
  await assert.rejects(store.saveDisplayPreferences({ nameStyle: 'original', timeZone: 'UTC' }), /Preference commit failed/);
  assert.equal(layer.state.displayPreferences.get('display'), before);
  assert.equal((await store.readDisplayPreferences()).timeZone, 'Asia/Shanghai');
  assert.equal(layer.state.rollbackCount, 1);
  assert.equal(layer.state.committedWrites, 1);
  await store.saveDisplayPreferences({ nameStyle: 'original', timeZone: 'UTC' });
  assert.equal((await store.readDisplayPreferences()).timeZone, 'UTC');
  assert.equal(layer.state.committedWrites, 2);
});

test('display choices stay separate from annual snapshots and individual widget configurations', async () => {
  const layer = loadDataLayer();
  const store = layer.F1Store.getInstance();
  await store.initialize({});
  const season2026 = realSeason();
  const season2025 = { ...season2026, season: 2025,
    races: season2026.races.map(race => ({ ...race, season: 2025 })) };
  const widget = { formId: 'display', kind: 'team', entityId: 'ferrari', season: 2026, theme: 'light' };
  await store.saveSnapshot(season2026);
  await store.saveSnapshot(season2025);
  await store.saveWidgetConfig(widget);
  const snapshotsBefore = Array.from(layer.state.snapshot.entries());
  const widgetBefore = JSON.stringify(await store.readWidgetConfig('display'));
  await store.saveDisplayPreferences({ nameStyle: 'original', timeZone: 'UTC' });
  assert.deepEqual(Array.from(layer.state.snapshot.entries()), snapshotsBefore);
  assert.equal(JSON.stringify(await store.readWidgetConfig('display')), widgetBefore);
  await store.saveSnapshot(season2026);
  await store.deleteWidgetConfig('display');
  assert.equal((await store.readDisplayPreferences()).nameStyle, 'original');
  assert.equal((await store.readDisplayPreferences()).timeZone, 'UTC');
  assert.equal((await store.readSnapshot()).season, 2026);
  assert.equal((await store.readSnapshot(2025)).season, 2025);
  assert.equal(await store.readWidgetConfig('display'), undefined);
});

test('unpublished UTC times remain empty and explicit UTC conversion handles date boundaries', () => {
  const layer = loadDataLayer();
  const snapshot = layer.createDemoSnapshot();
  snapshot.races[0].startAtUtc = '';
  snapshot.races[0].sessions[0].startAtUtc = '';
  assert.equal(layer.isValidSnapshot(snapshot), true);
  snapshot.races[0].startAtUtc = '2026-10-18T19:00:00';
  assert.equal(layer.isValidSnapshot(snapshot), false);
  snapshot.races[0].startAtUtc = '2026-10-18T19:00:00Z';
  assert.equal(layer.isValidSnapshot(snapshot), true);
  snapshot.races[0].sessions[0].startAtUtc = '2026-02-30T19:00:00Z';
  assert.equal(layer.isValidSnapshot(snapshot), false);
  snapshot.races[0].sessions[0].startAtUtc = '';
  const time = new Date(snapshot.races[0].startAtUtc);
  const shanghaiParts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23'
  }).formatToParts(time);
  const parts = Object.fromEntries(shanghaiParts.map(part => [part.type, part.value]));
  assert.equal(parts.day, '19');
  assert.equal(parts.hour, '03');
});

test('App time formatting uses 00 at midnight while preserving the converted calendar date', () => {
  const context = vm.createContext({});
  for (const filename of ['domain/DisplayPreferences.ets', 'common/DisplayTime.ets', 'common/Theme.ets']) {
    let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
    source = source.replace(/^import .*;\r?$/gm, '');
    source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename });
    source = source.replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
    vm.runInContext(source, context, { filename });
  }
  const raceTime = vm.runInContext('raceTime', context);
  assert.match(raceTime('2026-10-14T16:12:00Z', 'Asia/Shanghai'), /10\/15.*00:12/);
  assert.match(raceTime('2026-10-14T00:12:00Z', 'UTC'), /10\/14.*00:12/);
  assert.equal(raceTime(''), '时间待定');
  // Reproduce the native device's h24 output even when a locale ignores h23.
  vm.runInContext(`Intl.DateTimeFormat = function() {
    return { formatToParts() { return [
      { type: 'month', value: '10' }, { type: 'day', value: '15' },
      { type: 'hour', value: '24' }, { type: 'minute', value: '12' }
    ]; } };
  };`, context);
  assert.equal(raceTime('2026-10-14T16:12:00Z', 'Asia/Shanghai'), '10/15 00:12');
});

test('recreated pages restore the selected annual cache even after this repository singleton was already initialized',async()=>{
 const layer=loadDataLayer();const store=layer.F1Store.getInstance();await store.initialize({});
 const older=layer.createDemoSnapshot();older.isDemo=false;older.season=2025;older.source='2025 stored fixture';
 for(const race of older.races){race.season=2025;race.startAtUtc=race.startAtUtc.replace(/^2026/,'2025');if(race.date)race.date=race.date.replace(/^2026/,'2025');for(const session of race.sessions)session.startAtUtc=session.startAtUtc.replace(/^2026/,'2025');}
 const newer=layer.createDemoSnapshot();newer.isDemo=false;newer.source='2026 stored fixture';
 await store.saveSnapshot(older);await store.saveSnapshot(newer);const committed=layer.state.committedWrites;
 const repository=layer.F1Repository.getInstance();let network=0;repository.registerRemoteSource({async loadSnapshot(){network++;throw Error('offline');}});
 repository.setMode('remote',2026);await repository.initialize({});assert.equal(repository.getCachedSnapshot().season,2026);
 repository.setMode('remote',2025);await repository.initialize({});assert.equal((await repository.getSnapshot()).source,'2025 stored fixture');
 assert.equal(network,0);assert.equal((await store.readSnapshot()).season,2026);assert.equal(layer.state.committedWrites,committed);
});
test('waiting for an old refresh settles before another page changes mode after success or failure',async()=>{
 for(const rejectOld of [false,true]){
  const layer=loadDataLayer();const repository=layer.F1Repository.getInstance();await repository.initialize({});
  let resolve;let reject;const gate=new Promise((a,b)=>{resolve=a;reject=b;});repository.registerRemoteSource({async loadSnapshot(){return gate;}});
  const changing=repository.selectSource('remote',2026);const observed=rejectOld?assert.rejects(changing,/offline/):changing;
  let done=false;const waiting=repository.waitForIdle().then(()=>done=true);await Promise.resolve();assert.equal(done,false);
  if(rejectOld)reject(Error('offline'));else{const value=layer.createDemoSnapshot();value.isDemo=false;value.source='remote fixture';resolve(value);}
  await Promise.all([observed,waiting]);repository.setMode('remote',2025);assert.equal(repository.getMode(),'remote');
 }
});

test('startup restores and never overwrites an existing real 2026 cache after preference recovery fails',async()=>{
 const layer=loadDataLayer();const store=layer.F1Store.getInstance();await store.initialize({});
 const real=layer.createDemoSnapshot();real.isDemo=false;real.source='existing real 2026';real.drivers[0].points=987;
 await store.saveSnapshot(real);const active=layer.state.snapshot.get('active');const annual=layer.state.snapshot.get('season:2026');const writes=layer.state.committedWrites;
 const repository=layer.F1Repository.getInstance();await repository.initialize({});
 assert.equal(repository.getCachedSnapshot().source,real.source);assert.equal(layer.state.snapshot.get('active'),active);assert.equal(layer.state.snapshot.get('season:2026'),annual);
 assert.equal(layer.state.committedWrites,writes);
 repository.registerRemoteSource({async loadSnapshot(){throw Error('offline');}});repository.setMode('remote',2026);await repository.initialize({});assert.equal(repository.getCachedSnapshot().isDemo,false);
 assert.throws(() => repository.setMode('demo',2026), /requires real/);
 await repository.initialize({});assert.equal(repository.getCachedSnapshot().source,real.source);assert.equal(layer.state.snapshot.get('active'),active);
});
test('startup leaves an absent annual row empty while preserving another year active, and never overwrites a later real row',async()=>{
 const layer=loadDataLayer();const store=layer.F1Store.getInstance();await store.initialize({});
 const real=layer.createDemoSnapshot();real.season=2025;real.isDemo=false;real.source='real 2025';
 for(const race of real.races){race.season=2025;race.startAtUtc=race.startAtUtc.replace(/^2026/,'2025');if(race.date)race.date=race.date.replace(/^2026/,'2025');for(const session of race.sessions)session.startAtUtc=session.startAtUtc.replace(/^2026/,'2025');}
 await store.saveSnapshot(real);const active=layer.state.snapshot.get('active');const repository=layer.F1Repository.getInstance();await repository.initialize({});
 assert.equal(layer.state.snapshot.get('active'),active);assert.equal(await store.readSnapshot(2026),undefined);assert.equal((await store.readSnapshot(2025)).isDemo,false);
 const next=layer.createDemoSnapshot();next.isDemo=false;next.source='new real 2026';await store.saveSnapshot(next);
 await store.seedDemoSnapshot(layer.createDemoSnapshot());assert.equal((await store.readSnapshot(2026)).source,'new real 2026');
 await assert.rejects(store.seedDemoSnapshot(next),/demo fixture/);
});

test('explicit cache-first season navigation works offline without rewriting freshness or active card data',async()=>{
 const layer=loadDataLayer();const store=layer.F1Store.getInstance();await store.initialize({});
 const archive=layer.createDemoSnapshot();archive.season=2025;archive.isDemo=false;archive.source='2025 stored archive';
 for(const race of archive.races){race.season=2025;race.startAtUtc=race.startAtUtc.replace(/^2026/,'2025');if(race.date)race.date=race.date.replace(/^2026/,'2025');for(const session of race.sessions)session.startAtUtc=session.startAtUtc.replace(/^2026/,'2025');}
 await store.saveSnapshot(archive);const current=layer.createDemoSnapshot();current.isDemo=false;current.source='2026 stored snapshot';await store.saveSnapshot(current);
 const active=layer.state.snapshot.get('active');const annual=layer.state.snapshot.get('season:2025');const writes=layer.state.committedWrites;
 const repo=layer.F1Repository.getInstance();await repo.initialize({});let calls=0;
 repo.registerRemoteSource({async loadSnapshot(){calls++;throw Error('offline');}});
 const selected=await repo.selectSource('remote',2025,true);assert.equal(selected.season,2025);assert.equal(selected.isDemo,false);
 assert.equal(selected.fetchedAt,archive.fetchedAt);assert.equal(calls,0);assert.equal(repo.getMode(),'remote');
 assert.equal(layer.state.snapshot.get('active'),active);assert.equal(layer.state.snapshot.get('season:2025'),annual);
 assert.equal(layer.state.committedWrites,writes);selected.drivers[0].points=999;
 assert.equal((await repo.getSnapshot()).drivers[0].points,archive.drivers[0].points);
 await assert.rejects(repo.refresh(),/offline/);assert.equal(calls,1);assert.equal(repo.getCachedSnapshot().season,2025);
 assert.equal(repo.getCachedSnapshot().fetchedAt,archive.fetchedAt);
});

test('cache-first navigation never treats demo or another annual row as real data',async()=>{
 const layer=loadDataLayer();const repo=layer.F1Repository.getInstance();await repo.initialize({});
 let calls=0;repo.registerRemoteSource({async loadSnapshot(){calls++;throw Error('offline');}});
 await assert.rejects(repo.selectSource('remote',2026,true),/offline/);assert.equal(calls,1);
 assert.equal(repo.getMode(),'remote');assert.equal(repo.getCachedSnapshot().isDemo,false);
 await assert.rejects(repo.selectSource('remote',2025,true),/offline/);assert.equal(calls,2);
 assert.equal(repo.getMode(),'remote');assert.equal(repo.getCachedSnapshot().season,2026);
 const real=layer.createDemoSnapshot();real.isDemo=false;real.source='fresh real source';
 repo.registerRemoteSource({async loadSnapshot(){calls++;return real;}});
 assert.equal((await repo.selectSource('remote',2026,true)).source,'fresh real source');assert.equal(calls,3);
 assert.equal((await layer.F1Store.getInstance().readSnapshot(2026)).isDemo,false);
});
