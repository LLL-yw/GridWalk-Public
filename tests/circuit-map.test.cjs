'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');
const { stripTypeScriptTypes } = require('node:module');
const { normalizeCoordinates, resolveCatalogEntry, VIEWBOX_WIDTH, VIEWBOX_HEIGHT, PADDING } =
  require('../tools/circuits/generate.cjs');
const manifest = require('../tools/circuits/manifest.json');
const observedCalendars = require('../tools/circuits/calendar-coverage.json');
const source = JSON.parse(fs.readFileSync(path.join(__dirname, '../tools/circuits/source/f1-circuits.geojson'), 'utf8'));
const catalog = require('../tools/circuits/catalog.cjs');
const mediaRoot = path.join(__dirname, '../entry/src/main/resources/base/media');

function arkCatalog() {
  const sourceText = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/data/CircuitCatalog.ets'), 'utf8');
  const javascript = stripTypeScriptTypes(sourceText, { mode: 'strip' })
    .replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
  const context = vm.createContext({ $r: name => name });
  vm.runInContext(javascript, context);
  return vm.runInContext('({ CIRCUIT_MAPS, findCircuitMap })', context);
}

function asset(id, theme) {
  return fs.readFileSync(path.join(mediaRoot, `circuit_${id}_${theme}.svg`), 'utf8');
}

test('regional thumbnail themes use identical transparent outlines with the F1 stroke colours', () => {
  const root = path.join(mediaRoot, '../../rawfile');
  const files = theme => fs.readdirSync(path.join(root, theme)).filter(name => name.endsWith('.svg')).sort();
  const layouts = files('cover-tracks');
  assert.ok(layouts.length > 0);
  assert.deepEqual(files('cover-tracks-dark'), layouts);
  for (const name of layouts) {
    const light = fs.readFileSync(path.join(root, 'cover-tracks', name), 'utf8');
    const dark = fs.readFileSync(path.join(root, 'cover-tracks-dark', name), 'utf8');
    assert.match(light, /fill="none"/);
    assert.match(light, /stroke="#9F471D" transform="translate\(0 1\.8\)" stroke-opacity="\.15"/);
    assert.doesNotMatch(light, /<(?:rect|image)\b/);
    assert.equal(dark, light.replaceAll('#9F471D', '#FFB78B'), name);
  }
});

function pathData(svg) {
  const paths = Array.from(svg.matchAll(/<path\b[^>]*\bd="([^"]+)"/g), match => match[1]);
  assert.equal(paths.length, 2, 'the halo and visible stroke must share the same outline');
  assert.equal(paths[0], paths[1]);
  assert.match(paths[0], /^M.+ Z$/);
  const points = Array.from(paths[0].matchAll(/[ML](-?\d+(?:\.\d+)?) (-?\d+(?:\.\d+)?)/g),
    match => [Number(match[1]), Number(match[2])]);
  return { d: paths[0], points };
}

test('all eight demo tracks resolve to their specific geographic circuit', () => {
  const lookup = arkCatalog();
  const expected = {
    'demo-shanghai': 'shanghai', 'demo-suzuka': 'suzuka', 'demo-monaco': 'monaco',
    'demo-silverstone': 'silverstone', 'demo-austin': 'americas', 'demo-mexico': 'rodriguez',
    'demo-lusail': 'losail', 'demo-yas-marina': 'yas_marina'
  };
  for (const [raceId, circuitId] of Object.entries(expected)) {
    assert.equal(lookup.findCircuitMap('', raceId).id, circuitId);
    assert.equal(resolveCatalogEntry('', raceId).id, circuitId);
  }
});

test('an explicit unknown circuit never silently substitutes a demo or another map', () => {
  const lookup = arkCatalog();
  assert.equal(lookup.findCircuitMap('not-a-circuit', 'demo-suzuka'), undefined);
  assert.equal(lookup.findCircuitMap('', '2026-round-1'), undefined);
  assert.equal(lookup.findCircuitMap('', ''), undefined);
  assert.equal(lookup.findCircuitMap('monaco', 'demo-suzuka').id, 'monaco');
});

