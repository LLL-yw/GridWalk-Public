const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const {stripTypeScriptTypes}=require('node:module');
const calendars=require('../tools/junior-calendar/calendar-source.json');
const context=vm.createContext({});
for(const file of ['domain/DisplayPreferences.ets','common/DisplayTime.ets','domain/WeekendShare.ets']){
 const code=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(code,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
}
const Share=vm.runInContext('WeekendShare',context);
const base={series:'F1',season:2026,round:1,name:'比赛周末',circuit:'赛道',dates:'',demo:false,historical:false,
 provenance:'official fixture',sessions:[],notes:[]};

test('native share text orders all sessions with explicit converted dates and preserves demonstration status',()=>{
 const source={...base,demo:true,sessions:[{label:'正赛',startAtUtc:'2026-11-08T16:00:00Z'},
  {label:'练习赛 1',startAtUtc:'2026-11-06T16:30:00Z'},{label:'排位赛',startAtUtc:''}]};
 const before=JSON.stringify(source);const text=Share.text(source,'Asia/Shanghai');
 assert.match(text,/F1 · 2026/);assert.match(text,/演示数据（虚构）/);assert.match(text,/北京时间/);
 assert.match(text,/练习赛 1 · 11\/07 00:30/);assert.match(text,/正赛 · 11\/09 00:00/);
 assert.match(text,/排位赛 · 时间待定/);assert.match(text,/来源：official fixture/);
 assert.ok(text.indexOf('练习赛 1')<text.indexOf('正赛'));assert.ok(text.indexOf('正赛')<text.indexOf('排位赛'));
 assert.equal(JSON.stringify(source),before);
});

test('junior archival sharing retains its series, circuit dates, cancellation and historical-plan semantics',()=>{
 for(const series of ['F2','F3']){
  const calendar=calendars.seasons.find(s=>s.series===series&&s.season===2025);
  const round=calendar.rounds.find(r=>r.id=== (series==='F2'?'f2-2025-melbourne':'f3-2025-spa-francorchamps'));
  const text=Share.text({...base,series,season:2025,round:round.round,name:round.name,circuit:round.circuit,
   dates:round.startDate+'–'+round.endDate,historical:true,provenance:round.sourceUrl,sessions:round.sessions,
   notes:round.sessions.filter(s=>s.note).map(s=>s.label+'：'+s.note)},'UTC');
  assert.match(text,new RegExp(`GridWalk · ${series} · 2025`));assert.match(text,/赛场日期/);
  assert.match(text,/历史公布的计划时间，不代表实际发车或完赛/);assert.match(text,/来源：https:\/\/www.fia.com/);
  assert.doesNotMatch(text,/演示数据|F1 第/);
  assert.match(text,series==='F2'?/主赛（已取消）/:/红旗后未恢复，未分配比赛积分/);
 }
});

test('date-only sharing keeps missing times explicit and invalid zones never receive a successful zone label',()=>{
 const text=Share.text({...base,series:'F2',dates:'2026-11-27–2026-11-29'},'Invalid/Zone');
 assert.match(text,/具体场次时间尚未收录/);assert.match(text,/场次时间：设备时间/);
 assert.doesNotMatch(text,/Invalid|UTC|00:00/);
 assert.throws(()=>Share.text({...base,series:'F4'},'UTC'),/不完整/);
});

test('sharing a selected F1 detail uses that race rather than the home next-weekend focus',async()=>{
 const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
 const start=source.indexOf('  private async shareRace(');assert.ok(start>=0);
 const open=source.indexOf('{',start);let end=open+1,depth=1;
 for(;depth;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;assert.ok(end<source.length);}
 vm.runInContext(stripTypeScriptTypes('class DetailShare {'+source.slice(start,end)+'}',{mode:'strip'}),context);
 const C=vm.runInContext('DetailShare',context);const page=new C();let shared='';
 Object.assign(page,{snapshot:{isDemo:false,source:'Jolpica'},timeZone:'UTC',raceName:r=>r.name,circuitName:r=>r.circuit,
  nextRace(){throw Error('must not consult home focus');},async openShare(content){shared=content;}});
 await page.shareRace({season:2026,round:1,name:'所选历史分站',circuit:'该站赛道',sessions:[{label:'正赛',startAtUtc:'2026-03-08T04:00:00Z'}]});
 assert.match(shared,/所选历史分站/);assert.match(shared,/该站赛道/);assert.match(shared,/正赛 · 03\/08 04:00/);
});
