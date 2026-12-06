const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function load(header = { 'X-GridWalk-Cache': 'fresh' }) {
  const requests = [];
  const http = { RequestMethod: { GET: 'GET' }, HttpDataType: { STRING: 0 },
    createHttp: () => ({ request: async url => {
      requests.push(url); return { responseCode: 200, result: '{}', header };
    }, destroy() {} }) };
  const context = vm.createContext({ PrivacyAccess: { networkAllowed: () => true }, hilog: { warn: console.warn }, http, setTimeout, clearTimeout });
  for (const name of ['GridWalkHttp', 'JolpicaDataSource']) {
    const source = fs.readFileSync(`entry/src/main/ets/data/${name}.ets`, 'utf8')
      .replace(/^import .*;\r?$/gm, '').replace(/\bexport\s+/g, '');
    vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }), context);
  }
  return { ...vm.runInContext('({GridWalkEndpoint,JolpicaNativeTransport})', context), requests };
}

test('disabled backend preserves original endpoints', () => {
  const { GridWalkEndpoint } = load();
  const url = 'https://api.jolpi.ca/ergast/f1/2026/races.json?limit=100&offset=0';
  assert.equal(GridWalkEndpoint.resolve(url, ''), url);
});

test('backend maps all app sources without changing source attribution URLs', () => {
  const { GridWalkEndpoint: E } = load();
  for (const kind of ['races', 'driverstandings', 'constructorstandings', 'results', 'qualifying', 'sprint']) {
    const path = `/ergast/f1/2026/1/${kind}.json?limit=100&offset=0`;
    assert.equal(E.resolve('https://api.jolpi.ca' + path, 'https://api.example.com'), 'https://api.example.com' + path);
  }
  assert.equal(E.resolve('https://www.fiaformula2.com/en/standings/2026/drivers', 'https://api.example.com'),
    'https://api.example.com/junior/f2/2026/drivers');
});

test('backend rejects HTTP, URL credentials, paths and unrecognized sources', () => {
  const { GridWalkEndpoint: E } = load();
  for (const origin of ['http://api.example.com', 'https://user@api.example.com', 'https://api.example.com/path']) {
    assert.throws(() => E.resolve('https://api.jolpi.ca/ergast/f1/2026/races.json', origin));
  }
  assert.throws(() => E.resolve('https://other.example.com/data', 'https://api.example.com'));
});

test('native transport uses configured cache endpoint', async () => {
  const layer = load();
  const t = new layer.JolpicaNativeTransport('https://api.example.com');
  assert.equal(await t.get('https://api.jolpi.ca/ergast/f1/2026/races.json', Date.now()+2000), '{}');
  assert.deepEqual(layer.requests, ['https://api.example.com/ergast/f1/2026/races.json']);
});

test('native transport defaults to the production GridWalk API', async () => {
  const layer = load();
  const transport = new layer.JolpicaNativeTransport();
  await transport.get('https://api.jolpi.ca/ergast/f1/2026/races.json', Date.now() + 2000);
  assert.deepEqual(layer.requests, ['https://api.leiyiwei.com/ergast/f1/2026/races.json']);
});

test('stale or missing cache metadata is kept and marked outdated', async () => {
  for (const headers of [{ 'x-gridwalk-cache': 'stale' }, {}]) {
    const layer = load(headers);
    const t = new layer.JolpicaNativeTransport('https://api.example.com');
    assert.equal(await t.get('https://api.jolpi.ca/ergast/f1/2026/races.json', Date.now()+2000), '{}');
    assert.equal(t.cacheNotice, '数据可能不是最新');
  }
  const fresh = load({ 'X-GridWalk-Cache': 'fresh' });
  const ok = new fresh.JolpicaNativeTransport('https://api.example.com');
  assert.equal(await ok.get('https://api.jolpi.ca/ergast/f1/2026/races.json', Date.now()+2000), '{}');
  assert.equal(ok.cacheNotice, '');
});

test('views share only in-flight requests, recheck privacy and can retry after failure', async () => {
  let online = true;
  let calls = 0, destroyed = 0, release, fail;
  const http = { RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { STRING: 0 }, createHttp() {
    return {
      request() { calls++; return new Promise((resolve, reject) => { release = resolve; fail = reject; }); },
      destroy() { destroyed++; }
    };
  } };
  const context = vm.createContext({ http, PrivacyAccess: { networkAllowed: () => online }, setTimeout, clearTimeout });
  const source = fs.readFileSync('entry/src/main/ets/data/GridWalkHttp.ets', 'utf8')
    .replace(/^import .*;\r?$/gm, '').replace(/\bexport\s+/g, '');
  vm.runInContext(stripTypeScriptTypes(source), context);
  const transport = vm.runInContext('GridWalkHttp', context);
  for (const request of [() => transport.season('/series/f3/2024'), () => transport.history('2024'),
    () => transport.resultChanges('history/f1/2025', {})]) {
    const count = calls;
    const first = request(), second = request();
    assert.equal(calls, count + 1);
    online = false;
    await assert.rejects(request(), /隐私/);
    online = true;
    fail(new Error('offline'));
    for (const item of await Promise.allSettled([first, second])) { assert.equal(item.status, 'rejected'); }
    const next = request();
    release({ responseCode: 200, result: 'ok' });
    assert.equal((await next).result, 'ok');
    assert.equal(calls, count + 2);
    assert.equal(destroyed, calls);
  }
  const old = transport.resultChanges('history/f1/2025', { one: 'a'.repeat(64) });
  const resolveOld = release;
  const updated = transport.resultChanges('history/f1/2025', { one: 'b'.repeat(64) });
  assert.notEqual(release, resolveOld, 'different installed versions need their own response');
  release({ responseCode: 200, result: 'updated' });
  resolveOld({ responseCode: 200, result: 'old' });
  assert.equal((await old).result, 'old');
  assert.equal((await updated).result, 'updated');
});
