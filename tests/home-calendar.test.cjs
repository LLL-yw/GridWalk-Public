const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const base = 'entry/src/main/';
const read = file => fs.readFileSync(base + file, 'utf8');
const data = file => JSON.parse(read('resources/rawfile/' + file));
const source = file => read('ets/' + file + '.ets').replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');
function run(ctx, src) { return vm.runInContext(stripTypeScriptTypes(src, { mode: 'strip' }), ctx); }

function home(series) {
  const requested = [];
  const ctx = vm.createContext({ requested, Date, loadSeriesMeeting: async (_, name, season, current, render) => {
    requested.push([name, season]);
    await Promise.resolve();
    if (current()) { render(data('offline/series-' + name.toLowerCase() + '-' + season + '.json')); }
    return '';
  }, raceTime: str => str });
  for (const file of ['domain/ProvisionalPoints','domain/DriverDirectory','domain/CalendarRoundStatus','domain/WeekendSessions','domain/RoundWinner','data/RacingArchive', 'data/JuniorCalendar', 'data/HomeCoverArtwork', 'data/RoundNames']) {
    run(ctx, source(file));
  }
  let src = source('components/SeriesHomeWeekend').replace(/^.*@BuilderParam.*$/gm, '').split(/  @Builder\r?\n/)[0] + '}';
  src = src.replace('@Component', '').replace('struct SeriesHomeWeekend', 'class SeriesHomeWeekend')
    .replace(/@(Prop|Link|State)|@(?:Watch|StorageProp)\('[^']+'\)/g, '');
  run(ctx, src);
  const page = vm.runInContext('new SeriesHomeWeekend()', ctx);
  page.now = Date.parse('2026-11-25T06:11:00Z');
  page.series = series;
  page.getUIContext = () => ({ getHostContext: () => ({}) });
  const load = () => new Promise(resolve => { page.onLoaded = resolve; page.load(); });
  return { page, load, requested, ctx };
}

test('every home series opens its own published round, with adjacent rounds and a flat cover', async () => {
  for (const [series, place, end] of [
    ['F2','Qatar','2026-11-29'], ['F3','Bahrain','2027-03-14'], ['FE','Mexico City','2027-01-16'],
    ['IndyCar','St. Petersburg','2027-03-07'], ['WEC','Qatar','2027-03-27']
  ]) {
    const { page, load, ctx, requested } = home(series);
    await load();
    const round = page.selected();
    page.showRound(round);
    assert.equal(page.opened, true);
    assert.equal(page.detailRound.key, round.key);
    page.opened = false;
    page.sheetChanged();
    assert.equal(page.detailRound, undefined);
    if (page.recent()) assert.ok(page.recent().completed);
    ctx.coverKey = round.track;
    const [lettering, track] = vm.runInContext('homeCover(coverKey)', ctx);
    assert.equal(lettering, place); assert.equal(round.end, end);
    assert.ok(fs.existsSync(base + 'resources/rawfile/cover-tracks/' + track + '.svg'));
    const idx = page.candidates.findIndex(r => r.key === round.key);
    assert.ok(idx > 0 && idx < page.candidates.length - 1);
    page.browsedKey = page.candidates[idx - 1].key;
    const before = page.selected().key;
    await load();
    assert.equal(page.selected().key, before);
    assert.equal(requested.length, 4);
    assert.ok(requested.every(([s]) => s === series));
  }
});

test('late callbacks from another series cannot replace the selected home round', async () => {
  const { page, load } = home('WEC');
  page.load(); page.series = 'FE'; await load();
  assert.equal(page.selected().end, '2027-01-16');
  assert.ok(page.candidates.every(r => r.track.toLowerCase().startsWith('fe:')));
});

test('the Madrid double feature is the latest completed F3 weekend', async () => {
  const {page,load} = home('F3');
  await load();
  assert.equal(page.recent().key, 'f3-2026-madrid');
});

test('a junior sprint result or cancellation alone cannot end the weekend shown on the home card', () => {
  for (const series of ['F2', 'F3']) {
    const { page } = home(series);
    const round = { round: 13, start: '2026-11-27', end: '2026-11-29',
      times: ['qualifying', 'sprint-race', 'feature-race'].map(id => ({ id })) };
    const event = (id, status, date) => ({ round: 13, date, status, sessions: [{ id }] });
    const sprint = event('sprint-race', 'completed', '2026-11-28');
    const feature = event('feature-race', 'completed', '2026-11-29');
    assert.equal(page.juniorStatus(round, [sprint]), 'scheduled');
    assert.equal(page.juniorStatus(round, [{ ...sprint, status: 'cancelled' }]), 'scheduled');
    assert.equal(page.juniorStatus(round, [sprint, { ...feature, date: '2026-11-15' }]), 'scheduled');
    assert.equal(page.juniorStatus(round, [sprint, feature]), 'completed');
    assert.equal(page.juniorStatus(round, [sprint, { ...sprint, id: 'alternate-source' }, feature]), 'completed');
    assert.equal(page.juniorStatus(round, [sprint, { ...sprint, status: 'cancelled' }, feature]), 'scheduled');
    assert.equal(page.juniorStatus(round, [sprint, { ...feature, status: 'cancelled' }]), 'completed');
    assert.equal(page.juniorStatus(round, [sprint, feature].map(e => ({ ...e, status: 'cancelled' }))), 'cancelled');
  }
});

test('distance races, timed WEC races and Indianapolis road rounds retain distinct titles', () => {
  const ctx = vm.createContext({});
  const name = run(ctx, source('data/RoundNames') + '\nroundName');
  assert.equal(name('卡塔尔 1812 公里'), '卡塔尔1812公里');
  assert.equal(name('Le Mans', 'wec:2026:03_LE MANS'), '勒芒24小时');
  assert.equal(name('孤星勒芒 · 奥斯汀'), '奥斯汀6小时');
  assert.equal(name('印第安纳波利斯 500'), '印地500');
  assert.equal(name('110th Running of the Indianapolis 500', 'indycar:2026:5526'), '印地500');
  assert.notEqual(name('Sonsio Grand Prix', 'indycar:2026:5527'), '印地500');
});

test('published sprint badges survive a dates-only calendar, and a cancelled sprint stays unmarked', () => {
  const ctx = vm.createContext({});
  run(ctx, source('data/RacingArchive'));
  const method = source('components/RacingArchiveView').split('  private sprint(')[1].split('  @Builder')[0];
  const badge = run(ctx, 'class RoundList { private sprint(' + method + '} new RoundList()');
  badge.identity = 'F1:2027';
  const rounds = vm.runInContext("RacingArchive.upcoming('F1')", ctx);
  const marked = rounds.filter(r => badge.sprint({ name: '', dates: r.dates.slice(-10), sessions: [] }));
  assert.equal(marked.length, 10);
  assert.equal(badge.sprint({ ...marked[0], sessions: [{type:'sprint',cancelled:true}] }), false);
  badge.identity = 'F2:2027'; assert.equal(badge.sprint(marked[0]), false);
  const published = vm.runInContext('RacingArchive.publishedF1Weekends()', ctx);
  assert.equal(published.length, 24);
  assert.ok(published.every(r => r.circuitId && r.date && !r.startAtUtc));
});
