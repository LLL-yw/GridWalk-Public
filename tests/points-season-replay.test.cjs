const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const raw = 'entry/src/main/resources/rawfile/';
const fixture = name => JSON.parse(readFileSync(raw + name, 'utf8'));

function harness() {
  const records = new Map();
  const scope = vm.createContext({
    util: { TextDecoder: class { decodeToString(bytes) { return bytes.toString(); } } },
    PrivacyAccess: { networkAllowed: () => false },
    ResultUpdates: { load: async () => {} },
    SeriesMeetingCache: { read: async (_, k) => records.get(k), save: async (_, k, v) => records.set(k, v) },
    F1Store: { getInstance: () => ({ initialize: async () => {}, readSnapshot: async () => undefined }) },
  });
  for (const name of ['domain/DriverDirectory', 'domain/JuniorFiaRevision', 'domain/ProvisionalPoints', 'domain/ManufacturerProjection', 'domain/FeManufacturerPoints', 'domain/IndyManufacturerPoints', 'domain/WecManufacturerPoints', 'domain/FormulaPlacePoints', 'domain/RegionalPlacePoints', 'domain/WecPlacePoints', 'domain/PointsTrend', 'domain/SeasonWindow',
    'domain/SeriesMeeting', 'domain/ChampionshipHistory', 'forms/RegionalWidget', 'data/SeasonDrivers']) {
    const source = readFileSync('entry/src/main/ets/' + name + '.ets', 'utf8')
      .replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');
    vm.runInContext(stripTypeScriptTypes(source), scope);
  }
  const instance = name => vm.runInContext(name, scope);
  return { scope, service: instance('SeasonDrivers'), regional: instance('RegionalWidget'), directory: instance('DriverDirectory'),
    parse: instance('parseSeriesMeeting'), host: { resourceManager: { getRawFileContent: path => readFileSync(raw + path) } } };
}

test('a new FIA race revision recalculates both junior titles whichever feed delivers it first', async () => {
  const {scope,service,regional,host,directory}=harness();
  const source='https://www.fia.com/system/files/decision-document/2026_lusail_event_-_f2_race_1_sprint_-_final_classification.pdf';
  const id='f2-2026-lusail',session='sprint-race';
  const rows=[{position:'1',drivers:'Ugo Ugochukwu',team:'Team One',number:'1',racePoints:10},
    {position:'2',drivers:'Rafael Camara',team:'Team Two',number:'2',racePoints:8}];
  const base={sessionKey:session,date:'2026-11-28',round:1,label:'冲刺赛',source,classificationStatus:'final',fiaDocument:38,fiaPublishedAt:1790000000,rows};
  const amended={...base,fiaDocument:40,rows:[{...rows[1],position:'1',racePoints:10}]};
  let practice=base,standings=base;
  host.resourceManager.getRawFileContent=path=>Buffer.from(JSON.stringify(path.startsWith('practice-archive/')?{[id]:[practice]}:{}));
  scope.JuniorStandingsRepository=class{async initialize(){} async read(){return undefined;}};
  regional.read=async()=>({competitors:[],events:[{...standings,id:'f2:2026:lusail:sprint-race',name:'Lusail',status:'completed',
    sessions:[{id:session}],classification:standings.rows.map(r=>({number:r.number,position:Number(r.position),positionText:r.position,
      drivers:[r.drivers],team:r.team,points:r.racePoints,pointsPublished:true,result:'',laps:20,grid:''}))}]});
  async function points(){
    const result=await service.read(host,'F2',2026);
    return [...rows.map(r=>directory.match(result.drivers,'',r.drivers)?.score?.points||0),
      ...rows.map(r=>result.teams.find(t=>t.name===r.team)?.points||0)];
  }
  assert.deepEqual(await points(),[10,8,10,8]);
  standings=amended;assert.deepEqual(await points(),[0,10,0,10]);
  practice=amended;standings=base;assert.deepEqual(await points(),[0,10,0,10]);
});