test('all supported IDs and every alias select bundled resources without ambiguity', () => {
  const lookup = arkCatalog();
  assert.equal(lookup.CIRCUIT_MAPS.length, catalog.length);
  assert.equal(manifest.circuits.length, catalog.length);
  assert.equal(new Set(catalog.map(entry => entry.id)).size, catalog.length);
  const identities = new Set();
  for (const entry of catalog) {
    for (const identity of [entry.id, ...entry.aliases]) {
      assert.ok(!identities.has(identity), `ambiguous alias: ${identity}`);
      identities.add(identity);
      assert.equal(lookup.findCircuitMap(identity).id, entry.id);
    }
    const actual = lookup.findCircuitMap(entry.id);
    assert.equal(actual.sourceId, entry.sourceId);
    assert.equal(actual.darkResource, `app.media.circuit_${entry.id}_dark`);
    assert.equal(actual.lightResource, `app.media.circuit_${entry.id}_light`);
    assert.ok(fs.existsSync(path.join(mediaRoot, `circuit_${entry.id}_dark.svg`)));
    assert.ok(fs.existsSync(path.join(mediaRoot, `circuit_${entry.id}_light.svg`)));
  }
});

test('Sepang and Imola use their verified pinned source geometries', () => {
  const lookup = arkCatalog();
  for (const [circuitId, sourceId, sourceName] of [
    ['sepang', 'my-1999', 'Sepang International Circuit'],
    ['imola', 'it-1953', 'Autodromo Enzo e Dino Ferrari']
  ]) {
    const actual = lookup.findCircuitMap(circuitId);
    assert.equal(actual.sourceId, sourceId);
    const feature = source.features.find(item => item.properties.id === actual.sourceId);
    assert.equal(feature.properties.Name, sourceName);
    assert.equal(feature.geometry.type, 'LineString');
    assert.deepEqual(feature.geometry.coordinates[0], feature.geometry.coordinates.at(-1));
  }
});

test('every observed 2025 and 2026 calendar ID has its own mapped source and bundled vectors', () => {
  const lookup = arkCatalog();
  assert.deepEqual(observedCalendars.calendars.map(calendar => calendar.season).sort(), [2025, 2026]);
  for (const calendar of observedCalendars.calendars) {
    assert.ok(calendar.circuitIds.length > 0);
    assert.equal(new Set(calendar.circuitIds).size, calendar.circuitIds.length);
    for (const circuitId of calendar.circuitIds) {
      const entry = lookup.findCircuitMap(circuitId);
      assert.ok(entry, `${calendar.season}: missing map for actual API ID ${circuitId}`);
      assert.equal(entry.id, circuitId, 'actual source ID must map directly, without a generic fallback');
      assert.ok(source.features.some(feature => feature.properties.id === entry.sourceId));
      assert.ok(fs.existsSync(path.join(mediaRoot, `circuit_${circuitId}_dark.svg`)));
      assert.ok(fs.existsSync(path.join(mediaRoot, `circuit_${circuitId}_light.svg`)));
    }
  }
});

test('every asset has a distinct closed source, visible padding, and preserved point order', () => {
  const hashes = new Set();
  for (const entry of manifest.circuits) {
    const feature = source.features.find(item => item.properties.id === entry.sourceId);
    const original = feature.geometry.coordinates;
    assert.deepEqual(original[0], original.at(-1), `${entry.id}: upstream line is closed`);
    const darkSvg = asset(entry.id, 'dark');
    assert.match(darkSvg, /viewBox="0 0 512 320"/);
    assert.equal(pathData(darkSvg).d, pathData(asset(entry.id, 'light')).d);
    const { points, d } = pathData(darkSvg);
    assert.equal(points.length, original.length - 1, 'only the repeated closure point becomes Z');
    assert.equal(points.length, entry.sourcePointCount - 1);
    const hash = crypto.createHash('sha256').update(d).digest('hex');
    assert.equal(hash, entry.pathSha256);
    assert.ok(!hashes.has(hash), `${entry.id}: map duplicated from another circuit`);
    hashes.add(hash);
    for (const [x, y] of points) {
      assert.ok(x >= PADDING - 0.001 && x <= VIEWBOX_WIDTH - PADDING + 0.001);
      assert.ok(y >= PADDING - 0.001 && y <= VIEWBOX_HEIGHT - PADDING + 0.001);
    }
    // Check source-order affine correspondence independently of generation:
    // all longitude steps share one coefficient and all latitude steps share
    // another. Latitude is inverted for north-up display.
    const minLonIndex = original.reduce((best, point, index) => point[0] < original[best][0] ? index : best, 0);
    const maxLonIndex = original.reduce((best, point, index) => point[0] > original[best][0] ? index : best, 0);
    const minLatIndex = original.reduce((best, point, index) => point[1] < original[best][1] ? index : best, 0);
    const maxLatIndex = original.reduce((best, point, index) => point[1] > original[best][1] ? index : best, 0);
    const dx = (points[maxLonIndex][0] - points[minLonIndex][0]) /
      (original[maxLonIndex][0] - original[minLonIndex][0]);
    const dy = (points[maxLatIndex][1] - points[minLatIndex][1]) /
      (original[maxLatIndex][1] - original[minLatIndex][1]);
    assert.ok(dx > 0 && dy < 0);
    const meanLat = (original[maxLatIndex][1] + original[minLatIndex][1]) / 2;
    assert.ok(Math.abs(dx / -dy - Math.cos(meanLat * Math.PI / 180)) < 0.00002,
      `${entry.id}: projection cannot stretch one axis`);
    for (let index = 0; index < points.length; index += 1) {
      const expectedX = points[minLonIndex][0] + (original[index][0] - original[minLonIndex][0]) * dx;
      const expectedY = points[minLatIndex][1] + (original[index][1] - original[minLatIndex][1]) * dy;
      assert.ok(Math.abs(points[index][0] - expectedX) < 0.002);
      assert.ok(Math.abs(points[index][1] - expectedY) < 0.002);
    }
  }
});

