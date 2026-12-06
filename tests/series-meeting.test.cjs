const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const source = fs.readFileSync('entry/src/main/ets/domain/SeriesMeeting.ets', 'utf8').replace(/^import .*;\r?$/gm, '');
const context = vm.createContext({});
vm.runInContext(stripTypeScriptTypes(fs.readFileSync('entry/src/main/ets/domain/ProvisionalPoints.ets', 'utf8').replace(/^import .*;\r?$/gm, '').replace(/\bexport\s+/g,'')), context);
vm.runInContext(stripTypeScriptTypes(fs.readFileSync('entry/src/main/ets/domain/SeasonWindow.ets', 'utf8').replace(/\bexport\s+/g, ''), { mode: 'strip' }), context);
vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
const api = vm.runInContext('({parseSeriesMeeting, classNames, statusLabel, seasonLabels, feSeasonNumber, eventDateLabel, restoreJuniorRaceDates, archiveRaceLabel})', context);

test('old WEC aggregate clocks stay out of the timetable while individual sessions keep their starts', () => {
  const body = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-wec-2024.json'));
  const event = body.events[0];
  const combined = { id: 'qualifying', date: event.date, startAtUtc: event.date + 'T10:00:00Z',
    timeSource: 'https://files.alkamelcloud.com/wec/results/2024/Qualifying/90_Classification_Qualifying.CSV' };
  event.raceSchedule.push(combined, { ...combined, id: 'qualifying-after-hyperpole' });
  const parsed = () => api.parseSeriesMeeting(JSON.stringify(body)).events[0];
  assert.ok(parsed().raceSchedule.every(s => !['qualifying','qualifying-after-hyperpole'].includes(s.id)));
  assert.ok(parsed().raceSchedule.some(s => s.id === 'qualifying-lmgt3' && s.startAtUtc));
  assert.equal(parsed().classification.length, event.classification.length);
  combined.timeSource = 'https://www.fiawec.com/en/race/2024';
  assert.equal(parsed().raceSchedule.find(s => s.id === 'qualifying').startAtUtc, combined.startAtUtc);
});

test('one junior result keeps its complete table when the live source changes the venue ID', () => {
  const body = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-f3-2026.json'));
  const old = body.events.find(e => e.id === 'f3:2026:madrid:sprint-race');
  const current = {...old, id: 'f3:2026:wiki:MAD:sprint-race'};
  body.events.unshift(current);
  const madrid = () => api.parseSeriesMeeting(JSON.stringify(body)).events.filter(e => e.round === 9);
  assert.equal(madrid().length, 3);
  assert.equal(madrid()[0].id, current.id);
  current.classification = current.classification.slice(0, 3);
  assert.ok(madrid().some(e => e.id === old.id && e.classification.length === old.classification.length));
  current.weekendStartDate = '';
  assert.equal(madrid().length, 4);
});

test('all five published 2027 regional calendars open through the same offline series parser', () => {
  for (const [series, season, races] of [
    ['F2', '2027', 14], ['F3', '2027', 10], ['FE', '2026-2027', 21], ['IndyCar', '2027', 17], ['WEC', '2027', 9]
  ]) {
    const file = `entry/src/main/resources/rawfile/offline/series-${series.toLowerCase()}-${season}.json`;
    const raw = fs.readFileSync(file, 'utf8');
    const data = api.parseSeriesMeeting(raw, series === 'FE' ? api.feSeasonNumber(season) : undefined);
    assert.equal(data.series, series.toLowerCase());
    assert.equal(data.season, Number(season.slice(-4)));
    assert.equal(JSON.parse(raw).label, season);
    assert.equal(data.events.length, races);
    assert.ok(data.events.every(event => event.status === 'scheduled'));
    assert.equal(data.coverage, 'published-calendar');
  }
});

