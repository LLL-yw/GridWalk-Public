const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');
const raw = 'entry/src/main/resources/rawfile/';
const base = 'entry/src/main/ets/';
const read = name => JSON.parse(fs.readFileSync(raw + name, 'utf8'));
function functions(file, names, dependencies = {}) {
  const code = fs.readFileSync(base + file + '.ets', 'utf8').replace(/^import .*;$/gm, '').replace(/^export /gm, '');
  const ctx = vm.createContext(dependencies);
  vm.runInContext(stripTypeScriptTypes(code, {mode:'strip'}), ctx);
  return vm.runInContext('({' + names.join(',') + '})', ctx);
}
test('five championships publish Chinese venues for every bundled race without equating venue and layout', () => {
  const book = read('event-tracks/index.json');
  const {circuitVenueName,publishedVenue} = functions('data/CircuitVenueNames',['circuitVenueName','publishedVenue']);
  const {homeCover} = functions('data/HomeCoverArtwork',['homeCover']);
  for (const [event,layout] of Object.entries(book.events)) {
    if (!event.toLowerCase().startsWith('indy')) assert.match(circuitVenueName(layout), /[\u3400-\u9fff]/,event);
  }
  for (const f of fs.readdirSync(raw+'offline').filter(f=>/^series-(fe|wec|f2|f3)-.*\.json$/.test(f))) {
    for (const e of read('offline/'+f).events) {
      const venue = publishedVenue(e.id) || circuitVenueName(book.events[e.id] || homeCover(e.id)[1]);
      assert.ok(venue, e.id);
    }
  }
  assert.equal(publishedVenue('fe:2026-2027:calendar:伦敦 1'),'布兰兹哈奇赛道');
  assert.equal(homeCover('wec:2027:calendar:卡塔尔 1812 公里')[1],book.events['F1:2026:22']);
});
test('FE manufacturer names resolve independently from teams and include dark and light variants', () => {
  const marks=functions('data/TeamMarkIndex',['TEAM_MARKS','TEAM_MARK_SOURCES','MARK_PRESENTATION']);
  const {teamArtwork}=functions('data/TeamArtwork',['teamArtwork'],marks);
  const {teamMarkResource}=functions('data/TeamMarkResource',['teamMarkResource'],{...marks,$rawfile:k=>k});
  const makers = new Set();
  for (const f of fs.readdirSync(raw+'offline').filter(f=>f.startsWith('series-fe-'))) {
    for (const t of read('offline/'+f).standings.filter(t=>t.table==='manufacturers')) {
      for(const r of t.rows) makers.add(r.name);
    }
  }
  for(const m of makers) for(const dark of [false,true]) {
    const path = teamMarkResource(teamArtwork('femaker',2026,m),dark);
    assert.ok(fs.existsSync(raw+path),m+' '+path);
  }
  assert.equal(teamArtwork('FE',2002,'Jaguar'),'');
});
test('previous-season achievements stay within each championship', () => {
  assert.ok(read('competitor-history/f1.json')['teams|ferrari|']['2004'][0] > 0);
  assert.ok(read('competitor-history/fe.json')['drivers|mitchevans|']);
  for(const series of ['f2','f3','wec']) assert.ok(Object.keys(read('competitor-history/'+series+'.json')).length>20);
});
