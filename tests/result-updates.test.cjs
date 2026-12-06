const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');

test('numbered FIA amendments replace exactly one junior session, including removed rows and withdrawn times after restart', async () => {
  const read=name=>fs.readFileSync('entry/src/main/ets/'+name+'.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/^export /gm,'');
  const source=['domain/JuniorFiaRevision','domain/SeriesMeeting','data/ResultUpdates'].map(read).join('\n');
  for (const [series,year,venue,session,document] of [
    ['f2',2026,'lusail','feature-race','race_2_feature_final_classification'],
    ['f2',2026,'lusail','practice','free_practice_-_classification'],
    ['f3',2025,'monza','qualifying-a','qualifying_-_group_a_-_final_classification'],
    ['f3',2026,'madrid','feature-race-2','race_3_feature_2_-_final_classification']]) {
    for (const kind of (session.includes('race')?['series','practice']:['practice'])) {
      const scope=kind+'/'+series+'/'+year, key=kind==='series'?[series,year,venue,session].join(':'):[series,year,venue].join('-');
      const field=kind==='series'?'classification':'rows';
      const prefix='https://www.fia.com/system/files/decision-document/'+year+'_'+venue+'_event_-_'+series+'_';
      const rows=[{position:'1',drivers:'A',time:'1:02',laps:8,points:25},{position:'2',drivers:'B',gap:'+1',laps:8}];
      const base={round:9,date:year+'-09-04',source:prefix+document+'.pdf',fiaDocument:38,fiaPublishedAt:1790000000,
        classificationStatus:'final',sessionKey:session,[field]:rows};
      if(kind==='series') Object.assign(base,{id:key,status:'completed',sessions:[{id:session}],calendarSource:'https://www.fiaformula'+series.slice(1)+'.com/en/racing/'+year+'/'+venue});
      const amendment={...base,source:prefix+document.replace(/(final_)?classification$/,'amended_$1classification_v2')+'.pdf',fiaDocument:42,[field]:[{position:'1',drivers:'A'}]};
      const wrap=item=>kind==='series'?item:[item];
      const season=item=>JSON.stringify(kind==='series'?{events:[item]}:{[key]:[item]});
      let stored='', reported, reply;
      const bindings={PrivacyAccess:{networkAllowed:()=>true},util:{TextDecoder:class{decodeToString(v){return v.toString()}}},
        SeriesMeetingCache:{async read(){return stored?{body:stored}:undefined;},async replacePatch(_,k,before,next){assert.equal(before,stored); stored=next;return true;}},
        GridWalkHttp:{async resultChanges(){return {responseCode:200,result:JSON.stringify({scope,changes:[reply]})};}}};
      const create=()=>vm.runInNewContext(stripTypeScriptTypes(source)+'; ResultUpdates',{...bindings});
      const ctx={resourceManager:{async getRawFileContent(){return Buffer.from(JSON.stringify({[scope]:{[key]:'a'.repeat(64)}}));}}};
      let app=create();
      const fetch=async(item,version,network=true)=>{
        reply={key,version:version.repeat(64),value:wrap(item)};
        await app.load(ctx,scope,season(base),network,b=>{const data=JSON.parse(b);reported=kind==='series'?data.events[0]:data[key][0];},()=>true);
      };
      await fetch(amendment,'b'); assert.deepEqual(reported[field],amendment[field],scope+' '+session);
      for (const [i,invalid] of [base,{...base,fiaDocument:58,source:base.source.replace('_'+venue+'_','_baku_')},
        {...base,fiaDocument:59,source:base.source.replace('www.fia.com','not-fia.example')},
        {...base,fiaDocument:60,classificationStatus:'provisional'},
        {...base,fiaDocument:61,source:base.source.replace(document,'race_1_sprint_-_final_classification')},
        {...base,fiaDocument:62,date:year+'-09-05'}, {...amendment,[field]:rows}].entries()) {
        await fetch(invalid, String(i+1));
        assert.deepEqual(reported[field],amendment[field],key+' ignores invalid revision '+i);
        assert.equal(reported.fiaDocument,42);
      }
      const reissued={...amendment,fiaPublishedAt:amendment.fiaPublishedAt+60,[field]:[{position:'1',drivers:'B'}]};
      await fetch(reissued,'d');assert.deepEqual(reported[field],reissued[field]);
      await fetch({...amendment,source:amendment.source.replace('_v2.pdf','_v1.pdf'),fiaPublishedAt:amendment.fiaPublishedAt+120},'e');
      assert.deepEqual(reported[field],reissued[field]);
      app=create();await fetch(base,'f',false);assert.deepEqual(reported[field],reissued[field]);assert.equal(reported.fiaDocument,42);
    }
  }
});

test('reviewed event replacements survive offline reloads and withdraw published times and finishes', async () => {
  for (const series of ['f3','wec']) {
    const scope = `series/${series}/2020`, id = 'round', version = 'a'.repeat(64);
    const drivers = [{position:1,number:'1',drivers:['A'],time:'1:02',gap:'',laps:20},
      {position:2,number:'2',drivers:['B'],time:'1:04',gap:'+2',laps:20}];
    const first = {id, date:'2020-05-11', status:'completed', startAtUtc:'2020-05-11T16:00:00Z',
      classification:drivers, qualifyingClassification:drivers, manufacturerPointsSource:'timing'};
    const other = {...first, id:'other'};
    const base = JSON.stringify({series,season:2020,source:'timing',events:[first,other]});
    const corrected = {id,date:first.date,status:'completed',classification:[{position:1,number:'2',drivers:['B'],laps:20}]};
    const sameFinish = {...first}; delete sameFinish.manufacturerPointsSource;
    let store = '', requests = 0, writes = 0, notices = 0, shown, keys, removed;
    let revision = {key:id,reviewed:true,version:'e'.repeat(64),value:first};
    const env = {util:{TextDecoder:class {decodeToString(data){return data.toString();}}},PrivacyAccess:{networkAllowed:()=>true},
      GridWalkHttp:{async resultChanges(_,known){requests++;return {responseCode:200,result:JSON.stringify({scope,
        changes:known[id]===revision.version?[]:[revision]})};}},
      SeriesMeetingCache:{async read(){return store?{body:store}:undefined;},async replacePatch(_,key,old,next){
        assert.equal(old,store);store=next;writes++;return true;}}};
    const ctx={resourceManager:{async getRawFileContent(){return Buffer.from(JSON.stringify({[scope]:{[id]:version,other:version}}));}}};
    const code=['domain/DriverDirectory','domain/JuniorRaceTiming','domain/CachedManufacturerEvidence','data/ResultUpdates'].map(name =>
      fs.readFileSync('entry/src/main/ets/'+name+'.ets','utf8').replace(/^import .*;\r?$/gm,'')).join('\n');
    const restart=()=>vm.runInNewContext(stripTypeScriptTypes(code).replace(/\bexport\s+/g,'')+';ResultUpdates',{...env});
    let updates=restart(); updates.onSaved=()=>notices++;
    const load=(online, visit=false)=>updates.load(ctx,scope,base,online,(body,reviewed)=>{
      shown=JSON.parse(body);keys=Array.from(reviewed);
    },(_,withdrawn,reviewed)=>{removed=Array.from(withdrawn);return withdrawn.every(key=>reviewed.includes(key));},visit);
    await load(true);
    assert.deepEqual(shown.events,[first,other]); assert.deepEqual(keys,[id]); assert.equal(notices,1);
    revision={key:id,reviewed:true,version:'b'.repeat(64),value:corrected};
    await load(true);
    assert.deepEqual(shown.events,[corrected,other]); assert.deepEqual(keys,[id]);
    await load(true,true); assert.equal(requests,2); assert.equal(writes,2);
    updates=restart(); updates.onSaved=()=>notices++;
    await load(false); assert.deepEqual(shown.events,[corrected,other]); assert.deepEqual(keys,[id]);
    revision={key:id,reviewed:true,version:'c'.repeat(64),value:sameFinish};
    await load(true); assert.deepEqual(shown.events,[sameFinish,other]);
    revision={key:id,reviewed:true,version:'d'.repeat(64),deleted:true};
    await load(true); assert.deepEqual(shown.events,[other]); assert.deepEqual(removed,[id]); assert.deepEqual(keys,[id]);
    await load(false); assert.deepEqual(shown.events,[other]); assert.deepEqual(removed,[id]); assert.deepEqual(keys,[id]);
    assert.equal(notices,4); assert.equal(writes,4);
  }
});

test('a completed race and a revised result survive an offline restart without rewriting the bundled season',async () => {
  const a='a'.repeat(64), b='b'.repeat(64), c='c'.repeat(64);
  const scope='series/wec/2026';
  const first={id:'one',status:'completed',classification:[{position:1,name:'A'}]};
  const base=JSON.stringify({series:'wec',events:[first]});
  const second={id:'two',status:'completed',classification:[{position:1,name:'B'}]};
  const fixed={...second,classification:[{position:1,name:'C'}]};
  let stored='', writes=0, online=true, response=[];
  let announced;
  const layer=vm.createContext({util:{TextDecoder:class {decodeToString(bytes){return new TextDecoder().decode(bytes)}}}, PrivacyAccess:{networkAllowed:()=>online},
    GridWalkHttp:{async resultChanges(_,known) { announced={...known}; return {responseCode:200,result:JSON.stringify({scope,changes:response})}; }},
    SeriesMeetingCache:{async read(){return stored?{body:stored}:undefined;}, async replacePatch(_,key,prior,next){
      assert.equal(prior,stored);stored=next;writes++;return true;
    }}});
  const code=['domain/CachedManufacturerEvidence','data/ResultUpdates'].map(file =>
    fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'')).join('\n');
  vm.runInContext(stripTypeScriptTypes(code).replace(/\bexport\s+/g,''),layer);
  const updates=vm.runInContext('ResultUpdates',layer);
  const ctx={resourceManager:{async getRawFileContent(){return Buffer.from(JSON.stringify({[scope]:{one:a}}));}}};
  let view;
  const open=()=>updates.load(ctx,scope,base,true,x=>{view=JSON.parse(x)},()=>true);
  await open(); assert.equal(writes,0);assert.equal(announced.one,a);
  response=[{key:'two',version:b,value:second}];await open();
  assert.equal(view.events[1].classification[0].name,'B');assert.equal(writes,1);
  response=[];await open();assert.equal(writes,1);assert.equal(announced.two,b);
  response=[{key:'two',version:c,value:fixed}];await open();assert.equal(writes,2);
  online=false;await open();assert.equal(view.events[1].classification[0].name,'C');
  const record = JSON.parse(stored); assert.equal(record.format,2);
  assert.equal(record.rows.two.value.classification[0].name,'C');
  online=true; response=[{key:'two',version:a,deleted:true}];await open();
  assert.deepEqual(view.events.map(e=>e.id),['one']);
  online=false;await open();assert.equal(view.events.length,1);
});


