const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function loadAbility({ existing, explicitSeason, archive = true, display, name = 'DriverWidget', entityId, series, fontScale = 1, identity='900', gates={} } = {}) {
  const active = { season: 2025, source: 'Jolpica 2025', version: 2, points: 423 };
  const old = { season: 2026, source: 'Jolpica 2026', version: 1, points: 201 };
  const state = { configs: new Map(), removed: new Map(), renders: new Map(), published: [], requested: [], warnings: [] };
  const key = c => JSON.stringify([c.series || 'F1',c.kind,c.entityId,c.season,c.theme]);
  if (existing) state.configs.set('900', { ...existing });
  const store = {
    async markDelivery() {},
    async initialize() {if(gates.initialize)await gates.initialize();},
    async readWidgetConfig(id) {const value=state.configs.get(id);if(gates.config)await gates.config();return value;},
    async readFocusSource(id, kind) {
      if (gates.source) await gates.source();
      const cfg = state.configs.get(id) || state.removed.get(id);
      return cfg?.kind === kind && cfg.entityId ? {...cfg} : undefined;
    },
    async rememberFocus(config, view) { state.renders.set(key(config), view); },
    readFocusRender(_ctx, id, kind, allowRemoved) {
      const cfg = state.configs.get(id) || (allowRemoved && state.removed.get(id));
      return cfg?.kind === kind ? state.renders.get(key(cfg)) : undefined;
    },
    async deleteWidgetConfig(id) {
      if (state.configs.has(id)) state.removed.set(id, state.configs.get(id));
      state.configs.delete(id);
    },
    async ensureWidgetConfig(config, inherit) {
      const current = state.configs.get(config.formId);
      if (!current || (inherit && current.kind === config.kind && !current.entityId)) state.configs.set(config.formId, { ...config });
    },
    async readSnapshot(season) {
      state.requested.push(season);
      if(gates.snapshot)await gates.snapshot();
      if (season === undefined || season === 2025) return active;
      return archive && season === 2026 ? old : undefined;
    },
    async readDisplayPreferences() { return display; }
  };
  const sandbox = vm.createContext({
    DEBUG: true, DEMO_SEASON: 2026,
    SeasonWindow: { currentSeason:()=>2026, contains: () => true, bundledJunior: (series, year) => [2025, 2026].includes(year) },
    console: { info() {}, warn(message) { state.warnings.push(message); } },
    F1Store: { getInstance() { return store; } },
    PrivacyAccess: { networkAllowed: () => false },
    hilog: { warn() {} },
    RegionalWidget: {
      async read(_context, series, year) { return { series, year }; },
      present(data, cfg) { return { ...cfg, title: data.series + ' ' + data.year }; }
    },
    FormExtensionAbility: class { constructor() { this.context = {}; } },
    formInfo: { FormParam: { IDENTITY_KEY: 'identity', NAME_KEY: 'name', ORIGINAL_FORM_KEY:'original', EDIT_FORM_KEY:'editing', TEMPORARY_KEY:'temporary' }, FormState: { READY: 0 } },
    WidgetAppearance: { isSystemDark() { return false; }, systemTextScale(){return fontScale;} },
    JuniorStandingsSeed: { get(series,season){return{series,season,drivers:[{id:'junior-driver',points:211}],teams:[{id:'junior-team',points:316}]};} },
    JuniorStandingsStore: { getInstance(){return{async initialize(){},async migrateLegacy(){},async read(series,season){return{series,season};}};} },
    JuniorScorePresenter: {
      supported(c){return ['F2','F3'].includes(c.series)&&['driver','team'].includes(c.kind)&&c.entityId.length>0;},
      hasEntity(s,c){return s.series===c.series&&s.season===c.season&&c.entityId.startsWith('junior-');},
      present(s,c){return{...c,title:'Junior score',metric:c.kind==='driver'?'211':'316',isDemo:false,artworkKey:''};}
    },
    WidgetPresenter: { waiting(config, systemDark) { return { ...config, title: '等待赛季数据', metric: '—', badge: '待更新',
      dark: config.theme === 'dark' || (config.theme === 'system' && systemDark), entityId: '', artworkKey: '',
      circuitId: '', sessionLabels: [], sessionTimes: [], isDemo: false }; },
      present(data, config, systemDark, now, preferences) { return { ...config,
      display: preferences, title: 'Norris', subtitle: 'McLaren',
      artworkKey: `portrait:${data.season}:${config.entityId}`,
      circuitId: 'demo-circuit', dark: config.theme === 'dark' || (config.theme === 'system' && systemDark),
      sessionLabels: ['演示练习赛'], sessionTimes: ['10/18 12:00'],
      metric: String(data.points), badge: '演示', isDemo: true, footer: data.source }; } },
    JuniorWidgetPresenter: { supported(config){return config.kind==='sessions'&&['F2','F3'].includes(config.series)&&[2025,2026].includes(config.season);},
      present(config,systemDark,now,preferences){return {...config,entityId:'current-weekend',display:preferences,title:config.series+' timetable',metric:'',isDemo:false,
        sessionLabels:['练习赛','排位赛','冲刺赛','主赛'],sessionTimes:[],footer:'bundled official calendar'};} },
    formBindingData: { createFormBindingData(data) { return { data: JSON.stringify(data) }; } },
    formProvider: { async getFormRect(id) { return gates.rect?.(id) || {left:0,top:0,width:0,height:0}; },
      async getPublishedRunningFormInfos() { return gates.running || []; },
      async updateForm(id, binding) {
      if (gates.publish) await gates.publish(id);
      state.published.push(JSON.parse(binding.data));
    } },
    setTimeout, clearTimeout
  });
  for (const filename of ['common/F1Names.ets', 'domain/DisplayPreferences.ets', 'forms/WidgetUpdater.ets', 'forms/F1FormAbility.ets']) {
    let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
    source = source.replace(/^import .*;\r?$/gm, '').replace(/export default class/g, 'class');
    source = stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+(?=class\b)/g, '');
    vm.runInContext(source, sandbox, { filename });
  }
  const Ability = vm.runInContext('F1FormAbility', sandbox);
  const ability = new Ability();
  const parameters = { identity, name, entityId, series };
  if (explicitSeason !== undefined) parameters.season = explicitSeason;
  const initial = JSON.parse(ability.onAddForm({ parameters }).data);
  return { initial, state, ability };
}
const tick = () => new Promise(resolve => setImmediate(resolve));
const existing = { formId: '900', kind: 'driver', entityId: 'norris', season: 2026, theme: 'dark' };

