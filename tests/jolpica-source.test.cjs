// Native networking is replaced by a narrow SDK test double; parser and complete
// season/round/pagination orchestration execute from the actual .ets source.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function loadSource(nativeHandler = async () => ({ responseCode: 200, result: '{}' }), runtime = {}) {
  const native = { created: 0, destroyed: 0, requests: [] };
  const http = {
    RequestMethod: { GET: 'GET' }, HttpDataType: { STRING: 0 },
    createHttp() {
      native.created += 1;
      let destroyed = false;
      return {
        async request(url, options) {
          native.requests.push({ url, options, startedAt: Date.now() });
          return nativeHandler(url, options);
        },
        destroy() {
          assert.equal(destroyed, false, 'each HTTP resource must be destroyed once');
          destroyed = true;
          native.destroyed += 1;
        }
      };
    }
  };
  const context = vm.createContext({ PrivacyAccess: { networkAllowed: () => true }, hilog: { warn: console.warn }, http, setTimeout, clearTimeout, console, ...runtime });
  for (const file of ['domain/F1Models.ets', 'data/JolpicaParser.ets', 'data/GridWalkHttp.ets', 'data/JolpicaDataSource.ets']) {
    let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', file), 'utf8');
    source = stripTypeScriptTypes(source.replace(/^import .*;\r?$/gm, ''), { mode: 'strip', sourceUrl: file });
    source = source.replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
    vm.runInContext(source, context, { filename: file });
  }
  const classes = vm.runInContext('({ JolpicaParser, JolpicaDataSource, JolpicaNativeTransport, DataRateLimitError })', context);
  return { ...classes, native };
}

test('a cold GridWalk session retries once within the caller deadline', async () => {
  const url = 'https://api.jolpi.ca/ergast/f1/2026/2/sprint.json';
  const cold = { responseCode:503, header:{'Retry-After':'0'}, result:'' };
  let calls = 0;
  const layer = loadSource(async () => ++calls === 1 ? cold : { responseCode:200, header:{'X-GridWalk-Cache':'fresh'}, result:'ready' });
  assert.equal(await new layer.JolpicaNativeTransport().get(url,Date.now()+3000),'ready');
  assert.equal(layer.native.destroyed,2);
  const down = loadSource(async () => cold);
  await assert.rejects(new down.JolpicaNativeTransport().get(url,Date.now()+3000),/503/);
  assert.equal(down.native.created,2);
  const short = loadSource(async () => cold);
  await assert.rejects(new short.JolpicaNativeTransport().get(url,Date.now()+600),/503/);
  assert.equal(short.native.created,1);
});

function race(season, round) {
  return { season: String(season), round: String(round), raceName: `Race ${round}`,
    Circuit: { circuitId: `circuit_${round}`, circuitName: `Circuit ${round}`, Location: { country: 'Country' } },
    date: '2026-10-18', time: '19:00:00Z',
    FirstPractice: { date: '2026-10-16', time: '17:00:00Z' },
    Qualifying: { date: '2026-10-17', time: '19:00:00Z' } };
}
function driver(id, position, points, constructors = [{ constructorId: 'mclaren', name: 'McLaren' }]) {
  return { position: String(position), points: String(points), wins: '1',
    Driver: { driverId: id, givenName: 'Given', familyName: id, code: id.slice(0, 3).toUpperCase() }, Constructors: constructors };
}
function team(id, position, points) {
  return { position: String(position), points: String(points), wins: '2', Constructor: { constructorId: id, name: id } };
}
function calendar(season, rows, offset = 0, total = rows.length, limit = 100) {
  return JSON.stringify({ MRData: { series: 'f1', limit: String(limit), offset: String(offset), total: String(total),
    RaceTable: { season: String(season), Races: rows } } });
}
function standings(season, round, kind, rows, offset = 0, total = rows.length, limit = 100) {
  return JSON.stringify({ MRData: { series: 'f1', limit: String(limit), offset: String(offset), total: String(total),
    StandingsTable: { season: String(season), round: String(round), StandingsLists: [{ season: String(season), round: String(round), [kind]: rows }] } } });
}
function successfulTransport(season = 2026, override = undefined) {
  const requests = [];
  const transport = {
    async get(url, deadline) {
      requests.push({ url, deadline });
      assert.ok(deadline > Date.now());
      const route = new URL(url);
      assert.ok(!route.pathname.includes('current'));
      const offset = Number(route.searchParams.get('offset'));
      const limit = Number(route.searchParams.get('limit'));
      const rows = [driver('norris', 1, 12.5), driver('piastri', 2, 10), driver('other', 3, 3)];
      let body;
      if (route.pathname.endsWith('/races.json')) {
        body = calendar(season, [1, 2, 3, 4].slice(offset, offset + 2).map(round => race(season, round)), offset, 4, 2);
      } else if (route.pathname.endsWith('/driverstandings.json')) {
        const round = limit === 1 ? 4 : 3;
        body = standings(season, round, 'DriverStandings', rows.slice(offset, offset + (limit === 1 ? 1 : 2)), offset, 3, limit === 1 ? 1 : 2);
      } else {
        body = standings(season, 3, 'ConstructorStandings', [team('mclaren', 1, 99), team('unknown', 2, 50)].slice(offset, offset + 1), offset, 2, 1);
      }
      return override === undefined ? body : override(url, body, requests);
    }
  };
  return { transport, requests };
}

