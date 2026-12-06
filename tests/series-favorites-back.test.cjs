const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const ets = 'entry/src/main/ets/';
const raw = 'entry/src/main/resources/rawfile/';
const source = fs.readFileSync(ets + 'pages/Index.ets', 'utf8');
const context = vm.createContext({ Edge: { Top: 0 }, util: {
  TextDecoder: class { decodeToString(bytes) { return Buffer.from(bytes).toString('utf8'); } }
} });
function run(code) {
  return vm.runInContext(stripTypeScriptTypes(code, { mode: 'strip' }), context);
}
for (const name of ['domain/SeasonWindow', 'domain/SeriesMeeting', 'domain/FavoriteRoster', 'domain/DriverDirectory', 'domain/ProvisionalPoints', 'domain/ManufacturerProjection', 'domain/FeManufacturerPoints', 'domain/IndyManufacturerPoints', 'domain/WecManufacturerPoints', 'domain/WecAffiliation', 'domain/FormulaPlacePoints', 'domain/RegionalPlacePoints', 'domain/WecPlacePoints', 'domain/PointsTrend', 'data/JuniorStandingsSeed',
  'data/RacingArchive', 'forms/RegionalWidget','data/SeasonDrivers']) {
  run(fs.readFileSync(ets + name + '.ets', 'utf8').replace(/^import .*;$/gm, '').replace(/\bexport /g, ''));
}
const seed = run('JuniorStandingsSeed');
context.WidgetUpdater = { juniorSnapshot: async (_, series, year) => seed.get(series, year) };
context.loadSeriesMeeting = async (_, series, season, current, render) => {
  const path = raw + 'offline/series-' + series.toLowerCase() + '-' + season + '.json';
  if (current() && fs.existsSync(path)) render(run('parseSeriesMeeting')(fs.readFileSync(path, 'utf8')));
};
const host = { resourceManager: { getRawFileContent: name => fs.readFileSync(raw + name) } };
context.SeriesMeetingCache = {read:async()=>undefined,save:async()=>{}};
context.ResultUpdates = {load:async()=>{}};
context.PrivacyAccess = {networkAllowed:()=>false};
context.JuniorStandings = {isArchive:()=>false};
context.JuniorStandingsRepository = class {
  async initialize() {}
  async read(series,year) {return seed.get(series,year);}
};
function method(name) {
  const start = source.search(new RegExp('^  (?:private )?(?:async )?' + name + '\\(', 'm'));
  assert.ok(start >= 0, name);
  const open = source.indexOf('{', start);
  let depth = 1, end = open + 1;
  while (depth && end < source.length) {
    if (source[end] === '{') depth++;
    if (source[end] === '}') depth--;
    end++;
  }
  return source.slice(start, end);
}
const Page = run('(class Page {' + ['loadFavoriteRoster', 'refreshFollowedRoster', 'readFavoriteYear', 'support', 'savedFavorite', 'focusName',
  'focusSeries', 'focusStanding', 'roster', 'favoriteRows', 'openSupported', 'regionalSeries', 'currentInitialization',
  'tabChanged', 'closeCardEditor', 'onBackPress', 'openDetails', 'backWithinDetail'].map(method).join('\n') + '})');
function page() {
  const records = new Map();
  return Object.assign(new Page(), {
    records, pageAlive: true, ready: true, initializationRevision: 1, favoriteRosters: [], loadingRosters: [],
    clockNow: Date.UTC(2026, 10, 27), favoriteDriver: '', favoriteTeam: '', supportedDriver: '', supportedTeam: '',
    homeSeries: 'F1', activeTab: 0, visitedTabs: [0], browsingTemplates: true, editingFormId: '', seasonRound: '',
    context: () => host, persistSetting: async (key, value) => records.set(key, value),
    widgetsScroller: { scrollEdge() {} }, tabsController: { changeIndex() {} }, seasonScroller: { scrollEdge() {}, scrollTo() {} },
    selectCalendar(series) { this.calendarSeries = series; }
  });
}