test('initial synchronous binding contains no fabricated scores or old demo route', async () => {
  const result = loadAbility({ existing });
  assert.equal(result.initial.title, '等待赛季数据');
  assert.equal(result.initial.metric, '—');
  assert.equal(result.initial.badge, '待更新');
  assert.equal(result.initial.isDemo, false);
  assert.equal(result.initial.entityId, '');
  assert.equal(result.initial.artworkKey, '');
  assert.equal(result.initial.circuitId, '');
  assert.deepEqual(result.initial.sessionLabels, []);
  assert.deepEqual(result.initial.sessionTimes, []);
  await tick();
});

test('junior cold restoration preserves series/year/theme and never consults the active F1 season',async()=>{
  const junior={formId:'900',kind:'sessions',entityId:'',season:2026,theme:'light',series:'F2'};
  const restored=loadAbility({existing:junior,name:'SessionsWidget'});await tick();
  assert.deepEqual(restored.state.configs.get('900'),junior);
  assert.deepEqual(restored.state.requested,[]);assert.equal(restored.state.published.length,1);
  assert.equal(restored.state.published[0].series,'F2');assert.equal(restored.state.published[0].isDemo,false);
  const fresh=loadAbility({name:'SessionsWidget',series:'F3'});await tick();
  assert.equal(fresh.state.configs.get('900').series,'F3');assert.equal(fresh.state.configs.get('900').season,2026);
  assert.deepEqual(fresh.state.requested,[]);
  const explicit=loadAbility({name:'SessionsWidget',series:'F2',explicitSeason:2025});await tick();
  assert.equal(explicit.state.published[0].season,2026);assert.equal(explicit.state.published[0].series,'F2');
});

test('native driver and team templates retain explicit junior Want identity without a fallback F1 driver or season',async()=>{
 for(const [name,entityId] of [['DriverWidget','junior-driver'],['TeamWidget','junior-team']]){
  const result=loadAbility({name,entityId,series:'F2',explicitSeason:'2025'});await tick();
  const saved=result.state.configs.get('900');assert.equal(saved.series,'F2');assert.equal(saved.entityId,entityId);assert.equal(saved.season,2025);
  assert.deepEqual(result.state.requested,[]);assert.equal(result.state.published.length,1);assert.equal(result.state.published[0].isDemo,false);
 }
 const missing=loadAbility({name:'DriverWidget',series:'F3',explicitSeason:2026});await tick();
 assert.equal(missing.state.configs.get('900').entityId,'');assert.equal(missing.state.published.length,0);
});