test('an early race or qualifying patch cannot erase the other classification', () => {
  const layer = vm.createContext({});
  const code = fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets', 'utf8').replace(/^import .*;\r?$/gm, '');
  vm.runInContext(stripTypeScriptTypes(code).replace(/\bexport\s+/g, ''), layer);
  const merge = vm.runInContext('retainResults', layer);
  const previous = {status:'completed', classification:[{position:1}], qualifyingClassification:[]};
  const revised = {status:'scheduled', classification:[], qualifyingClassification:[{position:2}]};
  const result = merge('series/fe/2026', 'round-one', previous, revised);
  assert.deepEqual(result.classification, previous.classification);
  assert.equal(result.qualifyingClassification[0].position, 2);
  assert.equal(result.status, 'completed');
});

test('a shorter final classification replaces a provisional podium and cannot be reverted by an older provisional order', () => {
  const code = fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets','utf8').replace(/^import .*;$/gm,'').replace(/^export /gm,'');
  const merge = vm.runInNewContext(stripTypeScriptTypes(code) + '; retainResults');
  const pending = {id:'r1',status:'completed',classificationStatus:'provisional',classification:[{name:'A'},{name:'B'},{name:'C'},{name:'D'}]};
  const final = {...pending,classificationStatus:'final',classification:[{name:'B'},{name:'C'},{name:'D'}]};
  for (const series of ['f2','f3','fe','indycar','wec']) {
    const scope = 'series/'+series+'/2026';
    const fixed = merge(scope,'r1',pending,final);
    assert.deepEqual(Array.from(fixed.classification,r=>r.name),['B','C','D']);
    assert.equal(merge(scope,'r1',fixed,pending).classification[0].name,'B');
  }
});

