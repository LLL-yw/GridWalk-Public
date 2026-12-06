// Regression checks for the observed AddForm callback/host registration race.
// SDK doubles exercise update sequencing; they do not emulate a card renderer.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function loadUpdater({ publishErrors = [], saveError, configs = [], installed = [], snapshotError,
  deliveries, listError, initializeError, onPublish, onDisplayRead, display, displayError, fontScale = 1, debug = true } = {}) {
  const snapshot = { season: 2026, source: 'fixture', isDemo: false, version: 1 };
  const state = { saves: 0, formReads: 0, snapshotReads: 0, delays: [], publications: [],
    stored: undefined, configs, cachedSnapshot: snapshot, warnings: [], demoReads: 0,
    archives: new Map(), requestedSeasons: [], display, displayReads: 0 };
  const store = {
    async lastDelivery(id) { return deliveries?.get(id); },
    async markDelivery(id,signature) { deliveries?.set(id,signature); },
    async initialize() { if (initializeError) throw initializeError; },
    async ensureWidgetConfig(config) {
      if (!state.configs.some(row => row.formId === config.formId)) state.configs.push({ ...config });
    },
    async saveWidgetConfig(config) {
      state.saves += 1;
      if (saveError) throw saveError;
      state.stored = { ...config };
    },
    async readWidgetConfig(formId) {
      state.formReads += 1;
      const config=state.stored?.formId===formId?state.stored:state.configs.find(config=>config.formId===formId);
      return config?{...config}:undefined;
    },
    async listWidgetConfigs() {
      if (listError) throw listError;
      return state.configs.map(config => ({ ...config }));
    },
    async readSnapshot(season) {
      state.snapshotReads += 1;
      if (snapshotError) throw snapshotError;
      if (season === undefined) return state.cachedSnapshot;
      state.requestedSeasons.push(season);
      return state.archives.get(season) ??
        (state.cachedSnapshot?.season === season ? state.cachedSnapshot : undefined);
    },
    async readDisplayPreferences() {
      state.displayReads += 1;
      if (displayError) throw displayError;
      if (onDisplayRead) await onDisplayRead(state);
      return state.display;
    }
  };
  const formProvider = {
    async getPublishedRunningFormInfos() { return installed; },
    async updateForm(formId, binding) {
      state.publications.push({ formId, binding });
      if (onPublish) await onPublish(state, formId, binding);
      const error = publishErrors[state.publications.length - 1];
      if (error) throw error;
    }
  };
  const sandbox = vm.createContext({
    DEBUG: debug,
    hilog: { warn(...args) { state.warnings.push(args); } },
    console: { info() {}, warn(message) { state.warnings.push(message); } },
    F1Store: { getInstance() { return store; } },
    createDemoSnapshot() { state.demoReads += 1; return snapshot; },
    WidgetAppearance: { isSystemDark() { return true; }, systemTextScale(){return fontScale;} },
    WidgetPresenter: { waiting(config) { return { ...config, title: '等待赛季数据', metric: '—', isDemo: false }; },
      present(data, config, systemDark, now, preferences) {
      assert.equal(data.season, config.season);
      assert.equal(systemDark, true);
      assert.ok(Number.isFinite(now));
      return { ...config, title: 'fixture card', snapshotVersion: data.version, snapshotSource: data.source,
        display: { ...preferences } };
    } },
    JuniorWidgetPresenter: {
      supported(config) { return ['F2','F3'].includes(config.series)&&config.kind==='sessions'&&config.entityId===''&&[2025,2026].includes(config.season); },
      present(config,systemDark,now,preferences) { return {...config,entityId:'current-weekend',title:config.series+' timetable',isDemo:false,
        dark:config.theme==='dark'||(config.theme==='system'&&systemDark),display:{...preferences}}; }
    },
    formProvider,
    formBindingData: { createFormBindingData(payload) { return { data: JSON.stringify(payload) }; } },
    setTimeout(callback, delay) {
      state.delays.push(delay);
      // Deterministic timer: the test still observes every scheduled retry.
      queueMicrotask(callback);
    }
  });
  for (const filename of ['common/F1Names.ets', 'forms/WidgetSessionText.ets','domain/SeasonWindow.ets', 'domain/DisplayPreferences.ets', 'forms/JuniorScorePresenter.ets', 'forms/WidgetUpdater.ets']) {
    let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
    source = source.replace(/^import .*;\r?$/gm, '');
    source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename });
    source = source.replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
    vm.runInContext(source, sandbox, { filename });
  }
  return { WidgetUpdater: vm.runInContext('WidgetUpdater', sandbox), state };
}

