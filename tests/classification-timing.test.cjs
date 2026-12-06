const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const {stripTypeScriptTypes} = require('node:module');
const source = fs.readFileSync('entry/src/main/ets/domain/ClassificationTiming.ets','utf8').replace(/\bexport /g,'');
const {classificationTiming: timing, classificationKind: kind} = vm.runInNewContext(stripTypeScriptTypes(source) + '\n;({classificationTiming,classificationKind})');
const raw = name => JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/' + name));

test('official F2 and F3 practice and qualifying show actual laps and both intervals', () => {
  for (const series of ['f2','f3']) {
    const weekend = Object.values(raw('practice-archive/' + series + '-2026.json'))[0];
    for (const session of weekend.slice(0,2)) {
      const rows = timing(session.rows, 'lap');
      assert.equal(rows[2].clock, session.rows[2].time);
      assert.equal(rows[2].gaps.leader, session.rows[2].gap);
      assert.equal(rows[2].gaps.interval, '+' + (Number(session.rows[2].gap) - Number(session.rows[1].gap)).toFixed(3));
    }
  }
});
test('official archived F1 laps are compared inside each segment, including finalists in Q1', () => {
  const rows = raw('racing-history/f1-2026.json').rounds[0].sessions.find(s=>s.id==='qualifying').rows;
  const result = timing(rows.map(r=>({...r, stages:[r.q1 || '',r.q2 || '',r.q3 || ''],stageLabels:['Q1','Q2','Q3']})), 'lap');
  assert.equal(result[1].clock,'Q3 1:18.811'); assert.equal(result[1].gaps.interval,'+0.293');
  assert.equal(result[1].stages.length,3);
  const eliminated=rows.findIndex(r=>r.q1 && !r.q2);
  assert.match(result[eliminated].clock,/^Q1 /); assert.match(result[eliminated].gaps.leader,/^\+/);
});
test('race shows only leader; sprint also shows interval; IndyCar keeps fourth decimal and WEC lap units', () => {
  for (const series of ['f2','f3','wec','indycar','fe']) {
    const year = series === 'fe' ? '2025-2026' : '2026';
    const rows = raw('offline/series-' + series + '-' + year + '.json').events.find(e=>e.classification.length).classification;
    assert.equal(timing(rows,'race')[2].gaps.interval,undefined);
    assert.match(timing(rows,'race')[2].gaps.leader,/^\+/);
    assert.match(timing(rows,'sprint')[2].gaps.interval,/^\+/);
    if (series==='indycar') { assert.equal(timing(rows,'race')[2].gaps.leader,'+2.8108'); }
    if (series==='wec') { assert.equal(timing(rows,'race')[8].gaps.leader,'+1 圈'); }
  }
  assert.equal(kind('archive-a','Free Practice 1',false),'lap'); assert.equal(kind('sprint-qualifying','冲刺排位',true),'lap');
  assert.equal(kind('sprint-race','冲刺赛',false),'sprint'); assert.equal(kind('feature-race','主赛',false),'race');
});
test('gaps survive incomplete sheets without fabricated laps, retirements or comparisons to the wrong driver', () => {
  const rows=[{position:1,time:'1:03.100'},{position:3,gap:'+0.234'},{position:4,status:'DNS'}];
  const result=timing(rows,'lap'); assert.equal(result[1].clock,'1:03.334'); assert.equal(result[1].gaps.interval,'—');
  assert.equal(result[2].clock,'—');
  const race=timing([{position:1,laps:40},{position:2,laps:38,status:'Retired',gap:'28:01.501'}],'race');
  assert.equal(race[1].gaps.leader,'—');
  const sprint=timing([{position:1,time:'1:02:00.000'},{position:2,time:'+0.500'},{position:3,time:'+0.500'}],'sprint');
  assert.equal(sprint[2].gaps.interval,'+0.000');
  const groups=timing(['A','B','A'].map((group,i)=>({position:i+1,group,stageLabels:['小组'],stages:['1:01.00'+i]})),'lap');
  assert.equal(groups[1].gaps.interval,'—'); assert.equal(groups[2].gaps.interval,'+0.002');
});