test('a partial qualifying update keeps the published stage clocks and their source', () => {
  const code = fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/^export /gm,'');
  const merge = vm.runInNewContext(stripTypeScriptTypes(code) + '; retainResults');
  const scope = 'series/fe/2016-2017';
  const previous = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-fe-2016-2017.json')).events.find(e=>e.round===4);
  const partial = {...previous, qualifyingSource:undefined, qualifyingClassification:previous.qualifyingClassification.map(r=>({
    position:r.position, number:r.number, drivers:r.drivers, team:r.team
  }))};
  const retained = merge(scope,previous.id,previous,partial);
  assert.equal(retained.qualifyingClassification[0].superPole, '1:02.867');
  assert.equal(retained.qualifyingSource, previous.qualifyingSource);
  const blank = merge(scope,previous.id,previous,{...partial, qualifyingClassification:[]});
  assert.equal(blank.qualifyingSource, previous.qualifyingSource);
  const revised = {...partial, qualifyingClassification:partial.qualifyingClassification.map((r,i)=>i ? r : {...r,time:'1:02.700'})};
  assert.equal(merge(scope,previous.id,previous,revised).qualifyingClassification[0].superPole, undefined);
  const wet = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-fe-2024-2025.json')).events.find(e=>e.round===11);
  const thin = {...wet,qualifyingClassification:wet.qualifyingClassification.map(r=>({position:r.position,number:r.number,drivers:r.drivers}))};
  const kept = merge('series/fe/2024-2025',wet.id,wet,thin).qualifyingClassification[0];
  assert.equal(kept.group, 'A');
  assert.equal(kept.groupTime, '1:31.305');
});