function failure(code) {
  return Object.assign(new Error(`SDK failure ${code}`), { code });
}
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
const tick=()=>new Promise(resolve=>setImmediate(resolve));

const choice = { formId: '9223372036854775807', kind: 'driver', entityId: 'fixture-driver',
  season: 2026, theme: 'dark' };

test('release card restoration clears old demo payloads and refuses to save against demo data', async () => {
  const layer = loadUpdater({ debug: false, configs: [choice] });
  layer.state.cachedSnapshot = { season: 2026, isDemo: true, source: 'old demo' };
  await layer.WidgetUpdater.restoreOne({}, choice.formId);
  const report = await layer.WidgetUpdater.updateAll({}, choice.season, false);
  assert.equal(report.updated, 1);
  assert.equal(layer.state.publications.length, 2);
  for (const item of layer.state.publications) {
    const payload = JSON.parse(item.binding.data);
    assert.equal(payload.metric, '—');
    assert.equal(payload.isDemo, false);
  }
  await assert.rejects(layer.WidgetUpdater.saveAndUpdate({}, choice, false), /先同步/);
  assert.equal(layer.state.demoReads, 0);
  assert.equal(layer.state.saves, 0);
});

test('junior publication and cold restoration work without any F1 snapshot or demo lookup',async()=>{
  const config={...choice,kind:'sessions',entityId:'',series:'F2',season:2025};
  const layer=loadUpdater({snapshotError:Error('F1 cache unavailable'),publishErrors:[failure(16501001)]});
  await layer.WidgetUpdater.saveAndUpdate({},config);
  await layer.WidgetUpdater.updateOne({},config.formId);await layer.WidgetUpdater.restoreOne({},config.formId);
  assert.equal(layer.state.snapshotReads,0);assert.equal(layer.state.demoReads,0);
  assert.equal(layer.state.publications.length,4);assert.deepEqual(layer.state.delays,[500]);
  for(const item of layer.state.publications){const payload=JSON.parse(item.binding.data);
    assert.equal(payload.series,'F2');assert.equal(payload.season,2026);assert.equal(payload.isDemo,false);}
});

test('junior batches and display updates retain each card series/year and isolate native failures',async()=>{
  const configs=[{...choice,formId:'f2',kind:'sessions',entityId:'',series:'F2',season:2025},
    {...choice,formId:'f3',kind:'sessions',entityId:'',series:'F3',season:2026}];
  const display={nameStyle:'zh',timeZone:'America/New_York'};
  const layer=loadUpdater({configs,snapshotError:Error('F1 cache unavailable'),display,publishErrors:[failure(401)]});
  const report=await layer.WidgetUpdater.updateAll({});
  assert.equal(report.updated,1);assert.equal(report.failed,1);assert.equal(report.mismatchedSeason,0);
  const applied=await layer.WidgetUpdater.updateDisplay({});assert.equal(applied.updated,2);
  assert.equal(layer.state.snapshotReads,0);assert.equal(layer.state.demoReads,0);
  assert.deepEqual(layer.state.publications.slice(-2).map(p=>JSON.parse(p.binding.data).display),[display,display]);
  const invalid=loadUpdater();await assert.rejects(invalid.WidgetUpdater.saveAndUpdate({}, {...configs[0],kind:'driver'}),/积分卡配置/);
  assert.equal(invalid.state.saves,0);assert.equal(invalid.state.publications.length,0);
});

test('a caller changing its selection during native initialization cannot alter the submitted card',async()=>{
  const layer=loadUpdater();const requested={...choice};
  const saving=layer.WidgetUpdater.saveAndUpdate({},requested);
  requested.entityId='other-driver';requested.theme='light';requested.season=2025;
  await saving;assert.deepEqual(layer.state.stored,choice);
  assert.equal(JSON.parse(layer.state.publications[0].binding.data).entityId,choice.entityId);
});

