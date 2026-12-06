// Real presenter/updater/store SQL with SDK boundaries replaced; no card-renderer claim.
const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const {createLayer}=require('./helpers/junior-rdb.cjs');
const source=require('../tools/junior-standings/standings-source.json');
function provider(t,{configs=[],failIds=[]}={}){
 const l=createLayer();t.after(()=>l.close());const {context}=l;
 const state={saved:[],published:[],f1Reads:0,configurations:configs};
 context.F1Store={getInstance:()=>({async initialize(){},async readDisplayPreferences(){return{nameStyle:'zh',timeZone:'Asia/Shanghai'};},
  async listWidgetConfigs(){return state.configurations;},async readWidgetConfig(id){return state.configurations.find(c=>c.formId===id);},
  async saveWidgetConfig(config){state.saved.push({...config});state.configurations=state.configurations.filter(c=>c.formId!==config.formId).concat({...config});},async readSnapshot(){state.f1Reads++;throw Error('F1 must remain independent');}})};
 context.loadSeriesMeeting=async (_context,series,label,current,render,network)=>{
  assert.equal(network,false);
  const file='entry/src/main/resources/rawfile/offline/series-'+series.toLowerCase()+'-'+label+'.json';
  if(current() && fs.existsSync(file))render(JSON.parse(fs.readFileSync(file)));
 };
 context.WidgetAppearance={isSystemDark:()=>true,systemTextScale:()=>2};
 context.formBindingData={createFormBindingData:payload=>({data:JSON.stringify(payload)})};
 context.formProvider={async updateForm(id,binding){if(failIds.includes(id))throw Error('form unavailable');state.published.push({id,payload:JSON.parse(binding.data)});}};
 for(const file of ['domain/DisplayPreferences.ets','data/HistoricalPortraits.ets','data/RosterArtwork.ets','data/TeamMarkIndex.ets',
   'data/TeamArtwork.ets','forms/WidgetPresenter.ets','forms/JuniorScorePresenter.ets','data/SeriesTeamCar.ets','forms/SeriesTeamPoster.ets','forms/TeamRaceTotals.ets','forms/WidgetUpdater.ets']){
  const text=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(text,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 return{...l,dbState:l.state,state,...vm.runInContext('({WidgetUpdater,JuniorScorePresenter})',context)};
}
function config(snapshot,kind='driver',id='card'){
 return{formId:id,series:snapshot.series,season:snapshot.season,kind,entityId:(kind==='driver'?snapshot.drivers:snapshot.teams)[0].id,theme:'system'};
}
function current(series='F2'){return JSON.parse(JSON.stringify(source.snapshots.find(s=>s.series===series)));}

test('score presenter retains exact series/year/provenance, decimal points and honest missing-data states',t=>{
 const l=provider(t);const snapshot=current();snapshot.drivers[0].points=207.5;delete snapshot.drivers[0].roundPoints;const c=config(snapshot);
 const view=l.JuniorScorePresenter.present(snapshot,c,true);
 assert.equal(view.metric,'207.5');assert.equal(view.artworkKey,'rosters/f2_rafaelcamara.webp');assert.equal(view.isDemo,false);assert.equal(view.dark,true);
 assert.ok(l.JuniorScorePresenter.present(snapshot,config(snapshot,'team'),true).artworkKey);
 assert.match(view.heading,/F2/);assert.match(view.secondary,/2026.*P1.*R12/);assert.doesNotMatch(view.secondary,/胜/);
 for(const wrong of [undefined,{...snapshot,series:'F3'},{...snapshot,season:2025}]){
  assert.equal(l.JuniorScorePresenter.present(wrong,c).metric,'—');
 }
 assert.equal(l.JuniorScorePresenter.present(snapshot,{...c,entityId:'norris'}).metric,'—');
});

test('junior score cards format fractional gaps without rounding quarter points or showing floating point tails',t=>{
 const l=provider(t);
 for(const [top,points,expected] of [[207.25,207,'0.25'],[207.3,207.1,'0.2']]){
  const snapshot=current();snapshot.drivers[0].points=top;snapshot.drivers[1].points=points;
  delete snapshot.drivers[0].roundPoints;delete snapshot.drivers[1].roundPoints;
  const c=config(snapshot);c.entityId=snapshot.drivers[1].id;const view=l.JuniorScorePresenter.present(snapshot,c,true);
  assert.equal(view.detailLine2,`距榜首 ${expected} 分`);assert.equal(view.metric,points.toString());
 }
});
test('offline first installation can publish verified junior standings without an F1 cache',async t=>{
 const l=provider(t);const c=config(current());
 await l.WidgetUpdater.saveAndUpdate({},c);
 assert.equal(l.state.saved.length,1);assert.equal(l.state.published.length,1);assert.equal(l.state.f1Reads,0);
});

test('cold form restoration imports legacy cache without App or HTTP and preserves original fetch time',async t=>{
 const snapshot=current();const c=config(snapshot);const l=provider(t,{configs:[c]});
 l.legacy.set('F2_2026',JSON.stringify(snapshot));await l.WidgetUpdater.restoreOne({},c.formId);
 const view=l.state.published[0].payload;
 assert.equal(view.metric,'207');assert.equal(view.entityId,c.entityId);assert.equal(view.fontScale,2);
 assert.match(view.footer,new RegExp(snapshot.fetchedAt));assert.equal(l.state.f1Reads,0);
 assert.equal((await l.store.read('F2',2026)).fetchedAt,snapshot.fetchedAt);
 l.legacy.clear();await l.WidgetUpdater.updateOne({},c.formId);assert.equal(l.state.published.length,2);
});
test('FIA final archive score cards are fully offline and do not open current-season storage',async t=>{
 const l=provider(t);const snapshot=l.JuniorStandingsSeed.get('F2',2025);const c=config(snapshot,'team');c.theme='light';
 await l.WidgetUpdater.saveAndUpdate({},c);
 const view=l.state.published[0].payload;assert.equal(view.metric,'316');assert.match(view.secondary,/2025.*年终/);
 assert.equal(view.dark,false);assert.equal(view.badge,'终榜');assert.equal(l.dbState.opens,0);assert.equal(l.state.f1Reads,0);
});
test('a refreshed series updates only matching score cards and isolates failed native publications',async t=>{
 const f2=current();const f3=current('F3');const c1=config(f2,'driver','driver');const c2=config(f2,'team','team');
 const configs=[c1,c2,config(f3,'driver','f3'),{...c1,formId:'archive',season:2025},{...c1,formId:'time',kind:'sessions',entityId:''}];
 const l=provider(t,{configs,failIds:['driver']});await l.store.initialize({});await l.store.save(f2);
 const result=await l.WidgetUpdater.updateJunior({},'F2',2026);
 assert.equal(result.attempted,2);assert.equal(result.updated,1);assert.equal(result.failed,1);
 assert.deepEqual(Array.from(result.failedFormIds),['driver']);assert.deepEqual(l.state.published.map(p=>p.id),['team']);
 assert.equal(l.state.f1Reads,0);assert.equal(l.state.configurations.length,5);
});
test('missing entities and database failures preserve prior published content without saving invalid new choices',async t=>{
 const snapshot=current();const c={...config(snapshot),entityId:'removed-driver'};const l=provider(t,{configs:[c]});
 await l.store.initialize({});await l.store.save(snapshot);
 await assert.rejects(l.WidgetUpdater.saveAndUpdate({},c),/选择榜单对象/);assert.equal(l.state.saved.length,0);
 await assert.rejects(l.WidgetUpdater.updateOne({},c.formId),/关注对象/);assert.equal(l.state.published.length,0);
 const valid=config(snapshot);l.state.configurations=[valid];l.dbState.readError=Error('database unavailable');
 await assert.rejects(l.WidgetUpdater.updateOne({},valid.formId),/database unavailable/);assert.equal(l.state.published.length,0);
});

test('all batch entry points pin one shared junior snapshot while another refresh commits between publications',async t=>{
 for(const method of ['updateJunior','updateAll','updateDisplay']){
  const initial=current();const driver=config(initial,'driver',method+'-driver'),team=config(initial,'team',method+'-team');
  const l=provider(t,{configs:[driver,team]});await l.store.initialize({});await l.store.save(initial);
  const later=current();later.round++;for(const row of later.drivers.concat(later.teams))delete row.roundPoints;
  l.context.formProvider.updateForm=async(id,binding)=>{
   l.state.published.push({id,payload:JSON.parse(binding.data)});if(l.state.published.length===1)await l.store.save(later);
  };
  const result=method==='updateJunior'?await l.WidgetUpdater.updateJunior({},'F2',2026):await l.WidgetUpdater[method]({});
  assert.equal(result.updated,2);assert.equal(l.state.published.every(item=>item.payload.secondary.includes('R12')),true,method);
  assert.equal((await l.store.read('F2',2026)).round,13);assert.equal(l.state.f1Reads,0);
 }
});
test('host registration retries preserve the snapshot validated before saving a score card',async t=>{
 const initial=current();const c=config(initial);const l=provider(t);await l.store.initialize({});await l.store.save(initial);
 const later=current();later.round++;for(const row of later.drivers.concat(later.teams))delete row.roundPoints;
 l.context.setTimeout=callback=>{queueMicrotask(callback);return 0;};
 l.context.formProvider.updateForm=async(id,binding)=>{
  l.state.published.push({id,payload:JSON.parse(binding.data)});
  if(l.state.published.length===1){await l.store.save(later);throw Object.assign(Error('host not ready'),{code:16501001});}
 };
 await l.WidgetUpdater.saveAndUpdate({},c);assert.equal(l.state.published.length,2);assert.equal(l.state.saved.length,1);
 assert.equal(l.state.published.every(item=>item.payload.secondary.includes('R12')),true);
});
test('an F1 snapshot read failure cannot block an independently cached junior score card in the same batch',async t=>{
 const initial=current();const c=config(initial);const l=provider(t,{configs:[{...c,formId:'f1',series:'F1',entityId:'norris'},c]});
 await l.store.initialize({});await l.store.save(initial);const result=await l.WidgetUpdater.updateAll({});
 assert.equal(result.attempted,2);assert.equal(result.updated,1);assert.equal(result.failed,1);
 assert.deepEqual(Array.from(result.failedFormIds),['f1']);assert.equal(l.state.published[0].id,c.formId);assert.equal(l.state.f1Reads,1);
});
