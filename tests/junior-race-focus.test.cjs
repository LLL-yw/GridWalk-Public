const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const source = require('../tools/junior-calendar/calendar-source.json');
const code = fs.readFileSync('entry/src/main/ets/domain/JuniorRaceFocus.ets','utf8').replace(/^import .*;\r?$/gm,'');
const context=vm.createContext({});
vm.runInContext(stripTypeScriptTypes(code,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
const Focus=vm.runInContext('JuniorRaceFocus',context);
const rounds=source.seasons.find(s=>s.series==='F2'&&s.season===2026).rounds;

test('junior focus follows Melbourne circuit midnight, independent of UTC calendar date',()=>{
  const before=Date.parse('2026-03-08T12:59:59Z');
  const after=Date.parse('2026-03-08T13:00:00Z');
  assert.equal(Focus.dateAt(before,'Australia/Melbourne'),'2026-03-08');
  assert.equal(Focus.next(rounds,before).id,'f2-2026-melbourne');
  assert.equal(Focus.label(rounds[0],before),'当前周末');
  assert.equal(Focus.next(rounds,after).id,'f2-2026-miami-gardens');
  assert.equal(Focus.label(rounds[1],after),'下一站');
});
test('junior focus retains Miami on its Sunday after UTC has already reached Monday',()=>{
  const before=Date.parse('2026-05-04T03:59:59Z');
  const after=Date.parse('2026-05-04T04:00:00Z');
  assert.equal(Focus.dateAt(before,'America/New_York'),'2026-05-03');
  assert.equal(Focus.next(rounds,before).id,'f2-2026-miami-gardens');
  assert.equal(Focus.next(rounds,after).id,'f2-2026-montreal');
});
test('missing or unsupported timezone does not silently borrow device date or claim the calendar ended',()=>{
  const unknown=[{...rounds[0],timeZone:undefined}];
  assert.equal(Focus.dateAt(Date.now(),'Invalid/Zone'),undefined);
  assert.equal(Focus.dateAt(NaN,'UTC'),undefined);
  assert.equal(Focus.next(unknown,Date.parse('2026-03-07T12:00:00Z')),undefined);
  assert.equal(Focus.datesEnded(unknown,Date.parse('2026-03-09T00:00:00Z')),false);
  assert.equal(Focus.datesEnded(unknown,Date.parse('2026-03-10T00:00:00Z')),true);
  assert.equal(Focus.datesEnded([],Date.now()),false);
  assert.equal(Focus.datesEnded(rounds,Date.parse('2026-12-06T20:00:00Z')),true);
});

test('junior next-session summary sorts published starts, excludes arrived/unknown starts and preserves the input',()=>{
  const round={sessions:[{id:'cancelled',startAtUtc:'2026-11-27T12:00:00Z',cancelled:true},
    {id:'feature',startAtUtc:'2026-11-29T10:00:00Z'},
    {id:'unknown',startAtUtc:''},{id:'practice',startAtUtc:'2026-11-27T10:00:00Z'},
    {id:'qualifying',startAtUtc:'2026-11-27T14:00:00Z'}]};
  const before=JSON.stringify(round);
  assert.equal(Focus.nextSession(round,Date.parse('2026-11-27T10:00:00Z')).id,'qualifying');
  assert.equal(Focus.nextSession(round,Date.parse('2026-11-29T10:00:00Z')),undefined);
  assert.equal(Focus.nextSession(round,NaN),undefined);
  assert.equal(JSON.stringify(round),before);
});
