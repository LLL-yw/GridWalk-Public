const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { createHash } = require('node:crypto');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const { webpDimensions } = require('../tools/media/download.cjs');
const manifest = require('../tools/media/roster-2026.json');
const root = path.join(__dirname, '../entry/src/main');

const context = vm.createContext({ SeasonWindow: { currentSeason: () => 2026 } });
for (const file of ['F1MediaCatalog', 'HistoricalPortraits', 'RosterArtwork']) {
  const source = fs.readFileSync(path.join(root, 'ets/data', file + '.ets'), 'utf8')
    .replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');
  vm.runInContext(stripTypeScriptTypes(source), context);
}

test('each local roster image has a source and F2/F3 entrants use the uniform official headshot crop', () => {
  const directory = path.join(root, 'resources/rawfile/rosters');
  assert.deepEqual(fs.readdirSync(directory).sort(), Object.keys(manifest).map(key => key + '.webp').sort());
  for (const [key, asset] of Object.entries(manifest)) {
    assert.equal(new URL(asset.source).protocol, 'https:', key);
    const juniorDriver = /^(f2|f3)_/.test(key) && asset.framing !== 'logo';
    if (juniorDriver) { assert.equal(asset.framing, 'headshot', key); }
    // The independently credited preseason portrait was already cropped to 144px.
    const headshot = juniorDriver && key !== 'f3_patrickheuzenroeder';
    if (headshot) {
      assert.equal(asset.framing, 'headshot', key);
      assert.match(asset.source, /\/c_thumb,g_face,w_240,h_240,/);
    }
    if (key.startsWith('f1_')) {
      assert.equal(asset.framing, 'head-and-shoulders', key);
      assert.equal(asset.sourceCrop.length, 4, key);
    }
    if (key.startsWith('indycar_') && asset.framing === 'headshot') {
      const image = webpDimensions(fs.readFileSync(path.join(directory, key + '.webp')));
      assert.equal(image.width, image.height, key);
      assert.ok(image.width >= 320 && image.width <= 480, key);
      continue;
    }
    const size = asset.displayWidth || (headshot ? 240 : key.startsWith('f1_') ? 192 : 144);
    assert.deepEqual(webpDimensions(fs.readFileSync(path.join(directory, key + '.webp'))), { width: size, height: size }, key);
  }
});

test('Qatar sprint result names and official entry names resolve to the same F2 headshots', () => {
  for (const [name, entry] of [['Alex Dunne', 'Alexander Dunne'], ['Nico Pino', 'Nicolas Pino']]) {
    const photo = context.rosterArtwork('F2', '2026', name);
    assert.ok(photo);
    assert.equal(photo, context.rosterArtwork('F2', '2026', entry));
  }
});

test('every historical portrait resolves in its season and is bundled as a square WebP', () => {
  const catalog = require('../tools/media/historical-portraits.json');
  const directory = path.join(root, 'resources/rawfile/season-portraits');
  const expected = [];
  for (const [scope, drivers] of Object.entries(catalog)) {
    const [series, season] = scope.split('/');
    for (const [slug, driver] of Object.entries(drivers)) {
      const filename = [series, season, slug].join('-') + '.webp';
      const resource = 'season-portraits/' + filename;
      expected.push(filename);
      assert.equal(new URL(driver.source).protocol, 'https:');
      assert.equal(context.rosterArtwork(series, season, driver.name), resource, scope + ' ' + driver.name);
      for (const alias of driver.aliases || []) assert.equal(context.rosterArtwork(series, season, alias), resource);
      if (series === 'f1') assert.equal(context.f1DriverArtwork(Number(season), '', driver.name), resource);
      const size = webpDimensions(fs.readFileSync(path.join(directory, filename)));
      assert.ok(size.width >= 144 && size.width <= 512 && size.width === size.height, filename);
    }
  }
  assert.deepEqual(fs.readdirSync(directory).sort(), expected.sort());
  assert.equal(context.rosterArtwork('F1', '1950', 'Lewis Hamilton'), '');
});

