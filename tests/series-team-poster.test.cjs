const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const dir = 'entry/src/main/ets/';
const raw = 'entry/src/main/resources/rawfile/';
const ctx = vm.createContext({});
for (const name of ['domain/DriverDirectory', 'domain/JuniorFiaRevision', 'domain/FormulaPlacePoints', 'domain/WecPlacePoints', 'domain/WecManufacturerPoints', 'domain/FeManufacturerPoints', 'data/SeriesTeamCar', 'forms/SeriesTeamPoster']) {
  const text = fs.readFileSync(dir+name+'.ets','utf8').replace(/^import .*;$/gm,'').replace(/^export /gm,'');
  vm.runInContext(stripTypeScriptTypes(text),ctx);
}
const poster = vm.runInContext('SeriesTeamPoster',ctx);
const data = (series,label) => JSON.parse(fs.readFileSync(raw+'offline/series-'+series.toLowerCase()+'-'+label+'.json'));
function sample(series,label,title,kind,group='',cutoff) {
  const view = {posterSeries:series,posterLabel:label,posterKind:kind,posterGroup:group,posterCutoff:cutoff,title,metricUnit:'积分'};
  poster.apply(view,data(series,label).events);
  return view;
}
test('all current junior teams have one ranked entry number and their own official side view',()=>{
  const snapshots = require('../tools/junior-standings/standings-source.json').snapshots;
  for(const snapshot of snapshots) for(const team of snapshot.teams) {
    const view = sample(snapshot.series,String(snapshot.season),team.name,'teams');
    assert.equal(new Set(view.driverNumbers).size,1,team.name);
    assert.equal(new Set(view.driverNames).size,snapshot.series === 'F3' ? 3 : 2,team.name);
    const events=data(snapshot.series,String(snapshot.season)).events;
    const latest=events.filter(e=>e.classification.some(r=>r.team.toLowerCase()===team.name.toLowerCase())).at(-1);
    if(latest) for(const row of latest.classification.filter(row=>row.team.toLowerCase()===team.name.toLowerCase())) {
      for(const driver of row.drivers) assert.ok(view.driverNames.includes(driver),driver);
    }
    if(team.name==='DAMS Lucas Oil' && snapshot.series==='F3') assert.ok(view.driverNames.includes('G. Xie'));
    assert.ok(view.carPhoto.startsWith(snapshot.series.toLowerCase()+'-'), team.name);
    assert.ok(fs.existsSync(raw+'team-sideviews/'+view.carPhoto+'.webp'));
    assert.equal(view.poles,-1, 'reverse grids are never poles');
  }
});
test('FIA corrections select the same first place on driver and team cards when the two feeds cross',()=>{
  const session='feature-race',status='completed',source='https://www.fia.com/system/files/decision-document/2026_lusail_event_-_f2_race_2_feature_final_classification.pdf';
  const row={position:1,number:'1',drivers:['Ugo Ugochukwu'],team:'Team One',points:25,grid:'',className:'',result:''};
  const others=['Alex Dunne','Dino Beganovic'].map((name,i)=>({...row,position:i+2,number:String(i+4),drivers:[name],team:'Other Racing'}));
  const stamp={classificationStatus:'final',fiaPublishedAt:1790000000,source,round:1,date:'2026-11-29'};
  const event={...stamp,fiaDocument:38,id:'f2:2026:lusail:feature-race',status,sessions:[{id:session,label:'主赛',status}],classification:[row,...others]};
  const correction={...stamp,eventId:'f2-2026-lusail',fiaDocument:42,sessionKey:session,
    rows:[{position:'1',number:'2',drivers:'Rafael Camara',team:'Team Two',racePoints:25},...others.map(r=>({...r,position:String(r.position),drivers:r.drivers[0]}))]};
  for(const [kind,title] of [['driver','Rafael Camara'],['team','Team Two']]){
    const view={kind,title,posterSeries:'F2',posterLabel:'2026'};
    poster.apply(view,[event],[correction]);assert.equal(view.wins,1);
    const confirmed={...event,fiaDocument:42,classification:[{...row,number:'2',drivers:['Rafael Camara'],team:'Team Two'},...others]};
    const outdated={...correction,fiaDocument:38,rows:[{...correction.rows[0],drivers:'Ugo Ugochukwu',team:'Team One'}]};
    poster.apply(view,[confirmed],[outdated]);assert.equal(view.wins,1);
  }
});

