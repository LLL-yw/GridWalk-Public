const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const context = vm.createContext({});
for (const file of ['domain/DriverDirectory','domain/ProvisionalPoints','domain/WeekendSessions','domain/RoundWinner',
  'domain/CalendarRoundStatus','domain/JuniorRaceTiming','domain/SeriesMeeting','domain/ClassificationTiming']) {
  const src = fs.readFileSync('entry/src/main/ets/' + file + '.ets','utf8');
  vm.runInContext(stripTypeScriptTypes(src.replace(/^import .*;\r?$/gm,'').replace(/\bexport /g,'')),context);
}
const {regionalRoundWinner,calendarRoundStatus,eventDateLabel,juniorRaceTiming,classificationTiming} = context;
const data = name => JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-' + name + '.json'));

test('Barcelona and Silverstone keep their classified gaps across a thin live update and offline restart', async () => {
  const source = file => stripTypeScriptTypes(fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8')
    .replace(/^import .*;\r?$/gm,'').replace(/\bexport /g,''));
  const season = data('f3-2026');
  const ids = ['f3:2026:wiki:CAT:feature-race','f3:2026:silverstone:feature-race'];
  const races = ids.map(id=>season.events.find(e=>e.id===id));
  let database = '';
  const scope = 'series/f3/2026';
  const wiki = event => ({...event, date:'', source:'https://en.wikipedia.org/wiki/2026_FIA_Formula_3_Championship',
    classification:event.classification.map(row=>({position:row.position,drivers:row.drivers,team:'',number:'',result:row.result}))});
  const changes = races.map(event=>({key:event.id,version:'b'.repeat(64),value:wiki(event)}));
  const layer = vm.createContext({util:{TextDecoder:class{decodeToString(b){return b.toString()}}},
    PrivacyAccess:{networkAllowed:()=>true}, GridWalkHttp:{resultChanges:async()=>({responseCode:200,result:JSON.stringify({scope,changes})})},
    SeriesMeetingCache:{read:async()=>database?{body:database}:undefined,replacePatch:async(_c,_k,_s,v)=>{database=v;return true;}}});
  for(const file of ['domain/DriverDirectory','domain/JuniorRaceTiming','domain/SeriesMeeting','data/ResultUpdates']) vm.runInContext(source(file),layer);
  const updates = vm.runInContext('ResultUpdates',layer);
  const baseline = JSON.stringify({...season,events:races});
  const base = Object.fromEntries(ids.map(id=>[id,'a'.repeat(64)]));
  const host = {resourceManager:{getRawFileContent:async()=>Buffer.from(JSON.stringify({[scope]:base}))}};
  const verify = async online => {
    let shown;
    await updates.load(host,scope,baseline,online,value=>{shown=JSON.parse(value)},()=>true);
    assert.deepEqual(shown.events.map(e=>e.classification[1].gap),['0.740','0.908']);
    assert.equal(shown.events[0].classification[2].gap,'7.110');
  };
  await verify(true);
  const stale=JSON.parse(database);
  for(const event of races) stale.rows[event.id].value=wiki(event);
  database=JSON.stringify(stale);
  await verify(false);
  const same=vm.runInContext('sameJuniorResult',layer);
  assert.ok(same(races[1],{...wiki(races[1]),id:'f3:2026:wiki:SIL:feature-race'}));
});

test('a junior round has a single winner per race with separate sprint and feature results', () => {
  const events = data('f3-2026').events.filter(e=>e.id.startsWith('f3:2026:monaco:'));
  const feature = events.find(e=>e.sessions[0].id === 'feature-race');
  const alias = {...feature,id:'f3:2026:wiki:MON:feature-race',classification:[{...feature.classification[0],drivers:['Brando Badoer']}]};
  const winner = regionalRoundWinner('F3',events.concat(alias)).split('\n');
  assert.equal(winner.length,2);
  assert.ok(winner.includes('主赛 · Brando Badoer'));
  const races = data('f2-2018').events.filter(e=>e.round===1);
  assert.match(regionalRoundWinner('F2',races),/主赛 · .*Norris/i);
  assert.match(regionalRoundWinner('F2',races),/冲刺赛 · .*Markelov/i);
  const wec = data('wec-2026').events[0];
  const crew = regionalRoundWinner('WEC',[wec]);
  assert.match(crew,/#8 车组/);
  wec.classification[0].drivers.forEach(name=>assert.ok(crew.includes(name)));
  assert.equal(regionalRoundWinner('WEC',[{...wec,status:'cancelled'}]),'');
});

test('a reviewed shorter classification replaces the full cached race even with an older venue alias', async () => {
  const season = data('f3-2026');
  const event = season.events.find(e=>e.id==='f3:2026:silverstone:feature-race');
  const alias = {...event, id:'f3:2026:wiki:SIL:feature-race', date:'',source:'https://en.wikipedia.org/wiki/2026_FIA_Formula_3_Championship'};
  const revised = {...event, classification:event.classification.slice(0,2).map(row=>({...row,time:'',gap:''}))};
  const baseline = JSON.stringify({...season,events:[event]});
  const persisted = JSON.stringify({...season,events:[alias]});
  const effective = JSON.stringify({...season,events:[alias,revised]});
  const layer = vm.createContext({util:{TextDecoder:class{decodeToString(b){return b.toString()}}},
    rememberMeetingSources(){},SeriesMeetingCache:{read:async()=>({body:persisted,fetched:1})},
    hilog:{warn(){}},ResultUpdates:{load:async(_host,_scope,_body,_net,show,valid)=>{
      assert.equal(valid(effective,[],[revised.id]),true);
      show(effective,[revised.id]);return '';
    }}});
  for (const file of ['domain/DriverDirectory','domain/JuniorRaceTiming','domain/SeriesMeeting','data/SeriesMeetingClient']) {
    const source=fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/\bexport /g,'');
    vm.runInContext(stripTypeScriptTypes(source),layer);
  }
  let last;
  const host = {resourceManager:{getRawFileContent:async p=>Buffer.from(p==='session-clock-seed.json'?'{}':baseline)}};
  await layer.loadSeriesMeeting(host,'F3','2026',()=>true,s=>{last=s},false);
  assert.equal(last.events.length,1);
  assert.equal(last.events[0].id,revised.id);
  assert.equal(last.events[0].classification.length,2);
  assert.equal(last.events[0].classification[1].gap,'');
  assert.equal(last.events[0].reviewed,true);
});

