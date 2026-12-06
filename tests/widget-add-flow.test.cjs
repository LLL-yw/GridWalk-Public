// Actual page methods at the system form-picker callback boundary, not a native picker test.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){const start=source.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=source.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;assert.ok(end<source.length);}return source.slice(start,end);}
const copy=value=>JSON.parse(JSON.stringify(value));
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
function setup({save,read}={}){
 const saves=[];let reads=0,contexts=0;const captured={identity:'ability context'};
 const context=vm.createContext({formProvider:{async getPublishedRunningFormInfoById(id){return {formId:id};}},SeasonWindow:{currentSeason:()=>2026},console,DirectoryCard:{style(){}},savedStanding:()=>undefined,WidgetUpdater:{async saveAndUpdate(ctx,config,demo){saves.push({ctx,config:copy(config),demo});if(save)await save();}},
  F1Store:{getInstance:()=>({async readWidgetConfig(){return undefined;},async listWidgetConfigs(){reads++;return read?read():saves.map(s=>s.config);}})}});
 const methods=['widgetConfig','widgetView','publishWant','currentInitialization','widgetAddRequest','onWidgetAdded','saveCard','cardNotice','cleanMissingCards'].map(method).join('\n');
 vm.runInContext(stripTypeScriptTypes('class Page {'+methods+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Page',context),p=new C();
 Object.assign(p,{pageAlive:true,initializationRevision:1,widgetKind:'driver',widgetSeries:'F2',widgetJuniorSeason:2026,
  widgetEntity:'reviewed-f2-driver',widgetDimension:4,widgetTheme:'system',editingFormId:'',editingSeason:0,
  snapshot:{season:2026,isDemo:false},savingCard:false,feedback:'previous',cards:[],
  context(){contexts++;assert.equal(p.pageAlive,true);return captured;},
  directoryRows(){return [];},closeCardEditor(){this.editingFormId="";this.browsingTemplates=true;},presentWidget(config){return{kind:config.kind,entityId:config.entityId,season:config.season};}});
 return{p,saves,captured,context,get reads(){return reads;},get contexts(){return contexts;}};
}

test('a form-picker callback retains its original template, dimension, series, season, entity, source and context',async()=>{
 const l=setup(),p=l.p;const request=p.widgetAddRequest();
 p.widgetKind='team';p.widgetSeries='F3';p.widgetJuniorSeason=2025;p.widgetEntity='other-team';p.widgetTheme='dark';p.widgetDimension=2;
 p.snapshot.isDemo=true;p.pageAlive=false;
 await p.onWidgetAdded(request,undefined,'9223372036854775807');
 const saved=l.saves[0];assert.deepEqual(saved.config,{formId:'9223372036854775807',kind:'driver',entityId:'reviewed-f2-driver',season:2026,theme:'system',series:'F2'});
 assert.equal(saved.demo,false);assert.equal(saved.ctx,l.captured);assert.equal(l.contexts,1);assert.equal(l.reads,0);
 assert.equal(p.feedback,'previous');assert.equal(request.want.parameters['ohos.extra.param.key.form_name'],'DriverWidget');
 assert.equal(request.want.parameters['ohos.extra.param.key.form_dimension'],4);assert.equal(request.view.entityId,'reviewed-f2-driver');
});

test('independent callbacks can return in reverse order without applying another card selection',async()=>{
 const l=setup(),p=l.p;const first=p.widgetAddRequest();
 p.widgetKind='sessions';p.widgetSeries='F3';p.widgetJuniorSeason=2025;p.widgetEntity='ignored';const second=p.widgetAddRequest();
 assert.equal(second.want.parameters['ohos.extra.param.key.form_dimension'],2);
 await p.onWidgetAdded(second,{code:0},'second');await p.onWidgetAdded(first,undefined,'first');
 assert.equal(l.saves[0].config.series,'F3');assert.equal(l.saves[0].config.kind,'sessions');assert.equal(l.saves[0].config.entityId,'');
 assert.equal(l.saves[1].config.series,'F2');assert.equal(l.saves[1].config.kind,'driver');assert.equal(p.cards.length,2);
 assert.match(p.feedback,/已添加到桌面/);
});

test('cancelled picker or non-string form IDs cannot save a card, and a replaced page cannot receive feedback',async()=>{
 const l=setup(),p=l.p;const request=p.widgetAddRequest();
 for(const id of ['',123,{},'x'.repeat(101)])await p.onWidgetAdded(request,undefined,id);
 await p.onWidgetAdded(request,{code:1},'form');assert.equal(l.saves.length,0);
 p.initializationRevision++;p.feedback='new page';await p.onWidgetAdded(request,{code:1},'form');assert.equal(p.feedback,'new page');
});

test('list errors after successful creation distinguish saved configuration from a failed publication',async()=>{
 const l=setup({read(){throw Error('list unavailable');}});await l.p.onWidgetAdded(l.p.widgetAddRequest(),undefined,'form');
 assert.equal(l.saves.length,1);assert.match(l.p.feedback,/配置已保存，列表读取未完成/);
 const failed=setup({save(){throw Error('host unavailable');}});await failed.p.onWidgetAdded(failed.p.widgetAddRequest(),undefined,'form');
 assert.match(failed.p.feedback,/卡片已添加，配置同步未完成/);assert.equal(failed.reads,0);
});

test('editing saves are single-flight and capture configuration before awaiting, with no late UI mutation',async()=>{
 const gate=deferred(),l=setup({save:()=>gate.promise}),p=l.p;p.editingFormId='existing';p.editingSeason=2026;
 const pending=p.saveCard('existing');p.widgetKind='team';p.widgetEntity='later';await p.saveCard('existing');
 assert.equal(l.saves.length,1);assert.equal(l.saves[0].config.kind,'driver');assert.equal(l.saves[0].config.entityId,'reviewed-f2-driver');
 p.pageAlive=false;gate.resolve();await pending;assert.equal(l.reads,0);assert.equal(p.feedback,'previous');
 const failed=setup({save(){throw Error('failed publish');}});failed.p.editingFormId='form';await failed.p.saveCard('form');
 assert.equal(failed.p.savingCard,false);assert.equal(failed.p.feedback,'failed publish');
});

test('cleanup removes only positively missing desktop IDs and a missing target cannot be saved',async()=>{
 const rows=['installed','missing','temporarily-unavailable','returned'].map(formId=>({formId}));
 const {p,saves,context}=setup({read:()=>rows.slice()});
 context.formProvider.getPublishedRunningFormInfos=async()=>[rows[0]];
 context.formProvider.getPublishedRunningFormInfoById=async id=>{
   if(id==='returned')return {formId:id};
   throw Object.assign(Error(id),{code:id==='missing'?16501001:16501000});
 };
 context.F1Store.getInstance=()=>({listWidgetConfigs:async()=>rows.slice(),deleteWidgetConfig:async id=>{
   rows.splice(rows.findIndex(card=>card.formId===id),1);
 }});
 p.editingFormId='missing';
 await p.saveCard('missing');
 assert.equal(saves.length,0);
 await p.cleanMissingCards();
 assert.deepEqual(rows.map(card=>card.formId),['installed','returned']);
 assert.match(p.feedback,/已清理 2/);
});