test('every older regional season has a readable offline calendar with season-specific identities', () => {
  const calendars = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/regional-calendars.json', 'utf8'));
  for (const series of ['IndyCar', 'FE', 'WEC']) {
    for (const season of api.seasonLabels(series, Date.UTC(2026, 10)).filter(label => Number(label.slice(-4)) < 2026)) {
      const meeting = api.parseSeriesMeeting(JSON.stringify(calendars[series.toLowerCase() + '-' + season]),
        series === 'FE' ? api.feSeasonNumber(season) : undefined);
      assert.ok(meeting?.events.length, series + ' ' + season);
      assert.equal(meeting.season, Number(season.slice(-4)));
      assert.equal(meeting.coverage, 'bundled-calendar');
      assert.ok(meeting.attribution);
      if (series === 'IndyCar') {
        const dates = Array.from(meeting.events, event => event.date).filter(Boolean);
        assert.deepEqual(dates, dates.slice().sort());
      }
    }
  }
});

test('the bundled junior archives render dates and preserve cancelled weekends', () => {
  const archive = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/junior-calendar-dates.json', 'utf8'));
  const meetings = Object.values(archive).map(season => api.parseSeriesMeeting(JSON.stringify(season)));
  assert.equal(meetings.length, 14);
  assert.equal(meetings.reduce((total, meeting) => total + meeting.events.length, 0), 150);
  const f3 = api.parseSeriesMeeting(JSON.stringify(archive['f3-2023']));
  const imola = f3.events.find(event => event.name === 'Imola');
  assert.equal(api.eventDateLabel(imola), '2023-05-19 – 2023-05-21');
  assert.equal(imola.status, 'cancelled');
  assert.equal(imola.raceSchedule.length, 0);
  const races = meetings.flatMap(meeting => meeting.events.flatMap(event => event.raceSchedule));
  assert.equal(races.length, 307);
  assert.ok(races.every(race => /^([01]\d|2[0-3]):[0-5]\d$/.test(race.localTime) && race.timeSource.startsWith('https://')));
  const bahrain = api.parseSeriesMeeting(JSON.stringify(archive['f2-2017']));
  assert.equal(api.archiveRaceLabel(bahrain.events[0].raceSchedule[0]), '主赛  2017-04-15 · 计划 13:10（赛道当地时间）');
  const old = api.parseSeriesMeeting(JSON.stringify({ series: 'f2', season: 2017, gap: '', events: [
    { id: 'f2:2017:wiki:BHR:sprint-race', name: 'Bahrain', round: 1, status: 'completed', sessions: [{id: 'race-2'}] }
  ] }));
  api.restoreJuniorRaceDates(old, bahrain);
  assert.equal(old.events[0].date, '2017-04-16');
  assert.equal(old.events[0].raceSchedule[0].localTime, '14:15');
  const jerez = api.parseSeriesMeeting(JSON.stringify({ series: 'f2', season: 2017, gap: '', events: [
    { id: 'f2:2017:races-classification-0:race-2', name: 'Jerez', round: 5, status: 'completed', sessions: [{id: 'race-2'}] }
  ] }));
  api.restoreJuniorRaceDates(jerez, bahrain);
  assert.equal(jerez.events[0].round, 10);
  assert.equal(jerez.events[0].date, '2017-10-08');
  assert.equal(imola.classification.length, 0);
  assert.equal(api.eventDateLabel({ ...imola, date: '2023-05-20' }), '2023-05-20');
});

test('season labels follow Wikipedia spans and keep single years single', () => {
  const now = Date.parse('2026-11-19T00:00:00Z');
  const wec = api.seasonLabels('WEC', now);
  assert.equal(wec.includes('2018-2019'), true);
  assert.equal(wec.includes('2019-2020'), true);
  assert.equal(wec.includes('2018'), false);
  assert.equal(wec.includes('2019'), false);
  assert.equal(wec.includes('2020'), false);
  assert.equal(wec.includes('2020') , false);
  assert.equal(wec.includes('2021'), true);
  const fe = api.seasonLabels('FE', now);
  assert.equal(fe[0], '2026-2027');
  assert.equal(fe.includes('2014-2015'), true);
  assert.equal(fe.includes('2022'), false);
  assert.equal(fe.includes('2021-2022'), true);
});