test('junior team watermark follows official points order even when the leading driver has the higher number',()=>{
  const view={posterSeries:'F2',posterLabel:'2026',title:'Test Racing',posterDriverOrder:['Rafael Câmara','Alex Dunne']};
  const row=(number,name,position)=>({number,drivers:[name],position,team:'Test Racing',className:'',points:0});
  poster.apply(view,[{id:'f2:2026:r1',round:1,date:'2026-01-01',status:'completed',
    classification:[row('2','A. Dunne',1),row('18','R. Câmara',2)]}]);
  assert.deepEqual(Array.from(view.driverNumbers),['18']);
});
test('regional manufacturers and teams select actual cars from their own classification',()=>{
  for(const [series,label] of [['FE','2025-2026'],['WEC','2026'],['IndyCar','2026']]) {
    const meeting=data(series,label);
    for(const table of meeting.standings.filter(t=>['teams','manufacturers'].includes(t.table))) for(const row of table.rows) {
      const view=sample(series,label,row.name,table.table,table.className,table.throughEventId);
      assert.equal(new Set(view.driverNumbers).size,2,series+' '+row.name);
      if (series==='FE') {
        assert.match(view.carPhoto,/^fe-/);
        if (table.table === 'manufacturers') assert.equal(view.detailLine2, '厂商积分', row.name);
      }
      assert.ok(fs.existsSync(raw+'team-sideviews/'+view.carPhoto+'.webp'),series+' '+row.name);
    }
  }
  const peugeot = sample('WEC','2026','PEUGEOT','manufacturers','HYPERCAR');
  assert.equal(peugeot.podiums,0); assert.equal(peugeot.pointsFinishes,5);
  const aston=sample('WEC','2026','ASTON MARTIN','manufacturers','HYPERCAR');
  assert.deepEqual(Array.from(aston.driverNumbers),['007','009']);
  assert.equal(aston.carPhoto,'wec-007');
  const jag=sample('FE','2025-2026','Jaguar TCS Racing','teams');
  assert.equal(jag.poles,0); // The merged qualifying order covers the round without a published bonus.
  assert.ok(sample('FE','2025-2026','Jaguar TCS Racing','teams','','fe:2025-2026:8').poles >= 0);
});
test('unpublished and historical imagery and unknown cutoffs do not reuse a different car or standings',()=>{
  assert.equal(sample('F2','2025','Campos Racing','teams').carPhoto,'');
  assert.equal(sample('FE','2024-2025','Jaguar TCS Racing','teams').carPhoto,'');
  const view=sample('WEC','2026','ASTON MARTIN','manufacturers','HYPERCAR','missing');
  assert.equal(view.driverNumbers.length,0); assert.equal(view.carPhoto,'');assert.equal(view.podiums,-1);
});


test('both junior desktop cards resolve car numbers from their season entry list offline', async () => {
  ctx.loadSeriesMeeting = async () => {};
  ctx.JuniorRoster = { read: async (_, series, year) =>
    JSON.parse(fs.readFileSync(raw + 'junior-entries/' + series.toLowerCase() + '-' + year + '.json')).drivers };
  for (const series of ['F2','F3']) {
    const entries = await ctx.JuniorRoster.read(null, series, 2026);
    const first = entries[0];
    const driver = {kind:'driver', posterSeries:series, posterLabel:'2026', title:first.name};
    await poster.fill(null,driver);
    assert.equal(driver.driverNumber,first.number);
    const team = {kind:'team', posterSeries:series, posterLabel:'2026', title:first.team,posterDriverOrder:[first.name]};
    await poster.fill(null,team);
    assert.deepEqual(Array.from(team.driverNumbers),[first.number]);
  }
});

test('only a documented feature grid awards junior poles to the driver and team', () => {
  const rows = ['A. One', 'B. Two', 'C. Three'].map((driver, i) => ({
    drivers: [driver], team: 'Team ' + i, className: '', position: i + 1, number: String(i + 1), grid: i + 1
  }));
  const event = id => ({ id: 'f2:2026:test:' + id, round: 1, date: '2026-01-01', status: 'completed',
    gridSource: 'official grid', classification: rows });
  for (const kind of ['driver', 'team']) {
    const view = { kind, title: kind === 'driver' ? 'A. One' : 'Team 0', posterSeries: 'F2', posterLabel: '2026' };
    const feature = event('feature-race');
    poster.apply(view, [event('sprint-race'), feature]);
    assert.equal(view.poles, 1);
    assert.equal(view.podiums, 2);
    assert.equal(view.wins, 2);
    delete feature.gridSource;
    poster.apply(view, [feature]);
    assert.equal(view.poles, -1);
  }
});

