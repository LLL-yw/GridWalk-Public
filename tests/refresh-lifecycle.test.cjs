// Execute the real page methods around deferred SDK boundaries, not native rendering.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){const start=source.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);const open=source.indexOf('{',start);let end=open+1,depth=1;
 for(;depth;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;assert.ok(end<source.length);}return source.slice(start,end);}
function deferred(){let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};}
function setup(stage){const entered=deferred(),held=deferred();const calls={refresh:0,select:0,save:0,publish:[],cards:0,displaySave:0,displayPublish:0};
 async function boundary(name,value){if(stage===name){entered.resolve();return held.promise;}return value;}
 const next={season:2025,isDemo:false};const context=vm.createContext({hilog:{warn(){}},PrivacyAccess:{networkAllowed(){return true;},links(){return{statementUrl:'',agreementUrl:'',available:false,hint:''};},subscribe(){return Promise.resolve(undefined);},unsubscribe(){}},DEBUG:true,console:{warn(){}},
  DataRateLimitError:class extends Error{},F1Repository:{getInstance:()=>({async refresh(){calls.refresh++;return boundary('refresh',next);},async selectSource(...args){calls.select++;calls.selection=args;return boundary('select',next);}})},
  DisplaySettings:{normalize:value=>value,timeZones:()=>[{id:'',label:'设备时间'},{id:'UTC',label:'UTC'},{id:'America/Sao_Paulo',label:'圣保罗时间'}]},DisplayTime:{canFormat(){return !calls.zoneUnavailable;}},
  WidgetUpdater:{async updateAll(ctx,year,demo){calls.publish.push([year,demo]);return boundary('publish',{attempted:1,updated:1,failed:0,mismatchedSeason:0});},
   async updateDisplay(context){calls.displayPublish++;calls.displayContext=context;return boundary('display-publish',{attempted:1,updated:1,failed:0});}},
  F1Store:{getInstance:()=>({async listWidgetConfigs(){calls.cards++;return boundary('cards',[{formId:'new'}]);},
   async saveDisplayPreferences(choice){calls.displaySave++;return boundary('display-save',undefined);}})}});
 for (const file of ['domain/SeasonWindow.ets','data/JuniorStandingsSeed.ets','domain/SeasonCatalog.ets']) {
  const catalog=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(catalog,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 vm.runInContext(stripTypeScriptTypes('class Page {'+['refreshData','chooseSource','updateSnapshot','syncWidgets','changeDisplay','currentInitialization','sourcePickerIndex','sourcePickerLabel','timeZonePickerIndex','timeZonePickerLabel'].map(method).join('\n')+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Page',context);const p=new C();const old={season:2026,isDemo:false};
 Object.assign(p,{pageAlive:true,ready:true,initializationRevision:1,savingDisplay:false,timeZoneChangeIndex:-1,timeZonePickerRevision:0,nameStyle:'zh',timeZone:'UTC',displayStatus:'previous',
  busy:false,sourceChangeIndex:-1,snapshot:old,cards:[{formId:'old'}],feedback:'unchanged',syncStatus:'old-status',requestedCardSeason:0,
  context:()=>({}),async persistSetting(key,value){calls.save++;return boundary('save',undefined);}});
 return{p,calls,entered,held,next,old};}

test('late refresh or source selection cannot mutate a removed page, save a selection or start card publication',async()=>{
 for(const stage of ['refresh','select'])for(const fail of [false,true]){
  const l=setup(stage);const pending=stage==='refresh'?l.p.refreshData():l.p.chooseSource('remote',2025);await l.entered.promise;l.p.pageAlive=false;
  if(fail)l.held.reject(Error('offline'));else l.held.resolve(l.next);await pending;
  assert.equal(l.p.snapshot,l.old);assert.equal(l.p.feedback,'unchanged');assert.equal(l.p.syncStatus,'old-status');assert.equal(l.calls.save,0);assert.equal(l.calls.publish.length,0);
 }
});
test('page removal during preference save, card publication or card reads stops later UI work',async()=>{
 for(const stage of ['save','publish','cards']){
  const l=setup(stage);const pending=l.p.chooseSource('remote',2025);await l.entered.promise;const before=[l.p.feedback,l.p.syncStatus];l.p.pageAlive=false;
  l.held.resolve(stage==='publish'?{attempted:1,updated:1,failed:0,mismatchedSeason:0}:stage==='cards'?[{formId:'new'}]:undefined);await pending;
  assert.deepEqual([l.p.feedback,l.p.syncStatus],before);assert.equal(l.p.cards[0].formId,'old');
  if(stage==='save')assert.equal(l.calls.publish.length,0);if(stage==='publish')assert.equal(l.calls.cards,0);
 }
});
test('normal completion pins the visible season/source and a page already gone cannot start another action',async()=>{
 const l=setup();await l.p.chooseSource('remote',2025);assert.equal(l.p.snapshot,l.next);assert.equal(l.p.busy,false);assert.equal(l.calls.save,1);
 assert.deepEqual(l.calls.selection,['remote',2025,true]);
 assert.deepEqual(l.calls.publish,[[2025,false]]);assert.equal(l.p.cards[0].formId,'new');assert.match(l.p.feedback,/已读取所选赛季数据/);
 const gone=setup();gone.p.pageAlive=false;await gone.p.refreshData();await gone.p.chooseSource('remote',2025);await gone.p.syncWidgets();
 assert.equal(gone.calls.refresh,0);assert.equal(gone.calls.select,0);assert.equal(gone.calls.publish.length,0);
});

test('a previous page lifetime cannot finish the new page’s refresh or replace its cards', async () => {
  for (const stage of ['refresh', 'select', 'cards']) {
    const layer = setup(stage);
    const page = layer.p;
    const previous = stage === 'select' ? page.chooseSource('remote', 2025) : page.refreshData();
    await layer.entered.promise;
    page.initializationRevision++;
    page.snapshot = layer.old;
    page.busy = true;
    page.sourceChangeIndex = 4;
    layer.held.resolve(stage === 'cards' ? [{ formId: 'late' }] : layer.next);
    await previous;
    assert.equal(page.snapshot, layer.old);
    assert.equal(page.cards[0].formId, 'old');
    assert.equal(page.busy, true);
    assert.equal(page.sourceChangeIndex, 4);
  }
});

test('a saved display change completes card updates after exit without touching the removed page or reacquiring UI context',async()=>{
 for(const stage of ['display-save','display-publish']){
  const l=setup(stage);const captured={identity:'captured context'};let contexts=0;
  l.p.context=()=>{contexts++;assert.equal(l.p.pageAlive,true);return captured;};
  const pending=l.p.changeDisplay('original','America/Sao_Paulo');await l.entered.promise;
  l.p.pageAlive=false;const ui={name:l.p.nameStyle,zone:l.p.timeZone,status:l.p.displayStatus};
  l.held.resolve(stage==='display-publish'?{attempted:1,updated:1,failed:0}:undefined);await pending;
  assert.equal(contexts,1);assert.equal(l.calls.displayPublish,1);assert.equal(l.calls.displayContext,captured);
  assert.deepEqual({name:l.p.nameStyle,zone:l.p.timeZone,status:l.p.displayStatus},ui);
 }
});

test('display save failures preserve the visible preference and never start card publication',async()=>{
 const l=setup('display-save');const pending=l.p.changeDisplay('original','America/Sao_Paulo');await l.entered.promise;
 l.held.reject(Error('storage unavailable'));await pending;assert.equal(l.p.nameStyle,'zh');assert.equal(l.p.timeZone,'UTC');
 assert.equal(l.p.savingDisplay,false);assert.match(l.p.displayStatus,/未能保存/);assert.equal(l.calls.displayPublish,0);
 const gone=setup();gone.p.pageAlive=false;await gone.p.changeDisplay('original','Asia/Dubai');assert.equal(gone.calls.displaySave,0);
});

test('unsupported native timezone conversion leaves shared preferences and desktop cards unchanged',async()=>{
 const l=setup();l.calls.zoneUnavailable=true;await l.p.changeDisplay('original','America/Sao_Paulo');
 assert.equal(l.calls.displaySave,0);assert.equal(l.calls.displayPublish,0);assert.equal(l.p.nameStyle,'zh');assert.equal(l.p.timeZone,'UTC');
 assert.equal(l.p.savingDisplay,false);assert.match(l.p.displayStatus,/当前设备.*已保留原设置/);
 assert.equal(l.p.timeZonePickerIndex(),1);assert.equal(l.p.timeZonePickerRevision,1);
 l.calls.zoneUnavailable=false;await l.p.changeDisplay('original','America/Sao_Paulo');assert.equal(l.calls.displaySave,1);assert.equal(l.p.timeZone,'America/Sao_Paulo');
});

test('timezone selection exposes a pending target without changing effective time and resets after failure or success',async()=>{
 const l=setup('display-save');assert.equal(l.p.timeZonePickerIndex(),1);
 const pending=l.p.changeDisplay('zh','America/Sao_Paulo');await l.entered.promise;
 assert.equal(l.p.timeZone,'UTC');assert.equal(l.p.timeZonePickerIndex(),2);assert.match(l.p.timeZonePickerLabel(),/圣保罗时间.*应用中/);
 l.held.reject(Error('disk full'));await pending;
 assert.equal(l.p.timeZone,'UTC');assert.equal(l.p.timeZonePickerIndex(),1);assert.equal(l.p.timeZonePickerLabel(),'UTC');assert.equal(l.p.timeZonePickerRevision,1);
 const ok=setup();await ok.p.changeDisplay('zh','America/Sao_Paulo');assert.equal(ok.p.timeZone,'America/Sao_Paulo');
 assert.equal(ok.p.timeZonePickerIndex(),2);assert.equal(ok.p.timeZoneChangeIndex,-1);assert.doesNotMatch(ok.p.timeZonePickerLabel(),/应用中/);
});

test('season selection shows a pending target and returns to the actual source after failure',async()=>{
 const last=new Date().getUTCFullYear()+1;
 const indexOf=season=>last-season;
 const l=setup('select');assert.equal(l.p.sourcePickerIndex(),indexOf(2026));
 const pending=l.p.chooseSource('remote',2025);await l.entered.promise;
 assert.equal(l.p.sourcePickerIndex(),indexOf(2025));assert.match(l.p.sourcePickerLabel(),/2025.*切换中/);assert.equal(l.p.snapshot.season,2026);
 l.held.reject(Error('offline'));await pending;
 assert.equal(l.p.sourcePickerIndex(),indexOf(2026));assert.match(l.p.sourcePickerLabel(),/2026.*真实/);assert.doesNotMatch(l.p.sourcePickerLabel(),/切换中/);
 const success=setup();await success.p.chooseSource('remote',2025);assert.equal(success.p.sourcePickerIndex(),indexOf(2025));assert.doesNotMatch(success.p.sourcePickerLabel(),/切换中/);
});

test('data sync completes independently of a failed form provider and reports a stale server response', async () => {
  const l = setup('publish');
  let feedback = '';
  l.next.source = '数据可能不是最新';
  const pending = l.p.updateSnapshot(undefined, note => { feedback = note; });
  await l.entered.promise;
  assert.match(feedback, /服务器缓存.*不是最新/);
  l.held.reject(Error('form provider unavailable'));
  await pending;
  assert.equal(l.p.snapshot, l.next);
  assert.equal(l.p.feedback, feedback);
  assert.doesNotMatch(feedback, /卡片/);
});

test('a swipe during an automatic F1 fetch observes that fetch without making a second request', async () => {
  const l = setup('refresh');
  const pending = l.p.refreshData();
  await l.entered.promise;
  const seen = [];
  await l.p.updateSnapshot(undefined, status => seen.push(status));
  assert.deepEqual(seen, []);
  l.held.resolve(l.next); await pending;
  assert.deepEqual(seen, ['赛历与积分已与服务器同步']);
  assert.equal(l.calls.refresh, 1);
});