test('native font scale is carried as presentation data for F1 and junior cards without changing saved choices',async()=>{
  const configs=[choice,{...choice,formId:'f2',kind:'sessions',entityId:'',series:'F2'}];
  const layer=loadUpdater({configs,fontScale:2});const report=await layer.WidgetUpdater.updateAll({});
  assert.equal(report.updated,2);
  for(const item of layer.state.publications)assert.equal(JSON.parse(item.binding.data).fontScale,2);
  assert.deepEqual(layer.state.configs,configs);assert.equal(layer.state.saves,0);
});

test('new card survives delayed host registration, saves once, and bounds missing-ID retries', async () => {
  const pending = failure(16501001);
  const recovered = loadUpdater({ publishErrors: [pending, pending], onPublish(state) {
    // A season switch during the new-card registration gap must not cause a
    // skipped single-card update to be reported as a successful publication.
    state.cachedSnapshot = { ...state.cachedSnapshot, season: 2027, version: 2 };
  } });
  await recovered.WidgetUpdater.saveAndUpdate({}, choice);
  assert.equal(recovered.state.saves, 1);
  assert.equal(recovered.state.snapshotReads, 1);
  assert.equal(recovered.state.publications.length, 3);
  assert.deepEqual(recovered.state.delays, [500, 1000]);
  assert.deepEqual(recovered.state.stored, choice);
  for (const { formId, binding } of recovered.state.publications) {
    assert.equal(formId, choice.formId);
    const payload = JSON.parse(binding.data);
    assert.equal(payload.entityId, choice.entityId);
    assert.equal(payload.theme, choice.theme);
  }

  const unavailable = loadUpdater({ publishErrors: [pending, pending, pending] });
  await assert.rejects(unavailable.WidgetUpdater.saveAndUpdate({}, choice), error => error === pending);
  assert.equal(unavailable.state.saves, 1);
  assert.equal(unavailable.state.publications.length, 3);
  assert.deepEqual(unavailable.state.delays, [500, 1000]);
  assert.deepEqual(unavailable.state.stored, choice);
});

test('permission, parameter, unknown, and storage failures propagate without retry', async () => {
  for (const code of [16501003, 401, 16501000, undefined]) {
    const error = code === undefined ? new Error('Unknown native failure') : failure(code);
    const layer = loadUpdater({ publishErrors: [error] });
    await assert.rejects(layer.WidgetUpdater.saveAndUpdate({}, choice), actual => actual === error);
    assert.equal(layer.state.saves, 1);
    assert.equal(layer.state.publications.length, 1);
    assert.deepEqual(layer.state.delays, []);
    assert.deepEqual(layer.state.stored, choice);
  }

  const diskFailure = failure(14800028);
  const storage = loadUpdater({ saveError: diskFailure });
  await assert.rejects(storage.WidgetUpdater.saveAndUpdate({}, choice), error => error === diskFailure);
  assert.equal(storage.state.saves, 1);
  assert.equal(storage.state.publications.length, 0);
  assert.equal(storage.state.formReads, 0);
  assert.deepEqual(storage.state.delays, []);
});

test('batch reports partial failure, preserves other seasons, and publishes one fixed cached snapshot', async () => {
  const configs = ['11', '12', '13'].map(formId => ({ ...choice, formId }));
  configs.push({ ...choice, formId: '14', season: 2025, theme: 'light' });
  const original = JSON.stringify(configs);
  const layer = loadUpdater({ configs, publishErrors: [undefined, failure(401)],
    onPublish(state) {
      // A parallel App refresh replaces the persisted cache during this batch.
      state.cachedSnapshot = { ...state.cachedSnapshot, season: 2027, version: 2 };
    } });
  const report = await layer.WidgetUpdater.updateAll({});
  assert.deepEqual(JSON.parse(JSON.stringify(report)), {
    attempted: 3, updated: 2, failed: 1, mismatchedSeason: 1, failedFormIds: ['12']
  });
  assert.equal(layer.state.snapshotReads, 1);
  assert.equal(layer.state.saves, 0);
  assert.deepEqual(layer.state.delays, []);
  assert.deepEqual(layer.state.publications.map(item => item.formId), ['11', '12', '13']);
  for (const { binding } of layer.state.publications) {
    const payload = JSON.parse(binding.data);
    assert.equal(payload.season, 2026);
    assert.equal(payload.snapshotVersion, 1);
  }
  assert.equal(JSON.stringify(configs), original);
});

