const test=require('node:test');const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');const {stripTypeScriptTypes}=require('node:module');
const context=vm.createContext({});
for(const file of ['domain/SeasonWindow.ets','domain/DisplayPreferences.ets','common/DisplayTime.ets','data/JuniorCalendar.ets','domain/JuniorRaceFocus.ets',
  'forms/WidgetPresenter.ets','forms/JuniorWidgetPresenter.ets','forms/WidgetSessionText.ets','data/HomeCoverArtwork.ets']){
 const source=fs.readFileSync('entry/src/main/ets/'+file,'utf8').replace(/^import .*;\r?$/gm,'');
 vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),context);
}
const {JuniorWidgetPresenter:P,WidgetPresenter:F1,JuniorCalendar:C,WidgetSessionText:T}=vm.runInContext('({JuniorWidgetPresenter,WidgetPresenter,JuniorCalendar,WidgetSessionText})',context);
const base={formId:'900',kind:'sessions',entityId:'',season:2026,theme:'system',series:'F2'};
const display={nameStyle:'zh',timeZone:'Asia/Shanghai'};

test('F2 timetable uses its own four-session weekend, keeps passed practice and applies shared time and theme',()=>{
 const now=Date.parse('2026-03-06T00:00:00Z');const choice={...base};const before=JSON.stringify(choice);
 const view=P.present(choice,true,now,display);
 assert.equal(view.title,'F2 墨尔本站');assert.equal(view.kind,'sessions');assert.equal(view.dark,true);
 assert.deepEqual(Array.from(view.sessionLabels),['练习赛','排位赛','冲刺赛','主赛']);
 assert.equal(view.sessionTimes[0],'03/06 07:00');assert.equal(view.artworkKey,'');assert.equal(view.circuitId,'');
 const raceView=P.present({...choice,kind:'race'},true,now,display);
 assert.equal(raceView.circuitId,'F2:2026:round:1');
 const track=vm.runInContext('homeCover',context)(raceView.circuitId)[1];
 assert.ok(track && fs.existsSync('entry/src/main/resources/rawfile/cover-tracks/'+track+'.svg'));
 assert.equal(view.metric,'');assert.equal(view.isDemo,false);assert.equal(view.badge,'缓存');
 assert.equal(JSON.stringify(choice),before);view.sessionLabels.pop();
 assert.equal(P.present(choice,false,now,display).sessionLabels.length,4);
 assert.equal(P.present({...choice,theme:'light'},true,now,display).dark,false);
 assert.equal(P.present({...choice,theme:'dark'},false,now,display).dark,true);
});

test('grouped qualifying and extra feature races remain distinct; the card stays on the weekend through the final race',()=>{
 for(const [series,id,count] of [['F2','f2-2026-monte-carlo',5],['F2','f2-2026-baku',6],['F3','f3-2026-monza',5],['F3','f3-2026-madrid',6]]){
  const round=C.getSeason(series,2026).rounds.find(r=>r.id===id);
  const at=Date.parse(round.sessions[0].startAtUtc)-1;
  const view=P.present({...base,series},false,at,display);
  assert.equal(view.entityId,id);assert.equal(view.sessionLabels.length,count);
  assert.deepEqual(Array.from(view.sessionLabels),Array.from(round.sessions,s=>s.label));
  if(count===6){const first=round.sessions.find(s=>s.id==='feature-race-1');
    assert.equal(P.present({...base,series},false,Date.parse(first.startAtUtc),display).entityId,id);}
  const last=Math.max(...round.sessions.map(s=>Date.parse(s.startAtUtc)));
  assert.equal(P.present({...base,series},false,last,display).entityId,id);
  assert.notEqual(P.present({...base,series},false,last+86400000,display).entityId,id);
 }
 assert.equal(T.label('排位赛 A 组'),'排位 A');assert.equal(T.label('排位赛 B 组'),'排位 B');
});

test('2025 cancellations remain labelled throughout the scheduled weekend',()=>{
 const choice={...base,season:2025};
 const round=C.getSeason('F2',2025).rounds[0];
 const view=P.present(choice,false,Date.parse(round.sessions[0].startAtUtc)-1,{...display,timeZone:'UTC'});
 assert.equal(view.sessionLabels.at(-1),'主赛 · 已取消');assert.equal(T.label(view.sessionLabels.at(-1)),'主赛取消');
 const sprint=round.sessions.find(s=>s.id==='sprint-race');
 assert.equal(P.present(choice,false,Date.parse(sprint.startAtUtc),display).entityId,round.id);
 const ended=P.present(choice,false,Date.parse('2026-01-01T00:00:00Z'),display);
 assert.equal(ended.title,'F2 暂无后续赛程');assert.equal(ended.sessionLabels.length,0);
 assert.equal(ended.isDemo,false);assert.equal(ended.entityId,'');
});

test('unsupported junior configurations and cross-series F1 presentation never borrow scores or times',()=>{
 const now=Date.parse('2026-11-19T00:00:00Z');
 const empty=P.present({...base,season:2027},false,now,display);
 assert.equal(P.supported({...base,season:2027},now),true);assert.equal(empty.title,'F2 赛历未收录');
 for(const invalid of [{...base,season:2016},{...base,kind:'driver',entityId:'norris'},
  {...base,series:'F1'},{...base,entityId:'pinned'}]){
  assert.equal(P.supported(invalid,now),false);const view=P.present(invalid,false,now,display);
  assert.equal(view.title,'卡片配置不支持');assert.equal(view.sessionLabels.length,0);assert.equal(view.isDemo,false);
 }
 const wrong=F1.present({season:2026,isDemo:true},base,false,Date.now(),display);
 assert.equal(wrong.title,'系列数据不匹配');assert.equal(wrong.sessionLabels.length,0);assert.equal(wrong.metric,'—');
});