test('cards count published podiums while standings are provisional, including reversed WEC driver names', () => {
  for (const [series, label, title, group, expected] of [
    ['F2','2026','Joshua Dürksen','',4], ['F3','2026','B. Del Pino','',2],
    ['FE','2025-2026','Jake Dennis','',6], ['WEC','2026','Buemi Sébastien','HYPERCAR',4]
  ]) {
    const view = {kind:'driver', title, posterGroup:group, posterSeries:series, posterLabel:label, metricUnit:'暂计积分'};
    poster.apply(view,data(series,label).events);
    assert.equal(view.podiums,expected,series);
  }
  const indy = data('IndyCar','2026').events;
  const driver = indy[0].classification[0].drivers[0];
  const expected = indy.filter(e => e.classification.some(r => r.position >= 1 && r.position <= 3 && r.drivers.includes(driver))).length;
  const view = {kind:'driver', title:driver, posterSeries:'IndyCar', posterLabel:'2026'};
  poster.apply(view,indy.map(e=>({...e,classification:e.classification.map(r=>({...r,engineManufacturer:undefined}))})));
  assert.equal(view.podiums,expected); assert.ok(expected > 0);
});

test('an official junior pole sheet supersedes the grid, counts before the race without counting a provisional copy twice', () => {
  const view = {kind:'driver',title:'A. One',posterSeries:'F2',posterLabel:'2026'};
  const sheet = {round:2,sessionKey:'feature-race-pole',source:'https://www.fia.com/system/files/decision-document/grid.pdf',
    rows:[{drivers:'Alice One',number:'3',polePoints:2,team:'Team'}]};
  poster.apply(view,[],[sheet,sheet,{...sheet,sessionKey:'feature-race-provisional-pole'}]);
  assert.equal(view.poles,1); assert.equal(view.podiums,-1);
});

test('a WEC class podium belongs to the crew while an unidentified Hyperpole lap cannot be attributed to every driver', () => {
  const events = data('WEC','2026').events;
  const gt = events[0].classification.filter(r => r.className === 'LMGT3' && r.result === 'Classified')[0];
  const view = {kind:'driver',title:gt.drivers[0],posterSeries:'WEC',posterLabel:'2026',posterGroup:'LMGT3'};
  poster.apply(view,[events[0]]);
  assert.equal(view.podiums,1); assert.equal(view.wins,1);
  const pole = events[0].classification.find(r=>r.number === events[0].wecHyperpoleOrder[0]);
  const hyper = {...view, title:pole.drivers[0],posterGroup:'HYPERCAR'};
  poster.apply(hyper,[events[0]]);
  assert.equal(hyper.poles,-1);
});

test('junior cards replace provisional podiums and pole recipients even when a stale sheet is replayed', () => {
  for (const series of ['F2','F3']) {
    const host = 'https://www.fiaformula' + series.slice(1) + '.com';
    const rows = order => order.map((name,i)=>({position:String(i+1),drivers:name,team:name+' Racing',number:String(i+1)}));
    const pending = {round:1,sessionKey:'feature-race',classificationStatus:'provisional',source:host+'/livetiming/index.html',
      rows:rows(['A One','B Two','C Three','D Four'])};
    const final = {...pending,classificationStatus:'final',source:host+'/en/racing/2026/test',rows:rows(['B Two','C Three','D Four','A One'])};
    const pole = {round:1,sessionKey:'feature-race-provisional-pole',source:'https://www.fia.com/system/files/decision-document/grid.pdf',
      rows:[{drivers:'A One',team:'A One Racing',polePoints:2}]};
    const awarded = {...pole,sessionKey:'feature-race-pole',rows:[{drivers:'B Two',team:'B Two Racing',polePoints:2}]};
    for (const kind of ['driver','team']) {
      const view={kind,title:kind==='driver'?'A One':'A One Racing',posterSeries:series,posterLabel:'2026'};
      poster.apply(view,[],[pending,pole]);
      assert.deepEqual([view.wins,view.podiums,view.poles],[1,1,1]);
      for (const sheets of [[final,awarded],[pending,pole,final,awarded],[final,awarded,pending,pole]]) {
        poster.apply(view,[],sheets);
        assert.deepEqual([view.wins,view.podiums,view.poles],[0,0,0]);
      }
    }
  }
});

test('FE, IndyCar and WEC count a published pole before the race, then replace its recipient', () => {
  const rows = ['First Driver','Second Driver'].map((driver,i)=>({number:String(11+i), drivers:[driver],position:i+1,
    className:'HYPERCAR',team:'Toyota Racing',result:'Classified'}));
  for (const series of ['FE','IndyCar','WEC']) {
    const group=series==='WEC'?'HYPERCAR':'';
    const view={kind:'driver',title:'First Driver',posterSeries:series,posterGroup:group,posterLabel:'2026'};
    const event={id:series+':2026:round-1',round:1,date:'2026-01-01',status:'scheduled',classification:[],
      qualifyingClassification:rows,qualifyingSource:'timing',wecHyperpoleSource:'timing',wecHyperpoleOrder:['11'],indyPoleNumber:'11'};
    poster.apply(view,[event]); assert.equal(view.poles,1,series);
    const revised={...event,qualifyingClassification:[{...rows[1],position:1},{...rows[0],position:2}],indyPoleNumber:'12',wecHyperpoleOrder:['12']};
    for(const record of [revised,revised]) {
      poster.apply(view,[record]);
      assert.ok(view.poles <= 0,series);
      const winner={...view,title:'Second Driver'};
      poster.apply(winner,[record]);assert.equal(winner.poles,1,series);
    }
  }
});