test('initial and restored card bindings receive native font scale while persistent configuration remains independent',async()=>{
  const layer=loadAbility({existing,fontScale:2});assert.equal(layer.initial.fontScale,2);await tick();
  assert.equal(layer.state.published[0].fontScale,2);assert.deepEqual(layer.state.configs.get('900'),existing);
});

test('recreated card restores its archived scores and original theme without changing active year', async () => {
  const result = loadAbility({ existing });
  await tick();
  assert.deepEqual(result.state.configs.get('900'), existing);
  assert.equal(result.state.published.length, 1);
  assert.equal(result.state.published[0].season, 2026);
  assert.equal(result.state.published[0].theme, 'dark');
  assert.equal(result.state.published[0].metric, '201');
  assert.equal(result.state.published[0].footer, 'Jolpica 2026');
  assert.equal(result.state.published[0].artworkKey, 'portrait:2026:norris');
});

test('new system card follows the active year while an explicit App year is respected', async () => {
  const automatic = loadAbility();
  const explicit = loadAbility({ explicitSeason: 2026 });
  await tick();
  assert.equal(automatic.state.configs.get('900').season, 2025);
  assert.equal(automatic.state.published[0].metric, '423');
  assert.equal(automatic.state.configs.get('900').entityId, '');
  assert.equal(automatic.state.published[0].artworkKey, 'portrait:2025:');
  assert.equal(explicit.state.configs.get('900').season, 2026);
  assert.equal(explicit.state.published[0].metric, '201');
});

test('missing archive leaves an honest waiting card and never republishes demo points', async () => {
  const result = loadAbility({ existing, archive: false });
  await tick();
  assert.equal(result.initial.metric, '—');
  assert.equal(result.initial.artworkKey, '');
  assert.equal(result.initial.circuitId, '');
  assert.equal(result.state.published.length, 0);
  assert.deepEqual(result.state.configs.get('900'), existing);
});

test('cold card restoration applies persisted display settings while keeping its archived year', async () => {
  const display = { nameStyle: 'original', timeZone: 'Asia/Tokyo' };
  const result = loadAbility({ existing, display });
  await tick();
  assert.deepEqual(result.state.published[0].display, display);
  assert.equal(result.state.published[0].season, 2026);
  assert.equal(result.state.published[0].metric, '201');
  assert.deepEqual(result.state.configs.get('900'), existing);
});

test('registered timetable template restores as dynamic sessions and ignores a pinned entity', async () => {
  const result = loadAbility({ name: 'SessionsWidget', entityId: 'fixed-race', explicitSeason: 2026 });
  assert.equal(result.initial.kind, 'sessions');
  assert.deepEqual(result.initial.sessionLabels, []);
  assert.deepEqual(result.initial.sessionTimes, []);
  await tick();
  assert.equal(result.state.configs.get('900').kind, 'sessions');
  assert.equal(result.state.configs.get('900').entityId, '');
  assert.equal(result.state.published[0].kind, 'sessions');
});

const deferred=()=>{let resolve;const promise=new Promise(done=>resolve=done);return{promise,resolve};};
test('removal during initialization, configuration or active-season lookup cannot recreate a deleted card',async()=>{
 for(const stage of ['initialize','config','snapshot']){
  const entered=deferred(),gate=deferred();let first=true;
  const result=loadAbility({gates:{[stage](){if(first){first=false;entered.resolve();return gate.promise;}}}});
  await entered.promise;result.ability.onRemoveForm('900');await tick();assert.equal(result.state.configs.size,0);
  gate.resolve();await tick();assert.equal(result.state.configs.size,0);assert.equal(result.state.published.length,0);
 }
});

test('a newer add supersedes a delayed default restore and an old delayed removal cannot erase the new generation',async()=>{
 const entered=deferred(),gate=deferred();let first=true;
 const result=loadAbility({gates:{config(){if(first){first=false;entered.resolve();return gate.promise;}}}});
 await entered.promise;result.ability.onAddForm({parameters:{identity:'900',name:'TeamWidget',series:'F2',season:2025,entityId:'junior-team'}});
 await tick();gate.resolve();await tick();assert.equal(result.state.configs.get('900').series,'F2');
 assert.equal(result.state.configs.get('900').kind,'team');assert.equal(result.state.configs.get('900').entityId,'junior-team');
 assert.equal(result.state.published.length,1);
 let hold=false,paused=false;const deleting=deferred(),release=deferred();
 const warm=loadAbility({existing,gates:{initialize(){if(hold&&!paused){paused=true;deleting.resolve();return release.promise;}}}});
 await tick();hold=true;warm.ability.onRemoveForm('900');await deleting.promise;
 warm.ability.onAddForm({parameters:{identity:'900',name:'DriverWidget',season:2026}});await tick();release.resolve();await tick();
 assert.deepEqual(warm.state.configs.get('900'),existing);
});