test('Las Vegas race scores both titles from the preceding official F1 round and accepts archived zero finishes', async () => {
  const { service, host, directory } = harness();
  const season = fixture('racing-history/f1-2026.json');
  const race = season.rounds.find(r => r.number === 21);
  const official = race.standings;
  season.rounds = season.rounds.filter(r => r.number <= race.number);
  race.standings = [];
  host.resourceManager.getRawFileContent = () => Buffer.from(JSON.stringify(season));
  const result = await service.read(host, 'F1', 2026);
  assert.ok(result.projection.includes('R21'));
  for (const row of official.find(t => t.title === '车手').rows) {
    assert.equal(directory.match(result.drivers, '', row.name)?.score.points, row.points, row.name);
  }
  for (const row of official.find(t => t.title === '车队').rows) {
    assert.equal(result.teams.find(t => t.id === row.id)?.points, row.points, row.name);
  }
  race.standings = official;
  assert.equal((await service.read(host, 'F1', 2026)).projection, '');
});

for (const [series, label] of [['WEC', '2026'], ['FE', '2025-2026'], ['IndyCar', '2026']]) {
  test(series + ' retains class and round identity when the last race arrives ahead of the standings', async () => {
    const { service, regional, directory, parse, host } = harness();
    const meeting = parse(readFileSync(raw + 'offline/series-' + series.toLowerCase() + '-' + label + '.json', 'utf8'));
    const trend = fixture('points-trends/' + series.toLowerCase() + '-' + label + '.json');
    const tables = trend.tables.filter(t => t.kind === 'drivers');
    let index = trend.rounds.length - 2;
    regional.read = async () => ({ events: meeting.events, competitors: tables.flatMap(t =>
      t.rows.filter(line => line.values[index] !== null).map(line => ({ id: line.id, kind: 'drivers',
        group: t.className || '', name: line.name, points: line.values[index], position: 1 }))) });
    const result = await service.read(host, series, 2026);
    assert.ok(result.projection);
    index++;
    for (const table of tables) {
      for (const row of table.rows.filter(line => line.values[index] !== null)) {
        assert.equal(directory.match(result.drivers, table.className || '', row.name)?.score?.points, row.values[index], row.name);
      }
    }
    assert.equal((await service.read(host, series, 2026)).projection, '');
  });
}

test('F1 scores the published finishing order before points and replaces it with a steward correction', async () => {
  const { service, host, directory } = harness();
  const book = fixture('racing-history/f1-2026.json');
  const vegas = book.rounds.find(r => r.number === 21);
  book.rounds = book.rounds.filter(r => r.number <= 21);
  const race = vegas.sessions.find(s => s.id === 'race');
  vegas.standings = [];
  const winner = race.rows[0];
  const previous = book.rounds.at(-2).standings.find(t => t.title === '车手').rows.find(r => r.id === winner.id);
  race.rows.forEach(row => { delete row.points; });
  host.resourceManager.getRawFileContent = () => Buffer.from(JSON.stringify(book));
  const read = async () => directory.match((await service.read(host, 'F1', 2026)).drivers, '', winner.name).score;
  assert.equal((await read()).points, previous.points + 25);
  winner.points = 0;
  assert.equal((await read()).points, previous.points);
});

for (const series of ['F2', 'F3']) {
  test(series + ' scores a sprint from classified places when the results omit race points', async () => {
    const { scope, service, regional, parse, host, directory } = harness();
    const raw = fixture('offline/series-' + series.toLowerCase() + '-2026.json');
    const meeting = parse(JSON.stringify(raw));
    const race = meeting.events.find(e => e.id.endsWith(':sprint-race'));
    const winner = race.classification.find(r => r.position === 1);
    for (const r of race.classification) { r.pointsPublished = false; r.points = 0; }
    regional.read = async () => ({events:[race], competitors:[]});
    scope.JuniorStandingsRepository = class { async initialize() {} async read() { return undefined; } };
    host.resourceManager.getRawFileContent = () => Buffer.from('{}');
    const read = async () => directory.match((await service.read(host, series, 2026)).drivers, '', winner.drivers[0]).score;
    assert.equal((await read()).points, series === 'F3' ? 5 : 10);
    winner.pointsPublished = true;
    winner.points = 11;
    assert.equal((await read()).points, 11);
    winner.points = 0;
    assert.equal((await read()).points, 0);
  });
}

