const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');
const code = fs.readFileSync('entry/src/main/ets/domain/FusionWeekend.ets','utf8');
const ctx = vm.createContext({});
vm.runInContext(stripTypeScriptTypes(code.replace(/^export /gm,'')),ctx);
const schedule = async (events, instant = '2026-11-28T00:00Z', refine) =>
  JSON.parse(JSON.stringify(await ctx.fusionSchedule(events, Date.parse(instant), refine)));
function meeting(series, venue, model, times) {
  return {series,id:series+'-'+venue,venue,model,circuit:venue,endDay:'2026-11-29',sessions:times.map(([id,start]) =>
    ({id,label:id,start,day:'2026-11-29',status:'scheduled'}))};
}
test('same-track formula series share the map; mixed weekends keep separate venues and chronological race sessions', async () => {
  const f1 = meeting('F1','Lusail','losail',[['practice','2026-11-27T13:00Z'],['qualifying','2026-11-28T18:00Z']]);
  const f2 = meeting('F2','卡塔尔','losail',[['sprint-race','2026-11-28T16:15Z']]);
  const f3 = meeting('F3','Lusail','losail',[['feature-race','2026-11-29T12:30Z']]);
  assert.deepEqual((await schedule([f2,f3,f1])).venues,[{name:'Lusail',series:['F1','F2','F3']}]);
  assert.equal((await schedule([f2,f3,f1])).model,'losail');
  const fe = meeting('FE','Tokyo','tokyo',[['race','2026-11-29T06:00Z']]);
  const wec = meeting('WEC','Bahrain','sakhir',[['hyperpole','2026-11-28T15:00Z']]);
  const mixed = await schedule([fe,wec,f3,f2,f1]);
  assert.deepEqual(mixed.venues.map(v=>v.name),['Lusail','Bahrain','Tokyo']);
  assert.deepEqual(mixed.rows.map(r=>r.series),['WEC','F2','F1','FE','F3']);
  assert.equal(mixed.model,'');assert.equal(mixed.circuit,'');
});
test('separate formula venues, cancellation, an unpublished hour and the next weekend are handled independently', async () => {
  const f2=meeting('F2','Baku','baku',[['sprint','']]);
  const f1=meeting('F1','Lusail','losail',[['race','2026-11-29T18:00Z'],['qualifying','2026-11-28T18:00Z']]);
  f1.sessions[1].status='cancelled';
  const later={...f1,endDay:'2026-12-06',venue:'Abu Dhabi'};
  const got=await schedule([later,f1,f2]);
  assert.equal(got.rows.length,2);assert.equal(got.venues.length,2);assert.equal(got.rows.find(row => row.series === 'F2').start,'');
  assert.equal((await schedule([])).venues.length,0);
});

test('the bundled Lusail weekend yields to Yas Marina at the final session boundary, including on Beijing Monday', async () => {
  const raw = 'entry/src/main/resources/rawfile/';
  const calendar = JSON.parse(fs.readFileSync(raw+'f1-calendar-details.json'))['2026'];
  const ends = JSON.parse(fs.readFileSync(raw+'round-detail/ends.json'));
  const rounds = ['22','23'].map(k => {
    const r = calendar[k];
    const event = meeting('F1',r.name,r.circuit,r.sessions.map(s=>[s.title,s.start]));
    event.endDay = r.date;
    for (const s of event.sessions) s.day = r.date;
    return event;
  });
  const f2 = meeting('F2',rounds[0].venue,rounds[0].model,[['feature','2026-11-29T12:00Z']]);
  f2.sessions[0].status='completed';
  const refine = async rows => {
    for (const row of rows) if (row.start) row.end = ends[new Date(row.start).toISOString()] || '';
  };
  const events=[f2,...rounds];
  const before=await schedule(events,'2026-11-29T17:59:59Z',refine);
  assert.equal(before.venues[0].name,rounds[0].venue);
  assert.ok(before.rows.some(row=>row.series==='F2' && row.status==='completed'));
  assert.equal(before.nextChange,Date.parse('2026-11-29T18:00Z'));
  for (const when of ['2026-11-29T18:00Z','2026-11-30T06:00Z']) {
    assert.equal((await schedule(events,when,refine)).venues[0].name,rounds[1].venue);
  }
  assert.equal((await schedule(events,'2026-12-07T03:00Z',refine)).rows.length,0);
});

test('an official finish advances early, a concurrent live session holds the weekend, and date-only sessions expire', async () => {
  const races=[meeting('F1','Qatar','losail',[['race','2026-11-29T16:00Z']]),
    meeting('FE','Test venue','other',[['race','2026-11-29T16:40Z']])];
  const next=meeting('F2','Next','next',[['qualifying','2026-12-04T11:00Z']]);next.endDay='2026-12-06';
  let status='suspended';
  const refine=async rows=>{for(const row of rows) {
    if (row.series==='F1') row.status='completed';
    if (row.series==='FE') {row.status=status;row.end='2026-11-29T17:00Z';}
  }};
  assert.equal((await schedule([...races,next],'2026-11-29T17:10Z',refine)).venues.length,2);
  status='final';
  assert.equal((await schedule([...races,next],'2026-11-29T17:10Z',refine)).venues[0].name,'Next');
  const dayOnly=meeting('IndyCar','Date only','road',[['race','']]);
  assert.equal((await schedule([dayOnly,next],'2026-11-29T15:59Z')).venues[0].name,'Date only');
  assert.equal((await schedule([dayOnly,next],'2026-11-29T16:00Z')).venues[0].name,'Next');
});

