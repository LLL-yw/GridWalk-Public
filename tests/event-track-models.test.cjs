'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const raw = path.join(__dirname, '../entry/src/main/resources/rawfile');
const directory = path.join(raw, 'event-tracks');
const {events, models, aliases, evidence} = JSON.parse(fs.readFileSync(path.join(directory, 'index.json')));

test('every indexed model is packaged as a WebP with a traceable source', () => {
  assert.deepEqual(new Set(Object.values(events)), new Set(Object.keys(models)));
  for (const [id, info] of Object.entries(models)) {
    const bytes = fs.readFileSync(path.join(directory, id + '.webp'));
    assert.equal(bytes.toString('ascii', 8, 12), 'WEBP', id);
    assert.equal(bytes.readUInt32LE(4) + 8, bytes.length, id);
    assert.match(info.url, /^https:\/\//);
    assert.ok(info.credit);
  }
  for (const key of Object.values(aliases)) assert.ok(events[key]);
});

test('every bundled F1 result round resolves, including pre-modern circuits', () => {
  for (const file of fs.readdirSync(path.join(raw, 'racing-history'))) {
    if (!/^f1-\d{4}\.json$/.test(file)) continue;
    const season = JSON.parse(fs.readFileSync(path.join(raw,'racing-history',file)));
    for (const round of season.rounds) assert.ok(events[`F1:${season.season}:${round.number}`], file+' '+round.number);
  }
  assert.equal(events['F1:1950:1'], 'f1-silverstone-1');
  assert.equal(events['F1:2026:9'], 'f1-silverstone-8');
});

test('double headers, shared dates, and series-specific configurations stay distinct', () => {
  assert.equal(events['F2:2020:round:11'], 'f1-bahrain-1');
  assert.equal(events['F2:2020:round:12'], 'f1-bahrain-3');
  const berlin = [6,7,8,9,10,11].map(round => events['fe:2019-2020:'+round]);
  assert.equal(new Set(berlin).size, 3);
  for (const i of [0,2,4]) assert.ok(berlin[i] && berlin[i] === berlin[i+1]);
  for (const [first,second] of [
    ['indycar:2008:2056','indycar:2008:2057'],
    ['indycar:2010:1814','indycar:2011:2347'],
    ['fe:2014-2015:6','indycar:2008:2057'],
    ['wec:2012:03_LE MANS','wec:2024:04_LE MANS']
  ]) {
    assert.ok(evidence[first].source && evidence[second].source);
    assert.notEqual(events[first], events[second]);
  }
});

test('WEC shares the COTA Grand Prix layout while IndyCar retains its own evidence', () => {
  const austin = Object.keys(events).filter(id => id.startsWith('wec:') && id.includes('CIRCUIT OF THE AMERICAS'));
  assert.equal(austin.length, 9);
  for (const id of austin) {
    assert.equal(events[id], 'f1-austin-1');
    assert.ok(evidence[id].source && evidence[id].layoutSource);
  }
  assert.equal(models['f1-austin-1'].length, 5.513);
  assert.equal(models['f1-austin-1'].turns, 20);
  assert.ok(fs.readdirSync(directory).every(name => !name.endsWith('.glb')));
});