test('complete snapshot pins both paginated tables to the common round and preserves official constructor points', async () => {
  const layer = loadSource();
  const fixture = successfulTransport();
  const snapshot = await new layer.JolpicaDataSource(fixture.transport).loadSnapshot(2026);
  assert.equal(snapshot.isDemo, false);
  assert.equal(snapshot.standingsRound, 3);
  assert.equal(snapshot.races.length, 4);
  assert.equal(snapshot.races[0].circuitId, 'circuit_1');
  assert.equal(snapshot.drivers.length, 3);
  assert.equal(snapshot.drivers[0].points, 12.5);
  assert.equal(snapshot.teams[0].points, 99, 'constructor points must not be derived from driver points');
  assert.equal(snapshot.teams[1].color, '#8793A6');
  assert.match(snapshot.source, /Jolpica.*3.*非实时/);
  assert.ok(Number.isFinite(Date.parse(snapshot.fetchedAt)));
  assert.ok(snapshot.version > 0);
  const pinned = fixture.requests.filter(request => new URL(request.url).searchParams.get('limit') === '100' && request.url.includes('standings'));
  assert.ok(pinned.every(request => request.url.includes('/2026/3/')));
  assert.ok(pinned.some(request => request.url.endsWith('offset=2')));
  assert.ok(pinned.some(request => request.url.endsWith('offset=1')));
  assert.equal(new Set(fixture.requests.map(request => request.deadline)).size, 1);
});

test('explicit 2025 stays 2025; invalid years never start a request', async () => {
  const layer = loadSource();
  const fixture = successfulTransport(2025);
  const source = new layer.JolpicaDataSource(fixture.transport);
  assert.equal((await source.loadSnapshot(2025)).season, 2025);
  assert.ok(fixture.requests.every(request => request.url.includes('/2025/')));
  const count = fixture.requests.length;
  await assert.rejects(source.loadSnapshot(NaN), /年份/);
  await assert.rejects(source.loadSnapshot(2026.5), /年份/);
  assert.equal(fixture.requests.length, count);
});

