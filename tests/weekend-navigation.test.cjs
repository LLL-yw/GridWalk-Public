const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function load(files, expression, globals = {}) {
  const context = vm.createContext(globals);
  for (const file of files) {
    const source = fs.readFileSync('entry/src/main/ets/' + file + '.ets', 'utf8')
      .replace(/^import .*;\r?$/gm, '').replace(/\bexport /g, '');
    vm.runInContext(stripTypeScriptTypes(source), context);
  }
  return vm.runInContext(expression, context);
}

test('a sourced archive-only start respects timezone, exact session date and cancellation', () => {
  const slots = load(['domain/DisplayPreferences','common/DisplayTime','domain/WeekendSessions'], 'weekendSlots');
  const sheet = {key:'archive-warmup',label:'Warm Up',calendarDate:'2007-04-01',startAtUtc:'2007-04-01T19:00:00Z'};
  const visible = slots([], [sheet], 'IndyCar', 'Asia/Shanghai')[0];
  assert.deepEqual([visible.dateNumber,visible.weekday,visible.detail],['02','周一','03:00']);
  assert.equal(visible.resultKey, sheet.key);
  const scheduled = {key:'warmup',label:'Warm Up', calendarDate:'2007-03-31'};
  assert.equal(slots([scheduled],[sheet],'IndyCar','UTC')[0].startAtUtc, undefined);
  assert.equal(slots([{...scheduled,calendarDate:sheet.calendarDate,cancelled:true}],[sheet],'IndyCar','UTC')[0].startAtUtc, undefined);
});

test('session links address exact sheets, including split qualifying and standalone sprint qualifying', () => {
  const slots = load(['domain/WeekendSessions'], 'weekendSlots');
  const schedule = [
    {key:'2026-1-fp2',label:'练习赛 2'}, {key:'2026-1-sq',label:'冲刺排位'},
    {key:'qualifying-a',label:'排位 A'}, {key:'qualifying-b',label:'排位 B'},
    {key:'race',label:'正赛',cancelled:true}, {key:'fp3',label:'练习赛 3'}
  ];
  const sheets = [
    {key:'archive-qualifying-b',label:'排位赛 B 组'}, {key:'race',label:'正赛'},
    {key:'free-practice-2',label:'第二节练习'}, {key:'sprint-qualifying',label:'冲刺排位赛'},
    {key:'archive-qualifying-a',label:'排位赛 A 组'}, {key:'archive-warmup',label:'热身赛'}
  ];
  assert.deepEqual(Array.from(slots(schedule, sheets), r => r.resultKey),
    ['free-practice-2','sprint-qualifying','archive-qualifying-a','archive-qualifying-b',undefined,undefined,'archive-warmup']);
});

test('Indy 500 sessions keep qualifying stages and practice days identifiable in Chinese', () => {
  const title = load(['domain/WeekendSessions'], 'sessionTitle');
  const cases = [
    ['Qualifications - Fast 9', '排位赛 · 九强'],
    ['Qualifications - Positions 10-33', '排位赛 · 第 10–33 位'],
    ['Qualifying P1-24', '排位赛 · 第 1–24 位'],
    ['Combined Qualifications', '排位赛 · 综合成绩'],
    ['Qualifications - Last Row', '排位赛 · 最后一排'],
    ['Qualifications - Bump Day', '排位赛 · 淘汰日'],
    ['Indy 500: Pole Day morning practice', '练习赛 · 杆位日 · 上午'],
    ['Indy 500: Day ten practice', '练习赛 · 第 10 天'],
    ['Texas Thursday practice', '练习赛 · 周四'],
    ['Practice 3 (Fast Friday)', '练习赛 3 · 极速星期五']
  ];
  for (const [source, label] of cases) assert.equal(title(source), label, source);
});

