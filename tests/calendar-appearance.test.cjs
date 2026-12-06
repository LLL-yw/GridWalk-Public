const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const context = vm.createContext({});
for (const name of ['CalendarReminder', 'AppearanceSettings']) {
  const code = fs.readFileSync(`entry/src/main/ets/domain/${name}.ets`, 'utf8').replace(/^import .*;\r?$/gm, '');
  vm.runInContext(stripTypeScriptTypes(code, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
}
const { CalendarReminder, AppearanceSettings } = vm.runInContext('({CalendarReminder, AppearanceSettings})', context);
const now = Date.parse('2026-11-05T00:00:00Z');
const race = { id: '2026-brazil', season: 2026, circuit: 'Interlagos' };
const session = { id: 'sprint', label: '冲刺赛', startAtUtc: '2026-11-07T14:00:00Z' };

test('native drafts use supported reminder preferences without moving the scheduled instant or marker identity',()=>{
 const source={series:'F1',season:2026,weekendId:race.id,name:'圣保罗站',circuit:'Interlagos',demo:false,provenance:'fixture'};
 const key=CalendarReminder.keyFor('F1',2026,race.id,session);
 for(const minutes of CalendarReminder.leadOptions()){
  const draft=CalendarReminder.draftFor(source,session,now,minutes);
  assert.deepEqual(Array.from(draft.reminderTime),[minutes]);assert.match(draft.description,new RegExp(`提前 ${minutes} 分钟`));
  assert.equal(draft.startTime,Date.parse(session.startAtUtc));assert.equal(CalendarReminder.keyFor('F1',2026,race.id,session),key);
 }
 for(const value of [0,-5,7,NaN,Infinity,'30',null]){
  assert.equal(CalendarReminder.normalizeLead(value),10);assert.throws(()=>CalendarReminder.draftFor(source,session,now,value),/提前时间无效/);
 }
});
test('calendar draft preserves UTC instant, labels the editable 15-minute marker and records provenance', () => {
  const before = JSON.stringify({ race, session });
  const draft = CalendarReminder.draft(race, session, '圣保罗站', false, now, 'Jolpica snapshot');
  assert.equal(draft.startTime, Date.parse(session.startAtUtc));
  assert.equal(draft.endTime - draft.startTime, 15 * 60000);
  assert.deepEqual(Array.from(draft.reminderTime), [10]);
  assert.match(draft.title, /F1 2026.*圣保罗站.*冲刺赛/);
  assert.match(draft.description, /不代表比赛时长/);
  assert.match(draft.description, /不会自动随 App 同步/);
  assert.match(draft.description, /Jolpica snapshot/);
  assert.equal(JSON.stringify({ race, session }), before);
  assert.equal('timeZone' in draft, false, 'native editEvent does not accept a timeZone field');
});
test('demo, past, date-only, invalid dates and missing timezone cannot create real reminders', () => {
  assert.throws(() => CalendarReminder.draft(race, session, 'race', true, now, ''), /演示/);
  assert.throws(() => CalendarReminder.draft(race, {...session,cancelled:true}, 'race', false, now, ''), /取消/);
  for (const time of ['', '2026-11-05', '2026-11-07T14:00:00', '2026-02-30T12:00:00Z', '2026-11-04T23:59:59Z']) {
    assert.throws(() => CalendarReminder.draft(race, { ...session, startAtUtc: time }, 'race', false, now, ''));
  }
});
test('rescheduled sessions get distinct duplicate-detection keys and corrupt preference data stays safe', () => {
  const key = CalendarReminder.key(race, session);
  assert.notEqual(key, CalendarReminder.key(race, { ...session, startAtUtc: '2026-11-08T14:00:00Z' }));
  assert.notEqual(key, CalendarReminder.key({ ...race, season: 2025 }, session));
  assert.equal(CalendarReminder.savedKeys('{bad').length, 0);
  assert.equal(CalendarReminder.savedKeys('{}').length, 0);
  assert.deepEqual(Array.from(CalendarReminder.savedKeys(JSON.stringify([key, null, 123, {}]))), [key]);
  assert.equal(CalendarReminder.savedKeys(JSON.stringify(Array.from({ length: 1001 }, (_, i) => String(i)))).length, 1000);
});

test('equivalent UTC precision preserves duplicate reminders and migrates existing saved keys', () => {
  const key=CalendarReminder.key(race,session);
  assert.equal(CalendarReminder.key(race,{...session,startAtUtc:session.startAtUtc.replace('Z','.000Z')}),key);
  const fraction={...session,startAtUtc:'2026-11-07T14:00:00.1Z'};
  const normalized=CalendarReminder.keyFor('F2',2026,race.id,{...fraction,startAtUtc:'2026-11-07T14:00:00.100Z'});
  assert.equal(CalendarReminder.keyFor('F2',2026,race.id,fraction),normalized);
  const saved=CalendarReminder.savedKeys(JSON.stringify([key.replace('Z','.000Z'),key,
    normalized.replace('.100Z','.1Z'),'2026:x:practice:2026-02-30T12:00:00.000Z']));
  assert.deepEqual(Array.from(saved),[key,normalized,'2026:x:practice:2026-02-30T12:00:00.000Z']);
  assert.notEqual(CalendarReminder.key(race,{...session,startAtUtc:'2026-11-07T14:00:00.001Z'}),key);
});

test('reminder records distinguish exact, changed and unrelated schedules without confusing series or UTC precision',()=>{
  const status=(item,keys,series='F1',season=2026,id=race.id)=>CalendarReminder.recordStatus(series,season,id,item,keys);
  const old={...session,startAtUtc:'2026-11-07T13:00:00Z'};
  const oldKey=CalendarReminder.key(race,old);const exact=CalendarReminder.key(race,session);
  assert.equal(status(session,[oldKey]),'changed');assert.equal(status(session,[oldKey,exact]),'exact');
  assert.equal(status({...session,startAtUtc:session.startAtUtc.replace('Z','.000Z')},[exact]),'exact');
  assert.equal(status(session,[exact.replace('Z','.000Z')]),'exact');
  for(const [series,year,id] of [['F2',2026,race.id],['F1',2025,race.id],['F1',2026,'other-weekend']]){
    assert.equal(status(session,[oldKey],series,year,id),'none');
  }
  assert.equal(status({...session,id:'qualifying'},[oldKey]),'none');
  assert.equal(status(undefined,[exact]),'none');assert.equal(status({...session,startAtUtc:''},[exact]),'none');
  assert.equal(status(session,[exact.slice(0,-session.startAtUtc.length)+'2026-02-30T12:00:00Z']),'none');
});

test('local history removal is scoped to one series, year, weekend and session and preserves unknown or malformed records',()=>{
 const a=CalendarReminder.key(race,session),old=CalendarReminder.key(race,{...session,startAtUtc:'2026-11-07T13:00:00Z'});
 const f2=CalendarReminder.keyFor('F2',race.season,race.id,session),other=CalendarReminder.key(race,{...session,id:'qualifying'});
 const malformed=a.slice(0,-session.startAtUtc.length)+'2026-02-30T12:00:00Z';
 const keys=[a,old,f2,other,'future-format',malformed];const before=JSON.stringify(keys);
 const after=CalendarReminder.withoutSession('F1',race.season,race.id,session.id,keys);
 assert.deepEqual(Array.from(after),[f2,other,'future-format',malformed]);assert.equal(JSON.stringify(keys),before);
 assert.deepEqual(Array.from(CalendarReminder.withoutSession('F3',race.season,race.id,session.id,keys)),keys);
});

test('junior calendar drafts retain their own series and source while F1 saved keys remain compatible', () => {
  const f1 = CalendarReminder.key(race, session);
  assert.equal(f1, `${race.season}:${race.id}:${session.id}:${session.startAtUtc}`);
  const f2 = CalendarReminder.keyFor('F2', 2026, race.id, session);
  const f3 = CalendarReminder.keyFor('F3', 2026, race.id, session);
  assert.notEqual(f2,f1); assert.notEqual(f3,f2);
  for (const series of ['F2','F3']) {
    const source={series,season:2026,weekendId:'losail',name:'卢赛尔站',circuit:'Lusail',demo:false,provenance:`${series} official 2026-11-05`};
    const draft=CalendarReminder.draftFor(source,session,now);
    assert.match(draft.title,new RegExp(`^${series} 2026`));
    assert.equal(draft.startTime,Date.parse(session.startAtUtc));
    assert.match(draft.description,new RegExp(`${series} official`));
    assert.doesNotMatch(draft.description,/Jolpica/);
  }
});
test('calendar drafts reject expired confirmation times, invalid series and non-finite clock values',()=>{
  const source={series:'F2',season:2026,weekendId:'losail',name:'卢赛尔站',circuit:'Lusail',demo:false,provenance:'official'};
  assert.ok(CalendarReminder.draftFor(source,session,now));
  assert.throws(()=>CalendarReminder.draftFor(source,session,Date.parse(session.startAtUtc)));
  assert.throws(()=>CalendarReminder.draftFor(source,session,NaN));
  assert.throws(()=>CalendarReminder.draftFor({...source,series:'F4'},session,now));
  assert.throws(()=>CalendarReminder.draftFor({...source,weekendId:''},session,now));
});
test('appearance migration preserves explicit legacy dark/light, honors new choice and defaults new installs to system', () => {
  assert.equal(AppearanceSettings.migrate('', true), 'dark');
  assert.equal(AppearanceSettings.migrate('', false), 'light');
  assert.equal(AppearanceSettings.migrate('', undefined), 'system');
  assert.equal(AppearanceSettings.migrate('system', true), 'system');
  assert.equal(AppearanceSettings.migrate('light', true), 'light');
  assert.equal(AppearanceSettings.migrate('corrupt', false), 'light');
});
test('system appearance follows system state while explicit choices remain stable', () => {
  for (const system of [true, false]) {
    assert.equal(AppearanceSettings.isDark('system', system), system);
    assert.equal(AppearanceSettings.isDark('dark', system), true);
    assert.equal(AppearanceSettings.isDark('light', system), false);
  }
});

test('partial native configuration callbacks preserve font layout until a real font change arrives', () => {
  const values = new Map();
  const native = vm.createContext({ console, UIAbility: class {},
    AppStorage: { get: key=>values.get(key), setOrCreate: (key,value)=>values.set(key,value) } });
  const source = fs.readFileSync('entry/src/main/ets/entryability/EntryAbility.ets','utf8')
    .replace(/^import .*;\r?$/gm,'').replace('export default class EntryAbility','class EntryAbility');
  vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}),native);
  const Ability=vm.runInContext('EntryAbility',native);
  const ability=new Ability();
  ability.context={config:{fontSizeScale:1.45}};
  ability.onCreate({},{});
  assert.equal(values.get('appFontScale'),1.45);
  ability.context.config={};
  ability.onConfigurationUpdate({colorMode:1});
  assert.equal(values.get('appFontScale'),1.45,'theme-only callback must not revert large-text layout');
  ability.onConfigurationUpdate({fontSizeScale:3.2});
  assert.equal(values.get('appFontScale'),2,'layout follows the configured app maximum');
  ability.context.config={fontSizeScale:1};
  ability.onForeground();
  assert.equal(values.get('appFontScale'),1);
});
