const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
function setup(options = {}) {
  let nextTimer = 0; let time = 0;
  const timers = new Map(); const calls = []; const states = [];
  let callback; let offFails = false;
  const context = vm.createContext({
    motion: { HoldingHandStatus: { NOT_HELD: 0, LEFT_HAND_HELD: 1, RIGHT_HAND_HELD: 2, BOTH_HANDS_HELD: 3, UNKNOWN_STATUS: 16 } },
    setTimeout(fn, delay) { timers.set(++nextTimer, { fn, at: time + delay }); return nextTimer; },
    clearTimeout(id) { timers.delete(id); }
  });
  const source = fs.readFileSync('entry/src/main/ets/common/GripController.ets', 'utf8').replace(/^import .*;\r?$/gm, '');
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
  const C = vm.runInContext('GripController', context);
  const sensor = { supported() { return options.supported !== false; },
    on(fn) { calls.push(['on', fn]); if (options.error) throw { code: options.error }; callback = fn; },
    off(fn) { calls.push(['off', fn]); if (offFails) throw Error('IPC failure'); assert.equal(fn, callback); } };
  const controller = new C(sensor);
  const listener = state => states.push({ ...state });
  return { controller, calls, states, timers, listener, start(mode = 'auto') { controller.start(mode, listener); },
    emit(status) { callback(status); }, savedCallback() { return callback; },
    setOffFailure(value) { offFails = value; },
    tick(ms) { time += ms; for (const [id, task] of [...timers]) if (task.at <= time) { timers.delete(id); task.fn(); } } };
}
test('stable left/right poses debounce; repeated status cannot starve a stable transition', () => {
  const g = setup(); g.start(); g.emit(1); g.tick(200); g.emit(1); g.tick(149);
  assert.equal(g.states.at(-1).side, 'right'); g.tick(1); assert.equal(g.states.at(-1).side, 'left');
  g.emit(2); g.tick(350); assert.equal(g.states.at(-1).side, 'right');
});
test('ambiguous, unheld, both-hands and invalid states keep position and cancel pending flips', () => {
  const g = setup(); g.start(); g.emit(1); g.tick(350);
  for (const state of [0, 3, 16, 999]) { g.emit(2); g.tick(100); g.emit(state); g.tick(500); assert.equal(g.states.at(-1).side, 'left'); }
});
test('finger/scroll/sheet lock defers movement until interaction ends and cancels on stop', () => {
  const g = setup(); g.start(); g.controller.setBlocked(true); g.emit(1); g.tick(1000);
  assert.equal(g.states.at(-1).side, 'right');
  g.controller.setBlocked(false); g.tick(349); assert.equal(g.states.at(-1).side, 'right');
  g.tick(1); assert.equal(g.states.at(-1).side, 'left');
  g.emit(2); g.controller.stop(); g.tick(1000); assert.equal(g.states.at(-1).side, 'left'); assert.equal(g.timers.size, 0);
});
test('stop uses the exact callback; late events from a previous foreground session are ignored', () => {
  const g = setup(); g.start(); const previous = g.savedCallback(); g.controller.stop();
  assert.equal(g.calls[1][0], 'off'); assert.equal(g.calls[1][1], previous);
  const count = g.states.length; previous(1); g.tick(500); assert.equal(g.states.length, count);
  g.start(); previous(1); g.tick(500); assert.equal(g.states.at(-1).side, 'right');
  g.emit(1); g.tick(350); assert.equal(g.states.at(-1).side, 'left');
});
test('manual left/right and off require no sensor registration; capabilities and permission failures degrade safely', () => {
  for (const mode of ['left', 'right', 'off']) { const g = setup(); g.start(mode); assert.equal(g.calls.length, 0); }
  const unavailable = setup({ supported: false }); unavailable.start();
  assert.equal(unavailable.states.at(-1).support, 'unsupported'); assert.equal(unavailable.calls.length, 0);
  for (const [code, expected] of [[801, 'unsupported'], [201, 'denied'], [31500002, 'error']]) {
    const g = setup({ error: code }); g.start(); assert.equal(g.states.at(-1).support, expected);
    g.start('left'); assert.equal(g.states.at(-1).side, 'left');
  }
});
test('failed native cleanup never doubles subscriptions; a later successful stop permits recovery', () => {
  const g = setup(); g.start(); const previous = g.savedCallback(); g.setOffFailure(true); g.controller.stop();
  g.start(); assert.equal(g.calls.filter(call => call[0] === 'on').length, 1);
  assert.equal(g.states.at(-1).support, 'error'); previous(1); g.tick(500); assert.equal(g.states.at(-1).side, 'right');
  g.setOffFailure(false); g.start(); assert.equal(g.calls.filter(call => call[0] === 'on').length, 2);
});