test('opening a followed series uses the local roster first and refreshes newly ranked drivers without a manual sync', async () => {
  const p = page();
  const requests = [];
  context.PrivacyAccess = { networkAllowed: () => true };
  p.rosterCheckedAt = new Map();
  p.loadFavoriteRoster = async (s, network = false) => { requests.push([s, network]); };
  await p.refreshFollowedRoster('F2');
  await p.refreshFollowedRoster('F2');
  p.networkState = 'offline';
  await p.refreshFollowedRoster('F3');
  assert.deepEqual(requests, [['F2', false], ['F2', true], ['F2', false], ['F3', false]]);
});
for (const series of ['F2', 'F3', 'FE', 'WEC', 'IndyCar']) {
  test(series + ' offline choices persist and reopen their exact standings table', async () => {
    const p = page();
    p.favoriteSeries = series;
    await p.loadFavoriteRoster(series);
    for (const driver of [true, false]) {
      const rows = p.favoriteRows(series, driver);
      assert.ok(rows.length > 1, series);
      if (!driver && ['IndyCar', 'WEC'].includes(series)) assert.ok(rows.every(r => r.kind === 'manufacturers'));
      if (!driver && series === 'FE') assert.deepEqual(new Set(rows.map(r => r.kind)), new Set(['teams', 'manufacturers']));
      for (const row of rows) {
        assert.equal(await p.support(series, driver ? 'driver' : 'team', row), true);
        const field = driver ? 'supportedDriver' : 'supportedTeam';
        p[field] = p.records.get(field);
        assert.equal(p.focusName(driver), row.name);
        assert.equal(p.focusStanding(driver).id, row.id);
        p.openSupported(driver, row);
        assert.equal(p.openedWidgetStanding, JSON.stringify([row.kind, row.group]));
        assert.equal(p.seasonTab, driver ? 1 : series === 'FE' && row.kind === 'manufacturers' ? 3 : 2);
      }
    }
  });
}

test('empty current-season standings fall back independently and stale or unsuccessful picks do not commit', async () => {
  const p = page();
  const sample = (kind, name) => ({ kind, name, id: JSON.stringify([kind, '', name]), group: '', points: 20, position: 1 });
  p.readFavoriteYear = async (series, year) => ({ series, year, rows: year === 2026 ? [sample('drivers', 'New Driver')] :
    [sample('drivers', 'Old Driver'), sample('manufacturers', 'Honda')] });
  await p.loadFavoriteRoster('IndyCar');
  assert.equal(p.roster('IndyCar', true).year, 2026);
  assert.equal(p.roster('IndyCar', false).year, 2025);
  const row = p.favoriteRows('IndyCar', false)[0];
  p.favoriteSeries = 'FE';
  assert.equal(await p.support('IndyCar', 'team', row), false);
  p.favoriteSeries = 'IndyCar';
  p.persistSetting = async () => { throw Error('disk full'); };
  assert.equal(await p.support('IndyCar', 'team', row), false);
  assert.equal(p.supportedTeam, '');
  p.supportedTeam = 'IndyCar · Honda';
  assert.equal(p.focusStanding(false).id, row.id);
});

test('system back consumes the deepest detail, and returns through visited tabs', () => {
  const p = page();
  p.tabChanged(1);
  p.openDetails('team', 't'); p.openDetails('driver', 'd');
  assert.equal(p.onBackPress(), true); assert.equal(p.detailId, 't'); assert.equal(p.showDetails, true);
  assert.equal(p.onBackPress(), true); assert.equal(p.showDetails, false);
  assert.equal(p.activeTab, 1);
  p.tabChanged(2); p.browsingTemplates = false; p.editingFormId = '9';
  assert.equal(p.onBackPress(), true); assert.equal(p.editingFormId, ''); assert.equal(p.activeTab, 2);
  assert.equal(p.onBackPress(), true); assert.equal(p.activeTab, 1);
  assert.equal(p.onBackPress(), true); assert.equal(p.activeTab, 0);
  p.openDetails('race', 'f1-round', true);
  assert.equal(p.onBackPress(), true); assert.equal(p.showRaceResults, false); assert.equal(p.showDetails, true);
  assert.equal(p.onBackPress(), true); assert.equal(p.showDetails, false);
  p.overviewResults = true;
  assert.equal(p.onBackPress(), true); assert.equal(p.overviewResults, false);
  assert.equal(p.onBackPress(), false);
});

test('FE uses the season ending next year once it actually awards points', () => {
  const p = page();
  const driver = (points) => [{ kind: 'drivers', points, name: 'Driver' }];
  p.favoriteRosters = [{ series: 'FE', year: 2026, rows: driver(80) }, { series: 'FE', year: 2027, rows: driver(0) }];
  assert.equal(p.roster('FE', true).year, 2026);
  p.favoriteRosters[1].rows = driver(25);
  assert.equal(p.roster('FE', true).year, 2027);
});