test('linking published results preserves each calendar row and its reminder', () => {
  const slots = load(['domain/WeekendSessions'], 'weekendSlots');
  const session = {key:'fp1', label:'自由练习一', dateNumber:'27', weekday:'周五',
    detail:'21:30 – 22:30', reminder:'已添加', statusText:'已完成', note:'本地时间'};
  const linked = slots([session], [{key:'free-practice-1', label:'Practice 1'}])[0];
  for (const [field, value] of Object.entries(session)) assert.equal(linked[field], value);
  assert.equal(linked.resultKey, 'free-practice-1');
  assert.equal(session.resultKey, undefined);
});

test('opening a missing session waits for its own results and prefers a complete official timing sheet', () => {
  const slots = load(['domain/WeekendSessions'],'weekendSlots');
  const source = fs.readFileSync('entry/src/main/ets/components/WeekendResults.ets','utf8');
  const menu = source.slice(source.indexOf('  private menu()'), source.indexOf('  private async open()'));
  const view = vm.runInNewContext(stripTypeScriptTypes('new (class {' + menu + '})()'), {weekendSlots:slots});
  const sprint = {key:'sprint-race',label:'冲刺赛'};
  view.schedule = [sprint];
  view.requestedSlot = sprint;
  view.f1 = []; view.tables = []; view.archived = [{key:'archive-practice',label:'练习赛',rows:[{}]}];
  assert.equal(view.menu().waiting, sprint);
  const brief = { ...sprint,rows:[{drivers:['A']},{drivers:['B']}]};
  view.tables = [brief];
  const official = {key:'archive-sprint-race',label:'冲刺赛',officialTiming:true,rows:[{time:'1:00'},{time:'1:01'}]};
  view.archived.push(official);
  const ready = view.menu();
  assert.equal(ready.waiting, undefined);
  assert.equal(ready.tables[ready.index].rows, official.rows);
  official.rows.pop();
  assert.equal(view.menu().tables[0].rows, brief.rows);
});

for (const series of ['F1','F2','F3','FE','IndyCar','WEC']) test(series + ' follows an open session from waiting to provisional to official', () => {
  const slots = load(['domain/WeekendSessions'],'weekendSlots');
  const source = fs.readFileSync('entry/src/main/ets/components/WeekendResults.ets','utf8');
  const methods = source.slice(source.indexOf('  private menu()'), source.indexOf('  private async open()'));
  const view = vm.runInNewContext(stripTypeScriptTypes('new (class {' + methods + '})()'),
    { weekendSlots: slots, recentResultStart: load(['domain/SessionTime'], 'recentResultStart'), PrivacyAccess: {networkAllowed: () => true} });
  const slot = {key:'feature-race', label:'主赛', startAtUtc:'2030-05-12T12:00:00Z'};
  let polls = 0;
  Object.assign(view, {series, opened:true, readArchive:true, schedule:[slot], requestedSlot:slot,
    now:Date.parse(slot.startAtUtc)+3600000, f1:[], archived:[], tables:[], open:() => { polls++; }});
  view.onClock();
  assert.equal(polls,1);
  const provisional = {key:'archive-feature-race', label:'主赛 · 暂定成绩', provisional:true,
    rows:[{drivers:['A'],gap:'+1.1'}]};
  view.archived = [provisional];
  view.tables = [{key:'feature-race', label:'主赛', rows:[{drivers:['A']}]}];
  assert.equal(view.menu().tables[0].label, provisional.label);
  view.onClock();
  assert.equal(polls,2);
  view.opened=false;
  view.onClock();
  assert.equal(polls,2);
  view.opened=true;
  view.tables[0].rows[0].result='暂定成绩';
  const official = {key:'archive-feature-race',label:'主赛',officialTiming:true,rows:[{drivers:['B'],gap:'+1.3',pointsPublished:true}]};
  view.archived=[official];
  assert.equal(view.menu().tables[0].rows,official.rows);
  view.onClock();
  assert.equal(polls,2);
});

