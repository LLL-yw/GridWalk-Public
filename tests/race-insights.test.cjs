const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const context = vm.createContext({});
const code = fs.readFileSync('entry/src/main/ets/domain/RaceInsights.ets', 'utf8').replace(/^import .*;\r?$/gm, '');
vm.runInContext(stripTypeScriptTypes(code, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
const Insights = vm.runInContext('RaceInsights', context);
test('next session uses all session types, skips pending times and never infers a live session', () => {
  const sessions = [{ id: 'race', startAtUtc: '2026-11-08T14:00:00Z' },
    { id: 'fp', startAtUtc: '2026-11-06T10:00:00Z' }, { id: 'pending', startAtUtc: '' },
    { id: 'sq', startAtUtc: '2026-11-06T14:00:00Z' }, { id: 'sprint', startAtUtc: '2026-11-07T10:00:00Z' }];
  assert.equal(Insights.nextSession(sessions, Date.parse('2026-11-06T10:00:00Z')).id, 'sq');
  assert.equal(Insights.nextSession(sessions, Date.parse('2026-11-07T10:00:01Z')).id, 'race');
  assert.equal(Insights.nextSession(sessions, Date.parse('2026-11-09T00:00:00Z')), undefined);
  assert.deepEqual(sessions.map(item => item.id), ['race', 'fp', 'pending', 'sq', 'sprint']);
  assert.equal(Insights.sessions(sessions).at(-1).id, 'pending');
});
test('comparison defaults to teammate, excludes the same driver and supports missing teammate', () => {
  const drivers = [{ id: 'a', teamId: 'team' }, { id: 'b', teamId: 'other' }, { id: 'c', teamId: 'team' }];
  assert.equal(Insights.opponent(drivers, drivers[0]).id, 'c');
  assert.equal(Insights.opponent(drivers.slice(0, 2), drivers[0]).id, 'b');
  assert.equal(Insights.opponent([drivers[0]], drivers[0]), undefined);
});
test('comparison proportions preserve fractional points and handle a zero-score pair', () => {
  assert.equal(Insights.share(0, 0), 50);
  assert.equal(Insights.share(12.5, 37.5), 25);
  assert.equal(Insights.share(0, 10), 0);
  assert.equal(Insights.share(10, 0), 100);
});

test('comparison preserves manual choices and repairs missing or duplicate entities after a refresh',()=>{
  const drivers=[{id:'a',teamId:'t'},{id:'b',teamId:'t'},{id:'c',teamId:'u'}];
  let selected=Insights.comparison(drivers,'c','a','b');
  assert.equal(selected.leftId,'c'); assert.equal(selected.rightId,'a');
  selected=Insights.comparison(drivers,'missing','missing','a');
  assert.equal(selected.leftId,'a'); assert.equal(selected.rightId,'b');
  selected=Insights.comparison(drivers,'b','b','c');
  assert.equal(selected.leftId,'b'); assert.equal(selected.rightId,'a');
  selected=Insights.comparison([drivers[2]],'a','b','a');
  assert.equal(selected.leftId,'c'); assert.equal(selected.rightId,'');
  selected=Insights.comparison([],'a','b','a');
  assert.equal(selected.leftId,''); assert.equal(selected.rightId,'');
});

test('weekend state distinguishes unpublished, cancelled and empty schedules from elapsed plans',()=>{
 const now=Date.parse('2026-11-07T00:00:00Z');
 const past={id:'past',startAtUtc:'2026-11-06T14:00:00Z'};
 const future={id:'future',startAtUtc:'2026-11-08T14:00:00Z'};
 const pending={id:'pending',startAtUtc:''};
 assert.equal(Insights.scheduleState([],now),'empty');
 assert.equal(Insights.scheduleState([{...future,cancelled:true}],now),'cancelled');
 assert.equal(Insights.scheduleState([past,pending],now),'pending');
 assert.equal(Insights.scheduleState([past,{...future,cancelled:true}],now),'elapsed');
 assert.equal(Insights.scheduleState([past,pending,future],now),'future');
 assert.equal(Insights.scheduleState([past],NaN),'pending');
 assert.equal(Insights.nextSession([{...future,cancelled:true},past],now),undefined);
 assert.equal(Insights.scheduleState([future],Date.parse(future.startAtUtc)),'elapsed');
});

test('date-only, rollover and non-UTC times remain pending instead of becoming a countdown or elapsed claim',()=>{
 const now=Date.parse('2026-02-01T00:00:00Z');
 const invalid=['2026-02-30T12:00:00Z','2026-11-07','2026-11-07T14:00:00+08:00','bad',''];
 const sessions=invalid.map((startAtUtc,id)=>({id:String(id),startAtUtc}));
 assert.equal(Insights.nextSession(sessions,now),undefined);assert.equal(Insights.scheduleState(sessions,now),'pending');
 const fractional={id:'real',startAtUtc:'2026-11-07T14:00:00.1Z'};
 assert.equal(Insights.nextSession([...sessions,fractional],now).id,'real');
 assert.deepEqual(Array.from(Insights.sessions(sessions),s=>s.id),sessions.map(s=>s.id));
});
