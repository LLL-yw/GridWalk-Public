'use strict';
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');

const root = path.resolve(__dirname, '../..');
const manifest = require('./team-marks.json');
const images = path.join(root, 'entry/src/main/resources/rawfile/team-marks');
const index = new Map();
const used = new Set();
for (const asset of manifest) {
  assert.match(asset.file, /^[a-z0-9_]+\.webp$/);
  assert.ok(asset.keys.length && asset.period && asset.source.startsWith('https://') && asset.page.startsWith('https://'));
  const bytes = fs.readFileSync(path.join(images, asset.file));
  assert.equal(bytes.toString('ascii', 8, 12), 'WEBP', asset.file);
  // All archived cutouts are lossless WebP. Bit 28 in VP8L's image header declares alpha.
  assert.equal(bytes.toString('ascii', 12, 16), 'VP8L', asset.file);
  assert.ok(bytes.readUInt32LE(21) & 0x10000000, `Missing transparency: ${asset.file}`);
  assert.equal(crypto.createHash('sha256').update(bytes).digest('hex'), asset.sha256, asset.file);
  used.add(asset.file);
  for (const key of asset.keys) {
    assert.match(key, /^(f1|f2|f3|fe|wec|wecmaker|indycar|indyengine):\d{4}:[a-z0-9]+$/);
    assert.ok(!index.has(key), key);
    index.set(key, 'team-marks/' + asset.file);
  }
}
assert.deepEqual([...used].sort(), fs.readdirSync(images).sort());
const entries = [...index].sort(([a], [b]) => a.localeCompare(b, 'en'));
const sources = new Map(manifest.map(asset => ['team-marks/' + asset.file, asset.page]));
for (const asset of manifest) {
  for (const [key, url] of Object.entries(asset.seasonSources || {})) {
    assert.ok(asset.keys.includes(key) && new URL(url).protocol === 'https:', key);
    sources.set(key, url);
  }
}
const presentation = new Map();
for (const { file, presentation: style } of manifest) {
  if (!style) continue;
  assert.ok(!presentation.has(file) || presentation.get(file) === style, file);
  presentation.set('team-marks/' + file, style);
}
for (const [key, variants] of Object.entries(require('./standings-marks.json'))) {
  if (variants.standard.presentation) presentation.set(key, variants.standard.presentation);
}
const output = '// Generated from tools/media/team-marks.json.\n' +
  'export const TEAM_MARKS: Record<string, string> = {\n' +
  entries.map(([key, value]) => `  '${key}': '${value}'`).join(',\n') + '\n};\n' +
  '\nexport const TEAM_MARK_SOURCES: Record<string, string> = {\n' +
  [...sources].map(([key, url]) => `  '${key}': ${JSON.stringify(url)}`).join(',\n') + '\n};\n' +
  '\nexport const MARK_PRESENTATION: Record<string, string> = {\n' +
  [...presentation].map(([file, style]) =>
    `  '${file}': '${style}'`).join(',\n') + '\n};\n';
const destination = path.join(root, 'entry/src/main/ets/data/TeamMarkIndex.ets');
const listMissing = process.argv.includes('--missing');
if (process.argv.includes('--check') || listMissing) {
  assert.equal(fs.readFileSync(destination, 'utf8').replace(/\r\n/g, '\n'), output);
} else {
  fs.writeFileSync(destination, output);
}
console.log(`${used.size} images, ${index.size} series-season-team keys`);
if (listMissing) {
  let total = 0;
  const seriesNames = new Map();
  for (const [season, record] of Object.entries(require('./team-mark-coverage.json'))) {
    if (season.startsWith('wec/') || season.startsWith('indycar/') || Number(season.slice(-4)) < 1980 || !record.missing.length) continue;
    const series = season.split('/')[0];
    if (!seriesNames.has(series)) seriesNames.set(series, new Set());
    for (const name of record.missing) seriesNames.get(series).add(name);
    total += record.missing.length;
    console.log(`${season} (${record.missing.length}): ${record.missing.join(', ')}`);
  }
  for (const [series, names] of seriesNames) {
    console.log(`${series}: ${names.size} distinct missing entry names across seasons`);
  }
  const engines = require('../../entry/src/main/resources/rawfile/indycar-engines.json');
  let missingEngines = 0;
  for (const [year, record] of Object.entries(engines)) {
    for (const name of record.names) {
      if (index.has(`indyengine:${year}:${name.toLowerCase().replace(/[^a-z0-9]/g, '')}`)) continue;
      console.log(`indycar/${year} engine: ${name}`);
      missingEngines++;
    }
  }
  console.log(`${total} missing team-season records from 1980 onward; ${missingEngines} missing IndyCar engine-season records`);
  const archive = require('../../entry/src/main/resources/rawfile/regional-season-standings.json');
  let required = 0;
  let missing = 0;
  for (const [season, tables] of Object.entries(archive)) {
    if (!season.startsWith('wec:')) continue;
    const year = Number(season.slice(-4));
    const names = new Set();
    for (const table of tables) {
      const group = table.className.trim().toUpperCase();
      const mixed = year === 2021 && group === 'HYPERCAR' && table.table === 'teams';
      const eligibleGroup = ['LMP1', 'HYPERCAR'].includes(group) || (!group && year >= 2012 && year <= 2017) ||
        /^(LM)?GT(E|3)?( (PRO|AM))?$/.test(group);
      if (!mixed && !(eligibleGroup && table.table === 'manufacturers')) continue;
      for (const row of table.rows) names.add(row.name.trim().toLowerCase());
    }
    required += names.size;
    for (const name of names) {
      if (index.has(`wecmaker:${year}:${name.replace(/[^a-z0-9]/g, '')}`)) continue;
      console.log(`${season} manufacturer: ${name}`);
      missing++;
    }
  }
  console.log(`${missing} missing of ${required} required WEC manufacturer-season badges`);
}