test('the complete F1 seasons cover their race starters, including substitutes', () => {
  const completeSeasons = [1996, ...Array.from({ length: 13 }, (_, i) => 2013 + i)];
  for (const year of completeSeasons) {
    const archive = JSON.parse(fs.readFileSync(path.join(root, 'resources/rawfile/racing-history', 'f1-' + year + '.json')));
    for (const round of archive.rounds) {
      for (const row of round.sessions.find(session => session.id === 'race')?.rows || []) {
        if (/^(DNS|DNQ|DNPQ|WD|DNP|EX|DPO|DNA)$/i.test(row.position) ||
            /did not (start|qualify)|did not prequalify|withdrew/i.test(row.reason || '')) continue;
        assert.ok(context.f1DriverArtwork(year, row.id, row.name), year + ' ' + row.name);
      }
    }
  }
});

test('the two Hills in the 1962 programme each resolve to their own portrait', () => {
  for (const [name, key] of [['Graham Hill', 'grahamhill'], ['Phil Hill', 'philhill']]) {
    const expected = 'season-portraits/f1-1962-' + key + '.webp';
    assert.equal(context.rosterArtwork('F1', '1962', name), expected);
    assert.equal(context.rosterArtwork('F1', '1962', name[0] + '. Hill'), expected);
  }
  assert.equal(context.rosterArtwork('F1', '1962', 'Hill'), '');
});

test('Zhou and Bottas resolve to the verified Alfa Romeo and Kick Sauber portraits', () => {
  // These four FOM archive URLs return the opposite year's livery.
  // Pin the visually verified bytes since a path-only check cannot detect a transposition.
  const cases = [
    [2023, 'zhou', 'Zhou Guanyu', 'ab7b1a2111c755aa22afe90fd04aed2acbbe74e2e4c8e7ac29a7db6ba989e687'],
    [2024, 'zhou', 'Guanyu Zhou', '1599e452e9af301e893f548b5e4367b34c5611cbbc8a1fa2f4dfb267a2a16817'],
    [2023, 'bottas', 'Valtteri Bottas', 'fae121f8d781a47212b6e43f1fa820d53a5b2c1c5ecfe371c4d140f403edea57'],
    [2024, 'bottas', 'Valtteri Bottas', '0efed20c6c27a75a8a128ec7d2bd911bff997c8198dfc75c98a12f4df1a25967']
  ];
  for (const [season, id, name, expected] of cases) {
    const resource = context.f1DriverArtwork(season, id, name);
    const bytes = fs.readFileSync(path.join(root, 'resources/rawfile', resource));
    assert.equal(createHash('sha256').update(bytes).digest('hex'), expected, season + ' ' + name);
  }
});

test('bundled 2026 WEC and Formula E driver tables match an official portrait for each row', () => {
  const tables = JSON.parse(fs.readFileSync(path.join(root, 'resources/rawfile/regional-season-standings.json'), 'utf8'));
  for (const [series, season] of [['WEC', '2026'], ['FE', '2025-2026']]) {
    for (const table of tables[series.toLowerCase() + ':' + season].filter(t => t.table === 'drivers')) {
      for (const row of table.rows) {
        const key = context.rosterArtwork(series, season, row.name);
        assert.ok(key && fs.existsSync(path.join(root, 'resources/rawfile', key)), row.name);
      }
    }
  }
  assert.equal(context.rosterArtwork('FE', '2024-2025', 'Pascal Wehrlein'), '');
  assert.equal(context.rosterArtwork('WEC', '2026', 'Unknown driver'), '');
});

test('every driver and constructor in the current F1 race archive resolves to artwork', () => {
  const archive = JSON.parse(fs.readFileSync(path.join(root, 'resources/rawfile/racing-history/f1-2026.json'), 'utf8'));
  const catalog = vm.runInContext('F1MediaCatalog', context);
  for (const round of archive.rounds) {
    for (const session of round.sessions) {
      for (const row of session.rows) assert.ok(context.f1DriverArtwork(2026, row.id, row.name), row.id);
    }
    for (const table of round.standings.filter(t => t.title === '车队')) {
      for (const row of table.rows) assert.ok(catalog.teamKey(2026, row.id.split(':')[0].replace(/-/g, '_'), true), row.id);
    }
  }
  assert.equal(context.f1DriverArtwork(2025, 'russell', 'George Russell'), 'f1_driver_2025_russell');
});

