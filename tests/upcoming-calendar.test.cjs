const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function page(archive, allowed = true) {
  const source = fs.readFileSync('entry/src/main/ets/components/UpcomingF1Calendar.ets', 'utf8');
  const logic = source.slice(source.indexOf('const RECHECK_INTERVAL'), source.indexOf('  build()'))
    .replace('@Component', '').replace('export struct', 'class')
    .replace(/@(Prop|State)\s+|@(?:Watch|StorageProp)\('[a-zA-Z]+'\)\s+/g, '') + '}';
  const context = vm.createContext({
    F1CalendarArchive: archive, PrivacyAccess: { networkAllowed: () => allowed },
    RacingArchive: { upcoming: () => [], f1CalendarYears: () => [2030, 2031] }
  });
  const instance = vm.runInContext(stripTypeScriptTypes(logic, { mode: 'strip' }) + '\nnew UpcomingF1Calendar()', context);
  Object.assign(instance, { year: 2030, active: true, alive: true, getUIContext: () => ({ getHostContext: () => ({}) }) });
  return instance;
}

test('a late calendar from the previous selection cannot replace the visible year', async () => {
  let release;
  const first = new Promise(resolve => { release = resolve; });
  const view = page({
    read: async (_, year) => year === 2030 ? first : { fetchedAt: Date.now(), season: year },
    rounds: snapshot => [snapshot.season],
    refresh: () => { throw new Error('unexpected network request'); }
  });
  const old = view.refresh();
  view.year = 2031;
  view.selectYear();
  await new Promise(resolve => setImmediate(resolve));
  release({ fetchedAt: Date.now(), season: 2030 });
  await old;
  assert.deepEqual(view.rounds, [2031]);
  assert.equal(view.busy, false);
});

test('offline or without consent, cached calendars remain visible and discovery makes no network request', async () => {
  for (const network of ['offline', 'online']) {
    let calls = 0;
    const view = page({
      read: async (_, year) => ({ fetchedAt: 1, season: year }),
      rounds: snapshot => [snapshot.season],
      refresh: () => { calls++; }
    }, false);
    view.network = network;
    await view.refresh();
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(view.rounds, [2030]);
    assert.match(view.message, /离线|隐私/);
    assert.equal(calls, 0);
  }
});