test('the FIA final can shorten the race without removing the weekend timetable or accepting a later partial rollback', () => {
  const source=fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets','utf8').replace(/^import .*;\r?$/gm,'').replace(/\bexport /g,'');
  const merge=vm.runInContext(stripTypeScriptTypes(source)+';retainResults',context);
  const season=data('f3-2026');
  for(const [venue,expected] of [['melbourne',28],['monaco',29]]) {
    const e=season.events.find(event=>event.id==='f3:2026:'+venue+':feature-race');
    const old={...e,source:'https://en.wikipedia.org/wiki/2026_FIA_Formula_3_Championship',classificationStatus:undefined,
      classification:e.classification.concat(Array(30-expected).fill({position:0,drivers:['Other']}))};
    const fixed=merge('series/f3/2026',e.id,old,{...e,raceSchedule:undefined});
    assert.equal(fixed.classification.length,expected);
    assert.ok(fixed.raceSchedule.some(t=>!!t.startAtUtc));
    assert.equal(merge('series/f3/2026',e.id,fixed,old).classification.length,expected);
  }
});

test('date-only archives, cancelled rounds and late classifications never appear as unfinished races', () => {
  const now = Date.parse('2026-12-02T12:00:00Z');
  const state = (s,final,day,start='')=>calendarRoundStatus(s,final,day,start,now);
  assert.equal(state('scheduled',false,'2009-05-24'),'');
  assert.equal(state('scheduled',false,'2027-03-13'),'未完赛');
  assert.equal(state('scheduled',false,'2026-12-02','2026-12-02T19:00:00Z'),'未完赛');
  assert.equal(state('scheduled',true,'2026-12-02'),'');
  assert.equal(state('cancelled',false,'2027-03-13'),'已取消');
  assert.equal(state('postponed',false,''),'已延期');
  assert.equal(state('running',false,'2026-12-02','2026-12-02T11:00:00Z'),'未完赛');
  assert.equal(state('running',false,'2025-12-02','2025-12-02T11:00:00Z'),'');
  for (const series of ['f2','f3','wec','fe','indycar']) {
    const files = fs.readdirSync('entry/src/main/resources/rawfile/offline').filter(f=>f.startsWith('series-'+series+'-'));
    for (const file of files) for (const e of data(file.slice(7,-5)).events) {
      assert.match(eventDateLabel(e),/\d{4}-\d{2}-\d{2}/,e.id);
    }
  }
});

test('a points-only final can gain official leader gaps without borrowing a changed order or a retirement time', () => {
  const row = (position,name,gap='')=>({position,drivers:[name],gap,result:'classified',points:position===1?25:18});
  const base=[row(1,'B. Badoer'),row(2,'G. Xie'),row(3,'C. Driver')];
  const sheet=[row(1,'Brando Badoer','38:12.000'),row(2,'Gerrard Xie','0.723'),row(3,'C. Driver','1.511')];
  const merged=juniorRaceTiming(base,sheet);
  assert.equal(classificationTiming(merged,'race')[1].gaps.leader,'+0.723');
  assert.equal(merged[1].points,18);
  assert.equal(base[1].gap,'');
  sheet[1].result='DNF';
  assert.equal(juniorRaceTiming(base,sheet)[1].gap,'');
  sheet[0].drivers=['Someone Else'];
  assert.equal(juniorRaceTiming(base,sheet),base);
});