test('Abu Dhabi F1 detail, archive and overview wait for the selected real session with its current clock', () => {
  const source = file => fs.readFileSync('entry/src/main/ets/' + file + '.ets', 'utf8');
  const methods = (body, start, end, globals) => vm.runInNewContext(stripTypeScriptTypes(
    'new (class {' + body.slice(body.indexOf(start), body.indexOf(end, body.indexOf(start))) + '})()'), globals);
  const race = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/home-2026.json')).races.find(r => r.circuitId === 'yas_marina');
  const times = load(['domain/DisplayPreferences','common/DisplayTime'], 'DisplayTime');
  const detail = methods(source('components/RoundDetail'), '  private slots()', '  build()', {DisplayTime:times});
  Object.assign(detail, {sessions:()=>race.sessions,race,timeZone:'UTC',hours:()=>'',reminders:false});
  const current = detail.slots();
  const archive = methods(source('components/ChampionshipHistoryView'), '  private historySlots(', '  @LocalBuilder', {DisplayTime:times,raceTime:times.format});
  const archived = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/f1-calendar-details.json'))['2026'][race.round];
  const boundProps = source('pages/Index').match(/private f1WeekendResults[\s\S]*?schedule: (race\.sessions\.map\([\s\S]*?\}\)\))/);
  assert.ok(boundProps, 'the overview and full results pass the actual race schedule');
  const overview = vm.runInNewContext(stripTypeScriptTypes(boundProps[1]),{race});
  const globals = {weekendSlots:load(['domain/WeekendSessions'],'weekendSlots'),
    recentResultStart:load(['domain/SessionTime'],'recentResultStart'), PrivacyAccess:{networkAllowed:()=>true}};
  for (const [schedule, targeted] of [[current,true], [archive.historySlots(archived.sessions),true], [overview,false]]) {
    const view = methods(source('components/WeekendResults'), '  private menu()', '  private async open()', globals);
    const first = schedule.find(s=>Date.parse(s.startAtUtc)===Date.parse(race.sessions[0].startAtUtc));
    assert.ok(first, 'FP1 retains the UTC instant from the 2026 Abu Dhabi schedule');
    let requests = 0;
    Object.assign(view,{series:'F1',schedule,opened:targeted,inline:!targeted,readArchive:true,appForeground:true,
      requestedSlot:targeted ? {...first} : undefined, f1:[],archived:[],tables:[],open(){requests++; this.loading=true;}});
    const tick = (delta=0) => { view.now=Date.parse(first.startAtUtc)+delta; view.onClock(); };
    tick(-1000); assert.equal(requests,0);
    view.offline=true; tick(); assert.equal(requests,0);
    view.offline=false; view.appForeground=false; tick(); assert.equal(requests,0);
    view.appForeground=true; tick(); tick(); assert.equal(requests,1, 'no duplicate request in flight');
    view.loading=false;
    view.schedule=schedule.map(s=>s.key===first.key?{...s,startAtUtc:'2026-12-04T11:00:00Z'}:s);
    tick(1000); assert.equal(requests,1, 'the open sheet follows the postponed start');
    view.schedule=schedule.map(s=>s.key===first.key?{...s,cancelled:true}:s);
    tick(2000); assert.equal(requests,1);
    view.schedule=schedule.map(s=>s.key===first.key?{...s,startAtUtc:'2026-12-04'}:s);
    tick(3000); assert.equal(requests,1,'the date alone cannot start polling');
    view.schedule=schedule;
    view.f1=[{key:'free-practice-1',label:'第一节练习',rows:[{time:'1:23.000'}]}];
    tick(4000); assert.equal(requests,1,'a complete sheet stops the retry');
    view.f1[0].provisional=true; tick(5000); assert.equal(requests,2);
    view.loading=false; view.f1[0].provisional=false; tick(6000); assert.equal(requests,2);
    tick(10*86400000); assert.equal(requests,2);
  }
});

