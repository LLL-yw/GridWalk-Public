const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function runtime(bindings) {
  const layer = vm.createContext(bindings);
  for (const name of ['domain/CachedManufacturerEvidence','domain/SeriesMeeting','data/ViewedSources','data/ResultUpdates','data/SeriesMeetingClient']) {
    const file = fs.readFileSync('entry/src/main/ets/'+name+'.ets','utf8').replace(/^import .*;\r?$/gm,'');
    vm.runInContext(stripTypeScriptTypes(file).replace(/\bexport\s+/g,''),layer);
  }
  return vm.runInContext('({loadSeriesMeeting,parseSeriesMeeting,restoreManufacturerEvidence,viewedSources})',layer);
}

const sample = (series, season) => JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-'+series+'-'+season+'.json'));

function legacyCopy(archive) {
  const doc = structuredClone(archive);
  for (const event of doc.events) {
    for (const key of ['manufacturerPoints','manufacturerPointsSource','wecHyperpoleOrder','wecHyperpoleSource',
      'wecPointsFactor','indyEnginePlaces','indyPoleNumber','indy500']) { delete event[key]; }
    for (const row of event.classification) {
      for (const key of ['engineManufacturer','indyEngineEligible','wecSeasonEntry','wecEligibleDrivers']) { delete row[key]; }
    }
  }
  if (doc.series === 'indycar') { doc.standings = doc.standings.filter(t=>t.table!=='manufacturers'); }
  for (const table of doc.standings) { delete table.throughEventId; }
  return doc;
}

test('the full cache and a saved metadata and event delta recover matching manufacturer evidence offline',async () => {
  for (const [series,year,proof] of [['FE','2025-2026','manufacturerPoints'],['WEC','2026','manufacturerPoints'],['IndyCar','2026','indyEnginePlaces']]) {
    const archive = sample(series.toLowerCase(),year);
    const old = legacyCopy(archive);
    old.gap = 'cached server data';
    const full = JSON.stringify(old);
    const changes = {};
    const {events,...fields} = old;
    const scope='series/'+series.toLowerCase()+'/'+year;
    for (const event of events) { changes[event.id] = {base:'',version:'b'.repeat(64),value:event}; }
    changes['@']={base:'',version:'b'.repeat(64),value:{fields,order:events.map(e=>e.id)}};
    let storeOverlay=false;
    const api = runtime({util:{TextDecoder:class {decodeToString(bytes){return bytes.toString()}}},hilog:{warn(){}},
      PrivacyAccess:{networkAllowed:()=>false},SeriesMeetingCache:{async read(_ctx,key){
        if (key.startsWith('result-updates/')) { return storeOverlay ? {body:JSON.stringify(changes)} : undefined; }
        return storeOverlay ? undefined : {body:full,fetched:123};
      }}});
    const host={resourceManager:{getRawFileContent(file){return Buffer.from(JSON.stringify(file==='result-versions.json'?{[scope]:{}}:archive));}}};
    for (storeOverlay of [false,true]) {
      let seen;
      await api.loadSeriesMeeting(host,series,year,()=>true,value=>{seen=value;},false);
      assert.equal(seen.gap, old.gap);
      const expected=new Map(api.parseSeriesMeeting(JSON.stringify(archive)).events.map(e=>[e.id,e]));
      for (const event of seen.events) { assert.deepEqual(event[proof],expected.get(event.id)[proof]); }
      assert.equal(seen.standings.find(t=>t.table==='manufacturers').throughEventId,archive.standings.find(t=>t.table==='manufacturers').throughEventId);
      for (const field of ['manufacturerPointsSource','wecHyperpoleSource']) {
        const url = archive.events.find(e=>e[field])?.[field];
        if (url) { assert.ok(api.viewedSources().some(item=>item.url===url)); }
      }
    }
  }
});

test('new disqualifications, eligibility rulings and published zeroes invalidate older scores and checkpoints',() => {
  const archive=sample('wec','2026');
  const api=runtime({});
  for (const change of [
    e=>{e.classification[0].team='revised entry';},
    e=>{e.classification[0].wecSeasonEntry=!archive.events[0].classification[0].wecSeasonEntry;},
    e=>{e.manufacturerPoints=[];},
    e=>{e.manufacturerPoints=[{name:'Toyota',group:'HYPERCAR',points:0}];},
    e=>{e.status='cancelled';}
  ]) {
    const old=legacyCopy(archive);
    change(old.events[0]);
    const prior=JSON.stringify(old.events[0].manufacturerPoints);
    api.restoreManufacturerEvidence(archive,old);
    assert.equal(JSON.stringify(old.events[0].manufacturerPoints),prior);
    assert.equal(old.standings.find(t=>t.table==='manufacturers').throughEventId,undefined);
    assert.ok(old.events[1].manufacturerPoints.length);
  }
  const corrected=legacyCopy(archive);
  corrected.standings.find(t=>t.table==='manufacturers').rows[0].points++;
  api.restoreManufacturerEvidence(archive,corrected);
  assert.equal(corrected.standings.find(t=>t.table==='manufacturers').throughEventId,undefined);
});
