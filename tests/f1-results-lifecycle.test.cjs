// Real component methods with repository boundaries replaced; not native ArkUI evidence.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/components/F1ResultsView.ets','utf8');
function method(name){
 const start=source.search(new RegExp(`^  (?:private )?(?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));
 assert.ok(start>=0,name);let end=source.indexOf('{',start)+1,depth=1;
 for(;depth&&end<source.length;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;}
 assert.equal(depth,0);return source.slice(start,end);
}
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
const tick=()=>new Promise(resolve=>setImmediate(resolve));
function setup(repository){
 const context=vm.createContext({PrivacyAccess:{networkAllowed(){return true;},links(){return{statementUrl:'',agreementUrl:'',available:false,hint:''};},subscribe(){return Promise.resolve(undefined);},unsubscribe(){}},console,DataRateLimitError:class extends Error {publicMessage(){return '限流';}}});
 const insights=fs.readFileSync('entry/src/main/ets/domain/F1ResultInsights.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(insights,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 const methods=['current','reload','loadCache','refresh','aboutToDisappear','onSprintChanged','kinds','classificationLabel'].map(method).join('\n');
 vm.runInContext(stripTypeScriptTypes(`class Results {${methods}}`,{mode:'strip'}),context);
 const C=vm.runInContext('Results',context);const page=new C();
 Object.assign(page,{alive:true,revision:0,season:2025,round:24,kind:'race',circuitId:'yas_marina',realData:true,
  snapshot:undefined,loading:false,syncing:false,message:'',query:'',initializing:Promise.resolve(),repository});
 page.sharePanel={dispose(){}};
 return page;
}

test('opening and changing a result tab only read local cache; demo cannot fetch',async()=>{
 const calls=[];const page=setup({async read(...args){calls.push(args);},async refresh(){throw Error('unexpected HTTP');}});
 page.comparing=true;page.reload();await tick();assert.equal(page.loading,false);assert.equal(calls.length,1);assert.equal(page.comparing,false);
 page.kind='qualifying';page.reload();await tick();assert.equal(calls[1][2],'qualifying');
 page.realData=false;page.reload();await page.refresh();assert.equal(calls.length,2);assert.match(page.message,/演示/);
 page.kind='sprint';page.hasSprint=false;page.onSprintChanged();assert.equal(page.kind,'race');
});

test('late cache responses cannot show a previously selected race or a closed component',async()=>{
 const gates=[deferred(),deferred()];let reads=0;const page=setup({async read(){return gates[reads++].promise;}});
 page.reload();await tick();page.round=23;page.reload();await tick();
 gates[1].resolve({round:23});await tick();assert.equal(page.snapshot.round,23);
 gates[0].resolve({round:24});await tick();assert.equal(page.snapshot.round,23);
 const closing=deferred();page.repository={async read(){return closing.promise;}};page.reload();await tick();
 page.aboutToDisappear();closing.resolve({round:23});await tick();assert.equal(page.snapshot,undefined);
});

test('refresh completion from an old selection or closed component cannot replace active UI',async()=>{
 const gate=deferred();let refreshes=0;
 const page=setup({async refresh(){refreshes++;return gate.promise;},async read(){return{round:23};}});
 const pending=page.refresh();assert.equal(page.syncing,true);page.round=23;page.reload();await tick();
 gate.resolve({round:24});await pending;assert.equal(page.snapshot.round,23);assert.equal(page.syncing,false);
 const second=deferred();page.repository.refresh=async()=>second.promise;
 const closing=page.refresh();page.aboutToDisappear();second.resolve({round:22});await closing;
 assert.equal(page.snapshot.round,23);assert.equal(refreshes,1);
});

test('cache failure leaves manual recovery available and failed refresh preserves data and its timestamp',async()=>{
 let fail=true;const page=setup({async read(){throw Error('read unavailable');},
  async refresh(){if(fail)throw Error('offline');return{fetchedAt:'2026-11-06T16:04:30.366Z'};}});
 page.reload();await tick();assert.equal(page.loading,false);assert.match(page.message,/本地赛果/);
 fail=false;await page.refresh();assert.equal(page.snapshot.fetchedAt,'2026-11-06T16:04:30.366Z');
 fail=true;await page.refresh();assert.match(page.message,/保留缓存/);assert.equal(page.snapshot.fetchedAt,'2026-11-06T16:04:30.366Z');
 assert.equal(page.syncing,false);assert.equal(page.classificationLabel({position:20,positionText:'R'}),'R');
 assert.equal(page.classificationLabel({position:undefined,positionText:''}),'—');
});