test('detailed F1 standings and the individual practice tab retry only while their first current result is absent', () => {
  const recentResultStart=load(['domain/SessionTime'],'recentResultStart');
  const race=JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/home-2026.json')).races.find(r=>r.circuitId==='yas_marina');
  for (const file of ['F1ResultsView','PracticeClassification']) {
    const source=fs.readFileSync('entry/src/main/ets/components/'+file+'.ets','utf8');
    const block=source.match(/  private checkWaiting\(\): void \{[\s\S]*?\n  \}/)[0];
    const view=vm.runInNewContext(stripTypeScriptTypes('new (class {'+block+'})()'),{recentResultStart,PrivacyAccess:{networkAllowed:()=>true}});
    const slot=race.sessions.find(s=>s.type===(file==='F1ResultsView'?'qualifying':'practice'));
    let calls=0;
    const request=()=>{calls++; view.loading=true;};
    Object.assign(view,{alive:true,autoLoad:true,realData:true,appForeground:true,offline:false,sessions:race.sessions,
      startAtUtc:slot.startAtUtc,rows:[],kind:'qualifying',refresh:request,load:request,now:Date.parse(slot.startAtUtc)-1});
    view.checkWaiting(); assert.equal(calls,0);
    view.now++; view.offline=true; view.checkWaiting(); assert.equal(calls,0);
    view.offline=false; view.appForeground=false; view.checkWaiting(); assert.equal(calls,0);
    view.appForeground=true; view.checkWaiting(); view.checkWaiting(); assert.equal(calls,1);
    view.loading=false; view.snapshot={rows:[{}]}; view.rows=[{}]; view.checkWaiting(); assert.equal(calls,1);
    view.snapshot=undefined; view.rows=[]; view.startAtUtc=''; view.sessions=[{...slot,cancelled:true}]; view.checkWaiting(); assert.equal(calls,1);
  }
});

test('real F3 and IndyCar season finales select a routable recap and deduplicate rounds', () => {
  const [junior, regional] = load(['domain/SeasonWindow','domain/DisplayPreferences','domain/JuniorRaceFocus',
    'common/DisplayTime','data/JuniorCalendar','forms/WidgetPresenter','forms/JuniorWidgetPresenter','domain/SeriesMeeting','forms/RegionalWidget'],
    '[JuniorWidgetPresenter,RegionalWidget]', {seasonLabels: () => [], roundName: (s) => s});
  const now = Date.parse('2026-11-28T12:00:00Z');
  const config = {kind:'race',season:2026,theme:'dark',formId:'1',entityId:'',series:'F3'};
  const f3 = junior.present(config, true, now);
  assert.ok(f3.seasonReview && f3.entityId && f3.circuitId);
  assert.equal(f3.metric, '9');
  assert.equal(f3.detailLine1, '2026-09-13');
  const indy = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-indycar-2026.json'));
  const data = {series:'IndyCar',year:2026,label:'2026',events:indy.events,competitors:[]};
  const show = () => regional.present(data, {...config,series:'IndyCar'}, true, now);
  assert.equal(show().seasonReview, true);
  assert.equal(show().title, 'Mission Foods Grand Prix of Monterey');
  assert.equal(show().detailLine1, '2026-09-06');
  assert.equal(show().metric, String(new Set(indy.events.filter(e => e.status !== 'cancelled').map(e => e.round)).size));
  data.events = [{...indy.events[0],status:'scheduled',date:'2026-12-01',sessions:[]}];
  assert.equal(show().seasonReview, false);
  data.events = [];
  assert.equal(show().seasonReview, false);
});