test('a live timing sheet without its own round uses the cached Qatar weekend identity', async () => {
  const code = fs.readFileSync(dir+'data/JuniorCalendar.ets','utf8').replace(/^import .*;$/gm,'').replace(/^export /gm,'');
  vm.runInContext(stripTypeScriptTypes(code),ctx);
  ctx.util = {TextDecoder:class {decodeToString(bytes){return bytes.toString()}}};
  ctx.ResultUpdates = {async load(_host,_scope,body,_network,show){show(body)}};
  const getSheets=vm.runInContext('awardSheets',ctx);
  const host={resourceManager:{async getRawFileContent(){return Buffer.from(JSON.stringify({'f2-2026-lusail':[{
    sessionKey:'feature-race',source:'https://www.fiaformula2.com/livetiming/index.html',rows:[],classificationStatus:'provisional'
  }]}));}}};
  const sheets=await getSheets(host,'F2','2026');
  assert.equal(sheets[0].round,13);
});

test('WEC class Hyperpole credits only the classified entry and never attributes an unidentified lap to its whole crew', async () => {
  const race = data('WEC','2024').events[0];
  const source = JSON.parse(fs.readFileSync(raw+'practice-archive/wec-2024.json'));
  const read = vm.runInContext('awardSheets',ctx);
  const host = {resourceManager:{getRawFileContent:async () => Buffer.from(JSON.stringify(source))}};
  const sheets = await read(host,'WEC','2024');
  const team = {kind:'team',title:'TF Sport',posterSeries:'WEC',posterLabel:'2024',posterKind:'teams',
    posterGroup:'LMGT3',posterEntryNumber:'81'};
  poster.apply(team,[race],sheets);
  assert.equal(team.poles,1);
  const other = {...team,posterEntryNumber:'82'};
  poster.apply(other,[race],sheets);
  assert.notEqual(other.poles,1);
  const driver = {...team,kind:'driver',title:'Tom VAN ROMPUY'};
  poster.apply(driver,[race],sheets);
  assert.equal(driver.poles,-1);
  for (const change of [{eventId:race.id+'-other'}, {sessionKey:'hyperpole-1-lmgt3'},
      {classificationStatus:'provisional'}, {source:'https://example.com/Classification.CSV'}]) {
    const sheet = sheets.find(s => s.eventId===race.id && s.sessionKey==='hyperpole-lmgt3');
    poster.apply(team,[race],[{...sheet,...change}]);
    assert.equal(team.poles,-1);
  }
});

test('WEC team entry statistics and lineup belong to the selected car even when a sister car finishes ahead', () => {
  const race = data('WEC', '2026').events[0];
  const team = race.classification.find(r => r.number === '7').team;
  const view = {kind:'team',title:team,posterKind:'teams',posterSeries:'WEC',posterLabel:'2026',
    posterGroup:'HYPERCAR',posterEntryNumber:'7'};
  poster.apply(view, [race]);
  assert.equal(view.podiums,1);
  assert.equal(view.wins,0);
  assert.deepEqual(Array.from(view.driverNumbers),['7']);
});

test('profile and card fallback gaps belong to the same season table, class, entry and revision', async () => {
  const row = (kind,group,number,name,position,points) => ({kind,group,number,name,position,points});
  const entries = [
    row('teams','LMGT3','31','Other class',1,100),
    row('teams','LMGT3','91','Same entrant',2,30),
    row('teams','HYPERCAR','7','Same entrant',1,35.55),
    row('teams','HYPERCAR','8','Same entrant',2,30.35)
  ];
  ctx.SeasonDrivers = {cachedRoster:async () => ({teams:[],drivers:[],wecEntries:entries})};
  const view = {kind:'team',posterKind:'teams',posterGroup:'HYPERCAR',posterSeries:'WEC',
    posterLabel:'2026',posterEntryNumber:'8',title:'Same entrant',position:2,metric:'30.35',gapAhead:-1};
  await poster.fill({},view);
  assert.equal(view.gapAhead,5.2);
  for (const change of [{metric:'28'}, {posterEntryNumber:'7'}, {posterGroup:'LMGT3'}, {position:1}]) {
    const other = {...view,...change,gapAhead:-1};
    await poster.fill({},other);
    assert.equal(other.gapAhead,-1);
  }
  entries[2].points=30.35;
  await poster.fill({},view);
  assert.equal(view.gapAhead,0);
});