test('a shorter final junior result sheet replaces its provisional copy and preserves unrelated sessions', () => {
  const source = fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets','utf8').replace(/^import .*;$/gm,'').replace(/^export /gm,'');
  const merge = vm.runInNewContext(stripTypeScriptTypes(source) + '; retainResults');
  const prior = {sessionKey:'feature-race', classificationStatus:'provisional', rows:[{name:'A'},{name:'B'},{name:'C'}]};
  const practice = {sessionKey:'practice',rows:[{name:'C'}]};
  const final = {...prior, classificationStatus:'final', rows:[{name:'B'},{name:'C'}]};
  const next = merge('practice/f2/2026','lusail',[prior,practice],[final]);
  assert.deepEqual(Array.from(next[0].rows, row=>row.name),['B','C']);
  assert.equal(next[1].sessionKey,'practice');
  const late = merge('practice/f2/2026','lusail',next,[prior]);
  assert.equal(late[0].classificationStatus,'final');
});

test('corrected classifications never lend points or time gaps to a different driver or finishing order', () => {
  const source = fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets','utf8').replace(/^import .*;$/gm,'').replace(/^export /gm,'');
  const merge = vm.runInNewContext(stripTypeScriptTypes(source) + '; retainResults');
  const prior = {id:'round',date:'2026-05-10',status:'completed',classification:[
    {position:1,number:'1',drivers:['A'],points:25,laps:50},
    {position:2,number:'2',drivers:['B'],points:18,gap:'+3.1',laps:50},
    {position:3,number:'3',drivers:['C'],points:15,gap:'+5.6',laps:50}
  ]};
  const corrected = {...prior,classification:[
    {position:1,number:'2',drivers:['B']},
    {position:2,number:'1',drivers:['A']},
    {position:3,number:'3',drivers:['Reserve']}
  ]};
  const fixed = merge('series/fe/2026','round',prior,corrected);
  assert.equal(fixed.classification[0].points,undefined);
  assert.equal(fixed.classification[0].gap,undefined);
  assert.equal(fixed.classification[2].laps,undefined);
});