test('empty, other-season-only, and entirely failed batches do not claim successful updates', async () => {
  const empty = loadUpdater();
  const emptyReport = await empty.WidgetUpdater.updateAll({});
  assert.deepEqual(JSON.parse(JSON.stringify(emptyReport)), {
    attempted: 0, updated: 0, failed: 0, mismatchedSeason: 0, failedFormIds: []
  });
  const otherSeason = loadUpdater({ configs: [{ ...choice, season: 2025 }] });
  const mismatchReport = await otherSeason.WidgetUpdater.updateAll({});
  assert.equal(mismatchReport.attempted, 0);
  assert.equal(mismatchReport.updated, 0);
  assert.equal(mismatchReport.mismatchedSeason, 1);
  assert.equal(otherSeason.state.publications.length, 0);
  assert.equal(otherSeason.state.configs[0].season, 2025);

  const failed = loadUpdater({ configs: [{ ...choice, formId: '21' }, { ...choice, formId: '22' }],
    publishErrors: [failure(16501001), failure(401)] });
  const failureReport = await failed.WidgetUpdater.updateAll({});
  assert.deepEqual(JSON.parse(JSON.stringify(failureReport)), {
    attempted: 2, updated: 0, failed: 2, mismatchedSeason: 0, failedFormIds: ['21', '22']
  });
  // Batch updates do not use the separate new-card registration retry.
  assert.equal(failed.state.publications.length, 2);
  assert.deepEqual(failed.state.delays, []);
});

test('batch initialization and configuration reads fail observably before any publication', async () => {
  for (const phase of ['initializeError', 'listError']) {
    const error = failure(14800028);
    const layer = loadUpdater({ configs: [choice], [phase]: error });
    await assert.rejects(layer.WidgetUpdater.updateAll({}), actual => actual === error);
    assert.equal(layer.state.publications.length, 0);
    assert.equal(layer.state.saves, 0);
    assert.deepEqual(layer.state.delays, []);
  }
});

test('a missing F1 cache is reported per affected card without inventing data or aborting the batch',async()=>{
 const layer=loadUpdater({configs:[choice],snapshotError:failure(14800028)});
 const report=await layer.WidgetUpdater.updateAll({});assert.equal(report.attempted,1);assert.equal(report.failed,1);assert.equal(report.updated,0);
 assert.deepEqual(Array.from(report.failedFormIds),[choice.formId]);assert.equal(layer.state.publications.length,0);assert.equal(layer.state.demoReads,0);
});

test('system single-card updates preserve a different-season card without publishing placeholders', async () => {
  const layer = loadUpdater();
  await layer.WidgetUpdater.saveAndUpdate({}, choice);
  const previous = JSON.stringify(layer.state.stored);
  const published = layer.state.publications.length;
  layer.state.cachedSnapshot = { ...layer.state.cachedSnapshot, season: 2027, version: 2 };
  await layer.WidgetUpdater.updateOne({}, choice.formId);
  assert.equal(layer.state.formReads, 2);
  assert.equal(layer.state.publications.length, published);
  assert.equal(layer.state.saves, 1);
  assert.equal(JSON.stringify(layer.state.stored), previous);
  assert.deepEqual(layer.state.delays, []);
});

test('cross-season save rejects before overwriting the original card configuration', async () => {
  const layer = loadUpdater();
  await layer.WidgetUpdater.saveAndUpdate({}, choice);
  const previous = JSON.stringify(layer.state.stored);
  await assert.rejects(layer.WidgetUpdater.saveAndUpdate({}, { ...choice, season: 2025, theme: 'light' }),
    /先同步|2025.*2026/);
  assert.equal(layer.state.saves, 1);
  assert.equal(layer.state.publications.length, 1);
  assert.equal(JSON.stringify(layer.state.stored), previous);
  assert.deepEqual(layer.state.delays, []);
});