test('all six series order published session instants across midnight and keep undated slots stable', () => {
  const render = load(['domain/WeekendSessions'],'weekendSlots');
  for (const series of ['F1','F2','F3','FE','WEC','IndyCar']) {
    const schedule = [['race','2026-11-30T00:30:00Z'],['tbc',''],['qualifying','2026-11-30T01:00:00+08:00'],['fp','2026-11-29T16:00:00Z']]
      .map(([key,startAtUtc])=>({key,label:key,startAtUtc}));
    assert.deepEqual(Array.from(render(schedule,[]),s=>s.key),['fp','tbc','qualifying','race'],series);
  }
});

test('a classified session with only an archived local date stays on that day before the race without inventing a clock', () => {
  const render = load(['domain/WeekendSessions'],'weekendSlots');
  const race = {key:'race',label:'正赛',calendarDate:'2024-03-02',startAtUtc:'2024-03-02T08:00:00Z',
    dateNumber:'02',weekday:'周六',detail:'16:00'};
  const practice = {key:'archive-fp1',label:'练习赛 1',calendarDate:'2024-02-29'};
  const slots = render([race],[practice]);
  assert.deepEqual(Array.from(slots,r=>r.key),['result:archive-fp1','race']);
  assert.equal(slots[0].dateNumber,'29');
  assert.equal(slots[0].weekday,'周四');
  assert.equal(slots[0].detail,'2024-02-29');
  assert.equal(slots[0].startAtUtc,undefined);
  const matched = render([{key:'fp1',label:'练习赛 1'}],[practice])[0];
  assert.equal(matched.resultKey,practice.key);
  assert.equal(matched.detail,practice.calendarDate);
  assert.equal(render([], [{...practice,calendarDate:'2024-02-30'}])[0].dateNumber,undefined);
  assert.equal(render([race],[{key:'race',label:'正赛',calendarDate:'2024-03-01'}])[0].detail,'16:00');
});

test('the bundled WEC practice classification keeps each crew member and its actual local date', () => {
  const raw = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/practice-archive/wec-2024.json'));
  const session = raw['wec:2024:01_LOSAIL'][0];
  const text = fs.readFileSync('entry/src/main/ets/components/WeekendResults.ets','utf8');
  const method = text.slice(text.indexOf('  private practiceTables('),text.indexOf('  private poleFor('));
  const view = vm.runInNewContext(stripTypeScriptTypes('new (class {' + method + '})()'));
  Object.assign(view,{series:'WEC',label:row=>row.label});
  const [table]=view.practiceTables([session]);
  assert.equal(table.calendarDate,session.date);
  assert.deepEqual(Array.from(table.rows[0].drivers),['Matt CAMPBELL','Michael CHRISTENSEN','Frédéric MAKOWIECKI']);
});

test('Indy practice sessions keep published sequence numbers and distinguish identical titles on different days', () => {
  const title=load(['domain/WeekendSessions'],'sessionTitle');
  assert.equal(title('Pikes Peak Friday 2nd practice'),'练习赛 2 · 周五');
  assert.equal(title('Texas 2 Friday Practice Session One'),'练习赛 1 · 周五');
  assert.equal(title('Chicagoland practice session three'),'练习赛 3');
  assert.equal(title('open test session 4'),'公开测试 4');
  assert.equal(title('roprefreshers'),'新秀适应与老将复训');
  const text=fs.readFileSync('entry/src/main/ets/components/WeekendResults.ets','utf8');
  const method=text.slice(text.indexOf('  private menu()'),text.indexOf('  private onClock()'));
  const view=vm.runInNewContext(stripTypeScriptTypes('new (class {' + method + '})()'));
  const source=JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/practice-archive/indycar-2000.json'));
  const practice=source['indycar:2000:2189'].filter(s=>s.label==='Practice');
  Object.assign(view,{tables:[],f1:[],archived:practice.map(s=>({key:s.source,label:title(s.label),rows:s.rows,calendarDate:s.date}))});
  const options=Array.from(view.menu().options,o=>o.value);
  assert.equal(new Set(options).size,practice.length);
  assert.ok(options.includes('练习赛 · 05/19'));
  const sameDay=JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/practice-archive/indycar-2011.json'))['indycar:2011:2799'];
  view.archived=sameDay.map(s=>({key:s.source,label:title(s.label),rows:s.rows,calendarDate:s.date}));
  assert.deepEqual(Array.from(view.menu().options,o=>o.value),[
    '练习赛 · 03/14 · 成绩表 1','练习赛 · 03/14 · 成绩表 2','练习赛 · 03/15 · 成绩表 1','练习赛 · 03/15 · 成绩表 2']);
});

