const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const context = vm.createContext({ palette: () => ({ secondary: 'label', line: 'grid', surface: 'surface' }) });
const model = fs.readFileSync('entry/src/main/ets/domain/PointsTrend.ets', 'utf8');
vm.runInContext(stripTypeScriptTypes(model, { mode: 'strip' }).replace(/\bexport /g, ''), context);
const PointsTrend = vm.runInContext('PointsTrend', context);

test('season and WEC class identity, null observations and tied scoreboard order are preserved', () => {
  const row = (id, values) => ({ id, name: id, values });
  const table = { kind: 'drivers', className: 'LMGT3', rows: [
    row('a', [0, 2.5, 4]), row('b', [null, 0, 5]), row('c', [-2, 0, 4]),
    row('d', [null, null, null]), row('e', [9]), row('f', [9, 8, '']), row('a', [10, 10, 10])
  ] };
  const season = { series: 'wec', season: '2019-2020', rounds: [1, 2, 3].map(i => ({ id: String(i), label: 'R' + i })), tables: [table] };
  const body = JSON.stringify(season);
  assert.equal(PointsTrend.read(body, 'WEC', '2020'), undefined);
  const archive = PointsTrend.read(body, 'WEC', '2019-2020');
  assert.equal(PointsTrend.rows(archive, 'drivers', 'HYPERCAR').length, 0);
  const valid = PointsTrend.rows(archive, 'drivers', 'LMGT3');
  assert.deepEqual(Array.from(valid, r => r.id), ['a', 'b', 'c']);
  assert.deepEqual(Array.from(PointsTrend.comparisonLeaders(valid, 2)), ['b', 'a', 'c']);
  assert.deepEqual(Array.from(PointsTrend.comparisonLeaders(valid, 0)), ['a', 'c']);
  assert.equal(valid[1].values[0], null);
});

test('canvas draws an isolated zero and a real points deduction, breaking at missing rounds', () => {
  const code = fs.readFileSync('entry/src/main/ets/components/PointsTrendView.ets', 'utf8');
  const methods = code.slice(code.indexOf('  private chosen()'), code.indexOf('  @Builder'));
  const View = vm.runInContext(stripTypeScriptTypes('(class View {' + methods + '})', { mode: 'strip' }), context);
  const view = new View();
  const paths = [];
  let path = [];
  const dots = [];
  const canvas = {
    clearRect() {}, fillText() {}, beginPath() { path = []; }, moveTo(x, y) { path.push(['move', x, y]); },
    lineTo(x, y) { path.push(['line', x, y]); }, stroke() { paths.push([this.strokeStyle, path]); },
    arc(x, y) { dots.push([x, y]); }, fill() {}
  };
  Object.assign(view, { dark: true, canvas, ready: true, canvasWidth: 280, roundIndex: 3, rounds: ['1', '2', '3', '4'],
    selected: ['a'], lines: [{ id: 'a', name: 'Driver', values: [0, null, 10, -2] }] });
  view.draw();
  const trace = paths.find(([color, p]) => color === view.color(0) && p.length)[1];
  assert.deepEqual(trace.map(p => p[0]), ['move', 'move', 'line']);
  assert.equal(dots.length, 3);
  assert.ok(dots[2][1] > dots[0][1] && dots[0][1] > dots[1][1]);
});

test('round hit-testing clamps taps to the graph at phone and tablet widths', () => {
  const code = fs.readFileSync('entry/src/main/ets/components/PointsTrendView.ets', 'utf8');
  const methods = code.slice(code.indexOf('  private chooseRound('), code.indexOf('  private draw()'));
  const View = vm.runInContext(stripTypeScriptTypes('(class View {' + methods + '})', { mode: 'strip' }), context);
  const view = new View();
  view.draw = () => {};
  for (const width of [160, 320, 720, 1024]) {
    Object.assign(view, { rounds: Array.from({ length: 24 }), roundIndex: 0, canvasWidth: width });
    for (const round of [0, 5, 11, 23]) {
      view.pickAt(view.x(round));
      assert.equal(view.roundIndex, round);
    }
    view.pickAt(-1);
    assert.equal(view.roundIndex, 0);
    view.pickAt(width + 200);
    assert.equal(view.roundIndex, 23);
    view.pickAt(NaN);
    assert.equal(view.roundIndex, 23);
  }
});

test('late reads from a different season or a closed view cannot overwrite an active chart', async () => {
  const code = fs.readFileSync('entry/src/main/ets/components/PointsTrendView.ets', 'utf8');
  const methods = code.slice(code.indexOf('  aboutToAppear()'), code.indexOf('  private toggle('));
  context.SeasonDrivers = {onVisit:async(_ctx,_series,_year,_network,show)=>show({drivers:[]})};
  context.DriverDirectory = {resolve:()=>undefined,match:()=>undefined};
  context.util = { TextDecoder: class { decodeToString(text) { return text; } } };
  const View = vm.runInContext(stripTypeScriptTypes('(class View {' + methods + '})', { mode: 'strip' }), context);
  const waiting = new Map();
  const view = new View();
  Object.assign(view, { active: true, revision: 0, series: 'F1', season: '1950', kind: 'drivers', group: '', draw() {},
    getUIContext: () => ({ getHostContext: () => ({ resourceManager: {
      getRawFileContent: path => new Promise(resolve => waiting.set(path, resolve)) } }) }) });
  const body = year => JSON.stringify({ series: 'f1', season: year, rounds: [{ id: 'r1', label: 'Round One' }],
    tables: [{ kind: 'drivers', className: '', rows: [{ id: year, name: year, values: [0.5] }] }] });
  const old = view.load();
  view.season = '2025';
  const current = view.load();
  waiting.get('points-trends/f1-2025.json')(body('2025'));
  await current;
  assert.equal(view.selected[0], '2025');
  waiting.get('points-trends/f1-1950.json')(body('1950'));
  await old;
  assert.equal(view.selected[0], '2025');
  view.season = '2026';
  const closed = view.load();
  view.aboutToDisappear();
  waiting.get('points-trends/f1-2026.json')(body('2026'));
  await closed;
  assert.equal(view.archive, undefined);
});

test('default comparison shows distinct trajectories when WEC co-drivers share every point', () => {
  const crew = ['a', 'b', 'c', 'd', 'e'].map((id, i) => ({ id, values: i < 3 ? [10, 20] : [5, 21 - i] }));
  assert.deepEqual(Array.from(PointsTrend.comparisonLeaders(crew, 1)), ['a', 'd', 'e']);
});