test('date-only times stay unpublished and sprint shootout maps without inventing missing sessions', () => {
  const layer = loadSource();
  const raw = race(2026, 1);
  delete raw.time;
  delete raw.FirstPractice.time;
  raw.SprintShootout = { date: '2026-10-16', time: '21:00:00Z' };
  raw.Sprint = { date: '2026-10-17', time: '16:00:00Z' };
  const parsed = layer.JolpicaParser.racePage(calendar(2026, [raw]), 2026, 0).races[0];
  assert.equal(parsed.startAtUtc, '');
  assert.equal(parsed.sessions.find(session => session.id.endsWith('-fp1')).startAtUtc, '');
  assert.equal(parsed.sessions.find(session => session.type === 'race').startAtUtc, '');
  assert.equal(parsed.sessions.filter(session => session.type === 'practice').length, 1);
  assert.equal(parsed.sessions.find(session => session.type === 'sprintQualifying').startAtUtc, '2026-10-16T21:00:00.000Z');
  assert.equal(layer.JolpicaParser.utc('2026-10-18', '19:00:00Z'), '2026-10-18T19:00:00.000Z');
  assert.throws(() => layer.JolpicaParser.utc('2026-02-30', undefined), /日期/);
  assert.throws(() => layer.JolpicaParser.utc('2026-10-18', '19:00:00'), /UTC/);
});

test('multi-team season history is not presented as a current-team assignment', () => {
  const layer = loadSource();
  const row = driver('transfer', 1, 10, [{ constructorId: 'rb', name: 'RB' }, { constructorId: 'red_bull', name: 'Red Bull' }]);
  const parsed = layer.JolpicaParser.driverPage(standings(2026, 3, 'DriverStandings', [row]), 2026, 0, 3).drivers[0];
  assert.equal(parsed.teamId, '');
  assert.equal(parsed.teamName, 'RB / Red Bull');
  assert.equal(parsed.color, '#8793A6');
});

test('malformed JSON, wrong season/series, invalid points, and mismatched pinned round are rejected', () => {
  const layer = loadSource();
  assert.throws(() => layer.JolpicaParser.racePage('<html>server error</html>', 2026, 0), /JSON/);
  assert.throws(() => layer.JolpicaParser.racePage('null', 2026, 0), /F1/);
  assert.throws(() => layer.JolpicaParser.racePage(calendar(2025, [race(2025, 1)]), 2026, 0), /赛季/);
  assert.throws(() => layer.JolpicaParser.racePage(calendar(2026, [race(2026, 1)]).replace('"f1"', '"other"'), 2026, 0), /F1/);
  assert.throws(() => layer.JolpicaParser.driverPage(standings(2026, 4, 'DriverStandings', [driver('norris', 1, 10)]), 2026, 0, 3), /站次/);
  assert.throws(() => layer.JolpicaParser.driverPage(standings(2026, 3, 'DriverStandings', [driver('norris', 1, 'NaN')]), 2026, 0, 3), /积分/);
});

test('empty common-round table, moving totals, bad offset, and duplicate pages fail the whole sync', async () => {
  const layer = loadSource();
  for (const failure of ['empty', 'total', 'offset', 'duplicate']) {
    const fixture = successfulTransport(2026, (url, body) => {
      const route = new URL(url);
      if (route.pathname.includes('/3/driverstandings') && route.searchParams.get('offset') === '0' && failure === 'empty') {
        const parsed = JSON.parse(body);
        parsed.MRData.total = '0';
        parsed.MRData.StandingsTable.StandingsLists = [];
        return JSON.stringify(parsed);
      }
      if (route.pathname.includes('/3/driverstandings') && route.searchParams.get('offset') === '2') {
        const parsed = JSON.parse(body);
        if (failure === 'total') parsed.MRData.total = '4';
        if (failure === 'offset') parsed.MRData.offset = '0';
        if (failure === 'duplicate') parsed.MRData.StandingsTable.StandingsLists[0].DriverStandings[0].Driver.driverId = 'norris';
        return JSON.stringify(parsed);
      }
      return body;
    });
    await assert.rejects(new layer.JolpicaDataSource(fixture.transport).loadSnapshot(2026), /Jolpica/);
  }
});

test('native HTTP always releases resources on HTTP errors, non-string responses, and network rejection', async () => {
  for (const result of [{ responseCode: 429, result: '{}' }, { responseCode: 503, result: '{}' },
    { responseCode: 200, result: {} }, new Error('Network failed')]) {
    const layer = loadSource(async () => { if (result instanceof Error) throw result; return result; });
    const transport = new layer.JolpicaNativeTransport('');
    await assert.rejects(transport.get('https://api.jolpi.ca/ergast/f1/2026/races.json', Date.now() + 1000));
    assert.equal(layer.native.created, 1);
    assert.equal(layer.native.destroyed, 1);
  }
});

