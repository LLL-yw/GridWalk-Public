const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const index=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');const start=index.indexOf('  private async openShare(');const open=index.indexOf('{',start);let end=open+1,depth=1;
for(;depth;end++){if(index[end]==='{')depth++;else if(index[end]==='}')depth--;}
const method=index.slice(start,end);const at=Date.parse('2026-11-06T00:00:00Z');
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
function source(){return{series:'F1',season:2026,round:21,weekendId:'brazil',name:'圣保罗站',circuit:'Interlagos',dates:'',demo:false,historical:false,provenance:'Jolpica',notes:[],
 sessions:[{id:'fp1',label:'练习赛 1',startAtUtc:'2026-11-06T15:30:00Z'}]};}
function setup({choice=2,dialog,writeError=false,panelError=false,keepOpen=false,show}={}){
 let clock=at;const s=source();const state={dialogs:0,files:[],shown:[],panels:[]};
 const context=vm.createContext({console,Date:class extends Date{static now(){return clock;}},palette:()=>({secondary:'#888',accent:'#fff'}),
  uniformTypeDescriptor:{UniformDataType:{PLAIN_TEXT:'general.plain-text',ICS:'general.ics'}},
  CalendarExportFile:{write(ctx,content){if(writeError)throw Error('private path /data/secrets');state.files.push(content);return'file://calendar.ics';}},
  systemShare:{SharePreviewMode:{DEFAULT:0},SharedData:class{constructor(record){Object.assign(this,record);}},ShareController:class{
   constructor(data){this.data=data;this.callbacks=new Map();state.panels.push(this);}on(event,callback){this.callbacks.set(event,callback);}
   off(event,callback){assert.equal(this.callbacks.get(event),callback);this.callbacks.delete(event);}dismiss(){this.callbacks.get('dismiss')?.();}
   async show(){if(panelError)throw Error('panel failed');state.shown.push(this.data);if(show)await show();if(!keepOpen)this.dismiss();}}}});
 for(const name of ['CalendarReminder','WeekendCalendar']){
  const domain=fs.readFileSync(`entry/src/main/ets/domain/${name}.ets`,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(domain,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 const session=fs.readFileSync('entry/src/main/ets/common/SharePanelSession.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(session,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 vm.runInContext(stripTypeScriptTypes('class Page {'+method+'}',{mode:'strip'}),context);const C=vm.runInContext('Page',context);const p=new C();
 Object.assign(p,{sharing:false,pageAlive:true,initializationRevision:1,shareRevision:0,dark:true,feedback:'',calendarKeys:['old-key'],snapshot:{isDemo:false,races:[{id:s.weekendId,season:s.season,sessions:s.sessions}]},
  sharePanel:vm.runInContext('new SharePanelSession()',context),currentInitialization(revision){return this.pageAlive&&this.initializationRevision===revision;},
  context:()=>({cacheDir:'/cache'}),getUIContext:()=>({getPromptAction:()=>({async showDialog(){state.dialogs++;return dialog?dialog(p):{index:choice};}})})});
 return{p,s,state,setClock(value){clock=value;}};
}
test('calendar choice shares a typed ICS file through the native panel without changing reminder history',async()=>{
 const {p,s,state}=setup();await p.openShare('text',s);
 assert.equal(state.dialogs,1);assert.equal(state.files.length,1);assert.equal(state.shown[0].utd,'general.ics');
 assert.equal(state.shown[0].uri,'file://calendar.ics');assert.equal(state.shown[0].content,undefined);assert.match(state.shown[0].title,/1 场\.ics/);
 assert.deepEqual(p.calendarKeys,['old-key']);assert.equal(p.sharing,false);
});

test('export pins the chosen reminder lead time while its format dialog is open',async()=>{
 const l=setup({dialog:async p=>{p.reminderLeadMinutes=60;return{index:2};}});l.p.reminderLeadMinutes=30;
 await l.p.openShare('text',l.s);assert.match(l.state.files[0],/TRIGGER:-PT30M/);assert.doesNotMatch(l.state.files[0],/TRIGGER:-PT60M/);
 assert.deepEqual(l.p.calendarKeys,['old-key']);
});
test('text, demo and historical shares keep text semantics and cancellation never writes or opens a panel',async()=>{
 const text=setup({choice:1});await text.p.openShare('existing text',text.s);assert.equal(text.state.shown[0].content,'existing text');assert.equal(text.state.files.length,0);
 for(const tag of ['demo','historical']){const l=setup();l.s[tag]=true;await l.p.openShare('safe text',l.s);assert.equal(l.state.dialogs,0);assert.equal(l.state.shown[0].utd,'general.plain-text');}
 for(const choice of [0,-1,42]){const l=setup({choice});await l.p.openShare('text',l.s);assert.equal(l.state.shown.length,0);assert.equal(l.state.files.length,0);assert.equal(l.p.sharing,false);}
});
test('F1 rescheduling or source changes during the dialog abort stale exports',async()=>{
 for(const mutate of [p=>{p.snapshot.isDemo=true;},p=>{p.snapshot.races=[];},p=>{p.snapshot.races[0]={...p.snapshot.races[0],sessions:[{id:'fp1',label:'练习赛 1',startAtUtc:'2026-11-06T16:00:00Z'}]};}]){
  const l=setup({dialog:async p=>{mutate(p);return{index:2};}});await l.p.openShare('text',l.s);
  assert.equal(l.state.files.length,0);assert.equal(l.state.shown.length,0);assert.match(l.p.feedback,/赛程已变化/);
 }
});
test('expiration, write failures and post-dialog teardown leave no misleading success or calendar record',async()=>{
 const expired=setup({dialog:async()=>{expired.setClock(Date.parse('2026-11-06T16:00:00Z'));return{index:2};}});
 await expired.p.openShare('text',expired.s);assert.equal(expired.state.files.length,0);assert.match(expired.p.feedback,/没有可导出/);
 const failed=setup({writeError:true});await failed.p.openShare('text',failed.s);assert.equal(failed.state.shown.length,0);assert.doesNotMatch(failed.p.feedback,/secrets/);assert.deepEqual(failed.p.calendarKeys,['old-key']);
 const gone=setup({dialog:async p=>{p.pageAlive=false;return{index:2};}});await gone.p.openShare('text',gone.s);assert.equal(gone.state.shown.length,0);assert.equal(gone.state.files.length,0);
});

test('native acknowledgement keeps the weekend share locked until dismiss and preserves the receiver file',async()=>{
 const l=setup({keepOpen:true});await l.p.openShare('text',l.s);
 assert.equal(l.p.sharing,true);assert.equal(l.state.files.length,1);assert.equal(l.p.feedback,'');
 await l.p.openShare('second',l.s);assert.equal(l.state.panels.length,1);assert.equal(l.state.files.length,1);
 l.state.panels[0].dismiss();assert.equal(l.p.sharing,false);assert.equal(l.p.feedback,'');assert.equal(l.state.files.length,1);
});

test('in-place source mutations while choosing export are detected against a pinned calendar',async()=>{
 const l=setup({dialog:async p=>{p.snapshot.races[0].sessions[0].startAtUtc='2026-11-06T16:00:00Z';return{index:2};}});
 await l.p.openShare('text',l.s);assert.equal(l.state.files.length,0);assert.equal(l.state.shown.length,0);assert.match(l.p.feedback,/赛程已变化/);
});

test('late dialog results and errors cannot open a panel or change the state of a replacement page',async()=>{
 for(const error of [false,true]){
  const gate=deferred(),l=setup({dialog:()=>gate.promise});const pending=l.p.openShare('text',l.s);
  l.p.initializationRevision++;l.p.shareRevision++;l.p.feedback='replacement';l.p.sharing=true;
  if(error)gate.reject(Error('old dialog unavailable'));else gate.resolve({index:2});await pending;
  assert.equal(l.state.files.length,0);assert.equal(l.state.shown.length,0);assert.equal(l.p.feedback,'replacement');assert.equal(l.p.sharing,true);
 }
});

test('native show failures after disposal cannot release another share request or replace its feedback',async()=>{
 const gate=deferred(),l=setup({choice:1,keepOpen:true,show:()=>gate.promise});const pending=l.p.openShare('text',l.s);
 await new Promise(resolve=>setImmediate(resolve));l.p.initializationRevision++;l.p.shareRevision++;l.p.sharePanel.dispose();
 l.p.feedback='new request';l.p.sharing=true;gate.reject(Error('old IPC error'));await pending;
 assert.equal(l.p.feedback,'new request');assert.equal(l.p.sharing,true);
});
test('a pending share choice blocks duplicate panels and unlocks after cancellation',async()=>{
 let release;const held=new Promise(resolve=>release=resolve);const l=setup({dialog:()=>held});
 const first=l.p.openShare('text',l.s);await l.p.openShare('again',l.s);assert.equal(l.state.dialogs,1);assert.equal(l.p.sharing,true);
 release({index:0});await first;assert.equal(l.p.sharing,false);assert.equal(l.state.shown.length,0);
});