test('both builds preserve saved cards when real data is missing',async()=>{
 for (const debug of [true,false]) {
  const layer=loadUpdater({debug,configs:[choice]});
  layer.state.cachedSnapshot=undefined;
  await assert.rejects(layer.WidgetUpdater.saveAndUpdate({},choice),/先同步/);
  await layer.WidgetUpdater.updateOne({},choice.formId);
  assert.equal(layer.state.demoReads,0);
  assert.equal(layer.state.saves,0);
  assert.equal(layer.state.publications.length,0);
 }
});

test('cold restoration uses the saved season and theme while another season is active', async () => {
  const layer = loadUpdater({ publishErrors: [failure(16501001), undefined] });
  layer.state.stored = { ...choice, theme: 'dark' };
  const previous = layer.state.cachedSnapshot;
  layer.state.archives.set(2026, previous);
  layer.state.cachedSnapshot = { season: 2025, source: 'other year', version: 3 };
  await layer.WidgetUpdater.restoreOne({}, choice.formId);
  assert.deepEqual(layer.state.requestedSeasons, [2026]);
  assert.deepEqual(layer.state.delays, [500]);
  assert.equal(layer.state.saves, 0);
  assert.equal(layer.state.publications.length, 2);
  const restored = JSON.parse(layer.state.publications[1].binding.data);
  assert.equal(restored.season, 2026);
  assert.equal(restored.theme, 'dark');
  assert.equal(restored.snapshotVersion, 1);
  assert.equal(layer.state.cachedSnapshot.season, 2025);
  await layer.WidgetUpdater.updateOne({}, choice.formId);
  assert.equal(layer.state.publications.length, 3);
});

test('missing annual cache does not invent demo scores during restore or system refresh', async () => {
  const layer = loadUpdater();
  layer.state.stored = choice;
  layer.state.cachedSnapshot = { season: 2025, source: 'other year', version: 3 };
  await layer.WidgetUpdater.restoreOne({}, choice.formId);
  await layer.WidgetUpdater.updateOne({}, choice.formId);
  assert.equal(layer.state.publications.length, 0);
  assert.equal(layer.state.saves, 0);
  assert.equal(layer.state.demoReads, 0);
});

test('display refresh publishes each archived year with its original identity and theme', async () => {
  const cards = [{ ...choice, formId: '31' }, { ...choice, formId: '32', season: 2025,
    theme: 'light', entityId: 'another-driver' }];
  const before = JSON.stringify(cards);
  const display = { nameStyle: 'original', timeZone: 'America/New_York' };
  const layer = loadUpdater({ configs: cards, display });
  layer.state.archives.set(2025, { season: 2025, source: '2025 archive', version: 9 });
  const report = await layer.WidgetUpdater.updateDisplay({});
  assert.deepEqual(JSON.parse(JSON.stringify(report)), {
    attempted: 2, updated: 2, failed: 0, mismatchedSeason: 0, failedFormIds: []
  });
  assert.deepEqual(layer.state.requestedSeasons, [2026, 2025]);
  assert.equal(layer.state.demoReads, 0);
  assert.equal(layer.state.saves, 0);
  assert.equal(layer.state.displayReads, 2);
  const payloads = layer.state.publications.map(item => JSON.parse(item.binding.data));
  assert.equal(payloads[0].snapshotVersion, 1);
  assert.equal(payloads[1].snapshotVersion, 9);
  for (let index = 0; index < cards.length; index++) {
    for (const key of ['formId', 'entityId', 'season', 'theme']) {
      assert.equal(payloads[index][key], cards[index][key]);
    }
    assert.deepEqual(payloads[index].display, display);
  }
  assert.equal(JSON.stringify(cards), before);
  assert.equal(layer.state.cachedSnapshot.season, 2026);
});

test('display refresh isolates missing annual caches and native failures without publishing demo data', async () => {
  const cards = [{ ...choice, formId: '41', season: 2025 },
    { ...choice, formId: '42' }, { ...choice, formId: '43' }];
  const layer = loadUpdater({ configs: cards, publishErrors: [failure(401)] });
  const report = await layer.WidgetUpdater.updateDisplay({});
  assert.deepEqual(JSON.parse(JSON.stringify(report)), {
    attempted: 3, updated: 1, failed: 2, mismatchedSeason: 0, failedFormIds: ['41', '42']
  });
  assert.deepEqual(layer.state.publications.map(item => item.formId), ['42', '43']);
  assert.equal(layer.state.demoReads, 0);
  assert.equal(layer.state.saves, 0);
  assert.deepEqual(layer.state.delays, []);
  assert.equal(layer.state.configs[0].season, 2025);
});

