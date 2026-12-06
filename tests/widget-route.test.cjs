const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){
 const start=source.search(new RegExp(`^  (?:private )?(?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));
 assert.ok(start>=0);const open=source.indexOf('{',start);let depth=1,end=open+1;
 for(;depth;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;assert.ok(end<source.length);}
 return source.slice(start,end);
}
function page(config){
  const events=[];const storage=new Map();const context=vm.createContext({SeasonWindow:{currentSeason:()=>2026}, WidgetAppearance:{isSystemDark:()=>false},
   WidgetUpdater:{followsWeekend:c=>['race','sessions'].includes(c.kind),weekend:async(ctx,c)=>({config:c,view:{entityId:''}})},AppStorage:{get:key=>storage.get(key),setOrCreate:(key,value)=>storage.set(key,value)},
   RegionalWidget:{label:(series,y)=>series==='FE' || (series==='WEC' && y===2019) ? (y-1)+'-'+y : String(y)},
   F1Store:{getInstance:()=>({async readWidgetConfig(id){return typeof config==='function'?config(id):config;}})}});
  vm.runInContext(stripTypeScriptTypes('class Page {'+['regionalSeries','widgetConfig','publishWant','beginEditing','currentLaunch','onLaunchChanged','loadCardForEditing','openWidgetDetails'].map(method).join('\n')+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Page',context);const instance=new C();
  Object.assign(instance,{ready:true,pageAlive:true,launchRequestRevision:0,editingFormId:'',editingSeason:0,widgetKind:'sessions',widgetEntity:'norris',
    widgetTheme:'system',widgetDimension:2,widgetSeries:'F2',widgetJuniorSeason:2026,snapshot:{season:2025,isDemo:false,races:[{id:'visible-race'}]},
  favoriteDriver:'norris',favoriteTeam:'mclaren',calendarSeries:'F1',juniorSeason:2026,seasonTab:2,showDetails:true,
  context:()=>({}),displayPreferences:()=>({}),chooseDefaultWidgetYear(){},loadEditingSnapshot(){},widgetCompetitor:async()=>undefined,widgetRaceExists:async()=>false,widgetsScroller:{scrollEdge(){}},seasonScroller:{scrollEdge(){}},
  tabsController:{changeIndex(index){events.push(['tab',index]);}},openDetails(kind,id){events.push(['detail',kind,id]);}});
  context.Edge={Top:0};return{instance,events,storage};
}

test('native creation and editing retain the widget series/year independently of the active F1 season',()=>{
 const {instance:p}=page();const config=p.widgetConfig('9223372036854775807');
 assert.equal(config.series,'F2');assert.equal(config.season,2026);assert.equal(config.entityId,'');
 const want=p.publishWant();assert.equal(want.parameters.series,'F2');assert.equal(want.parameters.season,2026);
 assert.equal(want.parameters['ohos.extra.param.key.form_name'],'SessionsWidget');
 assert.equal(want.parameters['ohos.extra.param.key.form_dimension'],2);
 p.beginEditing({formId:'old-f3',series:'F3',season:2025,kind:'sessions',entityId:'',theme:'light'});
 const edited=p.widgetConfig('old-f3');assert.equal(edited.series,'F3');assert.equal(edited.season,2026);
 assert.equal(edited.theme,'light');assert.equal(p.snapshot.season,2025);assert.equal(p.calendarSeries,'F1');
 assert.equal(p.favoriteDriver,'norris');assert.equal(p.favoriteTeam,'mclaren');
});

test('junior card routing opens its own calendar and historical F1 cards open their own season',async()=>{
 const junior={formId:'f3',series:'F3',season:2026,kind:'sessions',entityId:'',theme:'dark'};
 const {instance:p,events}=page(junior);await p.openWidgetDetails('race','f3-2026-madrid','f3');
 assert.equal(p.calendarSeries,'F3');assert.equal(p.juniorSeason,2026);assert.equal(p.seasonTab,0);
 assert.equal(p.showDetails,false);assert.deepEqual(events,[['tab',1]]);assert.equal(p.snapshot.season,2025);
 const old=page({...junior,series:undefined,season:2026});await old.instance.openWidgetDetails('race','some-race','f3');
 assert.equal(old.instance.f1CalendarYear,2026);assert.equal(old.instance.calendarSeries,'F1');assert.equal(old.instance.snapshot.season,2025);assert.deepEqual(old.events,[['tab',1]]);
 const gone=page(junior);gone.instance.pageAlive=false;await gone.instance.openWidgetDetails('race','f3-2026-madrid','f3');
 assert.deepEqual(gone.events,[]);
});

test('junior driver and team cards keep native template, entity and series and open their matching standings tab',async()=>{
 for(const [kind,tab,name] of [['driver',1,'DriverWidget'],['team',2,'TeamWidget']]){
  const config={formId:'score-'+kind,series:'F2',season:2025,kind,entityId:'f2-2025-'+kind,theme:'system'};
  const {instance:p,events}=page(config);p.beginEditing(config);
  assert.equal(p.widgetConfig(config.formId).entityId,config.entityId);assert.equal(p.widgetConfig(config.formId).series,'F2');
  const want=p.publishWant();assert.equal(want.parameters['ohos.extra.param.key.form_name'],name);
  assert.equal(want.parameters.series,'F2');assert.equal(want.parameters.entityId,config.entityId);
  await p.openWidgetDetails(kind,'untrusted-route-entity',config.formId);
  assert.equal(p.calendarSeries,'F2');assert.equal(p.juniorSeason,2025);assert.equal(p.seasonTab,tab);
  assert.deepEqual(events,[['tab',1]]);assert.equal(p.favoriteDriver,'norris');assert.equal(p.snapshot.season,2025);
 }
});

const tick=()=>new Promise(resolve=>setImmediate(resolve));

test('a system edit request opens the card editor above a previously viewed round',async()=>{
 const config={formId:'native-form',series:'F2',season:2026,kind:'race',entityId:'',theme:'system'};
 const {instance:p,events}=page(config);
 p.showDetails=true;p.showComparison=true;p.showRaceResults=true;
 await p.loadCardForEditing(config.formId);
 assert.equal(p.editingFormId,config.formId);
 assert.deepEqual([p.showDetails,p.showComparison,p.showRaceResults],[false,false,false]);
 assert.deepEqual(events,[['tab',2]]);
});
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
function launch(layer,id,kind='sessions',entity=''){
 layer.storage.set('launchKind',kind);layer.storage.set('launchEntityId',entity);layer.storage.set('launchFormId',id);
 layer.instance.onLaunchChanged();
}

test('newer desktop taps win over late route completions and consumed wants do not reopen on another page',async()=>{
 const first=deferred(),second=deferred();const l=page(id=>id==='first'?first.promise:second.promise);
 launch(l,'first');launch(l,'second','team','f3-team');assert.equal(l.storage.get('launchFormId'),'');
 second.resolve({series:'F3',season:2026,kind:'team',entityId:'f3-team'});await tick();assert.equal(l.instance.calendarSeries,'F3');
 first.resolve({series:'F2',season:2025,kind:'sessions'});await tick();assert.equal(l.instance.calendarSeries,'F3');
 assert.deepEqual(l.events,[['tab',1]]);
 const recreated=page();for(const [key,value] of l.storage)recreated.storage.set(key,value);
 recreated.instance.onLaunchChanged();await tick();assert.deepEqual(recreated.events,[]);
});

test('late editor results or errors cannot replace a newer launch or its feedback',async()=>{
 for(const failure of [false,true]){
  const gate=deferred();const l=page(id=>id==='old'?gate.promise:{series:'F3',season:2026,kind:'driver',entityId:'f3-driver'});
  launch(l,'old','');launch(l,'new','driver','f3-driver');await tick();l.instance.feedback='new route';
  if(failure)gate.reject(Error('old failed'));else gate.resolve({formId:'old',kind:'driver',entityId:'old-driver',season:2025,theme:'dark'});
  await tick();assert.equal(l.instance.calendarSeries,'F3');assert.notEqual(l.instance.editingFormId,'old');
  assert.equal(l.instance.feedback,'new route');assert.equal(l.instance.widgetEntity,'norris');
 }
});

test('cold startup rechecking an already consumed tap preserves its pending route', async () => {
  const gate = deferred();
  const layer = page(() => gate.promise);
  launch(layer, 'race-form', 'sessions');
  layer.instance.onLaunchChanged();
  gate.resolve({ formId: 'race-form', kind: 'sessions', series: 'F2', season: 2025 });
  await tick();
  assert.equal(layer.instance.calendarSeries, 'F2');
  assert.deepEqual(layer.events, [['tab', 1]]);
});

test('a fusion tap before the first binding opens the card gallery', async () => {
  const layer = page();
  launch(layer, '', 'fusion');
  await tick();
  assert.equal(layer.instance.browsingTemplates, true);
  assert.equal(layer.instance.showDetails, false);
  assert.deepEqual(layer.events, [['tab', 2]]);
});

test('persisted F1 score identity wins over a stale tap while automatic race cards retain valid visible targets',async()=>{
 const score=page({series:'F1',season:2025,kind:'driver',entityId:'piastri'});
 await score.instance.openWidgetDetails('team','old-team','score');assert.deepEqual(score.events,[['detail','driver','piastri']]);
 const race=page({series:'F1',season:2025,kind:'sessions',entityId:''});
 await race.instance.openWidgetDetails('sessions','visible-race','race');assert.deepEqual(race.events,[['detail','race','visible-race']]);
 const missing=page({series:'F1',season:2025,kind:'sessions',entityId:''});
 await missing.instance.openWidgetDetails('driver','unrelated-driver','race');assert.deepEqual(missing.events,[['tab',1]]);
});

test('tapping a regional score card opens its series, cross-year season, table and standings tab', async () => {
  const cfg = {formId:'wec', series:'WEC', season:2019, kind:'team', entityId:JSON.stringify(['manufacturers','GT','PORSCHE']), theme:'dark'};
  const {instance:p}=page(cfg);
  await p.openWidgetDetails('team','old','wec');
  assert.equal(p.openedWidgetSeason,'2018-2019');
  assert.equal(p.openedWidgetStanding,JSON.stringify(['manufacturers','GT']));
  assert.equal(p.calendarSeries,'WEC');
  assert.equal(p.activeTab,1);
  assert.equal(p.seasonTab,2);
});

test('FE cards open separate team and manufacturer tabs', async () => {
  for (const [table, index] of [['teams', 2], ['manufacturers', 3]]) {
    const cfg = {formId:'fe', series:'FE', season:2026, kind:'team', entityId:JSON.stringify([table,'','PORSCHE']), theme:'dark'};
    const {instance:p}=page(cfg);
    await p.openWidgetDetails('team','old','fe');
    assert.equal(p.seasonTab,index);
    assert.equal(p.openedWidgetStanding,JSON.stringify([table,'']));
  }
});


test('a specific desktop weekend or score opens over the current page without moving its scroller', async () => {
  const row = {id:'stored',name:'Driver',kind:'drivers'};
  for (const series of ['F2','F3','FE','WEC','IndyCar']) {
    for (const kind of ['driver','race']) {
      const config = {series,season:2025,kind,entityId:kind==='driver'?'stored':''};
      const {instance:p,events}=page(config);
      Object.assign(p,{activeTab:2,seasonRound:'previous',widgetCompetitor:async()=>kind==='driver'?row:undefined,
        widgetRaceExists:async(_config,id)=>id==='visible',
        openStandingProfile:(s,year,person)=>events.push([s,year,person.name])});
      await p.openWidgetDetails(kind,'visible','desktop');
      assert.equal(p.activeTab,2);assert.equal(p.seasonRound,'previous');
      assert.deepEqual(events,kind==='driver'?[[series,2025,'Driver']]:[['detail','seriesWeekend','visible']]);
    }
  }
});

test('a removed form does not route a stale regional ID into F1 details',async()=>{
  const {instance:p,events}=page(undefined);
  await p.openWidgetDetails('driver','old-regional-driver','removed-form');
  assert.deepEqual(events,[]);assert.match(p.feedback,/暂未找到这张卡片的配置/);
});

test('unconfigured desktop driver card opens its own editor, preserving the saved choice during a resize',async()=>{
 const config={formId:'my-card',series:'F3',season:2026,kind:'driver',entityId:'saved-f3-driver',theme:'dark'};
 const l=page(config);
 await l.instance.openWidgetDetails('driver','','my-card');
 assert.deepEqual(l.events,[['tab',2]]);
 assert.equal(l.instance.widgetEntity,'saved-f3-driver');
 assert.equal(l.instance.editingFormId,'my-card');
});