test('native requests carry User-Agent and use serial rate spacing, bounded timeouts, and no platform cache', async () => {
  const layer = loadSource(async () => ({ responseCode: 200, result: '{}' }));
  const transport = new layer.JolpicaNativeTransport('');
  const deadline = Date.now() + 3000;
  await Promise.all([transport.get('https://api.jolpi.ca/a', deadline), transport.get('https://api.jolpi.ca/b', deadline)]);
  assert.equal(layer.native.destroyed, 2);
  const [first, second] = layer.native.requests;
  assert.ok(second.startedAt - first.startedAt >= 340);
  assert.equal(first.options.header['User-Agent'], 'GridWalk (HarmonyOS)');
  assert.equal(first.options.header.Accept, 'application/json');
  assert.equal(first.options.usingCache, false);
  assert.ok(first.options.connectTimeout <= 8000);
  assert.ok(first.options.readTimeout <= 15000);
  assert.equal(first.options.maxLimit, 1000000);
});

test('a stalled native request hits its overall deadline and is destroyed once', async () => {
  const layer = loadSource(() => new Promise(() => {}));
  const transport = new layer.JolpicaNativeTransport('');
  await assert.rejects(transport.get('https://api.jolpi.ca/stalled', Date.now() + 30), /超时/);
  assert.equal(layer.native.destroyed, 1);
  const expired = loadSource();
  await assert.rejects(new expired.JolpicaNativeTransport('').get('https://api.jolpi.ca/expired', Date.now() - 1), /超时/);
  assert.equal(expired.native.created, 0);
});

test('Retry-After supports seconds, case-insensitive names and all HTTP UTC date forms with bounded fallback',async()=>{
  const at=Date.parse('2026-11-06T00:00:00Z');
  const cases=[['retry-after','2',2000],['RETRY-AFTER',90,90000],['Retry-After','Fri, 06 Nov 2026 00:01:30 GMT',90000],
    ['retry-after','Friday, 06-Nov-26 00:01:30 GMT',90000],['retry-after','Fri Nov  6 00:01:30 2026',90000],
    ['retry-after','not a date',60000],['retry-after','0.5',60000],['retry-after','0',1000],
    ['retry-after','999999999999',86400000],['retry-after','9'.repeat(400),60000]];
  for(const [key,value,delay] of cases){
    const layer=loadSource(async()=>({responseCode:429,result:'{}',header:{[key]:value}}),{Date:class extends Date{static now(){return at;}}});
    await assert.rejects(new layer.JolpicaNativeTransport('').get('https://api.jolpi.ca/test',at+1000),error=>{
      assert.ok(error instanceof layer.DataRateLimitError);assert.equal(error.retryAt,at+delay);
      assert.match(error.publicMessage(at),/请求过于频繁/);return true;
    });
    assert.equal(layer.native.created,1);assert.equal(layer.native.destroyed,1);
  }
});

test('a host cooldown suppresses queued and new-instance requests without blocking other data origins',async()=>{
  const at=Date.parse('2026-11-06T00:00:00Z');let calls=0;
  const layer=loadSource(async()=>++calls===1?{responseCode:429,result:'{}',header:{'retry-after':'60'}}:{responseCode:200,result:'ok'},
    {Date:class extends Date{static now(){return at;}}});
  const transport=new layer.JolpicaNativeTransport('');
  const results=await Promise.allSettled([transport.get('https://api.jolpi.ca/a',at+1000),transport.get('https://api.jolpi.ca/b',at+1000)]);
  assert.equal(results.every(r=>r.status==='rejected'),true);assert.equal(layer.native.created,1);
  await assert.rejects(new layer.JolpicaNativeTransport('').get('https://API.JOLPI.CA/another',at+1000),layer.DataRateLimitError);
  assert.equal(layer.native.created,1);
  assert.equal(await new layer.JolpicaNativeTransport('').get('https://www.fiaformula2.com/test',at+1000),'ok');
  assert.equal(layer.native.created,2);assert.equal(layer.native.destroyed,2);
});