test('FE requests use the championship number and reject neighbouring season responses', () => {
  assert.equal(api.feSeasonNumber('2022-2023'), 9);
  assert.equal(api.feSeasonNumber('2023-2024'), 10);
  assert.throws(() => api.feSeasonNumber('2022-2024'));
  const body = JSON.stringify({series: 'fe', seasonNumber: 9, season: 2023, gap: '', events: []});
  assert.equal(api.parseSeriesMeeting(body, 9).seasonNumber, 9);
  assert.equal(api.parseSeriesMeeting(body, 10), undefined);
  assert.equal(api.parseSeriesMeeting(body.replace('2023','2024'), 9), undefined);
});

test('saved FE qualifying and points reopen offline, and an older response cannot replace them', async t => {
  const layer = require('./helpers/junior-rdb.cjs').createLayer();
  t.after(() => layer.close());
  const row = {position: 1, drivers: ['Driver'], points: 25, polePoints: 3, roundPoints: 28,
    positionText: '1', q1: '1:10.000', q2: '1:09.000', q3: '1:08.123'};
  const body = JSON.stringify({series:'fe', season:2023, seasonNumber:9, gap:'', events:[
    {id:'fe:2022-2023:1', name:'Race', round:1, classification:[row],
      qualifyingClassification:[{...row, final:'1:08.123'}], qualifyingSource:'https://example.org/final.pdf'}]});
  let online = true, calls = 0, stamp = Math.floor(Date.now()/1000);
  let responseBody = body, metadata = {};
  function open(extra = {}) {
    const context = layer.runtime().context;
    const updates = fs.readFileSync('entry/src/main/ets/data/ResultUpdates.ets','utf8')
      .replace(/^import .*;$/gm,'').replace(/^export /gm,'');
    context.retainResults = vm.runInNewContext(stripTypeScriptTypes(updates) + '; retainResults');
    Object.assign(context, extra);
    Object.assign(context, {PrivacyAccess:{networkAllowed:()=>online},
      hilog:{warn(){}, info(){}}, http:{RequestMethod:{GET:1},HttpDataType:{STRING:0},createHttp:()=>({
        async request(url) { assert.equal(new URL(url).pathname,'/series/fe/season-9'); calls++;
          return {responseCode:200,result:responseBody,header:{'X-GridWalk-Fetched-At':stamp,...metadata}}; }, destroy(){} })}});
    for (const file of ['domain/SeriesMeeting','domain/CachedManufacturerEvidence','data/ViewedSources','data/ResultUpdates','data/SeriesMeetingCache','data/GridWalkHttp','data/SeriesMeetingClient']) {
      const code = fs.readFileSync('entry/src/main/ets/'+file+'.ets','utf8').replace(/^import .*;\r?$/gm,'');
      vm.runInContext(stripTypeScriptTypes(code).replace(/\bexport\s+/g,''),context);
    }
    return vm.runInContext('loadSeriesMeeting',context);
  }
  const displays = [];
  const show = value => displays.push(value);
  const calendar = JSON.stringify({...JSON.parse(body), coverage:'published-calendar', events:[]});
  responseBody = calendar;
  await open()({},'FE','2022-2023',()=>true,show);
  online = false;
  await open()({},'FE','2022-2023',()=>true,show);
  assert.equal(displays.at(-1).coverage, 'published-calendar');
  online = true;
  responseBody = body;
  stamp -= 10;
  displays.length = 0;
  calls = 0;
  await open()({},'FE','2022-2023',()=>true,show);
  assert.equal(displays.shift().coverage, 'published-calendar');
  online = false;
  const reopened = open();
  assert.match(await reopened({},'FE','2022-2023',()=>true,show),/上次保存/);
  assert.equal(calls,1);
  assert.equal(displays.length,2);
  assert.equal(displays[1].events[0].qualifyingClassification[0].final,'1:08.123');
  assert.equal(displays[1].events[0].classification[0].positionText, '1');
  assert.equal(displays[1].events[0].qualifyingClassification[0].q3, '1:08.123');
  assert.equal(displays[1].events[0].classification[0].roundPoints,28);
  await reopened({},'FE','2023-2024',()=>true,show);
  assert.equal(displays.length,2);
  online = true; stamp -= 100;
  assert.match(await reopened({},'FE','2022-2023',()=>true,show),/较新/);
  assert.equal(displays.length,3);
  responseBody = calendar;
  stamp += 500;
  assert.match(await reopened({},'FE','2022-2023',()=>true,show),/较新/);
  assert.equal(displays.at(-1).events[0].classification[0].roundPoints,28);
  // A legacy row contains only a timestamp and a body. On revalidation the
  // server's status wins, even when the device clock or previous policy differs.
  responseBody = body;
  metadata = { 'X-GridWalk-Cache': 'fresh', 'X-GridWalk-Age': '259200' };
  const before = displays.length;
  assert.equal(await reopened({},'FE','2022-2023',()=>true,show), '');
  assert.equal(displays.length, before + 1, 'same body renders once from disk');
  metadata = { 'X-GridWalk-Cache': 'stale', 'X-GridWalk-Age': '1' };
  assert.match(await reopened({},'FE','2022-2023',()=>true,show), /可能不是最新/);
  metadata = { 'x-gridwalk-ttl': '604800', 'x-gridwalk-age': '259200' };
  assert.equal(await reopened({},'FE','2022-2023',()=>true,show), '');
  metadata['x-gridwalk-age'] = '604800';
  assert.match(await reopened({},'FE','2022-2023',()=>true,show), /可能不是最新/);

  // A delta check echoes its installed baseline before looking for changes.
  // Equal row counts do not make an older packaged result newer than the cache.
  const baseline = body.replaceAll('1:08.123', '1:09.999');
  const host = { resourceManager: { getRawFileContent: async () => Buffer.from(baseline) } };
  const loadWithBaseline = open({
    util: { TextDecoder: class { decodeToString(bytes) { return bytes.toString(); } } },
    ResultUpdates: { async load(_ctx, _scope, value, _network, display) { display(value); } }
  });
  displays.length = 0;
  await loadWithBaseline(host, 'FE', '2022-2023', () => true, show);
  assert.equal(displays.length, 1);
  assert.equal(displays[0].events[0].qualifyingClassification[0].final, '1:08.123');
});