for (const [series,label] of [['FE','2025-2026'], ['IndyCar','2026'], ['WEC','2026']]) {
  test(series + ' uses the finale classification when neither round points nor a later trend is available', async () => {
    const { service, regional, directory, parse, host } = harness();
    const rawDoc = fixture('offline/series-' + series.toLowerCase() + '-' + label + '.json');
    const trend = fixture('points-trends/' + series.toLowerCase() + '-' + label + '.json');
    const finaleId = trend.rounds.pop().id;
    const race = rawDoc.events.find(e => e.id === finaleId);
    for (const table of trend.tables) for (const line of table.rows) line.values.pop();
    for (const row of race.classification) {
      for (const field of ['points','roundPoints','driverPoints','bonusPoints','polePoints','fastestLapPoints','duelPoints','otherPoints']) delete row[field];
    }
    const winner = race.classification.find(r => r.position === 1);
    const group = series === 'WEC' ? winner.className : '';
    const tables = trend.tables.filter(t => t.kind === 'drivers');
    const preceding = tables.flatMap(t => t.rows.filter(line => line.values.at(-1) != null).map(line =>
      ({id:line.id,name:line.name,kind:t.kind,group:t.className || '',position:1,points:line.values.at(-1)})));
    const before = directory.build(preceding, []);
    const prior = directory.match(before, group, winner.drivers[0])?.score?.points || 0;
    const original = host.resourceManager.getRawFileContent;
    host.resourceManager.getRawFileContent = path => path.startsWith('points-trends/') ? Buffer.from(JSON.stringify(trend)) : original(path);
    regional.read = async () => ({events:parse(JSON.stringify(rawDoc)).events, competitors:preceding});
    const read = async () => directory.match((await service.read(host,series,2026)).drivers,group,winner.drivers[0]).score;
    assert.equal((await read())?.points, prior + (series === 'IndyCar' ? 50 : 25));
    if (series === 'WEC') winner.driverPoints = [{name:winner.drivers[0],points:0}];
    else winner[series === 'FE' ? 'roundPoints' : 'points'] = 0;
    assert.equal((await read())?.points, prior);
  });
}
function regionalReplay(series, yearLabel) {
  const { service, directory, regional, parse, host } = harness();
  const slug = series.toLowerCase();
  const trend = fixture('points-trends/' + slug + '-' + yearLabel + '.json');
  const document = fixture('offline/series-' + slug + '-' + yearLabel + '.json');
  const event = document.events.find(e => e.id === trend.rounds.at(-1).id);
  const standings = trend.tables.flatMap(t => t.rows.filter(r => r.values.at(-2) != null).map((r, i) =>
    ({id:r.id, kind:t.kind, group:t.className || '', name:r.name, points:r.values.at(-2), position:i+1})));
  for (const row of event.classification) {
    for (const key of ['points','roundPoints','polePoints','fastestLapPoints','duelPoints','otherPoints']) delete row[key];
  }
  regional.read = async () => ({events:parse(JSON.stringify(document)).events, competitors:structuredClone(standings)});
  return { event, standings, directory, read: () => service.read(host, series, 2026) };
}

test('London FE scores the team and independently replaces manufacturer projections with official awards', async () => {
  const { event, standings, read } = regionalReplay('FE', '2025-2026');
  const home = standings.find(r => r.kind === 'teams' && r.name === 'MAHINDRA RACING');
  const maker = standings.find(r => r.kind === 'manufacturers' && r.name === home.name);
  assert.equal(event.classification[1].team, home.name);
  assert.equal(event.classification[2].team, home.name);
  delete event.manufacturerPoints;
  const data = await read();
  const team = data.teams.find(r => r.kind === 'teams' && r.name === home.name);
  assert.equal(team.points, home.points + 18 + 15);
  assert.equal(team.provisional, true);
  const factory = data.teams.find(r => r.kind === 'manufacturers' && r.name === maker.name);
  assert.equal(factory.points, maker.points + 33);
  assert.equal(factory.provisional, true);
  event.manufacturerPoints = [{name:maker.name,group:'',points:0}];
  const revised = await read();
  assert.equal(revised.teams.find(r => r.id === maker.id && r.kind === maker.kind).points,maker.points);
  assert.equal(revised.teams.find(r => r.id === home.id && r.kind === home.kind).points,team.points);
  maker.throughEventId = event.id;
  for (const r of standings.filter(r => r.kind === 'manufacturers')) r.throughEventId = event.id;
  assert.equal((await read()).teams.find(r => r.name === maker.name && r.kind === maker.kind).provisional,undefined);
});

