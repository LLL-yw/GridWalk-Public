const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const raw = path.join(__dirname, '../entry/src/main/resources/rawfile');
const sources = require('../tools/media/widget-car-sources.json');
const index = JSON.parse(fs.readFileSync(path.join(raw, 'event-tracks/index.json'), 'utf8'));

test('every published circuit model has standalone vector artwork', () => {
  const shared = require('../tools/circuits/shared-wec-layouts.json');
  const covers = fs.readdirSync(path.join(raw,'cover-tracks')).map(name => path.basename(name,'.svg'));
  const layouts = covers.map(key => shared[key]?.[0] || key);
  const sets = [
    ['widget-tracks', [...new Set([...Object.keys(index.models), ...layouts])]]
  ];
  for (const [dir, keys] of sets) {
    assert.deepEqual(fs.readdirSync(path.join(raw, dir)).sort(), keys.map(key => key+'.svg').sort());
    for (const key of keys) {
      const svg = fs.readFileSync(path.join(raw, dir, key+'.svg'), 'utf8');
      assert.match(svg, /fill="url\(#wall\)"/, key);
      assert.match(svg, /fill="url\(#paint\)"/, key);
      assert.match(svg, /viewBox="/, key);
      assert.doesNotMatch(svg, /<image\b|data:image|<script\b|xlink:href="https?:|\b(?:NaN|Infinity)\b/i, key);
    }
  }
});

test('all current team cards use the full transparent side-on press renders', () => {
  const dir = path.join(raw, 'widget-sideviews');
  const keys = Object.keys(sources.sources);
  assert.equal(keys.length, 11);
  assert.equal(fs.readdirSync(dir).length, keys.length);
  for (const id of keys) {
    const data = fs.readFileSync(path.join(dir,'f1_team_' + sources.season + '_' + id + '.webp'));
    const format = data.toString('ascii',12,16);
    assert.ok(format==='VP8X' || format==='VP8L',id);
    const lossless = format==='VP8L';
    const dimensions = lossless ? data.readUInt32LE(21) : 0;
    const w = lossless ? (dimensions & 0x3fff)+1 : data.readUIntLE(24,3)+1;
    const h = lossless ? ((dimensions >>> 14) & 0x3fff)+1 : data.readUIntLE(27,3)+1;
    assert.ok(lossless ? (dimensions >>> 28) & 1 : data[20] & 16,id);
    assert.equal(w,3840);
    assert.ok(h>0 && h<1200,id);
  }
});

test('countdown and fusion cards resolve the reviewed geometry across season boundaries', () => {
  const vm = require('node:vm');
  const { stripTypeScriptTypes } = require('node:module');
  const source = name => fs.readFileSync(path.join(raw, '../../ets/data', name + '.ets'), 'utf8')
    .replace(/^import .*;\r?$/gm, '').replace(/^export /gm, '');
  const resolve = vm.runInNewContext(stripTypeScriptTypes(source('HomeCoverArtwork') + '\n' + source('EventTrackDirectory')) + '\nwidgetTrackModel');
  const cases = [
    ['F1:2026:22','f1-lusail-1'], ['F2:2026:round:13','f1-lusail-1'],
    ['F3:2027:round:1','f1-bahrain-1'], ['FE:2027:round:1','fe-mexico-2027'],
    ['IndyCar:2027:round:1','archive-7ee130825292c628'], ['WEC:2027:round:1','f1-lusail-1']
  ];
  for (const [key, model] of cases) {
    assert.equal(resolve(index, key), model, key);
    assert.ok(fs.existsSync(path.join(raw,'widget-tracks',model+'.svg')));
  }
  for (const [calendar, expected] of [['f2-2027','f1-bahrain-1'], ['f3-2027','f1-bahrain-1'], ['fe-2026-2027','fe-mexico-2027'], ['indycar-2027','archive-7ee130825292c628'], ['wec-2027','f1-lusail-1']]) {
    const first = JSON.parse(fs.readFileSync(path.join(raw,'offline','series-'+calendar+'.json'),'utf8')).events[0];
    assert.equal(resolve(index, first.id), expected, first.id);
  }
  assert.equal(resolve(index, 'unknown-season-or-course'), '');
  const alias = Object.keys(index.aliases).find(k => !index.events[k] && index.events[index.aliases[k]]);
  const actual = index.aliases[alias];
  for (const [event, alternate] of [[alias,''],['missing',actual],['missing',alias]]) {
    assert.equal(resolve(index,event,alternate),index.events[actual]);
  }
  assert.equal(resolve(index, 'FE:2027:round:2'), '');
});

test('each supported chassis uses a single opaque vector outline below the car photograph', () => {
  const data = file => fs.readFileSync(path.join(raw, '../../ets/data', file+'.ets'),'utf8');
  const labels = [...data('WidgetCarModels').matchAll(/'[^']+':\s*'([^']+)'/g)].map(m => m[1]);
  labels.push(...'0123456789');
  const keys = [...new Set(labels.map(label => label.toLowerCase().replace(/[^a-z0-9]/g,'')))].sort();
  const ratios = JSON.parse(data('ChassisArtwork').split(' = ')[1].split(';')[0]);
  const dir = path.join(raw,'widget-chassis');
  assert.deepEqual(Object.keys(ratios).sort(),keys);
  assert.deepEqual(fs.readdirSync(dir).sort(),keys.map(k => k+'.svg').sort());
  for (const key of keys) {
    const svg = fs.readFileSync(path.join(dir,key+'.svg'),'utf8');
    assert.equal((svg.match(/<path /g) || []).length, 1,key);
    assert.doesNotMatch(svg,/stroke=|opacity|<text|<image|NaN/,key);
    assert.ok(ratios[key] > 0,key);
  }
});
