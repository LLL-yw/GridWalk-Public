const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const raw = 'entry/src/main/resources/rawfile/';
const root = 'entry/src/main/ets/';
const context = vm.createContext({
  util: { TextDecoder: class { decodeToString(bytes) { return bytes.toString('utf8'); } } },
  WidgetPresenter: { shortCode: () => 'TEST', empty: () => ({sessionLabels: [], sessionTimes: []}) },
  teamArtwork: () => 'team', rosterArtwork: () => '', roundName: name => name
});
function load(file) {
  const source = fs.readFileSync(root + file + '.ets', 'utf8')
    .replace(/^import .*;$/gm, '').replace(/\bexport /g, '');
  vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }), context);
}
load('domain/SeasonWindow');
load('domain/SeriesMeeting');
load('forms/RegionalWidget');
const model = vm.runInContext('RegionalWidget', context);
const parse = vm.runInContext('parseSeriesMeeting', context);
const ui = { resourceManager: { getRawFileContent: file => fs.readFileSync(raw + file) } };
context.loadSeriesMeeting = async (ctx, series, season, current, render, network) => {
  assert.equal(network, false);
  const path = raw + 'offline/series-' + series.toLowerCase() + '-' + season + '.json';
  if (fs.existsSync(path)) render(parse(fs.readFileSync(path, 'utf8')));
};
context.RacingArchive = { standings: () => [{ title: '引擎厂商', rows: [{ name: 'Honda', points: 1571, position: 1 }] }] };
const config = (series, season, kind, entityId = '') => ({ series, season, kind, entityId, formId: '1', theme: 'system' });

test('FE and WEC season identity survives numeric widget persistence', () => {
  assert.equal(model.label('FE', 2026), '2025-2026');
  assert.equal(model.label('WEC', 2019), '2018-2019');
  assert.equal(model.label('WEC', 2020), '2019-2020');
  assert.equal(model.label('IndyCar', 2026), '2026');
});

test('regional standings cards use the selected series, season, class and competitor', async () => {
  for (const [series, year] of [['FE', 2026], ['WEC', 2019], ['WEC', 2026], ['IndyCar', 2026]]) {
    const archive = await model.read(ui, series, year);
    for (const kind of ['driver', 'team']) {
      const row = archive.competitors.find(r => (r.kind === 'drivers') === (kind === 'driver'));
      assert.ok(row, series + ' ' + year + ' ' + kind);
      const card = config(series, year, kind, row.id);
      const view = model.present(archive, card, true, Date.now());
      assert.equal(view.metric, row.points.toString());
      assert.equal(view.badge, series + ' · ' + archive.label);
      assert.equal(view.secondary, (row.group ? row.group + ' · ' : '') + 'P' + row.position);
      assert.notEqual(view.subtitle, view.secondary);
      assert.equal(model.present(archive, card, false, Date.now()).title, row.name);
      assert.notEqual(model.present(archive, {...card, season: year - 1}, true, Date.now()).title, row.name);
      assert.notEqual(model.present(archive, {...card, entityId: 'unrelated'}, false, Date.now()).title, row.name);
    }
  }
});

test('next round and weekend cards use published future calendars independently for all five non-F1 series', async () => {
  for (const series of ['FE', 'WEC', 'IndyCar', 'F2', 'F3']) {
    const year = 2027;
    const data = await model.read(ui, series, year);
    for (const kind of ['race', 'sessions']) {
      const view = model.present(data, config(series, year, kind), false, Date.UTC(2026, 10, 26));
      assert.ok(view.entityId, series + ' / ' + kind + ' has a dated future round');
      if (kind === 'race') assert.equal(view.circuitId, view.entityId);
      assert.ok(view.heading.startsWith(series));
      assert.ok(view.sessionTimes.length > 0);
    }
  }
});