test('IndyCar Monterey updates P12 and P25 from final position, withholds DNS and tied awards and removes a cancelled race', async () => {
  const { event, standings, read, directory } = regionalReplay('IndyCar', '2026');
  const driver = (data, row) => directory.match(data.drivers, '', row.drivers[0]);
  const baseline = directory.build(standings.filter(r => r.kind === 'drivers'), []);
  const before = row => directory.match(baseline, '', row.drivers[0])?.score?.points || 0;
  const twelfth = event.classification[11], last = event.classification.at(-1), nonstarter = event.classification[8];
  nonstarter.result = 'Did Not Start';
  const third = event.classification[2];
  event.classification[3].position = third.position;
  let data = await read();
  assert.equal(driver(data, twelfth).score.points, before(twelfth) + 18);
  assert.equal(driver(data, last).score.points, before(last) + 5);
  assert.equal(driver(data, third).score?.points || 0, before(third));
  assert.equal(driver(data, nonstarter).score?.points || 0, before(nonstarter));
  event.status = 'cancelled';
  data = await read();
  assert.equal(driver(data, twelfth).score.points, before(twelfth));
});

test('F1 Sunday race follows an official Saturday sprint table with the same round number', async () => {
  const { service, host, directory } = harness();
  const book = fixture('racing-history/f1-2026.json');
  const round = book.rounds.find(r => r.number > 1 && ['sprint','race'].every(id => r.sessions.some(s => s.id === id)));
  const lastRound = book.rounds.find(r => r.number === round.number - 1);
  const previous = lastRound.standings.find(t => t.title === '车手');
  const saturday = structuredClone(previous);
  const sprint = round.sessions.find(s => s.id === 'sprint');
  const race = round.sessions.find(s => s.id === 'race');
  for (const row of saturday.rows) {
    row.points += sprint.rows.find(r => r.id === row.id)?.points || 0;
  }
  round.standings = [saturday];
  book.rounds = book.rounds.filter(r => r.number <= round.number);
  const winner = race.rows[0];
  const base = saturday.rows.find(r => r.id === winner.id).points;
  for (const row of race.rows) delete row.points;
  host.resourceManager.getRawFileContent = () => Buffer.from(JSON.stringify(book));
  const result = await service.read(host,'F1',2026);
  assert.ok(result.projection);
  assert.equal(directory.match(result.drivers,'',winner.name).score.points, base + 25);
});

test('F3 sheets and season feed reconcile reduced-distance Melbourne points without adding the sprint twice', async () => {
  const { scope, service, regional, parse, host, directory } = harness();
  const race = parse(JSON.stringify(fixture('offline/series-f3-2026.json'))).events[0];
  const winner = race.classification.find(row => row.position === 1);
  race.classification.forEach(row => { row.pointsPublished = false; row.points = 0; });
  const sheet = {sessionKey:'sprint-race',round:race.round,label:'冲刺赛',source:race.source,
    rows:race.classification.map(row => ({ drivers:row.drivers[0],team:row.team,group:'',position:String(row.position) })) };
  host.resourceManager.getRawFileContent = () => Buffer.from(JSON.stringify({melbourne:[sheet]}));
  regional.read = async () => ({events:[race], competitors:[]});
  scope.JuniorStandingsRepository = class { async initialize() {} async read() { return undefined; } };
  const score = async () => directory.match((await service.read(host,'F3',2026)).drivers,'',winner.drivers[0]).score.points;
  assert.equal(await score(),5);
  winner.pointsPublished=true; winner.points=6;
  assert.equal(await score(),6);
  sheet.rows.find(row => row.position === '1').racePoints=0;
  assert.equal(await score(),0);
});

test('WEC manufacturer projection uses its own covered round even after driver standings have caught up', async () => {
  const { event, standings, read } = regionalReplay('WEC','2026');
  const trend = fixture('points-trends/wec-2026.json');
  for (const driver of standings.filter(r => r.kind === 'drivers')) {
    const line = trend.tables.find(t=>t.kind==='drivers' && t.className === driver.group)?.rows.find(r=>r.id===driver.id);
    if (line) driver.points = line.values.at(-1);
  }
  const official = event.manufacturerPoints;
  assert.ok(official?.length);
  delete event.manufacturerPoints;
  const result = await read();
  assert.equal(result.projection,'');
  const maker = name => result.teams.find(r=>r.name===name && r.kind==='manufacturers');
  for (const award of official) {
    assert.equal(maker(award.name).points,standings.find(r=>r.name===award.name && r.kind==='manufacturers').points+award.points);
  }
  assert.equal(maker('CADILLAC').provisional,true);
  assert.ok(result.manufacturers.labels.HYPERCAR);
  assert.ok(!result.manufacturers.labels.LMGT3);
});
