// Execute the actual ability with narrow SDK boundaries; not window or device evidence.
const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');
const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
function ability(){
 const storage=new Map();const context=vm.createContext({console:{warn(){},error(){}},UIAbility:class {},window:{AvoidAreaType:{TYPE_SYSTEM:0,TYPE_CUTOUT:1}},
  formInfo:{FormParam:{IDENTITY_KEY:'systemFormId'}},AppStorage:{get:key=>storage.get(key),setOrCreate:(key,value)=>storage.set(key,value)}});
 const source=fs.readFileSync('entry/src/main/ets/entryability/EntryAbility.ets','utf8').replace(/^import .*;\r?$/gm,'').replace('export default class','class');
 vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}),context);
 const C=vm.runInContext('EntryAbility',context);return{value:new C(),storage};
}
test('native wants retain string form identities and ignore numeric or object fields without coercion',()=>{
 const l=ability();const id='9223372036854775807';l.value.onNewWant({parameters:{kind:'driver',entityId:'norris',systemFormId:id}},{});
 assert.equal(l.storage.get('launchFormId'),id);assert.equal(l.storage.get('launchEntityId'),'norris');
 l.value.onNewWant({parameters:{kind:'sessions',entityId:{untrusted:true},formId:9223372036854776000}},{});
 assert.equal(l.storage.get('launchFormId'),'');assert.equal(l.storage.get('launchEntityId'),'');
 const revision=l.storage.get('launchRevision');l.value.onNewWant({parameters:{kind:{},formId:{}}},{});
 assert.equal(l.storage.get('launchRevision'),revision);
 l.value.onNewWant({parameters:{formId:id}},{});assert.equal(l.storage.get('launchKind'),'');assert.equal(l.storage.get('launchFormId'),id);
});

test('page content still loads if window acquisition or optional immersive decorations fail',async()=>{
 for(const failure of ['window','layout','bars','async-layout','async-bars','none']){
  const l=ability();const calls=[];const stage={getMainWindowSync(){
   if(failure==='window')throw Error('window unavailable');
   return{setWindowLayoutFullScreen(){calls.push('layout');if(failure==='layout')throw Error('sync layout');return failure==='async-layout'?Promise.reject(Error('async layout')):Promise.resolve();},
    setWindowSystemBarProperties(){calls.push('bars');if(failure==='bars')throw Error('sync bars');return failure==='async-bars'?Promise.reject(Error('async bars')):Promise.resolve();}};
  },loadContent(page,done){calls.push(page);done({code:0});}};
  l.value.onWindowStageCreate(stage);await new Promise(resolve=>setImmediate(resolve));
  assert.equal(calls.filter(x=>x==='pages/Index').length,1,failure);
  if(failure==='layout')assert.ok(calls.includes('bars'));
 }
});


test('top clearance follows the lower edge of the status bar or cutout and updates on window changes', () => {
 const runtime = ability(); let listener, released, cutout = { top: 5, height: 82 };
 const win = {
  getWindowAvoidArea: type => ({ topRect: type === 0 ? { top: 0, height: 72 } : cutout }),
  on: (event, cb) => { if (event === 'avoidAreaChange') listener = cb; },
  off: (_, cb) => { released = cb; },
  setWindowLayoutFullScreen: async () => {}, setWindowSystemBarProperties: async () => {}
 };
 runtime.value.onWindowStageCreate({ getMainWindowSync: () => win, loadContent: (_, cb) => cb({code:0}) });
 assert.equal(runtime.storage.get('contentTopPx'), 87);
 cutout = { top: 1000, height: 0 }; listener();
 assert.equal(runtime.storage.get('contentTopPx'), 72);
 runtime.value.onWindowStageDestroy(); assert.equal(released, listener);
});
