// Actual local-history refresh sequencing; no system calendar access.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){const start=source.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=source.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;}return source.slice(start,end);}
function setup(open){const context=vm.createContext({});
 const domain=fs.readFileSync('entry/src/main/ets/domain/CalendarReminder.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(domain,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 vm.runInContext(stripTypeScriptTypes('class Page {'+['reloadCalendarRecords','currentInitialization','onCalendarRecordsChanged'].map(method).join('\n')+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Page',context),p=new C();Object.assign(p,{pageAlive:true,ready:true,initializationRevision:1,calendarReadRevision:0,calendarKeys:['existing'],calendarRecordsStatus:'',context:()=>({}),settings:{open}});return p;
}
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
const view=keys=>({async get(){return JSON.stringify(keys);}});
test('late history reads cannot replace newer committed records or write a removed page',async()=>{
 const gate=deferred();let reads=0;const p=setup(async()=>++reads===1?gate.promise:view(['new']));
 const old=p.reloadCalendarRecords();await p.reloadCalendarRecords();gate.resolve(view(['old']));await old;
 assert.deepEqual(Array.from(p.calendarKeys),['new']);const closing=deferred();p.settings.open=()=>closing.promise;
 const next=p.reloadCalendarRecords();p.pageAlive=false;closing.resolve(view(['gone']));await next;assert.deepEqual(Array.from(p.calendarKeys),['new']);
});
test('read failure retains existing guards with a visible retry warning and a later success clears the warning',async()=>{
 const p=setup(async()=>{throw Error('read unavailable');});await assert.rejects(p.reloadCalendarRecords(),/unavailable/);
 assert.deepEqual(p.calendarKeys,['existing']);assert.match(p.calendarRecordsStatus,/再次添加前请核对/);
 p.settings.open=async()=>view(['recovered']);await p.reloadCalendarRecords();assert.deepEqual(Array.from(p.calendarKeys),['recovered']);assert.equal(p.calendarRecordsStatus,'');
});
