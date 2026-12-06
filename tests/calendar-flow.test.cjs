// Exercise the actual Index reminder operation with native dialog/editor doubles.
// These do not accept privacy prompts, create real events or prove device UI.
const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source={series:'F1',season:2026,weekendId:'2026-brazil',name:'圣保罗站',circuit:'Interlagos',demo:false,provenance:'official fixture'};
const session={id:'practice-1',label:'练习赛 1',startAtUtc:'2026-11-06T15:00:00Z'};
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
function runtime({record='changed',choice=1,onDialog,id=12,saveFailure=false,readFailure=false,edit}={}){
 let now=Date.parse('2026-11-05T00:00:00Z');let page,stored;let contexts=0;const dialogs=[],editors=[],notices=[],saved=[],signals=new Map();
 const context=vm.createContext({console,Date:class extends Date{static now(){return now;}},canIUse:()=>true,
  AppStorage:{get:key=>signals.get(key),setOrCreate:(key,value)=>signals.set(key,value)},
  palette:()=>({secondary:'#888888',accent:'#FF9B64'}),calendarManager:{EventType:{NORMAL:0},getCalendarManager:()=>({
   async editEvent(event){editors.push(JSON.parse(JSON.stringify(event)));return edit?edit():id;}})}});
 const domain=fs.readFileSync('entry/src/main/ets/domain/CalendarReminder.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(domain,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 const text=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
 function method(name){const start=text.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
  const open=text.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(text[end]==='{')depth++;else if(text[end]==='}')depth--;}return text.slice(start,end);}
 vm.runInContext(stripTypeScriptTypes('class Page {'+['addReminder','notifyCalendarRecords','reloadCalendarRecords','currentInitialization'].map(method).join('\n')+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Page',context);const Reminder=vm.runInContext('CalendarReminder',context);page=new C();
 const old={...session,startAtUtc:record==='exact'?session.startAtUtc:'2026-11-06T14:00:00Z'};
 Object.assign(page,{calendarBusy:false,pageAlive:true,ready:true,initializationRevision:1,calendarReadRevision:0,calendarRecordsStatus:'',dark:true,
  calendarKeys:record==='none'?[]:[Reminder.keyFor('F1',source.season,source.weekendId,old)],
  snapshot:{season:2026,isDemo:false,races:[{id:source.weekendId,season:2026,sessions:[{...session}]}]},
  getUIContext(){return{getPromptAction(){return{async showDialog(options){dialogs.push(options);
   if(onDialog)await onDialog(page,value=>{now=value;});return{index:choice};}};}};},context(){contexts++;assert.equal(page.pageAlive,true);return{id:'captured context'};},
  settings:{async modify(ctx,key,transform,fallback){if(saveFailure)throw Error('disk unavailable');const value=transform(stored??fallback);stored=value;saved.push({key,value});return value;},
   async open(){if(readFailure)throw Error('read unavailable');const value=stored;return{async get(){return value;}};}},
  calendarNotice(message){notices.push(message);}});
 stored=JSON.stringify(page.calendarKeys);
 return{page,Reminder,dialogs,editors,notices,saved,signals,get contexts(){return contexts;},getRecord:()=>JSON.parse(stored),setRecord(value){stored=JSON.stringify(value);}};
}

test('changed-time reminders explain the existing event before explicit creation and retain both historical keys',async()=>{
 const layer=runtime();await layer.page.addReminder(source,session);
 assert.equal(layer.dialogs[0].title,'场次时间已调整');assert.match(layer.dialogs[0].message,/不会自动跟随 App 改期/);
 assert.equal(layer.dialogs[0].buttons[1].text,'继续新建');assert.equal(layer.editors.length,1);
 assert.equal(layer.editors[0].startTime,Date.parse(session.startAtUtc));assert.equal(layer.saved.length,1);
 assert.equal(layer.page.calendarKeys.length,2);assert.equal(layer.page.calendarBusy,false);
 assert.equal(layer.Reminder.recordStatus('F1',2026,source.weekendId,session,layer.page.calendarKeys),'exact');
});

test('a native reminder pins its advance time before a duplicate confirmation changes preferences',async()=>{
 const l=runtime({onDialog:page=>{page.reminderLeadMinutes=60;}});l.page.reminderLeadMinutes=15;
 await l.page.addReminder(source,session);assert.deepEqual(l.editors[0].reminderTime,[15]);assert.match(l.editors[0].description,/提前 15 分钟/);
});

test('cancelled confirmations and editor cancellation never record another saved reminder',async()=>{
 const restoring=runtime({record:'none'});restoring.page.ready=false;await restoring.page.addReminder(source,session);
 assert.equal(restoring.editors.length,0);assert.equal(restoring.saved.length,0);assert.equal(restoring.contexts,0);
 for(const record of ['changed','exact']){
  const layer=runtime({record,choice:0});const before=JSON.stringify(layer.page.calendarKeys);
  await layer.page.addReminder(source,session);assert.equal(layer.editors.length,0);assert.equal(layer.saved.length,0);
  assert.equal(JSON.stringify(layer.page.calendarKeys),before);assert.equal(layer.page.calendarBusy,false);
 }
 const layer=runtime({record:'none',id:-1});await layer.page.addReminder(source,session);
 assert.equal(layer.dialogs.length,0);assert.equal(layer.editors.length,1);assert.equal(layer.page.calendarKeys.length,0);
 assert.match(layer.notices[0],/已取消/);
});

test('expiry, a newly changed F1 snapshot or page teardown during confirmation prevents opening a stale editor',async()=>{
 for(const onDialog of [
  (page,setNow)=>setNow(Date.parse(session.startAtUtc)+1),
  page=>{page.snapshot.races[0].sessions[0].startAtUtc='2026-11-06T16:00:00Z';},
  page=>{page.pageAlive=false;}
 ]){
  const layer=runtime({onDialog});await layer.page.addReminder(source,session);
  assert.equal(layer.editors.length,0);assert.equal(layer.saved.length,0);assert.equal(layer.page.calendarKeys.length,1);
  assert.equal(layer.page.calendarBusy,!layer.page.pageAlive);
 }
});

test('UTC precision alone is not a changed schedule, and a junior reminder does not depend on the F1 data mode',async()=>{
 const exact=runtime({record:'exact'});exact.page.snapshot.races[0].sessions[0].startAtUtc=session.startAtUtc.replace('Z','.000Z');
 await exact.page.addReminder(source,session);assert.equal(exact.dialogs[0].title,'检查重复日程');assert.equal(exact.editors.length,1);
 const junior=runtime({record:'none'});junior.page.snapshot.isDemo=true;
 await junior.page.addReminder({...source,series:'F2'},session);assert.equal(junior.editors.length,1);
 assert.match(junior.editors[0].title,/^F2 2026/);assert.match(junior.page.calendarKeys[0],/^F2:/);
});

test('saving an actual event without a local record commit reports the distinction and keeps the in-memory duplicate guard',async()=>{
 const layer=runtime({record:'none',saveFailure:true});await layer.page.addReminder(source,session);
 assert.equal(layer.editors.length,1);assert.equal(layer.saved.length,0);assert.equal(layer.page.calendarKeys.length,1);
 assert.match(layer.notices[0],/日历已保存，但 App 记录未保存/);assert.equal(layer.page.calendarBusy,false);
});

test('explicit local-marker removal preserves other sessions and never opens or changes a system calendar event',async()=>{
 const l=runtime({choice:2});const other=l.Reminder.keyFor('F2',2026,source.weekendId,session);
 l.page.calendarKeys.push(other);l.setRecord(l.page.calendarKeys);
 await l.page.addReminder(source,session);assert.equal(l.editors.length,0);assert.deepEqual(l.getRecord(),[other]);
 assert.deepEqual(Array.from(l.page.calendarKeys),[other]);assert.match(l.notices[0],/本机标记已清除.*系统日历事件未修改/);
 assert.equal(l.signals.get('calendarRecordsRevision'),1);assert.match(l.dialogs[0].message,/不会删除或调整系统日历事件/);
});

test('failed marker writes preserve history while a post-commit read error accurately reports saved removal',async()=>{
 const failed=runtime({choice:2,saveFailure:true});const before=failed.getRecord();await failed.page.addReminder(source,session);
 assert.deepEqual(failed.getRecord(),before);assert.equal(failed.page.calendarKeys.length,1);assert.equal(failed.editors.length,0);assert.match(failed.notices[0],/标记未能清除/);
 const unreadable=runtime({choice:2,readFailure:true});await unreadable.page.addReminder(source,session);
 assert.deepEqual(unreadable.getRecord(),[]);assert.match(unreadable.notices[0],/标记已清除，列表读取未完成/);
 assert.match(unreadable.page.calendarRecordsStatus,/读取未完成/);assert.equal(unreadable.editors.length,0);
});

test('a saved native editor returning to an old page merges newer history and uses only its captured context',async()=>{
 const gate=deferred(),l=runtime({record:'none',edit:()=>gate.promise});const pending=l.page.addReminder(source,session);
 assert.equal(l.editors.length,1);l.page.pageAlive=false;l.page.initializationRevision++;
 const other=l.Reminder.keyFor('F3',2026,'another-weekend',{...session,id:'race'});l.setRecord([other]);
 gate.resolve(72);await pending;
 assert.deepEqual(l.getRecord(),[other,l.Reminder.keyFor('F1',2026,source.weekendId,session)]);
 assert.equal(l.page.calendarKeys.length,0);assert.equal(l.notices.length,0);assert.equal(l.contexts,1);assert.equal(l.signals.get('calendarRecordsRevision'),1);
});

test('late native cancellation or error cannot change another page notice or reset its operation lock',async()=>{
 for(const failed of [false,true]){
  const gate=deferred(),l=runtime({record:'none',edit:()=>gate.promise});const pending=l.page.addReminder(source,session);
  l.page.initializationRevision++;l.page.calendarBusy=true;
  if(failed)gate.reject(Error('old editor failed'));else gate.resolve(-1);await pending;
  assert.equal(l.page.calendarBusy,true);assert.equal(l.notices.length,0);assert.equal(l.saved.length,0);assert.equal(l.page.calendarKeys.length,0);
 }
});