test('closed projection preserves input and leaves vertical and horizontal margins', () => {
  const square = [[0, 0], [0.01, 0], [0.01, 0.01], [0, 0.01], [0, 0]];
  const before = JSON.stringify(square);
  const normalized = normalizeCoordinates(square);
  assert.equal(JSON.stringify(square), before);
  assert.deepEqual(normalized.points[0], normalized.points.at(-1));
  assert.ok(normalized.points[3][1] < normalized.points[0][1]);
  assert.ok(normalized.points.every(([x, y]) => x > 7.5 && x < VIEWBOX_WIDTH - 7.5 &&
    y > 7.5 && y < VIEWBOX_HEIGHT - 7.5), 'even the 15-unit halo must fit');
});

test('invalid and unclosed inputs fail rather than inventing an outline', () => {
  assert.throws(() => normalizeCoordinates([[0, 0], [1, 0], [1, 1], [0, 1]]), /closed/);
  assert.throws(() => normalizeCoordinates([[0, 0], [NaN, 0], [1, 1], [0, 0]]), /finite/);
  assert.throws(() => normalizeCoordinates([[0, 0], [181, 0], [1, 1], [0, 0]]), /geographic/);
  assert.throws(() => normalizeCoordinates([[0, 0], [0, 0], [0, 0], [0, 0]]), /nonzero/);
  assert.throws(() => normalizeCoordinates([[0, 0], [1, 0], [1, 1], [0, 0]], 10, 10, 24), /padding/);
});

test('distributed vectors retain the source license and have no invented start marker', () => {
  const license = fs.readFileSync(path.join(__dirname, '../tools/circuits/source/LICENSE.md'), 'utf8').trim();
  const distributedLicense = fs.readFileSync(path.join(__dirname,
    '../entry/src/main/resources/rawfile/circuit-data-license.txt'), 'utf8');
  assert.ok(distributedLicense.includes(license));
  for (const entry of catalog) {
    for (const theme of ['dark', 'light']) {
      const svg = asset(entry.id, theme);
      assert.ok(svg.includes(license));
      assert.ok(svg.includes(manifest.revision));
      assert.ok(!/<(?:circle|image|filter)\b/.test(svg));
      assert.match(svg, /stroke-linecap="round"/);
    }
  }
});

test('cover framing keeps the full route and its halo in a tight north-up view', () => {
  for (const entry of manifest.circuits) {
    const svg = asset(entry.id, 'cover');
    assert.equal(pathData(svg).d, pathData(asset(entry.id, 'light')).d);
    const [x, y, width, height] = svg.match(/viewBox="([^"]+)"/)[1].split(' ').map(Number);
    const [left, top, right, bottom] = entry.normalizedBounds;
    const margins = [left - x, top - y, x + width - right, y + height - bottom];
    assert.ok(margins.every(margin => margin >= 12 && margin < 13), entry.id);
  }
});