test('legacy cards without display preferences use defaults while a failed read preserves existing content', async () => {
  const legacy = loadUpdater();
  await legacy.WidgetUpdater.saveAndUpdate({}, choice);
  const payload = JSON.parse(legacy.state.publications[0].binding.data);
  assert.deepEqual(payload.display, { nameStyle: 'zh', timeZone: '' });
  assert.equal(legacy.state.saves, 1);
  assert.equal(legacy.state.displayReads, 1);

  const error = failure(14800028);
  const unavailable = loadUpdater({ displayError: error, configs: [choice] });
  unavailable.state.stored = { ...choice };
  await assert.rejects(unavailable.WidgetUpdater.updateOne({}, choice.formId), actual => actual === error);
  assert.equal(unavailable.state.publications.length, 0);
  assert.equal(unavailable.state.saves, 0);
  const report = await unavailable.WidgetUpdater.updateDisplay({});
  assert.deepEqual(JSON.parse(JSON.stringify(report)), {
    attempted: 1, updated: 0, failed: 1, mismatchedSeason: 0, failedFormIds: [choice.formId]
  });
  assert.equal(unavailable.state.publications.length, 0);
  assert.equal(unavailable.state.saves, 0);
});

test('explicit annual card saves and batches use their own archive while another season is active',async()=>{
 const layer=loadUpdater({configs:[{...choice,season:2025}]});const archive={...layer.state.cachedSnapshot,season:2025,version:99,source:'annual cache',isDemo:false};
 layer.state.archives.set(2025,archive);await layer.WidgetUpdater.saveAndUpdate({}, {...choice,season:2025},false);
 assert.equal(JSON.parse(layer.state.publications[0].binding.data).snapshotVersion,99);
 const report=await layer.WidgetUpdater.updateAll({},2025,false);assert.equal(report.updated,1);
 assert.equal(JSON.parse(layer.state.publications.at(-1).binding.data).snapshotSource,'annual cache');
 assert.equal(layer.state.cachedSnapshot.season,2026);
});
test('explicit missing or conflicting source caches preserve existing cards and cannot fabricate demo content',async()=>{
 for(const year of [2025,2026]){
  const layer=loadUpdater({configs:[{...choice,season:year}]});layer.state.cachedSnapshot=undefined;
  const result=await layer.WidgetUpdater.updateAll({},year,false);assert.equal(result.failed,1);assert.equal(layer.state.publications.length,0);assert.equal(layer.state.demoReads,0);
  await assert.rejects(layer.WidgetUpdater.saveAndUpdate({}, {...choice,season:year},false),/先同步/);assert.equal(layer.state.saves,0);
 }
 const mismatch=loadUpdater({configs:[choice]});mismatch.state.cachedSnapshot.isDemo=true;
 assert.equal((await mismatch.WidgetUpdater.updateAll({},2026,false)).updated,1);assert.equal(JSON.parse(mismatch.state.publications[0].binding.data).metric,'—');
 await assert.rejects(mismatch.WidgetUpdater.saveAndUpdate({},choice,false),/先同步/);
});

test('registration retries stop once a stored object or theme changes, preserving the newer choice',async()=>{
 const newer={...choice,entityId:'newer-driver',theme:'light'};
 const l=loadUpdater({publishErrors:[failure(16501001)],onPublish(state){state.stored={...newer};}});
 await assert.rejects(l.WidgetUpdater.saveAndUpdate({},choice),/配置已变化/);
 assert.equal(l.state.publications.length,1);assert.deepEqual(l.state.delays,[500]);assert.equal(l.state.stored.entityId,'newer-driver');
});