test('cache an incomplete server revision without refreshing cards when the visible event is unchanged', async () => {
  const scope='series/fe/2026', first='a'.repeat(64), second='b'.repeat(64);
  const event={id:'r',date:'2026-03-01',status:'completed',classification:[{number:'1',drivers:['A'],position:1,laps:42}]};
  const base=JSON.stringify({events:[event]});
  let store='', notices=0, writes=0;
  const layer=vm.createContext({
    util:{TextDecoder:class {decodeToString(v){return v.toString();}}},
    PrivacyAccess:{networkAllowed:()=>true},
    SeriesMeetingCache:{async read(){return store?{body:store}:undefined;},async replacePatch(_,key,old,next){store=next;writes++;return true;}},
    GridWalkHttp:{async resultChanges(_,known){return {responseCode:200,result:JSON.stringify({scope,changes:
      known.r===second?[]:[{key:'r',version:second,value:{classification:[],status:'completed',date:event.date,id:'r'}}]})};}}
  });
  const code=['domain/CachedManufacturerEvidence','data/ResultUpdates'].map(file =>
    fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'')).join('\n');
  const updates=vm.runInContext(stripTypeScriptTypes(code).replace(/\bexport\s+/g,'')+'; ResultUpdates',layer);
  updates.onSaved=()=>notices++;
  const ctx={resourceManager:{getRawFileContent:async()=>Buffer.from(JSON.stringify({[scope]:{r:first}}))}};
  for(let i=0;i<2;i++) await updates.load(ctx,scope,base,true,shown=>{
    assert.equal(JSON.parse(shown).events[0].classification[0].laps,42);
  },()=>true);
  assert.equal(JSON.parse(store).rows.r.incomplete,true);
  assert.equal(writes,1);
  assert.equal(notices,0);
});

test('concurrent home and weekend refreshes present the committed revision to both readers and publish cards once', async () => {
  for (const differentReplies of [false,true]) {
    const scope='practice/f2/2026';
    const sheet = name=>[{sessionKey:'practice',source:'https://timing.example/session',rows:[{position:'1',number:'1',drivers:name}]}];
    let stored='',writes=0,notices=0,requests=0,release;
    const together=new Promise(resolve=>{release=resolve;});
    const layer=vm.createContext({util:{TextDecoder:class{decodeToString(v){return v.toString();}}},
      PrivacyAccess:{networkAllowed:()=>true},
      GridWalkHttp:{async resultChanges(){
        const request=++requests;
        if(request===2)release();
        await together;
        const other=differentReplies&&request===2;
        return {responseCode:200,result:JSON.stringify({scope,changes:[{key:'weekend',version:(other?'c':'b').repeat(64),value:sheet(other?'C':'B')}]})};
      }},
      SeriesMeetingCache:{async read(){return stored?{body:stored}:undefined;},async replacePatch(_,key,prior,next){
        if(prior!==stored)return false;
        stored=next;writes++;return true;
      }}
    });
    const source=fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/^export /gm,'');
    const updates=vm.runInContext(stripTypeScriptTypes(source)+';ResultUpdates',layer);
    updates.onSaved=()=>notices++;
    const ctx={resourceManager:{getRawFileContent:async()=>Buffer.from(JSON.stringify({[scope]:{weekend:'a'.repeat(64)}}))}};
    const views=[[],[]];
    await Promise.all(views.map(seen=>updates.load(ctx,scope,JSON.stringify({weekend:sheet('A')}),true,
      body=>seen.push(JSON.parse(body).weekend[0].rows[0].drivers),()=>true)));
    const winner=JSON.parse(stored).rows.weekend.value[0].rows[0].drivers;
    assert.equal(writes,1);
    assert.equal(notices,1);
    assert.deepEqual(views,[['A',winner],['A',winner]]);
  }
});
