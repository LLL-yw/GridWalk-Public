// Actual foreground observer; SDK/network events replaced. This is not device connectivity evidence.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/common/NetworkController.ets','utf8').replace(/^import .*;\r?$/gm,'');
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const deferred=()=>{let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return{promise,resolve,reject};};
function runtime(sdk={}){
 const context=vm.createContext({console:{warn(){}},setTimeout,clearTimeout,...sdk});
 vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 return vm.runInContext('({NetworkController,NativeNetworkSensor})',context);
}
function sensor(){
 const s={available:true,reads:0,creates:0,registers:0,closes:0,active:0,maxActive:0,observations:[],supportedValue:true,closeErrors:[],registerError:undefined,
  supported(){return this.supportedValue;},
  create(changed){this.creates++;const index=this.creates;const observation={changed,registered:false,
   async register(){s.registers++;if(s.registerGate&&index===1)await s.registerGate.promise;
    if(s.registerError){const e=s.registerError;s.registerError=undefined;throw e;}
    this.registered=true;s.maxActive=Math.max(s.maxActive,++s.active);},
   async close(){s.closes++;if(s.closeErrors.length)throw s.closeErrors.shift();if(this.registered){s.active--;this.registered=false;}}};
   this.observations.push(observation);return observation;
  },
  async hasDefaultNet(){this.reads++;return this.read?this.read(this.reads):this.available;}
 };return s;
}

test('default-network reads distinguish loss of another transport from offline and never probe HTTP',async()=>{
 const {NetworkController:C}=runtime(),s=sensor(),c=new C(s),states=[];c.start(value=>states.push(value));await tick();
 assert.equal(states.at(-1),'online');s.observations[0].changed();await tick();assert.equal(states.at(-1),'online');
 s.available=false;s.observations[0].changed();await tick();assert.equal(states.at(-1),'offline');
 s.available=true;s.observations[0].changed();await tick();assert.equal(states.at(-1),'online');
 c.stop();await tick();const reads=s.reads,length=states.length;s.observations[0].changed();await tick();
 assert.equal(s.reads,reads);assert.equal(states.length,length);assert.equal(s.active,0);
});

test('event bursts coalesce a pending read and suppress a result already invalidated by a newer event',async()=>{
 const {NetworkController:C}=runtime(),s=sensor(),c=new C(s),gate=deferred(),states=[];
 s.read=count=>count===1?gate.promise:true;c.start(value=>states.push(value));await tick();
 s.observations[0].changed();s.observations[0].changed();assert.equal(s.reads,1);
 gate.resolve(false);await tick();assert.equal(s.reads,2);assert.equal(states.includes('offline'),false);assert.equal(states.at(-1),'online');
 c.stop();await tick();
});

test('stop and immediate restart cannot leak old callbacks or old read results into the new listener',async()=>{
 const {NetworkController:C}=runtime(),s=sensor(),c=new C(s),gate=deferred(),old=[],next=[];
 s.read=count=>count===1?gate.promise:true;c.start(value=>old.push(value));await tick();
 c.stop();c.start(value=>next.push(value));await tick();s.observations[0].changed();gate.resolve(false);await tick();
 assert.equal(old.includes('offline'),false);assert.equal(next.at(-1),'online');assert.equal(s.creates,2);assert.equal(s.maxActive,1);
 c.stop();await tick();assert.equal(s.active,0);
});

test('stopping during native registration cleans the late observer before starting another registration',async()=>{
 const {NetworkController:C}=runtime(),s=sensor(),c=new C(s),states=[];s.registerGate=deferred();
 c.start(()=>{});await tick();c.start(()=>{});assert.equal(s.creates,1);
 c.stop();c.start(value=>states.push(value));s.registerGate.resolve();await tick();
 assert.equal(s.creates,2);assert.equal(s.closes,1);assert.equal(s.maxActive,1);assert.equal(states.at(-1),'online');
 c.stop();await tick();
});

test('failed unregister retains its handle and blocks replacement until cleanup can actually succeed',async()=>{
 const {NetworkController:C}=runtime(),s=sensor(),c=new C(s),states=[];c.start(value=>states.push(value));await tick();
 s.closeErrors=[Error('service unavailable'),Error('still unavailable')];c.stop();await tick();c.start(value=>states.push(value));await tick();
 assert.equal(s.creates,1);assert.equal(s.active,1);assert.equal(states.at(-1),'unknown');
 c.start(value=>states.push(value));await tick();assert.equal(s.creates,2);assert.equal(s.maxActive,1);assert.equal(states.at(-1),'online');
 c.stop();await tick();assert.equal(s.active,0);
});

test('unsupported, denied registration and failed reads stay unknown and recover without a false offline claim',async()=>{
 const {NetworkController:C}=runtime(),s=sensor(),c=new C(s),states=[];s.supportedValue=false;c.start(value=>states.push(value));await tick();
 assert.equal(s.creates,0);s.supportedValue=true;s.registerError=Object.assign(Error('denied'),{code:201});c.start(value=>states.push(value));await tick();
 assert.equal(s.closes,1);assert.equal(states.at(-1),'unknown');
 s.read=()=>Promise.reject(Error('read unavailable'));c.start(value=>states.push(value));await tick();assert.equal(states.at(-1),'unknown');
 s.read=()=>true;s.observations.at(-1).changed();await tick();assert.equal(states.at(-1),'online');assert.equal(states.includes('offline'),false);
 c.stop();await tick();
});

test('native adapter binds documented events, reads default network and treats already-unregistered as clean',async()=>{
 const hooks={};let reads=0,registered=0,closed=0,available=false;
 const connection={createNetConnection(){return{on(name,callback){hooks[name]=callback;},register(callback){registered++;callback(undefined);},
  unregister(callback){closed++;callback({code:2101007});}};},async hasDefaultNet(){reads++;return available;}};
 const {NetworkController:C}=runtime({connection,canIUse:()=>true}),c=new C(),states=[];c.start(value=>states.push(value));await tick();
 assert.deepEqual(Object.keys(hooks).sort(),['netAvailable','netLost','netUnavailable']);assert.equal(registered,1);assert.equal(states.at(-1),'offline');
 available=true;hooks.netLost({netId:123});await tick();assert.equal(states.at(-1),'online');assert.equal(reads,2);
 c.stop();await tick();assert.equal(closed,1);
});

test('a stalled default-network read expires and a later event recovers without accepting its late result',async()=>{
 const timers=new Map();let id=0;
 const {NetworkController:C}=runtime({setTimeout(callback,delay){assert.equal(delay,5000);timers.set(++id,callback);return id;},clearTimeout(key){timers.delete(key);}});
 const s=sensor(),c=new C(s),gate=deferred(),states=[];s.read=count=>count===1?gate.promise:true;
 c.start(value=>states.push(value));await tick();const callback=timers.values().next().value;callback();await tick();
 assert.equal(states.at(-1),'unknown');s.observations[0].changed();await tick();assert.equal(states.at(-1),'online');
 gate.resolve(false);await tick();assert.equal(states.at(-1),'online');assert.equal(timers.size,0);c.stop();await tick();
});
