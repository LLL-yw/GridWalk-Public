const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const context = vm.createContext({});
for (const filename of ['domain/DisplayPreferences.ets', 'common/DisplayTime.ets']) {
  let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
  source = source.replace(/^import .*;\r?$/gm, '');
  source = stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, '');
  vm.runInContext(source, context, { filename });
}
const DisplayTime = vm.runInContext('DisplayTime', context);
const DisplaySettings = vm.runInContext('DisplaySettings', context);

test('explicit zones preserve the converted calendar date across midnight and year boundaries', () => {
  assert.equal(DisplayTime.format('2026-10-14T16:12:00Z', 'Asia/Shanghai'), '10/15 00:12');
  assert.equal(DisplayTime.format('2026-12-31T15:05:00Z', 'Asia/Tokyo'), '01/01 00:05');
  assert.equal(DisplayTime.format('2026-01-01T02:05:00Z', 'America/New_York'), '12/31 21:05');
  assert.equal(DisplayTime.format('2026-10-14T00:12:00Z', 'UTC'), '10/14 00:12');
});

test('New York follows daylight saving transitions rather than a fixed UTC offset', () => {
  assert.equal(DisplayTime.format('2026-03-08T06:30:00Z', 'America/New_York'), '03/08 01:30');
  assert.equal(DisplayTime.format('2026-03-08T07:30:00Z', 'America/New_York'), '03/08 03:30');
  assert.equal(DisplayTime.format('2026-11-01T05:30:00Z', 'America/New_York'), '11/01 01:30');
  assert.equal(DisplayTime.format('2026-11-01T06:30:00Z', 'America/New_York'), '11/01 01:30');
});

test('London uses its own daylight saving transition dates', () => {
  assert.equal(DisplayTime.format('2026-03-29T00:30:00Z', 'Europe/London'), '03/29 00:30');
  assert.equal(DisplayTime.format('2026-03-29T01:30:00Z', 'Europe/London'), '03/29 02:30');
  assert.equal(DisplayTime.format('2026-10-25T00:30:00Z', 'Europe/London'), '10/25 01:30');
  assert.equal(DisplayTime.format('2026-10-25T01:30:00Z', 'Europe/London'), '10/25 01:30');
});

test('unknown or unsupported timezone preferences safely use device time', () => {
  const iso = '2026-10-14T16:12:00Z';
  for (const zone of ['Bad/Time_Zone', 'Pacific/Honolulu', '__proto__']) {
    assert.equal(DisplayTime.format(iso, zone), DisplayTime.format(iso));
    assert.equal(DisplayTime.zoneLabel(zone), '设备时间');
    assert.equal(DisplayTime.zoneShort(zone), '本地');
  }
});

test('missing, invalid and date-only values never invent a published midnight', () => {
  for (const iso of ['', 'invalid', '2026-10-14', '2026-02-30T12:00:00Z',
    '2026-10-14T12:30:00', '2026-10-14T25:00:00Z']) {
    assert.equal(DisplayTime.format(iso, 'Asia/Shanghai'), '时间待定');
  }
  assert.equal(DisplayTime.format('2026-10-14T12:30:00.123Z', 'UTC'), '10/14 12:30');
});

test('all supported zones have clear long and compact labels', () => {
  const values = [
    ['', '设备时间', '本地'], ['Asia/Shanghai', '北京时间', '北京'],
    ['Asia/Tokyo', '日本时间', '东京'], ['Europe/London', '伦敦时间', '伦敦'],
    ['America/New_York', '纽约时间', '纽约'], ['UTC', 'UTC', 'UTC']
  ];
  for (const [zone, long, short] of values) {
    assert.equal(DisplayTime.zoneLabel(zone), long);
    assert.equal(DisplayTime.zoneShort(zone), short);
  }
});

test('unavailable Intl data never presents device hours as a selected explicit timezone', () => {
  vm.runInContext('const originalDateTimeFormat = Intl.DateTimeFormat; Intl.DateTimeFormat = function() { throw new Error("Intl unavailable"); };', context);
  try {
    for (const zone of DisplaySettings.timeZones().map(zone=>zone.id).filter(Boolean)) {
      assert.equal(DisplayTime.format('2026-10-14T16:12:00Z', zone), '时间待定');
      assert.equal(DisplayTime.canFormat(zone),false);
    }
    assert.equal(DisplayTime.canFormat(''),true);assert.equal(DisplayTime.canFormat('Invalid/Zone'),false);
    assert.match(DisplayTime.format('2026-10-14T16:12:00Z'), /^\d{2}\/\d{2} \d{2}:\d{2}$/);
    assert.equal(DisplayTime.format('2026-10-14T16:12:00Z', 'invalid'),
      DisplayTime.format('2026-10-14T16:12:00Z'));
  } finally {
    vm.runInContext('Intl.DateTimeFormat = originalDateTimeFormat;', context);
  }
});

test('race-region timezone choices have unique stable IDs, independent values and valid Intl support',()=>{
 const zones=DisplaySettings.timeZones();assert.equal(zones.length,25);
 assert.equal(new Set(zones.map(zone=>zone.id)).size,zones.length);
 for(const zone of zones){
  assert.equal(DisplaySettings.validTimeZone(zone.id),true);assert.ok(zone.label);assert.ok(zone.shortName);
    assert.equal(DisplayTime.canFormat(zone.id),true);
  if(zone.id)assert.doesNotThrow(()=>new Intl.DateTimeFormat('zh-CN',{timeZone:zone.id}));
  assert.equal(DisplaySettings.normalize({nameStyle:'original',timeZone:zone.id}).timeZone,zone.id);
 }
 zones[0].label='changed';zones.push({id:'Invalid/Zone'});
 assert.equal(DisplayTime.zoneLabel(''),'设备时间');assert.equal(DisplaySettings.validTimeZone('Invalid/Zone'),false);
});

test('southern-hemisphere seasons and race-region cross-day times use timezone rules rather than fixed offsets',()=>{
 assert.equal(DisplayTime.format('2025-01-15T12:00:00Z','Australia/Melbourne'),'01/15 23:00');
 assert.equal(DisplayTime.format('2025-07-15T12:00:00Z','Australia/Melbourne'),'07/15 22:00');
 assert.equal(DisplayTime.format('2025-12-31T22:30:00Z','Asia/Dubai'),'01/01 02:30');
 assert.equal(DisplayTime.format('2025-11-09T01:30:00Z','America/Sao_Paulo'),'11/08 22:30');
 assert.equal(DisplayTime.format('2025-11-09T01:30:00Z','America/Mexico_City'),'11/08 19:30');
});

test('reviewed F2 Gulf timetables display every start in Beijing including Sunday rollover', () => {
  const { seasons } = require('../tools/junior-calendar/calendar-source.json');
  const [qatar, abuDhabi] = seasons.find(s => s.series === 'F2' && s.season === 2026).rounds.slice(-2);
  const beijing = round => round.sessions.map(session => DisplayTime.format(session.startAtUtc, 'Asia/Shanghai'));
  assert.deepEqual(beijing(qatar), ['11/27 19:00', '11/27 23:00', '11/29 00:15', '11/29 20:00']);
  assert.deepEqual(beijing(abuDhabi), ['12/04 15:05', '12/04 19:00', '12/05 20:15', '12/06 17:15']);
});
