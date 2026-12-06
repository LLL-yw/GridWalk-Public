// Geometry regression checks; actual ArkUI size events are verified on the emulator.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const filename = 'forms/WidgetLayout.ets';
let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename });
source = source.replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
const sandbox = vm.createContext({});
vm.runInContext(source, sandbox, { filename });
const isWideWidget = vm.runInContext('isWideWidget', sandbox);

test('phone and tablet cards choose layout by aspect ratio and respond to resizing', () => {
  // Real simulator 2x4 geometry, alongside a larger square tablet card.
  assert.equal(isWideWidget(344.04, 158), true);
  assert.equal(isWideWidget(158, 158), false);
  assert.equal(isWideWidget(440, 440), false);
  assert.equal(isWideWidget(440, 210), true);
  assert.equal(isWideWidget(158, 158, true), false);
  assert.equal(isWideWidget(344.04, 158, false), true);
});

test('missing or invalid geometry keeps the previous layout', () => {
  for (const [width, height] of [[0, 0], [344, 0], [-1, 158], [344, -1],
    [NaN, 158], [344, Infinity], [undefined, undefined]]) {
    assert.equal(isWideWidget(width, height), false);
    assert.equal(isWideWidget(width, height, true), true);
    assert.equal(isWideWidget(width, height, false), false);
  }
});

test('session rows fit the measured desktop viewport without showing a clipped final clock', () => {
  const fit = vm.runInContext('fittedSessionRowHeight', sandbox);
  for (const height of [65.5, 80, 85.25, 92, 107, 116]) {
    for (const scale of [1, 1.15, 1.25]) {
      const row = fit(height, 32, scale);
      assert.ok(row >= 22 * scale);
      assert.ok(Math.abs(height / row - Math.round(height / row)) < 1e-6);
    }
  }
  assert.equal(fit(0, 32, 1), 32);
});

test('card text applies native scale exactly once and retains readable rows inside a 150vp host at 200 percent',()=>{
  const {widgetTextScale,widgetTextSize,widgetHeaderHeight,widgetSessionRowHeight}=vm.runInContext(
    '({widgetTextScale,widgetTextSize,widgetHeaderHeight,widgetSessionRowHeight})',sandbox);
  for(const invalid of [undefined,NaN,Infinity,0,-1])assert.equal(widgetTextScale(invalid),1);
  assert.equal(widgetTextScale(3),2);assert.equal(widgetTextScale(.85),.85);
  assert.equal(widgetTextSize(14,2),'28vp','vp prevents a second implicit fp multiplication');
  assert.equal(widgetTextSize(12,1.45),'17.4vp');
  for(const scale of [1,1.15,1.3,1.45,1.6,1.8,2]){
    const viewport=150-20-4-widgetHeaderHeight(scale);
    assert.ok(viewport>=widgetSessionRowHeight(scale),`one complete row must fit at ${scale}`);
  }
  assert.equal(widgetHeaderHeight(2),50);assert.equal(widgetSessionRowHeight(2),72);
});
