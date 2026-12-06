// Actual Index operation + AppSettings transactions on SQLite. Native editor is a double.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const {createLayer}=require('./helpers/junior-rdb.cjs');
const index=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){const start=index.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=index.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(index[end]==='{')depth++;else if(index[end]==='}')depth--;}return index.slice(start,end);}
const source={series:'F2',season:2026,weekendId:'2026-test',name:'测试站',circuit:'测试赛道',demo:false,provenance:'test fixture'};
const session={id:'feature',label:'正赛',startAtUtc:'2026-12-06T10:00:00Z'};
function setup(t){const l=createLayer();t.after(()=>l.close());
 for(const file of ['data/AppSettings.ets','domain/CalendarReminder.ets']){
  const text=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(text,{mode:'strip'}).replace(/\bexport\s+/g,''),l.context);
 }
 let enter,release;const entered=new Promise(r=>enter=r),editor=new Promise(r=>release=r);const signals=new Map(),notices=[];
 Object.assign(l.context,{canIUse:()=>true,Date:class extends Date{static now(){return Date.parse('2026-11-07T00:00:00Z');}},
  AppStorage:{get:key=>signals.get(key),setOrCreate:(key,value)=>signals.set(key,value)},
  calendarManager:{EventType:{NORMAL:0},getCalendarManager:()=>({async editEvent(){enter();return editor;}})}});
 vm.runInContext(stripTypeScriptTypes('class Page {'+['addReminder','notifyCalendarRecords','reloadCalendarRecords','currentInitialization'].map(method).join('\n')+'}',{mode:'strip'}),l.context);
 const {Page,AppSettings,CalendarReminder}=vm.runInContext('({Page,AppSettings,CalendarReminder})',l.context);const p=new Page();
 Object.assign(p,{pageAlive:true,ready:true,initializationRevision:1,calendarReadRevision:0,calendarKeys:[],calendarBusy:false,
  context:()=>({}),settings:new AppSettings(),calendarNotice:message=>notices.push(message)});
 return{...l,p,AppSettings,CalendarReminder,entered,release,signals,notices};
}
function record(l,id='active'){return Object.fromEntries(JSON.parse(l.database.prepare('SELECT PAYLOAD FROM APP_SETTINGS WHERE ID=?').get(id).PAYLOAD).map(e=>[e.key,e.value]));}

test('a saved editor from a removed page merges the latest SQL history and preserves unrelated settings',async t=>{
 const l=setup(t);await l.p.settings.save({},'calendarKeys','["base"]');await l.p.settings.save({},'nameStyle','original');
 const pending=l.p.addReminder(source,session);await l.entered;l.p.pageAlive=false;l.p.initializationRevision++;
 await new l.AppSettings().modify({},'calendarKeys',raw=>JSON.stringify(JSON.parse(raw).concat('other page')),'[]');
 l.release(51);await pending;
 const expected=['base','other page',l.CalendarReminder.keyFor('F2',2026,source.weekendId,session)];
 assert.deepEqual(JSON.parse(record(l).calendarKeys),expected);assert.equal(record(l).nameStyle,'original');
 assert.deepEqual(JSON.parse(record(l,'previous').calendarKeys),['base','other page']);
 assert.equal(l.notices.length,0);assert.equal(l.signals.get('calendarRecordsRevision'),1);assert.equal(l.state.results,l.state.closedResults);
});

test('a saved native event followed by SQL commit failure retains both database versions and the current duplicate guard',async t=>{
 const l=setup(t);await l.p.settings.save({},'calendarKeys','["base"]');await l.p.settings.save({},'nameStyle','zh');
 const active=record(l),previous=record(l,'previous');const pending=l.p.addReminder(source,session);await l.entered;
 l.state.commitError=Error('disk full');l.release(52);await pending;
 assert.deepEqual(record(l),active);assert.deepEqual(record(l,'previous'),previous);
 assert.equal(l.CalendarReminder.recordStatus('F2',2026,source.weekendId,session,l.p.calendarKeys),'exact');
 assert.match(l.notices[0],/日历已保存，但 App 记录未保存/);assert.equal(l.p.calendarBusy,false);assert.equal(l.signals.size,0);
 assert.equal(l.state.results,l.state.closedResults);assert.equal(l.state.rollbacks,1);
});
