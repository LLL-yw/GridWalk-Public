const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const main = path.join(__dirname, '../entry/src/main');
const read = (file) => fs.readFileSync(path.join(main, 'ets', file), 'utf8');

test('the root page loads every font before building and retries only failed families on re-entry', () => {
  assert.match(read('pages/Index.ets'), /aboutToAppear\(\): void \{\s*registerAppFonts\(\)/);
  const loads = [];
  const failures = [];
  const collection = {
    loadFontSyncWithCheck(family, resource) {
      assert.ok(fs.statSync(path.join(main, 'resources/rawfile', resource)).size > 0);
      loads.push(family);
      if (loads.length === 1) throw Object.assign(new Error('test read failure'), { code: 25900006 });
    }
  };
  const context = vm.createContext({
    text: { FontCollection: { getGlobalInstance: () => collection } },
    $rawfile: (value) => value,
    hilog: { warn: (_domain, _tag, _format, family, code) => failures.push([family, code]) }
  });
  const source = read('common/AppFonts.ets').replace(/^import .*;\s*$/gm, '').replace(/^export /gm, '');
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }), context);
  context.registerAppFonts();
  const families = [...read('common/Typography.ets').matchAll(/readonly \w+: string = '([^']+)'/g)]
    .flatMap((match) => match[1].split(', '));
  assert.deepEqual(new Set(loads), new Set([...families, 'GridWalk Formula 1']));
  assert.deepEqual(failures, [[loads[0], 25900006]]);
  const firstLoadCount = loads.length;
  context.registerAppFonts();
  context.registerAppFonts();
  assert.deepEqual(loads.slice(firstLoadCount), [loads[0]]);
});

test('desktop fonts use the card-local collection, share pending loads, and tolerate renderer recycling', async () => {
  const loads = [];
  let acknowledge;
  let collection = { async loadFont(name) {
    loads.push(name);
    if (loads.length === 1) await new Promise(resolve => { acknowledge = resolve; });
  } };
  const context = vm.createContext({ text: { FontCollection: { getLocalInstance: () => collection } },
    $rawfile: file => file, hilog: { warn() {} } });
  const source = read('forms/WidgetFonts.ets').replace(/^import .*;\s*$/gm, '').replace(/^export /gm, '');
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }), context);
  context.registerWidgetFonts(); context.registerWidgetFonts();
  assert.deepEqual(loads, ['GridWalk Formula 1']);
  acknowledge(); await new Promise(resolve => setImmediate(resolve));
  assert.equal(loads.length, 3);
  collection = { async loadFont(name) { loads.push(name); } };
  context.registerWidgetFonts(); await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(loads.slice(0,3), loads.slice(3));
});
