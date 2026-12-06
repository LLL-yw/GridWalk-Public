const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const context=vm.createContext({});for(const name of ['CalendarReminder','WeekendCalendar']){
 const text=fs.readFileSync(`entry/src/main/ets/domain/${name}.ets`,'utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(text,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
}const C=vm.runInContext('WeekendCalendar',context);
const now=Date.parse('2026-11-06T00:00:00Z');
function weekend(){return{series:'F2',season:2026,round:13,weekendId:'f2-weekend',name:'测试站',circuit:'Circuit',dates:'',demo:false,historical:false,
 provenance:'https://www.fiaformula2.com/racing/2026/test',notes:[],sessions:[
 {id:'p',label:'练习赛',startAtUtc:'2026-11-06T11:00:00Z'},{id:'q',label:'排位赛',startAtUtc:'2026-11-06T15:00:00Z'},
 {id:'s',label:'冲刺赛',startAtUtc:'2026-11-07T11:00:00Z'},{id:'r',label:'主赛',startAtUtc:'2026-11-08T10:00:00Z'}]};}
function lines(content){return content.replace(/\r\n[ \t]/g,'').split('\r\n');}
function property(content,key){return lines(content).filter(line=>line.startsWith(key+':')).map(line=>line.slice(key.length+1));}

test('regional calendars preserve venue dates across New Year with an exclusive end and no invented alarm', () => {
  for (const series of ['WEC', 'FE', 'IndyCar']) {
    const source = {...weekend(), series, sessions: [], startDate: '2026-12-31', endDate: '2027-01-02'};
    const {content, events} = C.build(source, now);
    assert.equal(events, 1);
    assert.deepEqual(property(content, 'DTSTART;VALUE=DATE'), ['20261231']);
    assert.deepEqual(property(content, 'DTEND;VALUE=DATE'), ['20270103']);
    assert.doesNotMatch(content, /VALARM/);
    for (const endDate of ['2026-12-30', '2027-02-30']) {
      assert.throws(() => C.build({...source, endDate}, now), /没有可导出/);
    }
  }
});

test('configured advance alarms preserve UTC starts and stable event identities while invalid preferences are rejected',()=>{
 const source=weekend(),base=C.build(source,now).content;
 for(const minutes of [5,10,15,30,60]){
  const result=C.build(source,now,minutes).content;
  assert.equal(property(result,'TRIGGER').every(x=>x===`-PT${minutes}M`),true);
  assert.deepEqual(property(result,'UID'),property(base,'UID'));assert.deepEqual(property(result,'DTSTART'),property(base,'DTSTART'));
 }
 for(const invalid of [0,-5,7,Infinity,'30',null])assert.throws(()=>C.build(source,now,invalid),/提前时间无效/);
});

test('exports sorted UTC future starts with unique identities, ten minute alarms and no invented duration',()=>{
 const source=weekend();source.sessions.reverse();const before=JSON.stringify(source);const result=C.build(source,now);
 assert.equal(result.events,4);assert.equal(result.skipped,0);assert.equal(JSON.stringify(source),before);
 assert.ok(result.content.endsWith('END:VCALENDAR\r\n'));assert.equal(property(result.content,'DTSTART')[0],'20261106T110000Z');
 assert.equal(new Set(property(result.content,'UID')).size,4);assert.equal(property(result.content,'DTSTAMP').every(x=>x==='20261106T000000Z'),true);
 assert.equal(property(result.content,'TRIGGER').every(x=>x==='-PT10M'),true);
 assert.equal(property(result.content,'DTEND').length,0);assert.equal(property(result.content,'DURATION').length,0);
 assert.match(property(result.content,'DESCRIPTION')[0],/不是订阅/);assert.equal(/(^|[^\r])\n/.test(result.content),false);
});
test('past, cancelled, unpublished and impossible dates never create an export event',()=>{
 const source=weekend();source.sessions.push({id:'past',label:'旧场次',startAtUtc:'2026-11-05T10:00:00Z'},
 {id:'cancel',label:'取消',startAtUtc:'2026-11-09T10:00:00Z',cancelled:true},
 {id:'date',label:'日期',startAtUtc:'2026-11-09'}, {id:'bad',label:'错误日期',startAtUtc:'2026-02-30T10:00:00Z'});
 const result=C.build(source,now);assert.equal(result.events,4);assert.equal(result.skipped,4);
 assert.throws(()=>C.build({...source,demo:true},now),/演示/);assert.throws(()=>C.build({...source,historical:true},now),/历史/);
 assert.throws(()=>C.build({...source,sessions:[]},now),/没有可导出/);assert.throws(()=>C.build(source,NaN),/不完整/);
});
test('Chinese, emoji and hostile text remain valid folded UTF-8 properties without injected events',()=>{
 const source=weekend();source.name='圣保罗🏁'.repeat(35)+'\r\nBEGIN:VEVENT';source.circuit='A;B,C\\D\nLOCATION:fake';source.notes=['line1\r\nline2\u0000'];
 const result=C.build(source,now);for(const line of result.content.split('\r\n'))assert.ok(Buffer.byteLength(line,'utf8')<=75);
 assert.equal(lines(result.content).filter(line=>line==='BEGIN:VEVENT').length,4);
 assert.match(property(result.content,'SUMMARY')[0],/\\nBEGIN:VEVENT/);
 assert.equal(property(result.content,'LOCATION')[0],'A\\;B\\,C\\\\D\\nLOCATION:fake');
 assert.equal(result.content.includes('\u0000'),false);assert.equal(result.content.includes('�'),false);
});
test('UIDs survive equivalent timestamp precision or rescheduling and are isolated by series/year/ambiguous IDs',()=>{
 const source=weekend();const uid=property(C.build(source,now).content,'UID');source.sessions[0].startAtUtc='2026-11-06T11:00:00.000Z';
 assert.deepEqual(property(C.build(source,now).content,'UID'),uid);
 source.sessions[0].startAtUtc='2026-11-06T11:05:00Z';assert.equal(property(C.build(source,now).content,'UID')[0],uid[0]);
 assert.notEqual(property(C.build({...source,series:'F3'},now).content,'UID')[0],uid[0]);
 const a={...source,weekendId:'a.b',sessions:[{...source.sessions[0],id:'c'}]};const b={...source,weekendId:'a',sessions:[{...source.sessions[0],id:'b.c'}]};
 assert.notEqual(property(C.build(a,now).content,'UID')[0],property(C.build(b,now).content,'UID')[0]);
 assert.throws(()=>C.build({...source,sessions:[source.sessions[0],source.sessions[0]]},now),/重复/);
});
test('plan fingerprints ignore ordering and equivalent UTC precision but detect time, label and cancellation changes',()=>{
 const source=weekend();const first=C.fingerprint(source.sessions);const copy=JSON.parse(JSON.stringify(source.sessions)).reverse();copy[0].startAtUtc=copy[0].startAtUtc.replace('Z','.000Z');
 assert.equal(C.fingerprint(copy),first);copy[0].cancelled=true;assert.notEqual(C.fingerprint(copy),first);
 copy[0].cancelled=false;copy[0].label+='改';assert.notEqual(C.fingerprint(copy),first);
});