test('same-form native publications remain serial so an older in-flight write finishes before a newer save',async()=>{
 const entered=deferred(),gate=deferred();
 const l=loadUpdater({async onPublish(state){if(state.publications.length===1){entered.resolve();await gate.promise;}}});
 const first=l.WidgetUpdater.saveAndUpdate({},choice);await entered.promise;
 const next={...choice,entityId:'later-driver',theme:'light'};const second=l.WidgetUpdater.saveAndUpdate({},next);await tick();
 assert.equal(l.state.stored.entityId,'later-driver');assert.equal(l.state.publications.length,1);
 gate.resolve();await Promise.all([first,second]);assert.equal(l.state.publications.length,2);
 assert.equal(JSON.parse(l.state.publications[1].binding.data).entityId,'later-driver');
 assert.equal(JSON.parse(l.state.publications[1].binding.data).theme,'light');
});

test('per-form queues do not block another card and a failed publication releases its own queue',async()=>{
 const entered=deferred(),gate=deferred();let hold=true;
 const a={...choice,formId:'a'},b={...choice,formId:'b'};
 const l=loadUpdater({configs:[a,b],async onPublish(state,id){if(id==='a'&&hold){entered.resolve();await gate.promise;throw Error('old host failed');}}});
 const first=l.WidgetUpdater.updateOne({},'a');const failed=assert.rejects(first,/old host failed/);await entered.promise;
 await l.WidgetUpdater.updateOne({},'b');assert.equal(l.state.publications.at(-1).formId,'b');
 hold=false;gate.resolve();await failed;await l.WidgetUpdater.updateOne({},'a');assert.equal(l.state.publications.at(-1).formId,'a');
});

test('a removed card during display lookup is not sent to the host and does not produce a false success',async()=>{
 const entered=deferred(),gate=deferred();const l=loadUpdater({configs:[choice],async onDisplayRead(){entered.resolve();await gate.promise;}});
 const updating=l.WidgetUpdater.updateOne({},choice.formId);await entered.promise;l.state.configs=[];
 const rejected=assert.rejects(updating,/配置已变化/);gate.resolve();await rejected;assert.equal(l.state.publications.length,0);
});

test('a changed batch configuration preserves that card, reports the skipped old attempt and still updates other cards',async()=>{
 const a={...choice,formId:'a'},b={...choice,formId:'b'};let first=true;
 const l=loadUpdater({configs:[a,b],onDisplayRead(state){if(first){first=false;state.configs[0]={...a,entityId:'newer-choice'};}}});
 const report=await l.WidgetUpdater.updateAll({},2026,false);
 assert.equal(report.attempted,2);assert.equal(report.updated,1);assert.equal(report.failed,1);
 assert.deepEqual(Array.from(report.failedFormIds),['a']);assert.equal(l.state.publications[0].formId,'b');
 assert.equal(l.state.configs[0].entityId,'newer-choice');assert.equal(l.state.saves,0);
});

test('upgrade republishes installed forms, preserves choices, and repairs an orphan without guessing a driver', async () => {
  const live = (formId, formName) => ({ formId, formName, moduleName: 'entry', abilityName: 'F1FormAbility' });
  const old = { ...choice, formId: 'old' };
  const { WidgetUpdater, state } = loadUpdater({ configs: [old, { ...choice, formId: 'removed' }],
    installed: [live('old','DriverWidget'), live('new','DriverWidget'), live('unknown','OtherWidget')] });
  await WidgetUpdater.restoreDesktop({});
  assert.deepEqual(state.publications.map(item => item.formId), ['old']);
  assert.equal(state.configs.find(c => c.formId === 'old').entityId, choice.entityId);
  assert.equal(state.configs.find(c => c.formId === 'new').entityId, '');
  assert.equal(state.configs.some(c => c.formId === 'unknown'), false);
});

test('a focus widget republishes only on a visible change and retries after a provider failure', async () => {
  const layer = loadUpdater({configs:[choice],deliveries:new Map(),publishErrors:[failure(123)]});
  const send = (metric, footer) => layer.WidgetUpdater.sendView({}, choice, {kind:'driver',title:'Oscar Piastri',
    metric,footer,sessionStarts:[],sessionLabels:[],entityId:choice.entityId});
  await assert.rejects(send('182','09:00'));
  await send('182','09:05');
  await send('182','09:10');
  await send('184','09:15');
  assert.deepEqual(layer.state.publications.map(p=>JSON.parse(p.binding.data).metric),['182','182','184']);
});
