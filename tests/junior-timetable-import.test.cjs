const test=require('node:test');
const assert=require('node:assert/strict');
const {applyTimetables,trackTime}=require('../tools/junior-calendar/import-timetables.cjs');
const calendar=require('../tools/junior-calendar/calendar-source.json');
const archive=require('../tools/junior-calendar/timetable-2025-source.json');
const clone=value=>JSON.parse(JSON.stringify(value));

test('reviewed FIA archive import is repeatable, preserves current-season facts and verifies all 99 track/UTC pairs',()=>{
  const before=JSON.stringify(calendar);
  const next=applyTimetables(calendar,archive);
  assert.deepEqual(next,calendar);assert.equal(JSON.stringify(calendar),before);
  assert.deepEqual(next.seasons.filter(s=>s.season===2026),calendar.seasons.filter(s=>s.season===2026));
  assert.equal(archive.documents.length,18);
  assert.equal(archive.rounds.reduce((n,r)=>n+r.sessions.length,0),99);
  for(const round of archive.rounds)for(const s of round.sessions)assert.equal(trackTime(s.startAtUtc,round.timeZone),s.local);
  assert.equal(trackTime('2025-03-13T23:00:00.000Z','Australia/Melbourne'),'2025-03-14T10:00:00');
  assert.equal(trackTime('2025-11-28T11:05:00.000Z','Asia/Qatar'),'2025-11-28T14:05:00');
});

test('archive import rejects altered time, provenance, missing groups, duplicated identities and misattached notes',()=>{
  for(const alter of [
    a=>{a.rounds[0].sessions[0].startAtUtc='2025-03-14T10:00:00.000Z';},
    a=>{a.rounds[0].timeZone='Europe/London';},
    a=>{a.rounds[0].sessions[0].sourceUrl='https://example.com/other.pdf';},
    a=>{a.documents[0].sha256='bad';},
    a=>{a.rounds[0].id=a.rounds[1].id;},
    a=>{a.rounds[0].sourceUrl='https://www.fia.com/documents/championships/formula-2-championship-44/season/season-2026-2072/event/Melbourne';},
    a=>{a.rounds.find(r=>r.id==='f3-2025-monza').sessions.pop();},
    a=>{a.rounds[0].sessions[1].id=a.rounds[0].sessions[0].id;},
    a=>{a.notes[0].roundId='f2-2026-melbourne';},
    a=>{a.notes[0].sourceUrl='https://example.com/cancelled';}
  ]){const changed=clone(archive);alter(changed);assert.throws(()=>applyTimetables(calendar,changed));}
});
