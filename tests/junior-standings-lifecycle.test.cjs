// Real component async methods with repository boundaries replaced; no native UI claims.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const text=fs.readFileSync('entry/src/main/ets/components/JuniorStandingsView.ets','utf8');
function method(name){const start=text.search(new RegExp(`^  (?:private )?(?:async )?${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0,name);
 const open=text.indexOf('{',start);let end=open+1,depth=1;for(;depth;end++){if(text[end]==='{')depth++;else if(text[end]==='}')depth--;}return text.slice(start,end);}
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
const flush=()=>new Promise(resolve=>setImmediate(resolve));
function setup(){const ctx=vm.createContext({PrivacyAccess:{networkAllowed(){return true;},links(){return{statementUrl:'',agreementUrl:'',available:false,hint:''};},subscribe(){return Promise.resolve(undefined);},unsubscribe(){}},DataRateLimitError:class extends Error{},JuniorStandings:{isArchive:()=>true,valid:()=>true}});
 vm.runInContext(stripTypeScriptTypes('class Page {'+['aboutToAppear','aboutToDisappear','current','reload','loadCache','refresh'].map(method).join('\n')+'}',{mode:'strip'}),ctx);
 const C=vm.runInContext('Page',ctx),p=new C(),calls={reads:[],refreshes:[],updated:[]};
 const read=deferred(),refresh=deferred();
 Object.assign(p,{alive:false,revision:0,series:'F2',season:2026,table:1,loading:false,syncing:false,comparing:false,message:'',
  getUIContext:()=>({getHostContext:()=>({})}),
  repository:{cacheMessage:'cached source',async initialize(){},read(...args){calls.reads.push(args);return read.promise;},refresh(...args){calls.refreshes.push(args);return refresh.promise;}},
  onUpdated:(...args)=>calls.updated.push(args)});
 return{p,calls,read,refresh};
}

test('junior cache loads ignore replaced seasons, drop late failures after exit and can recover on reentry',async()=>{
 const l=setup();l.p.aboutToAppear();await flush();l.p.aboutToDisappear();l.p.message='replacement';l.read.reject(Error('late read'));await flush();
 assert.equal(l.p.message,'replacement');assert.equal(l.p.comparing,false);
 const f=setup();f.p.aboutToAppear();await flush();f.read.reject(Error('read unavailable'));await flush();
 assert.match(f.p.message,/本地积分暂不可用/);assert.equal(f.p.loading,false);
 f.p.repository.read=async()=>({series:'F3',season:2026});f.p.series='F3';f.p.reload();await flush();assert.equal(f.p.snapshot.series,'F3');assert.equal(f.p.loading,false);
});

test('late junior refreshes cannot publish widget updates, reset another view lock or change its feedback',async()=>{
 for(const fail of [false,true]){
  const l=setup();l.p.alive=true;l.p.snapshot={series:'F2',season:2026};const pending=l.p.refresh();
  l.p.aboutToDisappear();l.p.message='new view';l.p.syncing=true;
  fail?l.refresh.reject(Error('late offline')):l.refresh.resolve({series:'F2',season:2026,round:13});await pending;
  assert.equal(l.p.snapshot.round,undefined);assert.equal(l.p.message,'new view');assert.equal(l.p.syncing,true);assert.equal(l.calls.updated.length,0);
  const count=l.calls.refreshes.length;l.p.reload();await l.p.refresh();assert.equal(l.calls.refreshes.length,count);
 }
});

test('healthy junior refreshes commit the pinned series and preserve cached points on a recoverable failure',async()=>{
 const l=setup();l.p.alive=true;const pending=l.p.refresh();l.refresh.resolve({series:'F2',season:2026,round:13});await pending;
 assert.deepEqual(l.calls.updated,[['F2',2026]]);assert.equal(l.p.syncing,false);assert.equal(l.p.snapshot.round,13);
 const f=setup();f.p.alive=true;const cached={round:12};f.p.snapshot=cached;const failed=f.p.refresh();f.refresh.reject(Error('offline'));await failed;
 assert.equal(f.p.snapshot,cached);assert.match(f.p.message,/保留上次积分/);assert.equal(f.p.syncing,false);
});

test('Settings retains every junior classification source without an inline outbound action', () => {
  assert.doesNotMatch(text, /\.openLink\(/);
  const raw = 'entry/src/main/resources/rawfile/source-library/';
  const groups = JSON.parse(fs.readFileSync(raw + 'index.json', 'utf8'));
  const group = groups.find(item => item.name === '逐站积分与冠军');
  const records = JSON.parse(fs.readFileSync(raw + group.file, 'utf8'));
  const sources = new Set(records.map(row => row.url));
  const archive = JSON.parse(fs.readFileSync('tools/junior-standings/historical-season-tables.json', 'utf8'));
  for (const season of archive) {
    assert.ok(sources.has(season.sourceUrl));
    assert.ok(sources.has(season.teamSourceUrl));
  }
});
