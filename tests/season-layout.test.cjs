// Exercise the actual directory selection and layout breakpoints.
const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const source=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8');
function method(name){
 const start=source.search(new RegExp(`^  private ${name}\\([^)]*\\)[^{]*\\{`,'m'));assert.ok(start>=0);
 const open=source.indexOf('{',start);let end=open+1,depth=1;
 for(;depth;end++){if(source[end]==='{')depth++;else if(source[end]==='}')depth--;assert.ok(end<source.length);}
 return source.slice(start,end);
}
function page(){
 const context=vm.createContext({Edge:{Top:0}});
 for(const file of ['domain/RaceSchedule.ets','domain/RaceFocus.ets']){
  const text=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
  vm.runInContext(stripTypeScriptTypes(text,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
 }
 vm.runInContext(stripTypeScriptTypes('class Page {'+['wideSeasonCalendar','raceFocus','recentRace','selectSeasonRace','calendarRowKey','raceHasResults'].map(method).join('\n')+'}',{mode:'strip'}),context);
 const C=vm.runInContext('Page',context);const instance=new C();const actions=[];
 const races=[{id:'r1',round:1,season:2026,startAtUtc:'2026-11-08T17:00:00Z',sessions:[]},
  {id:'r2',round:2,season:2026,startAtUtc:'2026-11-22T17:00:00Z',sessions:[]}];
 Object.assign(instance,{calendarSeries:'F1',seasonTab:0,windowWidth:1000,windowHeight:800,fontScale:1,
  clockNow:Date.parse('2026-11-05T12:00:00Z'),snapshot:{season:2026,races},
  openDetails(kind,id,showResults){actions.push(['sheet',kind,id,showResults]);}});
 return{instance,actions,races};
}

test('two-column calendar activates only with enough width/height, readable text size and the calendar tab selected',()=>{
 const {instance:p}=page();assert.equal(p.wideSeasonCalendar(),true);
 for(const change of [{windowWidth:839},{windowHeight:639},{fontScale:1.3},{seasonTab:1}]){
  const old={...p};Object.assign(p,change);assert.equal(p.wideSeasonCalendar(),false);Object.assign(p,old);
 }
 p.fontScale=1.15;assert.equal(p.wideSeasonCalendar(),true);
});

test('all six series use the same grid limits and only on the calendar tab',()=>{
 const {instance:p}=page();for(const series of ['F1','F2','F3','FE','WEC','IndyCar']){
  p.calendarSeries=series;assert.equal(p.wideSeasonCalendar(),true);
  for(const changes of [{windowWidth:839},{windowHeight:639},{fontScale:1.3},{seasonTab:1},{seasonTab:2}]){
   const original={...p};Object.assign(p,changes);assert.equal(p.wideSeasonCalendar(),false);Object.assign(p,original);
  }
 }

});

test('tapping any round opens its overview sheet without scrolling the directory',()=>{
 const {instance:p,actions,races}=page();
 for (const width of [360, 440, 1000]) {
  p.windowWidth=width;
  for (const race of [races[0], races[1], {...races[0],status:'cancelled'}]) {
   p.selectSeasonRace(race);
   assert.deepEqual(actions.pop(), ['sheet','race',race.id,undefined]);
  }
 }
 assert.notEqual(p.calendarRowKey(races[0]),p.calendarRowKey({...races[0],startAtUtc:'2026-11-08T18:00:00Z'}));
 p.snapshot.isDemo=true;
 assert.equal(p.raceHasResults({...races[0],status:'completed'}),false);
});

test('real Qatar remains the home round across qualifying and race start; official completion advances to Abu Dhabi', () => {
 const { instance: p } = page();
 p.snapshot = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/offline/home-2026.json', 'utf8'));
 p.homeRaces = () => p.snapshot.races;
 const qatar = p.snapshot.races.find(r => r.name === 'Qatar Grand Prix');
 for (const when of ['2026-11-28T16:00:00Z','2026-11-29T15:59:59Z','2026-11-29T16:01:00Z']) {
   p.clockNow = Date.parse(when);
   assert.equal(p.raceFocus(true).selected.id, qatar.id);
 }
 qatar.status = 'completed';
 assert.equal(p.raceFocus(true).selected.name, 'Abu Dhabi Grand Prix');
});