test('extension identities preserve large strings, accept only lossless numeric IDs and ignore null or objects',async()=>{
 for(const identity of [null,{},NaN,Infinity,0,9223372036854776000,'x'.repeat(101)]){
  const result=loadAbility({identity});await tick();assert.equal(result.state.configs.size,0);assert.equal(result.state.published.length,0);
 }
 const string=loadAbility({identity:'9223372036854775807'}),safe=loadAbility({identity:900});await tick();
 assert.equal(string.state.configs.has('9223372036854775807'),true);assert.equal(safe.state.configs.has('900'),true);
});

test('regional form Want, registration and cold restore preserve all four template kinds without an F1 read', async () => {
  for (const series of ['WEC', 'FE', 'IndyCar']) {
    for (const [name, kind] of [['RaceWidget','race'], ['SessionsWidget','sessions'], ['DriverWidget','driver'], ['TeamWidget','team']]) {
      const entityId = kind === 'driver' || kind === 'team' ? JSON.stringify([kind, 'group', 'name']) : '';
      const created = loadAbility({ series, explicitSeason: 2026, name, entityId });
      await tick();
      const cfg = created.state.configs.get('900');
      assert.equal(cfg.series, series);
      assert.equal(cfg.kind, kind);
      assert.equal(cfg.entityId, entityId);
      assert.equal(created.state.published[0].title, series + ' 2026');
      assert.deepEqual(created.state.requested, []);
      const restored = loadAbility({ existing: cfg });
      await tick();
      assert.equal(restored.state.published[0].series, series);
      assert.deepEqual(restored.state.requested, []);
    }
  }
});

test('desktop resize republishes the saved driver under exactly the same form ID', async () => {
  const {ability,state} = loadAbility({existing});
  await tick();
  for (const dimension of [2,3,2]) {
    ability.onSizeChanged('900', dimension, {width:dimension === 2 ? 160 : 320,height:160});
    await tick();
    assert.equal(state.published.at(-1).entityId, 'norris');
    assert.deepEqual(state.configs.get('900'), existing);
  }
});

test('focus cards inherit the exact original across two rapid replacements and an edit preview in all six series', async () => {
  for (const series of ['F1','F2','F3','FE','WEC','IndyCar']) {
    for (const kind of ['driver','team']) {
      const name = kind === 'driver' ? 'DriverWidget' : 'TeamWidget';
      const config = {formId:'900',kind,entityId:'junior-' + kind,season:2026,theme:'light',series};
      const {ability,state} = loadAbility({existing:config,name});
      await tick();
      const rendered = {...config,title:'Chosen ' + series + ' ' + kind,metric:'31',isDemo:false,focusResolved:true};
      state.renders.set(JSON.stringify([series,kind,config.entityId,2026,'light']), JSON.stringify(rendered));
      const replacement = (id, source, field) => JSON.parse(ability.onAddForm({
        parameters:{identity:id, name, [field]:source}
      }).data);
      ability.onRemoveForm('900');
      await tick();
      const initial = replacement('901','900','original');
      assert.deepEqual([initial.formId,initial.title,initial.entityId],['901',rendered.title,config.entityId]);
      const chained = replacement('902','901','original');
      assert.deepEqual([chained.formId,chained.entityId,chained.title],['902',config.entityId,rendered.title]);
      ability.onRemoveForm('901');
      await tick();
      assert.deepEqual(state.configs.get('902'), {...config,formId:'902'});
      assert.equal(state.configs.has('901'), false);
      const preview = replacement('903','902','editing');
      assert.deepEqual([preview.formId,preview.title],['902',rendered.title]);
      await tick();
      ability.onUpdateForm('903');
      ability.onSizeChanged('903',2,{width:160,height:160});
      await tick();
      assert.equal(state.configs.has('903'),false);
      assert.equal(state.published.some(view=>view.formId==='903'),false);
      // On resize we can repaint the *same* card even when its upstream season data cannot be reloaded.
      for (const dimension of [3,2]) {
        ability.onSizeChanged('902',dimension,{width:dimension === 3 ? 320 : 160,height:160});
        await tick();
        const sent = state.published.at(-1);
        assert.deepEqual([sent.formId,sent.entityId,sent.title,sent.metric],['902',config.entityId,rendered.title,'31']);
      }
      const fresh = replacement('904','missing','original');
      assert.equal(fresh.entityId,'');
      await tick();
      assert.equal(state.configs.get('904').entityId,'');
    }
  }
});