test('a meeting keeps stable ids, class tabs and an empty classification', () => {
  const meeting = api.parseSeriesMeeting(JSON.stringify({
    series: 'WEC', season: 2024, source: 'https://query.wikidata.org/sparql', license: 'CC0',
    coverage: 'dates-and-recorded-winners', gap: '不完整',
    events: [
      { id: 'wec:2024:Q200', name: 'Sample 6 Hours', circuit: 'Spa', round: 1, date: '2024-05-11', status: 'completed',
        sessions: [{ id: 'race', label: '正赛', status: 'completed' }],
        classification: [
          { position: 1, drivers: ['Crew One', 'Crew Two'], team: '', className: 'Hypercar', gap: '', result: 'winner' },
          { position: 0, drivers: ['GT Crew'], team: '', className: 'LMGT3', gap: '', result: 'DNF', laps: 0 }
        ] },
      { id: 'wec:2024:Q300', name: 'Future', circuit: '', round: 2, date: '2027-05-24', status: 'scheduled',
        sessions: [], classification: [] }
    ]
  }));
  assert.equal(meeting.events[0].id, 'wec:2024:Q200');
  assert.equal(meeting.events[0].classification[0].laps, null);
  assert.equal(meeting.events[0].classification[1].laps, 0);
  assert.deepEqual([...api.classNames(meeting, 'wec:2024:Q200')], ['Hypercar', 'LMGT3']);
  assert.equal(meeting.events[1].classification.length, 0);
  assert.equal(api.statusLabel('cancelled'), '已取消');
  assert.equal(api.parseSeriesMeeting('{'), undefined);
  const copy = JSON.parse(JSON.stringify(meeting));
  copy.events.push(copy.events[0]);
  assert.equal(api.parseSeriesMeeting(JSON.stringify(copy)), undefined);
});