test('the second Le Mans publication with the same 56 crews is displayed once and a revision with changed rows stays available', () => {
  const raw = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/practice-archive/wec-2013.json'));
  const sheets=raw['wec:2013:03_LE MANS'].filter(s=>s.label==='Qualifying Practice 3');
  assert.equal(sheets.length,2);
  const text=fs.readFileSync('entry/src/main/ets/components/WeekendResults.ets','utf8');
  const method=text.slice(text.indexOf('  private practiceTables('),text.indexOf('  private poleFor('));
  const view=vm.runInNewContext(stripTypeScriptTypes('new (class {' + method + '})()'));
  Object.assign(view,{series:'WEC',label:s=>s.label});
  assert.equal(view.practiceTables(sheets).length,1);
  sheets[1].rows[0].time='3:23.500';
  assert.equal(view.practiceTables(sheets).length,2);
});

test('the first British Grand Prix lists its qualifying classification before the race without assigning a qualifying start time', () => {
  const render=load(['domain/WeekendSessions'],'weekendSlots');
  const round=JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/racing-history/f1-1950.json')).rounds[0];
  const tables=round.sessions.map(s=>({key:s.id,label:s.title}));
  const rows=render([{key:'正赛',label:'正赛',startAtUtc:'1950-05-13T14:00:00Z'}],tables,'F1');
  assert.deepEqual(Array.from(rows,r=>r.resultKey),['qualifying','race']);
  assert.equal(rows[0].startAtUtc,undefined);
});

test('a combined Formula E qualifying sheet follows timed stages and precedes the race', () => {
  const render = load(['domain/WeekendSessions'], 'weekendSlots');
  const event = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/series-fe-2016-2017.json')).events.find(r => r.round === 4);
  const schedule = event.raceSchedule.map(s => ({key:s.id, label:s.alias, calendarDate:s.date, startAtUtc:s.startAtUtc}));
  const sheets = [{key:'race', label:'正赛'}, {key:'qualifying', label:'排位赛'}];
  const rows = render(schedule, sheets, 'FE');
  const index = rows.findIndex(r => r.resultKey === 'qualifying');
  assert.ok(index > rows.findIndex(r => r.key === 'super-pole') && index < rows.findIndex(r => r.resultKey === 'race'));
  assert.equal(rows[index].startAtUtc, undefined);
  assert.equal(event.qualifyingClassification[0].superPole, '1:02.867');
});

test('the New York Super Pole keeps its complete five-driver result sheet', () => {
  const archive = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/practice-archive/fe-2016-2017.json'));
  const source = fs.readFileSync('entry/src/main/ets/components/WeekendResults.ets', 'utf8');
  const method = source.slice(source.indexOf('  private practiceTables('), source.indexOf('  private poleFor('));
  const view = vm.runInNewContext(stripTypeScriptTypes('new (class {' + method + '})()'));
  Object.assign(view, {series:'FE', label:s=>s.label});
  const tables = view.practiceTables(archive['fe:2016-2017:10']);
  const pole = tables.find(table=>table.key === 'archive-super-pole');
  assert.equal(pole.rows.length, 5);
  assert.equal(pole.rows[0].drivers[0], 'Sam BIRD');
  assert.equal(pole.rows[0].time, '1:02.285');
  assert.equal(pole.qualifying, true);
  assert.equal(tables.find(table=>table.label.includes('Practice')).qualifying, false);
});