test('a resized focus can replay its last successful view across the desktop registration gap', async () => {
  const firstFailure = deferred(), delivered = deferred();
  let attempts = 0;
  const {ability,state} = loadAbility({existing,gates:{publish(id) {
    if (id !== 'replacement') return;
    if (++attempts === 1) { firstFailure.resolve(); throw Object.assign(Error('registering'),{code:16501001}); }
    delivered.resolve();
  }}});
  await tick();
  state.renders.set(JSON.stringify(['F1','driver',existing.entityId,2026,'dark']),
    JSON.stringify({...existing,title:'Norris',metric:'201',isDemo:false,focusResolved:true}));
  ability.onAddForm({parameters:{identity:'replacement',name:'DriverWidget',original:'900'}});
  await firstFailure.promise;
  await delivered.promise;
  await tick();
  assert.equal(attempts,2);
  const card = state.published.at(-1);
  assert.deepEqual([card.formId,card.entityId,card.metric],['replacement','norris','201']);
});

test('an unbound focus renderer requests only its own view and coalesces a simultaneous resize', async () => {
  const {ability,state} = loadAbility({existing});
  await tick();
  state.renders.set(JSON.stringify(['F1','driver',existing.entityId,2026,'dark']),
    JSON.stringify({...existing,title:'Norris',isDemo:false,focusResolved:true}));
  const start = state.published.length;
  ability.onFormEvent('900','not JSON');
  ability.onFormEvent('900',JSON.stringify({request:'unknown'}));
  ability.onFormEvent('900',JSON.stringify({request:'restoreFocus',formId:'other'}));
  ability.onSizeChanged('900',2,{width:160,height:160});
  await tick();
  assert.deepEqual(state.published.slice(start).map(v=>[v.formId,v.entityId,v.title]),[['900','norris','Norris']]);
});

test('a passive update waits for a replacement to inherit its driver before publishing', async () => {
  const transfer = deferred();
  const {ability,state} = loadAbility({existing,gates:{source:()=>transfer.promise}});
  await tick();
  state.configs.set('replacement',{...existing,formId:'replacement',entityId:''});
  ability.onAddForm({parameters:{identity:'replacement',name:'DriverWidget',original:'900'}});
  ability.onUpdateForm('replacement');
  await tick();
  assert.equal(state.published.some(v=>v.formId==='replacement'),false);
  transfer.resolve();
  await tick();
  const writes = state.published.filter(v=>v.formId==='replacement');
  assert.ok(writes.length);
  assert.ok(writes.every(v=>v.entityId==='norris'));
});

test('anonymous size previews replay only a unique aligned focus and never save it as a selection', async () => {
  const installed = formId => ({formId,formName:'DriverWidget',moduleName:'entry',abilityName:'F1FormAbility'});
  const running = [installed('900')];
  const rect = id => ({left:10,top:80,width:id==='900'?300:140,height:140});
  const {ability,state}=loadAbility({existing,gates:{running,rect}});
  await tick();
  const preview=(id,name)=>JSON.parse(ability.onAddForm({parameters:{identity:id,name,temporary:true}}).data);
  state.renders.set(JSON.stringify(['F1','driver',existing.entityId,2026,'dark']),
    JSON.stringify({...existing,title:'Norris',isDemo:false,focusResolved:true}));
  assert.equal(preview('square','DriverWidget').formId,'');
  await tick();
  assert.deepEqual(state.published.filter(v=>v.formId==='square').map(v=>v.entityId), ['norris']);
  running.push(installed('other'));
  assert.equal(preview('ambiguous','DriverWidget').formId,'');
  assert.equal(preview('team','TeamWidget').formId,'');
  ability.onUpdateForm('square');ability.onSizeChanged('square',2,{width:160,height:160});
  await tick();assert.equal(state.configs.has('square'),false);
  assert.equal(state.published.some(v=>['ambiguous','team'].includes(v.formId)),false);
  assert.deepEqual(state.published.filter(v=>v.formId==='square').map(v=>v.entityId), ['norris']);
  ability.onCastToNormalForm('square');await tick();assert.equal(state.configs.get('square').entityId,'');
});
