const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
function layer({short=false,writeError=false,uriError=false,listError=false}={}){
 const state={opened:[],closed:[],removed:[],written:[]};const now=1793952000000;const cache='/data/harf1/cache';
 const uuid='12345678-1234-1234-1234-123456789abc';
 const names=[`harf1-weekend-${now-86400001}-${uuid}.ics`,`harf1-weekend-${now-1000}-${uuid}.ics`,
 `harf1-weekend-${now+1000}-${uuid}.ics`,'user-calendar.ics','../harf1-weekend-1-'+uuid+'.ics','harf1-weekend-1-fake.ics'];
 const context=vm.createContext({console,util:{generateRandomUUID:()=>uuid,TextEncoder:class{encodeInto(text){return new TextEncoder().encode(text);}}},
  fileUri:{getUriFromPath(path){if(uriError)throw Error('uri unavailable');return 'file://'+path;}},
  fileIo:{OpenMode:{READ_WRITE:1,CREATE:2,TRUNC:4},listFileSync(){if(listError)throw Error('list failed');return names;},
   openSync(path){state.opened.push(path);return{fd:7};},writeSync(fd,buffer){assert.equal(fd,7);if(writeError)throw Error('disk full');state.written.push(Buffer.from(buffer));return buffer.byteLength-(short?1:0);},
   closeSync(file){state.closed.push(file.fd);},unlinkSync(path){state.removed.push(path);}}});
 const source=fs.readFileSync('entry/src/main/ets/common/CalendarExportFile.ets','utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 return{C:vm.runInContext('CalendarExportFile',context),state,now,cache,names};
}
test('native file sharing writes exact UTF-8, closes its handle and retains the new file for the receiver',()=>{
 const {C,state,now,cache,names}=layer();const text='BEGIN:VCALENDAR\r\n中文🏁\r\nEND:VCALENDAR\r\n';
 const uri=C.write({cacheDir:cache},text,now);assert.ok(uri.startsWith('file://'+cache+'/harf1-weekend-'));
 assert.equal(state.written[0].toString('utf8'),text);assert.deepEqual(state.closed,[7]);
 assert.deepEqual(state.removed,[cache+'/'+names[0]]);assert.equal(state.removed.includes(state.opened[0]),false);
});
test('partial writes, disk failures and URI failures close and remove only their own failed export',()=>{
 for(const option of [{short:true},{writeError:true},{uriError:true}]){
  const {C,state,now,cache,names}=layer(option);assert.throws(()=>C.write({cacheDir:cache},'日历',now));
  assert.deepEqual(state.closed,[7]);assert.deepEqual(state.removed,[cache+'/'+names[0],state.opened[0]]);
 }
});
test('optional cleanup failure does not block export, while oversized or empty data never opens a file',()=>{
 const {C,state,now,cache}=layer({listError:true});assert.ok(C.write({cacheDir:cache},'正常',now));assert.equal(state.removed.length,0);
 for(const text of ['', '汉'.repeat(100000)])assert.throws(()=>C.write({cacheDir:cache},text,now),/大小无效/);
 assert.equal(state.opened.length,1);
});
