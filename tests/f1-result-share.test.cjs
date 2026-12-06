// Actual formatter and Share Kit call boundary; no messages sent and no native panel emulation.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const pageSource=fs.readFileSync('entry/src/main/ets/components/F1ResultsView.ets','utf8');
function method(name){const start=pageSource.search(new RegExp(`^  (?:private )?(?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=pageSource.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(pageSource[end]==='{')depth++;else if(pageSource[end]==='}')depth--;assert.ok(end<pageSource.length);}return pageSource.slice(start,end);}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
function setup({show,onError,offError}={}){
 const calls=[];const sdk={SharePreviewMode:{DEFAULT:0},SharedData:class{constructor(value){Object.assign(this,value);}},
  ShareController:class{constructor(data){this.data=data;this.callbacks=new Map();this.offCalls=0;calls.push(this);}
   on(event,callback){if(onError)throw onError;this.callbacks.set(event,callback);}
   off(event,callback){this.offCalls++;if(offError&&this.offCalls===1)throw offError;assert.equal(this.callbacks.get(event),callback);this.callbacks.delete(event);}
   async show(context,options){this.context=context;if(show)return show(this);}
   dismiss(){this.callbacks.get('dismiss')?.();}}};
 const context=vm.createContext({console:{warn(){}},systemShare:sdk,uniformTypeDescriptor:{UniformDataType:{PLAIN_TEXT:'plain'}}});
 for(const file of ['domain/SeasonWindow','domain/SeasonCatalog','domain/F1Results','data/F1ResultsParser','domain/F1ResultInsights','common/F1Names','domain/F1ResultShare','common/SharePanelSession']){
  const text=fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(text,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 vm.runInContext(stripTypeScriptTypes('class Page {'+['current','share','aboutToDisappear'].map(method).join('\n')+'}',{mode:'strip'}),context);
 const {Page,Share,Parser,Session}=vm.runInContext('({Page,Share:F1ResultShare,Parser:F1ResultsParser,Session:SharePanelSession})',context);
 function snapshot(kind='race'){
  const file=kind==='race'?'results-2025-24':'qualifying-2025-24';const raw=require('./fixtures/f1-results/'+file+'.json');
  const p=Parser.parse(JSON.stringify(raw),2025,24,kind,0);
  return{season:2025,round:24,kind,raceName:p.raceName,circuitId:p.circuitId,date:p.date,rows:p.rows,
   fetchedAt:'2026-11-06T16:04:30.366Z',sourceUrl:`https://api.jolpi.ca/ergast/f1/2025/24/${kind==='race'?'results':kind}.json`};
 }
 const page=new Page(),host={id:'captured host'};
 Object.assign(page,{alive:true,realData:true,loading:false,syncing:false,sharing:false,shareRevision:0,revision:1,nameStyle:'zh',message:'',
  snapshot:snapshot(),sharePanel:new Session(),getUIContext:()=>({getHostContext:()=>host})});
 return{page,calls,Share,snapshot,host,Session};
}

test('race share preserves all source classifications, per-session points, original names, provenance and fetch time',()=>{
 const l=setup(),s=l.snapshot();const before=JSON.stringify(s);const text=l.Share.text(s,'original');
 assert.match(text,/F1 2025 · R24 · Abu Dhabi Grand Prix/);assert.match(text,/Max Verstappen.*25 分/);
 assert.match(text,/Oscar Piastri.*18 分/);assert.match(text,/不是赛季总分/);assert.match(text,/非实时/);
 assert.ok(text.includes(s.sourceUrl));assert.ok(text.includes(s.fetchedAt));assert.equal(JSON.stringify(s),before);
 assert.match(l.Share.text(s,'zh'),/维斯塔潘/);
});

test('qualifying share shows missing times without zero points or an invented qualifying date',()=>{
 const l=setup(),s=l.snapshot('qualifying');const text=l.Share.text(s,'original');
 assert.match(text,/Q3 1:22.207/);assert.match(text,/Q3 —/);assert.doesNotMatch(text,/· \d+(\.\d+)? 分( ·|\n)/);
 assert.match(text,/排位成绩不等于最终发车位/);assert.equal(text.includes(s.date),false,'Race.date is Grand Prix day, not qualifying day');
 const broken={...s,rows:[]};assert.throws(()=>l.Share.text(broken),/完整性/);
});

test('an otherwise valid but oversized published text is rejected before it reaches the system IPC',()=>{
 const l=setup(),s=l.snapshot('qualifying'),base=s.rows[0];
 s.rows=Array.from({length:60},(_,index)=>({...base,driverId:'share_'+index,name:'甲'.repeat(200),teamName:'乙'.repeat(200),
  position:index+1,positionText:String(index+1),q1:'x'.repeat(150),q2:'y'.repeat(150),q3:'z'.repeat(150)}));
 assert.throws(()=>l.Share.text(s,'original'),/文字过长/);assert.equal(l.calls.length,0);
});

test('system show acknowledgement does not claim delivery or unlock before the dismiss event',async()=>{
 const l=setup();await l.page.share();assert.equal(l.calls.length,1);assert.equal(l.page.sharing,true);
 assert.equal(l.calls[0].context,l.host);assert.match(l.calls[0].data.content,/阿布扎比/);assert.equal(l.page.message,'');
 await l.page.share();assert.equal(l.calls.length,1);
 l.calls[0].dismiss();assert.equal(l.page.sharing,false);assert.equal(l.page.message,'');assert.equal(l.calls[0].offCalls,1);
});

test('the captured result survives source changes and closing only releases its own session lock',async()=>{
 const gate=deferred(),l=setup({show:()=>gate.promise});const pending=l.page.share();
 l.page.revision++;l.page.snapshot=l.snapshot('qualifying');l.page.nameStyle='original';
 gate.resolve();await pending;assert.match(l.calls[0].data.content,/正赛赛果/);assert.doesNotMatch(l.calls[0].data.content,/Q3/);
 assert.equal(l.page.sharing,true);l.calls[0].dismiss();assert.equal(l.page.sharing,false);assert.equal(l.page.message,'');
});

test('teardown unsubscribes the native dismiss callback and late failures cannot change a replacement page',async()=>{
 const gate=deferred(),l=setup({show:()=>gate.promise});const pending=l.page.share();const oldDismiss=l.calls[0].callbacks.get('dismiss');
 l.page.aboutToDisappear();assert.equal(l.calls[0].offCalls,1);l.page.alive=true;l.page.revision++;l.page.shareRevision++;l.page.sharing=true;l.page.message='replacement';
 oldDismiss();gate.reject(Error('old failure'));await pending;assert.equal(l.page.message,'replacement');assert.equal(l.page.sharing,true);
});

test('show or event registration failures recover, and failed cleanup retries before another panel can be created',async()=>{
 for(const options of [{show(){throw Error('unavailable');}},{onError:Error('unsupported events')}]){
  const l=setup(options);await l.page.share();assert.equal(l.page.sharing,false);assert.match(l.page.message,/暂不可用/);
 }
 const l=setup({offError:Error('cleanup unavailable')});await l.page.share();l.calls[0].dismiss();assert.equal(l.page.sharing,false);
 await l.page.share();assert.equal(l.calls[0].offCalls,2);assert.equal(l.calls.length,2);l.calls[1].dismiss();
 const demo=setup();demo.page.realData=false;await demo.page.share();assert.equal(demo.calls.length,0);
});

test('a close callback can synchronously open the next panel without its state being cleared by the old release',async()=>{
 const l=setup(),session=new l.Session();let next,closed=0;
 await session.show({title:'first'},l.host,()=>{closed++;next=session.show({title:'second'},l.host,()=>closed++);});
 l.calls[0].dismiss();await next;assert.equal(l.calls.length,2);assert.equal(closed,1);
 await assert.rejects(session.show({title:'third'},l.host,()=>{}),/尚未关闭/);
 l.calls[1].dismiss();assert.equal(closed,2);
});
