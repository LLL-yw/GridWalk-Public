// Execute production selection sequencing; no native focus or UI claims.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const text=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){const start=text.search(new RegExp(`^  private (?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=text.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(text[end]==='{')depth++;else if(text[end]==='}')depth--;}return text.slice(start,end);}
function setup(){let resolve,reject;const gate=new Promise((a,b)=>{resolve=a;reject=b;});const calls=[];const ctx=vm.createContext({});
 const reminder=fs.readFileSync('entry/src/main/ets/domain/CalendarReminder.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(reminder,{mode:'strip'}).replace(/\bexport\s+/g,''),ctx);
 vm.runInContext(stripTypeScriptTypes('class Page {'+['changeFavorite','changeReminderLead','changeAppearance','changeGrip','setSmartGrip','saveGripChoice','persistSetting','currentInitialization'].map(method).join('\n')+'}',{mode:'strip'}),ctx);
 const C=vm.runInContext('Page',ctx),p=new C(),captured={identity:'original page'};let contexts=0;
 Object.assign(p,{pageAlive:true,ready:true,savingFavorite:false,savingReminder:false,reminderLeadMinutes:10,reminderStatus:'',initializationRevision:1,favoriteDriver:'old-driver',favoriteTeam:'old-team',feedback:'original',
  appearanceMode:'system',gripMode:'auto',smartGripEnabled:true,appearanceSaveRevision:0,gripSaveRevision:0,applyTheme(){},configureGrip(){},
  snapshot:{drivers:[{id:'a'},{id:'b'}],teams:[{id:'t'}]},context(){assert.equal(p.pageAlive,true);contexts++;return captured;},
  settings:{async save(context,key,id){calls.push({context,key,id});return gate;}}});
 return{p,calls,resolve,reject,captured,get contexts(){return contexts;}};
}

test('only a committed favorite becomes selected and duplicate pending taps cannot start more writes',async()=>{
 const l=setup(),pending=l.p.changeFavorite('driver','a');assert.equal(l.p.savingFavorite,true);assert.equal(l.p.favoriteDriver,'old-driver');
 await l.p.changeFavorite('driver','b');await l.p.changeFavorite('team','t');assert.equal(l.calls.length,1);
 l.resolve();await pending;assert.equal(l.p.favoriteDriver,'a');assert.equal(l.p.favoriteTeam,'old-team');assert.equal(l.p.savingFavorite,false);
 assert.deepEqual(l.calls[0],{context:l.captured,key:'driver',id:'a'});assert.match(l.p.feedback,/已保存/);
 const team=setup(),saving=team.p.changeFavorite('team','t');team.resolve();await saving;assert.equal(team.p.favoriteTeam,'t');assert.equal(team.p.favoriteDriver,'old-driver');
});

test('appearance and grip apply immediately but expose a failed save separately and permit retry',async()=>{
 for(const [method,field,status,value] of [['changeAppearance','appearanceMode','appearanceSaveStatus','dark'],['changeGrip','gripMode','gripSaveStatus','left']]){
  const l=setup();l.p[method](value);assert.equal(l.p[field],value);assert.match(l.p[status],/保存/);l.reject(Error('disk full'));
  await new Promise(r=>setImmediate(r));assert.match(l.p[status],/已应用.*未能保存.*重启/);assert.equal(l.p[field],value);
  l.p.settings.save=async()=>{};l.p[method](value);await new Promise(r=>setImmediate(r));assert.equal(l.p[status],'');
 }
});

test('old appearance/grip save failures cannot overwrite a newer success or a replacement page',async()=>{
 for(const [method,field,status,first,next] of [['changeAppearance','appearanceMode','appearanceSaveStatus','dark','light'],['changeGrip','gripMode','gripSaveStatus','left','right']]){
  const l=setup();let release;const current=new Promise(r=>release=r);let calls=0;l.p.settings.save=()=>++calls===1?new Promise((r,j)=>l.oldReject=j):current;
  l.p[method](first);l.p[method](next);release();await new Promise(r=>setImmediate(r));l.oldReject(Error('old save failure'));await new Promise(r=>setImmediate(r));
  assert.equal(l.p[field],next);assert.equal(l.p[status],'');
  const late=setup();late.p[method](first);late.p.initializationRevision++;late.p[status]='new page';late.reject(Error('late save failure'));
  await new Promise(r=>setImmediate(r));assert.equal(late.p[status],'new page');
 }
});

test('reminder preferences commit before selection, preserve the previous value on failure and guard late page callbacks',async()=>{
 const l=setup(),pending=l.p.changeReminderLead(30);assert.equal(l.p.reminderLeadMinutes,10);assert.equal(l.p.savingReminder,true);
 await l.p.changeReminderLead(60);assert.equal(l.calls.length,1);assert.equal(l.calls[0].key,'reminderLeadMinutes');
 l.resolve();await pending;assert.equal(l.p.reminderLeadMinutes,30);assert.equal(l.p.savingReminder,false);assert.match(l.p.reminderStatus,/已保存/);
 const failed=setup(),failing=failed.p.changeReminderLead(15);failed.reject(Error('disk full'));await failing;
 assert.equal(failed.p.reminderLeadMinutes,10);assert.equal(failed.p.savingReminder,false);assert.match(failed.p.reminderStatus,/原提醒时间/);
 const late=setup(),saving=late.p.changeReminderLead(60);late.p.initializationRevision++;late.p.reminderStatus='new';late.resolve();await saving;
 assert.equal(late.p.reminderLeadMinutes,10);assert.equal(late.p.savingReminder,true);assert.equal(late.p.reminderStatus,'new');
 const invalid=setup();for(const value of [0,7,-1,Infinity])await invalid.p.changeReminderLead(value);assert.equal(invalid.calls.length,0);
});

test('storage failure retains the previous favorite and permits a successful retry',async()=>{
 const l=setup(),pending=l.p.changeFavorite('driver','a');l.reject(Error('disk full'));await pending;
 assert.equal(l.p.favoriteDriver,'old-driver');assert.equal(l.p.savingFavorite,false);assert.match(l.p.feedback,/未保存.*原选择/);
 l.p.settings.save=async()=>{};await l.p.changeFavorite('driver','b');assert.equal(l.p.favoriteDriver,'b');
});

test('late success or failure cannot change replacement page state, and unavailable choices never start storage',async()=>{
 for(const fail of [false,true]){
  const l=setup(),pending=l.p.changeFavorite('driver','a');l.p.initializationRevision++;
  Object.assign(l.p,{favoriteDriver:'replacement',savingFavorite:true,feedback:'new operation'});
  fail?l.reject(Error('late error')):l.resolve();await pending;
  assert.equal(l.p.favoriteDriver,'replacement');assert.equal(l.p.savingFavorite,true);assert.equal(l.p.feedback,'new operation');assert.equal(l.contexts,1);
 }
 const l=setup();await l.p.changeFavorite('driver','missing');l.p.ready=false;await l.p.changeFavorite('team','t');
 l.p.ready=true;l.p.pageAlive=false;await l.p.changeFavorite('driver','a');assert.equal(l.calls.length,0);assert.equal(l.contexts,0);
});
