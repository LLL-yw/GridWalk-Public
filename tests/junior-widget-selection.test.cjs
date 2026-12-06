// Execute actual page selection/reload methods; this is not native Select rendering.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');
const {stripTypeScriptTypes}=require('node:module');const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
const snapshots=require('../tools/junior-standings/standings-source.json').snapshots;
function method(name){const start=source.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=source.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;assert.ok(end<source.length);}
 return source.slice(start,end);}
function page(loader=async(ctx,series,year)=>snapshots.find(s=>s.series===series&&s.season===year)){
 const context=vm.createContext({teamCardColor:()=> '#aaa',savedStanding:(rows,id)=>rows.find(r=>r.id===id),SeasonWindow:{bundledJunior:(s,y)=>y===2025||y===2026},WidgetUpdater:{juniorSnapshot:loader}});
 for(const file of ['domain/SeasonWindow.ets','domain/JuniorStandings.ets','data/JuniorStandingsSeed.ets','forms/JuniorScorePresenter.ets']){
  const text=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(text,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 vm.runInContext(stripTypeScriptTypes('class Page {'+['widgetTeamChoices','regionalSeries','usesMeetingCard','widgetConfig','juniorSnapshotFor','juniorWidgetRows','widgetDrivers','onWidgetSelectionChanged','canPublishWidget','reloadJuniorWidgets','currentInitialization'].map(method).join('\n')+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Page',context);const p=new C();Object.assign(p,{context:()=>({}),pageAlive:true,initializationRevision:1,juniorWidgetRevision:0,
  juniorWidgetSnapshots:JSON.parse(JSON.stringify(snapshots)),juniorWidgetStatus:'',widgetSeries:'F2',widgetKind:'driver',widgetJuniorSeason:2026,
  widgetEntity:'norris',widgetTheme:'system',editingFormId:'',editingSeason:0,favoriteDriver:'norris',favoriteTeam:'mclaren',
  savedFavorite:()=>'',directoryRows:()=>p.widgetSeries==='F1'?p.snapshot.drivers:p.juniorWidgetRows(),snapshot:{season:2026,drivers:[{id:'norris'},{id:'manual-driver'}],teams:[{id:'mclaren'},{id:'manual-team'}]}});return p;
}
function deferred(){let resolve;const promise=new Promise(done=>resolve=done);return{promise,resolve};}

test('changing series repairs the selection while valid manual choices and F1 favorites remain independent',()=>{
 const p=page();p.onWidgetSelectionChanged();assert.equal(p.widgetEntity,p.juniorWidgetRows()[0].id);assert.equal(p.canPublishWidget(),true);
 const manual=p.juniorWidgetRows()[1].id;p.widgetEntity=manual;p.onWidgetSelectionChanged();assert.equal(p.widgetEntity,manual);
 p.widgetSeries='F3';p.onWidgetSelectionChanged();assert.equal(p.widgetEntity,p.juniorWidgetRows()[0].id);assert.notEqual(p.widgetEntity,manual);
 p.widgetSeries='F1';p.widgetEntity='manual-driver';p.onWidgetSelectionChanged();assert.equal(p.widgetEntity,'manual-driver');
 assert.equal(p.favoriteDriver,'norris');assert.equal(p.favoriteTeam,'mclaren');
 p.widgetSeries='F2';p.widgetJuniorSeason=2025;p.onWidgetSelectionChanged();assert.match(p.widgetEntity,/2025/);assert.equal(p.canPublishWidget(),true);
});
test('current score cards cannot publish absent cache or removed entities; immutable archives and time cards stay available',()=>{
 const p=page();p.juniorWidgetSnapshots=[];p.onWidgetSelectionChanged();assert.equal(p.canPublishWidget(),false);assert.equal(p.widgetEntity,'');
 p.widgetKind='sessions';assert.equal(p.canPublishWidget(),true);
 p.widgetKind='team';p.widgetJuniorSeason=2025;p.onWidgetSelectionChanged();assert.equal(p.canPublishWidget(),true);
 p.editingFormId='existing';p.widgetEntity='removed';p.onWidgetSelectionChanged();assert.equal(p.widgetEntity,'removed');assert.equal(p.canPublishWidget(),false);
});
test('out-of-order or post-teardown widget cache reloads cannot overwrite a newer selection or state',async()=>{
 const held=deferred();let first=true;const p=page(async(ctx,series)=>{
  if(first){first=false;return held.promise;}return snapshots.find(s=>s.series===series);
 });
 const old=p.reloadJuniorWidgets();await p.reloadJuniorWidgets();const fresh=p.juniorWidgetSnapshots;
 held.resolve({...snapshots[0],round:1});await old;assert.equal(p.juniorWidgetSnapshots,fresh);assert.equal(p.juniorWidgetSnapshots[0].round,12);
 const ending=deferred();const gone=page(()=>ending.promise);const original=gone.juniorWidgetSnapshots;
 const loading=gone.reloadJuniorWidgets();gone.pageAlive=false;ending.resolve(snapshots[0]);await loading;assert.equal(gone.juniorWidgetSnapshots,original);
});