test('cooldown expiry and backward clock correction recover, while impossible spacing and invalid deadlines allocate no request',async()=>{
  const at=Date.parse('2026-11-06T00:00:00Z');
  for(const adjustment of [61000,-10000]){
    let clock=at;let calls=0;const layer=loadSource(async()=>++calls===1?{responseCode:429,result:'{}'}:{responseCode:200,result:'ok'},
      {Date:class extends Date{static now(){return clock;}}});
    const transport=new layer.JolpicaNativeTransport('');
    await assert.rejects(transport.get('https://api.jolpi.ca/test',clock+1000),layer.DataRateLimitError);
    clock+=adjustment;
    assert.equal(await transport.get('https://api.jolpi.ca/test',clock+1000),'ok');assert.equal(layer.native.created,2);
  }
  const layer=loadSource(async()=>({responseCode:200,result:'ok'}),{Date:class extends Date{static now(){return at;}}});
  const transport=new layer.JolpicaNativeTransport('');await transport.get('https://api.jolpi.ca/test',at+1000);
  await assert.rejects(transport.get('https://api.jolpi.ca/test',at+100),/超时/);
  for(const deadline of [at-1,NaN,Infinity])await assert.rejects(transport.get('https://api.jolpi.ca/test',deadline),/超时/);
  assert.equal(layer.native.created,1);assert.equal(layer.native.destroyed,1);
});

test('different instances share same-origin serial spacing, including differently cased hosts',async()=>{
 let active=0;const layer=loadSource(async()=>{
  assert.equal(++active,1);await new Promise(resolve=>setTimeout(resolve,15));active--;
  return{responseCode:200,result:'ok'};
 });
 const a=new layer.JolpicaNativeTransport(''),b=new layer.JolpicaNativeTransport('');const deadline=Date.now()+3000;
 await Promise.all([a.get('https://api.jolpi.ca/a',deadline),b.get('https://API.JOLPI.CA/b',deadline),a.get('https://api.jolpi.ca/c',deadline)]);
 const times=layer.native.requests.map(r=>r.startedAt);
 assert.ok(times[1]-times[0]>=340);assert.ok(times[2]-times[1]>=340);
 assert.equal(layer.native.created,3);assert.equal(layer.native.destroyed,3);
});

test('a stalled source does not block other origins and expired queued work allocates no HTTP handle',async()=>{
 const at=Date.now();let clock=at;let release,entered;
 const waiting=new Promise(resolve=>entered=resolve);const gate=new Promise(resolve=>release=resolve);
 const layer=loadSource(async url=>{
  if(url.includes('/stalled')){entered();await gate;}
  return{responseCode:200,result:'ok'};
 },{Date:class extends Date{static now(){return clock;}}});
 const a=new layer.JolpicaNativeTransport(''),b=new layer.JolpicaNativeTransport('');
 const stalled=a.get('https://api.jolpi.ca/stalled',at+3000);await waiting;
 const queued=b.get('https://api.jolpi.ca/expired',at+500);const rejected=assert.rejects(queued,/超时/);
 assert.equal(await b.get('https://www.fiaformula2.com/free',at+3000),'ok');
 clock=at+600;release();await stalled;await rejected;
 assert.equal(layer.native.created,2);assert.equal(layer.native.destroyed,2);
});

test('a failed shared request releases the host queue for a different instance to recover',async()=>{
 let calls=0;const layer=loadSource(async()=>{
  if(++calls===1)throw Error('offline');return{responseCode:200,result:'recovered'};
 });
 const a=new layer.JolpicaNativeTransport(''),b=new layer.JolpicaNativeTransport('');const deadline=Date.now()+3000;
 const results=await Promise.allSettled([a.get('https://api.jolpi.ca/a',deadline),b.get('https://api.jolpi.ca/b',deadline)]);
 assert.equal(results[0].status,'rejected');assert.equal(results[1].value,'recovered');
 assert.equal(layer.native.destroyed,2);
});
