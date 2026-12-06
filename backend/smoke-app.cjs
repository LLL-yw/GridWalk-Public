// Optional live contract test through an SSH tunnel; never run by ordinary unit tests.
// ssh -N -L 127.0.0.1:18787:127.0.0.1:8787 admin@SERVER
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const { stripTypeScriptTypes } = require('node:module');
const base = process.env.GRIDWALK_TEST_URL || 'http://127.0.0.1:18787';
const http = { RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { STRING: 0 }, createHttp() {
  const controller = new AbortController();
  return { async request(url, options) {
    const parsed = new URL(url);
    assert.equal(parsed.origin, 'https://api.leiyiwei.com');
    const response = await fetch(base + parsed.pathname + parsed.search, {
      signal: controller.signal, method: options.method, headers: options.header,
      body: options.method === 'POST' ? options.extraData : undefined
    });
    return { responseCode: response.status, result: await response.text(), header: Object.fromEntries(response.headers) };
  }, destroy() { controller.abort(); } };
} };
const context = vm.createContext({ PrivacyAccess: { networkAllowed: () => true }, hilog: { warn: console.warn }, http, setTimeout, clearTimeout, console });
for (const file of ['domain/SeasonWindow.ets', 'domain/F1Models.ets', 'data/JolpicaParser.ets', 'data/GridWalkHttp.ets', 'data/JolpicaDataSource.ets',
  'domain/JuniorStandings.ets', 'data/JuniorStandingsParser.ets', 'domain/SeasonCatalog.ets',
  'domain/F1Results.ets', 'data/F1ResultsParser.ets']) {
  let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', file), 'utf8');
  source = source.replace(/^import .*;\r?$/gm, '').replace(/\bexport\s+/g, '');
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }), context, { filename: file });
}
const classes = vm.runInContext('({JolpicaNativeTransport,JolpicaDataSource,JuniorStandingsParser,JuniorStandings,F1ResultsParser,F1Results})', context);
const meetingSource = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/domain/SeriesMeeting.ets'), 'utf8');
vm.runInContext(stripTypeScriptTypes(meetingSource.replace(/^import .*;\r?$/gm, '').replace(/\bexport\s+/g, '')), context);
const parseMeeting = vm.runInContext('parseSeriesMeeting', context);
(async () => {
  const transport = new classes.JolpicaNativeTransport();
  async function check(label, load) {
    try {
      await load();
    } catch (error) {
      console.error(label, error.message);
      process.exitCode = 1;
    }
  }
  const calendars = require('./published-calendars.json');
  const client = vm.runInContext('GridWalkHttp', context);
  const manifest = require('../entry/src/main/resources/rawfile/result-versions.json');
  for (const scope of ['history/f1/2025', 'series/f2/2025', 'series/f3/2025',
    'series/fe/2024-2025', 'series/indycar/2025', 'series/wec/2025', 'practice/f2/2025']) {
    await check(scope, async () => {
      assert.ok(Object.keys(manifest[scope]).length);
      const response = await client.resultChanges(scope, manifest[scope]);
      assert.equal(response.responseCode, 200);
      const data = JSON.parse(response.result);
      assert.equal(data.scope, scope);
      assert.ok(Array.isArray(data.changes));
      const installed = { ...manifest[scope] };
      for (const item of data.changes) {
        assert.match(item.version, /^[0-9a-f]{64}$/);
        assert.ok(item.key && item.value);
        installed[item.key] = item.version;
      }
      // These past seasons do not change during the test. A client caught up to the
      // server should receive an empty patch instead of downloading the season again.
      if (data.changes.length) {
        const next = await client.resultChanges(scope, installed);
        assert.equal(next.responseCode, 200);
        assert.deepEqual(JSON.parse(next.result), { scope, changes: [] });
      }
      console.log(scope, data.changes.length, 'updated entries');
    });
  }
  for (const [key, published] of Object.entries(calendars)) {
    await check(key, async () => {
      const [series, year] = key.split('/');
      const season = series === 'fe' ? vm.runInContext('feSeasonNumber', context)(`${Number(year)-1}-${year}`) : undefined;
      const response = await fetch(base + '/series/' + (season ? 'fe/season-' + season : key));
      assert.equal(response.status, 200);
      const parsed = parseMeeting(await response.text(), season);
      assert.equal(parsed.series, series);
      assert.equal(parsed.season, Number(year));
      assert.ok(parsed.events.length);
      if (parsed.coverage === 'published-calendar') {
        assert.equal(parsed.events.length, published.rounds.length);
        assert.ok(parsed.events.every(event => event.status === 'scheduled' && !event.classification.length));
      }
      console.log(key, parsed.coverage, parsed.events.length);
    });
  }
  for (const year of [2025, 2026]) {
    await check('F1 ' + year, async () => {
      const at = performance.now();
      const snapshot = await new classes.JolpicaDataSource(transport).loadSnapshot(year);
      console.log(JSON.stringify({ series: 'F1', year, round: snapshot.standingsRound,
        races: snapshot.races.length, drivers: snapshot.drivers.length, teams: snapshot.teams.length,
        elapsedMs: Math.round(performance.now() - at) }));
    });
  }
  for (const series of ['F2', 'F3']) {
    for (const archived of require('../tools/junior-standings/archive-2025-source.json').snapshots.filter(s => s.series === series)) {
      await check(series + ' FIA final', async () => {
        const read = kind => transport.get(classes.JuniorStandings.url(series, archived.season, kind), Date.now()+15000);
        const parsed = classes.JuniorStandingsParser.parse(await read('drivers'), await read('teams'), series, archived.season);
        assert.deepEqual(JSON.parse(JSON.stringify(parsed)), archived);
        console.log(series, archived.season, 'FIA final', parsed.drivers.length, parsed.teams.length);
      });
    }
    await check(series + ' 2026', async () => {
      const drivers = await transport.get(classes.JuniorStandings.url(series, 2026, 'drivers'), Date.now()+15000);
      const teams = await transport.get(classes.JuniorStandings.url(series, 2026, 'teams'), Date.now()+15000);
      const snapshot = classes.JuniorStandingsParser.parse(drivers, teams, series, 2026);
      console.log(JSON.stringify({series, year: 2026, round: snapshot.round, drivers: snapshot.drivers.length, teams: snapshot.teams.length}));
    });
  }
  await check('F1 2026 正赛', async () => {
    const url = classes.F1Results.url(2026, 1, 'race') + '?limit=100&offset=0';
    const body = await transport.get(url, Date.now()+15000);
    const page = classes.F1ResultsParser.parse(body, 2026, 1, 'race', 0);
    assert.ok(page.total > 0);
    assert.equal(page.rows.length, page.total);
    console.log(JSON.stringify({series: 'F1', year: 2026, round: 1, results: page.total}));
  });
})().catch(error => { console.error(error); process.exitCode = 1; });
