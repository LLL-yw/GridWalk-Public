// Execute the page's real async lifecycle methods with SDK boundaries replaced.
// This verifies teardown sequencing, not ArkUI rendering or native subscriptions.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){
 const expression=new RegExp(`^  (?:private )?(?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m');
 const start=source.search(expression);assert.ok(start>=0,'method '+name);
 const open=source.indexOf('{',start);let depth=1;let end=open+1;
 for(;depth&&end<source.length;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;}
 assert.equal(depth,0);return source.slice(start,end);
}
function deferred(){let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b});return{promise,resolve,reject};}
function setup({stage,remote=false,migration=false,selection=remote?'remote:2025':'remote:2026',juniorSeason=2026,cached,recovery='',debug=true,gripSettings={}}={}){
 const entered=deferred();const blocked=deferred();const calls={mode:[],cache:0,display:0,cards:0,publish:0,visible:0,routes:0,configure:0,refresh:0,stop:0};
 async function boundary(name,value){if(name===stage){entered.resolve();await blocked.promise;}return value;}
 const store={async readDisplayPreferences(){calls.display++;return boundary('display',migration?undefined:{nameStyle:'zh',timeZone:''});},
  async saveDisplayPreferences(){},async listWidgetConfigs(){calls.cards++;return boundary('cards',[{formId:'900'}]);}};
 const repository={registerRemoteSource(){},setMode(mode,season){calls.mode.push([mode,season]);},
  async waitForIdle(){await boundary('idle');},
  async initialize(){await boundary('database');},getCachedSnapshot(){return cached??{season:2026,isDemo:true,fetchedAt:'2026-11-05T00:00:00Z'};},
  async getSnapshot(){calls.cache++;return boundary('snapshot',{season:2025,isDemo:false,fetchedAt:'2026-11-05T00:00:00Z'});}};
 const context=vm.createContext({F1ResultsRepository:{},ResultUpdates:{},SeasonDrivers:{},PrivacyAccess:{networkAllowed(){return true;},links(){return{statementUrl:'',agreementUrl:'',available:false,hint:''};},subscribe(){return Promise.resolve(undefined);},unsubscribe(){}},DEBUG:debug,console,clearInterval,hdsMaterial:{getSystemMaterialTypes:()=>[],MaterialType:{IMMERSIVE:1}},
  FusionCard:{async followed(){return ['F1'];}},
  registerAppFonts(){},F1Repository:{getInstance:()=>repository},F1Store:{getInstance:()=>store},JolpicaDataSource:class{},
  createDemoSnapshot:()=>({season:2026,isDemo:true,source:'explicit demo fixture'}),
  WidgetUpdater:{async restoreDesktop(){},async updateDisplay(){calls.publish++;return{updated:1,attempted:1};}},
  AppearanceSettings:{migrate:()=> 'system'},CalendarReminder:{savedKeys:()=>[],normalizeLead:value=>value},
  DisplaySettings:{normalize:value=>value,validTimeZone:()=>true}});
 for(const file of ['domain/SeasonWindow.ets','data/JuniorStandingsSeed.ets','domain/SeasonCatalog.ets','data/ReleaseSeason.ets']){
  const source=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 const freshness=fs.readFileSync('entry/src/main/ets/domain/SnapshotFreshness.ets','utf8');
 vm.runInContext(stripTypeScriptTypes(freshness,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 const body=['currentInitialization','initialize','aboutToAppear','aboutToDisappear','onForegroundChanged','retryInitialize','chooseSource','updateSnapshot','onAppVisibility','inUpcomingCalendar','calendarYear','loadPrivacyLinks','watchPrivacyConsent','cloneIndex'].map(method).join('\n');
 vm.runInContext(stripTypeScriptTypes(`class Page {${body}}`,{mode:'strip'}),context);
 const C=vm.runInContext('Page',context);const page=new C();
 Object.assign(page,{pageAlive:true,initializationRevision:1,ready:false,loading:true,appForeground:true,
  busy:false,lastSyncAttempt:0,clockId:-1,feedback:'',cards:[],rosterTimers:new Map(),gripSurfaceActive:true,
  settings:{status:recovery,async open(){await boundary('preferences');return{async get(key,fallback){const value=key==='dataSelection'?selection:key==='juniorSeason'?juniorSeason:gripSettings[key]??fallback;return boundary('preference-'+key,value);}};}},
  context:()=>({}),startClock(){},gripTouches:new Set(),applyTheme(){},reloadJuniorWidgets(){},grip:{stop(){calls.stop++;}},network:{stop(){}},sharePanel:{dispose(){}},tabsController:{bindScroller(){},unbindScroller(){}},
  onAppVisibility(){calls.visible++;},onLaunchChanged(){calls.routes++;},
  allHomeArchives(){return Promise.resolve([]);},onCalendarRecordsChanged(){},loadFollowedSeries(){},onConfigurationChanged(){calls.configure++;},async refreshData(){calls.refresh++;}});
 return{page,calls,entered,blocked};
}

test('an upgrade preserves an old grip opt-out and a disabled switch retains the selected side',async()=>{
 for(const [gripSettings,enabled,mode] of [[{},true,'auto'],[{gripMode:'off'},false,'auto'],
  [{gripMode:'right',smartGripEnabled:false},false,'right'],[{gripMode:'off',smartGripEnabled:true},true,'auto']]){
  const {page}=setup({gripSettings});await page.initialize(1);
  assert.equal(page.smartGripEnabled,enabled);assert.equal(page.gripMode,mode);
 }
});

test('foreground network hints subscribe once through the controller, stop in background and reject late state changes',()=>{
 const l=setup(),p=l.page;delete p.onAppVisibility;let listener;let starts=0,stops=0;
 Object.assign(p,{ready:true,networkState:'unknown',networkRestored:false,gripTouches:new Set(),startClock(){},configureGrip(){},
  network:{start(callback){starts++;listener=callback;},stop(){stops++;}}});
 p.onAppVisibility();assert.equal(starts,1);listener('offline');assert.equal(p.networkState,'offline');
 listener('online');assert.equal(p.networkRestored,true);assert.equal(l.calls.refresh,0,'connectivity alone must not fetch season data');
 p.appForeground=false;p.onAppVisibility();assert.equal(stops,1);listener('offline');assert.equal(p.networkState,'online');
 p.pageAlive=false;p.appForeground=true;listener('offline');assert.equal(p.networkState,'online');
});

test('page teardown during preference or database initialization prevents subsequent startup work',async()=>{
 for(const stage of ['preferences','idle','database']){
  const layer=setup({stage});const operation=layer.page.initialize(1);
  await layer.entered.promise;layer.page.aboutToDisappear();layer.blocked.resolve();await operation;
  assert.equal(layer.page.ready,false);assert.equal(layer.calls.visible,0);assert.equal(layer.calls.routes,0);
  assert.equal(layer.calls.display,0);assert.equal(layer.calls.cards,0);assert.equal(layer.calls.publish,0);
  assert.equal(layer.calls.stop,1);
  if(stage==='preferences'||stage==='idle')assert.deepEqual(layer.calls.mode,[]);
 }
});

test('delayed individual preference reads never apply partial choices after page removal or replacement',async()=>{
 for(const stage of ['preference-appearanceMode','preference-calendarKeys','preference-driver','preference-dataSelection'])for(const replace of [false,true]){
  const l=setup({stage,remote:true}),p=l.page;
  Object.assign(p,{appearanceMode:'light',favoriteDriver:'replacement-driver',calendarKeys:['replacement-key'],reminderLeadMinutes:30});
  const pending=p.initialize(1);await l.entered.promise;
  if(replace)p.initializationRevision++;else p.aboutToDisappear();l.blocked.resolve(stage==='preference-dataSelection'?'remote:2025':'old value');await pending;
  assert.equal(p.appearanceMode,'light');assert.equal(p.favoriteDriver,'replacement-driver');assert.deepEqual(p.calendarKeys,['replacement-key']);assert.equal(p.reminderLeadMinutes,30);
  assert.deepEqual(l.calls.mode,[]);assert.equal(l.calls.visible,0);
 }
});

test('backup recovery remains separate from transient sync feedback and late initialization cannot show it after teardown',async()=>{
 const layer=setup({recovery:'设置已恢复，请核对日历提醒'});await layer.page.initialize(1);
 layer.page.feedback='卡片已更新';assert.match(layer.page.settingsRecoveryMessage,/核对日历/);
 const ended=setup({stage:'preferences',recovery:'恢复提示'});const pending=ended.page.initialize(1);
 await ended.entered.promise;ended.page.aboutToDisappear();ended.blocked.resolve();await pending;
 assert.notEqual(ended.page.settingsRecoveryMessage,'恢复提示');assert.equal(ended.calls.visible,0);
});

test('unsupported stored seasons are visible and preserved for a future version instead of silently accepted',async()=>{
 for(const selection of ['remote:1949','demo:2025','remote:2026extra','']){
  const layer=setup({selection});await layer.page.initialize(1);
  assert.equal(layer.page.ready,true);assert.match(layer.page.feedback,/2026 F1 赛季/);
  assert.deepEqual(layer.calls.mode,[['remote',2026]]);assert.equal(layer.calls.refresh,1);
 }
 const earlyF2=setup({juniorSeason:2017});await earlyF2.page.initialize(1);
 assert.equal(earlyF2.page.juniorSeason,2017);assert.doesNotMatch(earlyF2.page.feedback || '',/F2\/F3 年份/);
 const junior=setup({juniorSeason:2016});await junior.page.initialize(1);
 assert.match(junior.page.feedback,/F2\/F3 年份/);assert.notEqual(junior.page.juniorSeason,2027);
});

test('unsupported direct source selection leaves the repository, saved preference and current snapshot unchanged',async()=>{
 const layer=setup();const snapshot={season:2025};layer.page.snapshot=snapshot;
 await layer.page.chooseSource('remote',1949);
 assert.equal(layer.page.snapshot,snapshot);assert.equal(layer.page.busy,false);
 assert.deepEqual(layer.calls.mode,[]);assert.match(layer.page.feedback,/尚未收录/);
});

test('release startup ignores a saved demo and requests its first real sync',async()=>{
 const layer=setup({debug:false,selection:'demo:2026'});await layer.page.initialize(1);
 assert.deepEqual(layer.calls.mode,[['remote',2026]]);
 assert.equal(layer.page.ready,true);
 assert.equal(layer.page.snapshot.isDemo,false);
 assert.equal(layer.page.snapshot.races.length,0);
 assert.equal(layer.page.syncStatus,'赛季数据尚未同步');
 assert.equal(layer.calls.cache,0);assert.equal(layer.calls.refresh,1);
 await layer.page.chooseSource('demo',2026);
 assert.deepEqual(layer.calls.mode,[['remote',2026]]);
});

test('release startup shows the selected real season cache and requests an update',async()=>{
 const cached={season:2025,isDemo:false,fetchedAt:new Date().toISOString()};
 const layer=setup({debug:false,remote:true,cached});await layer.page.initialize(1);
 assert.equal(layer.page.snapshot,cached);
 assert.equal(layer.calls.cache,0);assert.equal(layer.calls.refresh,1);
});

test('mismatching cached seasons leave the selected year pending in a network-test build',async()=>{
 const cached={season:2026,isDemo:false,source:'older real snapshot'};
 const layer=setup({remote:true,cached});await layer.page.initialize(1);
 assert.equal(layer.page.ready,true);assert.equal(layer.page.snapshot.isDemo,false);
 assert.equal(layer.page.snapshot.season,2025);assert.equal(layer.page.snapshot.races.length,0);
 assert.deepEqual(layer.calls.mode,[['remote',2025]]);
 assert.equal(layer.calls.refresh,1);
});

test('a late selected-season failure cannot reset repository mode or navigate after the page disappears',async()=>{
 const layer=setup({stage:'database',remote:true});const operation=layer.page.initialize(1);
 await layer.entered.promise;layer.page.aboutToDisappear();layer.blocked.reject(Error('offline'));await assert.rejects(operation,/offline/);
 assert.deepEqual(layer.calls.mode,[['remote',2025]]);
 assert.equal(layer.page.ready,false);assert.equal(layer.calls.cards,0);assert.equal(layer.calls.routes,0);
 assert.equal(layer.calls.refresh,0);
});

test('late display or card reads do not publish migration results, restore routes or restart page activity',async()=>{
 for(const stage of ['display','cards']){
  const layer=setup({stage,migration:true});const operation=layer.page.initialize(1);
  await layer.entered.promise;layer.page.aboutToDisappear();layer.blocked.resolve();await operation;
  assert.equal(layer.page.ready,false);assert.equal(layer.calls.visible,0);assert.equal(layer.calls.routes,0);
  assert.equal(layer.calls.publish,0);assert.equal(layer.calls.refresh,0);
 }
});

test('foreground callbacks stay inactive after teardown or in background, while a healthy startup still completes',async()=>{
 const layer=setup();await layer.page.initialize(1);
 assert.equal(layer.page.ready,true);assert.equal(layer.calls.visible,1);assert.equal(layer.calls.routes,1);
 assert.equal(layer.calls.refresh,1);
 layer.calls.refresh=0;
 layer.page.appForeground=false;layer.page.onForegroundChanged();assert.equal(layer.calls.refresh,0);
 layer.page.appForeground=true;layer.page.aboutToDisappear();layer.page.onForegroundChanged();assert.equal(layer.calls.refresh,0);
 const active=setup({remote:true});await active.page.initialize(1);assert.equal(active.calls.refresh,1);
});

test('a superseded retry cannot clear the loading state of a newer initialization',async()=>{
 const layer=setup({stage:'database'});layer.page.loading=false;
 const retry=layer.page.retryInitialize();await layer.entered.promise;
 layer.page.initializationRevision++;layer.page.loading=true;
 layer.blocked.reject(Error('old operation failed'));await retry;
 assert.equal(layer.page.loading,true);assert.equal(layer.page.feedback,'');assert.equal(layer.page.ready,false);
});

test('reentering the same page resets old ready/operation/touch locks and exposes storage recovery after startup failure',async()=>{
 const l=setup({stage:'database'}),p=l.page;
 Object.assign(p,{pageAlive:false,ready:true,loading:false,busy:true,savingCard:true,sourceChangeIndex:2,overviewRefreshing:true,
  calendarBusy:true,savingDisplay:true,savingFavorite:true,savingReminder:true,showDetails:true,showComparison:true,showRaceResults:true,gripTouching:true,gripScrolling:true});p.gripTouches.add(3);
 p.aboutToAppear();await l.entered.promise;
 assert.equal(p.ready,false);assert.equal(p.loading,true);assert.equal(p.busy,false);assert.equal(p.savingCard,false);assert.equal(p.sourceChangeIndex,-1);
 for(const key of ['overviewRefreshing','calendarBusy','savingDisplay','savingFavorite','savingReminder','showDetails','showComparison','showRaceResults','gripTouching','gripScrolling'])assert.equal(p[key],false,key);
 assert.equal(p.gripTouches.size,0);l.blocked.reject(Error('database unavailable'));await new Promise(r=>setImmediate(r));
 assert.equal(p.loading,false);assert.equal(p.ready,false);assert.match(p.feedback,/本地数据读取未完成/);
});
