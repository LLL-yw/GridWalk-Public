'use strict';

// Offline provenance and media checks; no network access or image modifications.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const { webpDimensions } = require('./download.cjs');
const manifest = require('./manifest.json');
const root = path.resolve(__dirname, '../..');
const downloaded = manifest.assets.filter(asset => asset.downloaded);
const hashes = new Map();
const sharedLogos = [];
for (const asset of downloaded) {
  const source = new URL(asset.downloadUrl);
  assert.equal(source.hostname, 'media.formula1.com');
  assert.ok(asset.observedUrl.includes(`/common/f1/${asset.season}/`));
  const observedPath = asset.observedUrl.match(/\/v\d+\/(common\/f1\/.+)$/)[1];
  const downloadedPath = asset.downloadUrl.match(/\/v\d+\/(common\/f1\/.+)$/)[1];
  const colourPath = asset.kind === 'team' ? observedPath.replace(/logowhite\.webp$/, 'logo.webp') : observedPath;
  assert.ok(downloadedPath === observedPath || downloadedPath === colourPath, 'same official entity, year and logo edition');
  assert.equal(source.pathname.match(/\/v\d+\//)[0], new URL(asset.observedUrl).pathname.match(/\/v\d+\//)[0]);
  assert.ok(!asset.downloadUrl.includes('fallback'));
  if (asset.kind === 'driver') assert.ok(/c_crop,g_north,w_1.0,h_0.35\/c_fit,w_(300,h_300|480,h_480)\/c_lpad,w_(320,h_320|512,h_512),b_transparent/.test(asset.downloadUrl), 'same official photo, full portrait framing');
  const bytes = fs.readFileSync(path.join(root, 'entry/src/main/resources/base/media', asset.file));
  const dims = webpDimensions(bytes);
  assert.equal(dims.width, asset.width);
  assert.equal(dims.height, asset.height);
  assert.ok(dims.width > 0 && dims.width <= 512 && dims.height > 0 && dims.height <= 512);
  assert.equal(bytes.length, asset.bytes);
  const hash = crypto.createHash('sha256').update(bytes).digest('hex');
  assert.equal(hash, asset.sha256);
  const previous = hashes.get(hash);
  if (previous) {
    assert.ok(previous.kind === asset.kind && previous.id === asset.id,
      `${asset.key} unexpectedly shares an image with a different entity (${previous.key})`);
    if (asset.kind === 'team') sharedLogos.push(`${previous.key} = ${asset.key}`);
  }
  hashes.set(hash, asset);
}
const catalogSource = fs.readFileSync(path.join(root, 'entry/src/main/ets/data/F1MediaCatalog.ets'), 'utf8');
const catalogJavascript = stripTypeScriptTypes(catalogSource, { mode: 'strip' }).replace(/\bexport\s+(?=class\b)/g, '');
const context = vm.createContext({ $r: name => name, $rawfile: name => name });
vm.runInContext(catalogJavascript, context);
const catalog = vm.runInContext('F1MediaCatalog', context);
for (const asset of downloaded) {
  const key = asset.kind === 'driver' ? catalog.driverKey(asset.season, asset.id) : catalog.teamKey(asset.season, asset.id);
  assert.equal(key, asset.key);
  assert.equal(catalog.resource(key), `app.media.${key}`);
  if (asset.kind === 'team') assert.equal(catalog.teamKey(asset.season, asset.id, true), key);
}
const standingsMarks = require('./standings-marks.json');
for (const [key, variants] of Object.entries(standingsMarks)) {
  const team = downloaded.find(asset => asset.kind === 'team' && asset.key === key);
  assert.ok(team, key);
  for (const [kind, mark] of Object.entries(variants)) {
    const relative = 'f1-standings-marks/' + mark.file;
    assert.equal(catalog.standingsMark(key, kind === 'dark'), relative);
    const source = new URL(mark.source);
    assert.equal(source.hostname, 'media.formula1.com');
    const variantPath = team.observedUrl.split('/common/f1/')[1];
    assert.equal(source.pathname.split('/common/f1/')[1],
      kind === 'dark' ? variantPath : variantPath.replace(/logowhite\.webp$/, 'logo.webp'));
    const bytes = fs.readFileSync(path.join(root, 'entry/src/main/resources/rawfile', relative));
    assert.equal(crypto.createHash('sha256').update(bytes).digest('hex'), mark.sha256);
    const [left, top, right, bottom] = mark.crop;
    assert.deepEqual(webpDimensions(bytes), { width: right - left, height: bottom - top });
  }
  assert.equal(catalog.standingsMark(key, true), 'f1-standings-marks/' + (variants.dark || variants.standard).file);
}
assert.equal(catalog.standingsMark('unknown', false), undefined);
assert.equal(catalog.driverKey(2027, 'norris'), '');
assert.equal(catalog.driverKey(2026, 'not-a-driver'), '');
assert.equal(catalog.teamKey(2025, 'audi'), '');
assert.equal(catalog.teamKey(2026, 'sauber'), '');
assert.equal(catalog.teamKey(2025, 'cadillac'), '');
assert.equal(catalog.teamKey(2026, 'racing_bulls'), catalog.teamKey(2026, 'rb'));
assert.equal(catalog.driverKey(2026, 'verstappen'), catalog.driverKey(2026, 'max_verstappen'));
assert.equal(catalog.resource('app.media.f1_driver_2026_norris'), undefined);
assert.equal(catalog.resource('arbitrary_url'), undefined);
console.log(`${downloaded.length} official local WebP assets verified; dimensions, entity hashes, provenance, year/ID mapping and unknown-key fallbacks passed.`);
if (sharedLogos.length) console.log(`Official logos reused across years: ${sharedLogos.join('; ')}`);
