// Production parent cache/card pipeline with deferred native publication boundaries.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const text=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){const start=text.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=text.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(text[end]==='{')depth++;else if(text[end]==='}')depth--;}return text.slice(start,end);}
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
const flush=()=>new Promise(resolve=>setImmediate(resolve));
function setup(stage){const entered=deferred(),held=deferred(),calls={cache:[],publish:[],selection:0,contexts:0};const captured={page:1};
 const ctx=vm.createContext({WidgetUpdater:{async juniorSnapshot(context,series,season){calls.cache.push([context,series,season]);if(stage==='cache'&&series==='F2'){entered.resolve();return held.promise;}return{series,season};},
  async updateJunior(context,series,season){calls.publish.push([context,series,season]);if(stage==='publish'){entered.resolve();return held.promise;}return{attempted:2,updated:1,failed:1};}}});
 vm.runInContext(stripTypeScriptTypes('class Page {'+['reloadJuniorWidgets','requestJuniorUpdate','onJuniorStandingsUpdated','currentInitialization'].map(method).join('\n')+'}',{mode:'strip'}),ctx);
 const C=vm.runInContext('Page',ctx),p=new C();Object.assign(p,{ready:true,pageAlive:true,initializationRevision:1,juniorWidgetRevision:0,juniorWidgetSnapshots:[],favoriteRosters:[],juniorWidgetStatus:'old',feedback:'old',
  context(){calls.contexts++;assert.equal(p.pageAlive,true);return captured;},loadFavoriteRoster(){},onWidgetSelectionChanged(){calls.selection++;}});return{p,calls,captured,entered,held};
}

test('a replaced page drops old junior cache loads before selection or native card publication',async()=>{
 const l=setup('cache'),pending=l.p.onJuniorStandingsUpdated('F2',2026);await l.entered.promise;l.p.initializationRevision++;
 l.p.juniorWidgetSnapshots=[{series:'replacement'}];l.held.resolve({series:'F2',season:2026});await pending;
 assert.equal(l.p.juniorWidgetSnapshots[0].series,'replacement');assert.equal(l.calls.selection,0);assert.equal(l.calls.publish.length,0);assert.equal(l.calls.cache.length,1);
});

test('late card reports and failures cannot write replacement status while the already-started call uses captured context',async()=>{
 for(const fail of [false,true]){
  const l=setup('publish');l.p.requestJuniorUpdate('F3',2026);await l.entered.promise;l.p.initializationRevision++;
  l.p.feedback='replacement';l.p.juniorWidgetStatus='replacement';
  fail?l.held.reject(Error('late publication error')):l.held.resolve({attempted:2,updated:1,failed:1});await flush();
  assert.equal(l.p.feedback,'replacement');assert.equal(l.p.juniorWidgetStatus,'replacement');assert.deepEqual(l.calls.publish,[[l.captured,'F3',2026]]);
 }
});

test('healthy partial publication reports only updated cards and recoverable failure stays distinct from saved points',async()=>{
 const l=setup();await l.p.onJuniorStandingsUpdated('F2',2026);assert.match(l.p.juniorWidgetStatus,/已更新 1\/2.*保留原内容/);assert.equal(l.calls.selection,1);
 const f=setup('publish');f.p.requestJuniorUpdate('F2',2026);await f.entered.promise;f.held.reject(Error('host unavailable'));await flush();assert.match(f.p.feedback,/积分已保存，卡片同步未完成/);
 f.p.pageAlive=false;f.p.requestJuniorUpdate('F2',2026);assert.equal(f.calls.publish.length,1);
});

test('opening a junior score editor refreshes once per series and only for its current season',async()=>{
  const requests=[];
  class Repository {
    async initialize() {}
    async refresh(series,year) { requests.push([series,year]); }
  }
  const ctx=vm.createContext({JuniorStandingsRepository:Repository,PrivacyAccess:{networkAllowed:()=>true},
    SeasonWindow:{currentSeason:()=>2026},JuniorStandings:{isArchive:()=>false},JuniorStandingsSeed:{get:()=>undefined}});
  vm.runInContext(stripTypeScriptTypes('class Page {'+method('refreshJuniorWidget')+'}',{mode:'strip'}),ctx);
  const C=vm.runInContext('Page',ctx),page=new C();
  Object.assign(page,{ready:true,widgetKind:'driver',widgetSeries:'F2',widgetJuniorSeason:2026,juniorWidgetRequests:new Map(),
    context:()=>({}),currentInitialization:()=>true,onJuniorStandingsUpdated:async()=>{}});
  await Promise.all([page.refreshJuniorWidget(),page.refreshJuniorWidget()]);
  page.widgetSeries='F3';await page.refreshJuniorWidget();
  page.editingFormId='saved';page.editingSeason=2024;await page.refreshJuniorWidget();
  assert.deepEqual(requests,[['F2',2026],['F3',2026]]);
});
