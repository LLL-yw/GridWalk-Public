const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const base = 'entry/src/main/';
function read(name) { return fs.readFileSync(base + 'ets/' + name + '.ets', 'utf8').replace(/\r/g, ''); }
const page = read('pages/Index');
const six = ['F1', 'F2', 'F3', 'FE', 'IndyCar', 'WEC'];
test('the season directory keeps both margins free and reserves space above the native dock', () => {
  const screen = methods(page, ['seasonContentLimit']);
  const season = page.split('  private Season()')[1].split('  private teamChipLabel')[0];
  for (const [width,height,scale,expected] of [[320,800,1,720],[975,800,1,1120],[975,800,1.5,720],[920,480,1,720]]) {
    Object.assign(screen, {windowWidth:width, windowHeight:height, fontScale:scale});
    assert.equal(screen.seasonContentLimit(), expected);
  }
  assert.match(season, /padding\(\{ left: 20, right: 20/);
  assert.match(season, /Scroll\(this\.seasonScroller\)[\s\S]+layoutWeight\(1\)[\s\S]+SeasonSeriesRail\(/);
  assert.equal(season.includes('gripOffset'), false);
  assert.match(season, /bottom: DOCK_HEIGHT \+ DOCK_BOTTOM_MARGIN \+ SEASON_DOCK_GAP/);
  assert.match(page, /\.barHeight\(DOCK_HEIGHT\)/);
  assert.match(page, /barBottomMargin: DOCK_BOTTOM_MARGIN/);
});

test('the saved smart grip setting moves the season menu between the home-style header and the dock', () => {
  const season = page.split('  private Season()')[1].split('  private teamChipLabel')[0];
  const header = page.split('  private tabHeader(index: number)')[1].split('  @Builder')[0];
  const rail = page.split('  private topSeriesRail(home: boolean)')[1].split('  @Builder')[0];
  assert.match(rail, /SeriesRail\(\{ selected: home \? this.homeSeries : this.calendarSeries/);
  assert.match(rail, /if \(home\) \{ this.selectHomeSeries\(series\); \}\s*else \{ this.selectCalendar\(series\); \}/);
  assert.match(header, /index === 1[\s\S]*if \(!this.smartGripEnabled\) \{ this.topSeriesRail\(false\)/);
  assert.match(page, /hideTitleBar\(index === 1 && this.smartGripEnabled\)/);
  assert.match(page, /this.topSeriesRail\(true\), height: 52/);
  assert.match(season, /if \(this.smartGripEnabled\) \{\s*SeasonSeriesRail\(/);
  assert.doesNotMatch(season, /this\.(calendarSeries|seasonTab)\s*=[^=]/);
});

test('returning from a display zoom change recomputes the dock width from the same screen pixels', () => {
  const screen = methods(page, ['refreshViewportMetrics']);
  let density = 2;
  const size = {width:720, height:1604};
  screen.getUIContext = () => ({
    getComponentUtils: () => ({ getRectangleById: id => { assert.equal(id,'gridwalk-app-shell'); return {size}; } }),
    px2vp: value => value/density
  });
  screen.refreshViewportMetrics();
  assert.equal(screen.windowWidth,360);
  density = 2.25;
  screen.refreshViewportMetrics();
  assert.equal(screen.windowWidth,320);
  assert.equal(screen.windowHeight,1604/2.25);
  size.width = 0;
  screen.refreshViewportMetrics();
  assert.equal(screen.windowWidth,320);
});

test('the six bottom series fit a 320vp phone and scroll at larger font sizes', () => {
  const source = read('components/SeriesRail').split('export struct SeriesRail')[0];
  const rail = methods(source, ['minimumWidth','itemWidth','itemHeight'], {HOME_SERIES:six});
  for (const [viewport,scale,overflow] of [[320,1,false],[360,1.3,false],[320,2,true],[976,2,false]]) {
    Object.assign(rail, {railWidth:Math.min(560,viewport-24),fontScale:scale});
    const widths = six.map(series => rail.itemWidth(series));
    assert.ok(widths.every(width => width>=44));
    assert.ok(rail.itemHeight() >= 44 && rail.itemHeight() > 14*scale);
    assert.ok(rail.itemWidth('IndyCar')>=44*scale + 12);
    assert.equal(widths.reduce((sum,n) => sum+n,0) > rail.railWidth-9, overflow);
  }
  assert.match(source, /listDirection\(Axis.Horizontal\)/);
  assert.match(source, /ForEach\(HOME_SERIES/);
  assert.match(source, /accessibilitySelected\(this.selected === series\)/);
  assert.match(source, /scrollToIndex\(HOME_SERIES.indexOf\(this.selected\), true, ScrollAlign.AUTO\)/);
  assert.match(source, /onSizeChange\(\(\) => this.revealSelection\(\)\)/);
});
test('overview and season swipes track the finger and ignore diagonal or reversed short flings', () => {
  const screen = methods(page, ['swipeProgress', 'swipeStep', 'slideOpacity']);
  screen.windowWidth = 360;
  const drag = (x, y = 0, v = 0) => ({ offsetX:x, offsetY:y, velocityX:v });
  assert.equal(screen.swipeProgress(drag(20, 30)), 0);
  assert.equal(screen.swipeStep(drag(50, 40)), 0);
  assert.equal(screen.swipeStep(drag(25, 1, 720)), -1);
  assert.equal(screen.swipeStep(drag(25, 1, -720)), 0);
  assert.equal(screen.swipeStep(drag(-48)), 1);
  const small = screen.swipeProgress(drag(-25));
  const large = screen.swipeProgress(drag(-10000));
  assert.ok(large < small && small < 0 && Math.abs(large) <= 360 * 0.22);
  assert.equal(screen.slideOpacity(0), 1);
  assert.ok(screen.slideOpacity(large) < screen.slideOpacity(small));
});

test('a confirmed hand switch retains the same edge clearance at either side and after resizing', () => {
  const screen = methods(page, ['gripOffset']);
  for (const viewport of [320, 420, 976]) {
    for (const [width, margin] of [[52, 8], [88, 8]]) {
      Object.assign(screen, {windowWidth:viewport, smartGripEnabled:true, gripSide:'left', gripMode:'auto'});
      const rightEdgePosition = viewport - width - margin;
      assert.equal(rightEdgePosition + screen.gripOffset(width, margin), margin);
      screen.gripSide = 'right';
      assert.equal(screen.gripOffset(width, margin), 0);
      screen.smartGripEnabled = false;
      screen.gripSide = 'left';
      assert.equal(screen.gripOffset(width, margin), 0);
    }
  }
});

test('the shared standings directory finds canonical names, accents and published car numbers', () => {
  const board = methods(read('components/StandingsBoard'), ['visibleRows','matchesQuery','entryDetail']);
  const row = { name:'塞巴斯蒂安', originalName:'Sébastien Buemi', number:'8', subtitle:'Toyota', code:'BUE' };
  board.displayRows = () => [row];
  for (const query of ['Sebastien', 'buemi', '#8', 'Toyota', 'bue', '塞巴']) {
    board.query = query;
    assert.equal(board.visibleRows()[0], row, query);
  }
  assert.equal(board.entryDetail(row), '#8 · Toyota');
  assert.equal(board.entryDetail({...row, subtitle:'#8 · Hypercar'}), '#8 · Hypercar');
  board.entrants = {a:{name:'Alexander Dunne',team:'Rodin Motorsport',number:'17'}};
  const junior = {id:'a',name:'Alex Dunne',code:'DUN',subtitle:''};
  assert.equal(board.entryDetail(junior),'#17 · Rodin Motorsport');
  board.query = 'Rodin';
  assert.equal(board.matchesQuery(junior),true);
});
function methods(source, names, context = {}) {
  const segments = names.map(name => {
    const start = source.indexOf('  private ' + name + '(');
    assert.notEqual(start, -1, name);
    const end = source.indexOf('\n  }', start);
    return source.slice(start, end + 4);
  });
  return vm.runInNewContext(stripTypeScriptTypes('class Page {\n' + segments.join('\n') +
    '\n} new Page()', { mode: 'strip' }), context);
}
test('every installed season resolves to its real year in the same season selector, including split-year championships', () => {
  const now = Date.parse('2026-11-29T09:00:00Z');
  const context = vm.createContext({ Date });
  for (const file of ['domain/SeasonWindow', 'domain/SeriesMeeting']) {
    const code = read(file).replace(/^import [^;]*;/gm, '').replace(/\bexport /g, '');
    vm.runInContext(stripTypeScriptTypes(code, { mode: 'strip' }), context);
  }
  const seasonWindow = vm.runInContext('SeasonWindow', context);
  const labels = vm.runInContext('seasonLabels', context);
  const screen = methods(page, ['seasonChoices', 'selectedSeasonLabel', 'chooseSeasonLabel', 'seasonTabLabels'], {
    SeasonWindow: seasonWindow, seasonLabels: labels
  });
  Object.assign(screen, { clockNow: now, regionalSeries: s => ['WEC','FE','IndyCar'].includes(s),
    juniorYears: () => seasonWindow.years(screen.calendarSeries, now), calendarYear: () => screen.year,
    chooseCalendarYear: n => { screen.year = n; }, juniorCalendarYear: () => screen.juniorSeason,
    persistSetting: async () => {} });
  const raw = base + 'resources/rawfile/';
  const stored = { F1: fs.readdirSync(raw + 'racing-history').map(f => f.match(/^f1-(\d{4})\.json$/)?.[1]).filter(Boolean) };
  for (const series of six.slice(1)) {
    const regex = new RegExp('^series-' + series.toLowerCase() + '-(\\d{4}(?:-\\d{4})?)\\.json$');
    stored[series] = fs.readdirSync(raw + 'offline').map(f => f.match(regex)?.[1]).filter(Boolean);
  }
  for (const series of six) {
    screen.calendarSeries = series;
    assert.ok(stored[series].length >= 8, series);
    for (const label of stored[series]) {
      assert.ok(screen.seasonChoices().includes(label), series + ' ' + label);
      screen.chooseSeasonLabel(label);
      assert.equal(screen.selectedSeasonLabel(), label, series + ' ' + label);
    }
    const tabs = Array.from(screen.seasonTabLabels());
    assert.equal(tabs[0], '赛历'); assert.equal(tabs[1], '车手');
    if (series === 'IndyCar') { assert.ok(tabs.includes('引擎厂商')); assert.ok(!tabs.includes('车队')); }
    if (series === 'FE') assert.deepEqual(tabs.slice(2), ['车队', '厂商']);
  }
});
test('current, archived, published and fallback routes render the same calendar, profiles, standings and results', () => {
  const season = page.split('  private Season()')[1].split('  @Builder')[0];
  assert.match(season, /this\.seasonHeader\(\)/); assert.doesNotMatch(season, /SeasonSelector\(|SeasonTeams\(/);
  for (const file of ['pages/Index','components/RacingArchiveView','components/ChampionshipHistoryView',
    'components/JuniorCalendarView','components/SeriesMeetingView']) assert.match(read(file), /CalendarRoundCard\(\{/, file);
  for (const file of ['pages/Index','components/ChampionshipHistoryView','components/JuniorStandingsView','components/SeriesMeetingView']) {
    const code = read(file); assert.match(code, /StandingsBoard\(\{/); assert.doesNotMatch(code, /TrendEntry\(\{|Button\('对比车手'\)|JuniorComparisonView\(\{/);
  }
  assert.match(read('components/StandingsBoard'), /TrendEntry\(\{/);
  for (const file of ['RoundDetail','ChampionshipHistoryView','JuniorCalendarView','SeriesWeekendSchedule']) {
    const code = read('components/' + file);
    assert.match(code, /WeekendResults\(\{/); assert.match(code, /WeekendItinerary\(\{/);
  }
  assert.match(read('components/JuniorCalendarView'), /eyebrow: this\.series \+ ' · ' \+ this\.season \+ ' · 第 '/);
  for (const file of ['F1ResultsView','PracticeClassification','SeriesResultRows']) assert.match(read('components/' + file), /ClassificationRow\(\{/);
  assert.match(page, /SeasonProfile\(\{ row: this.driverProfile/); assert.match(page, /SeasonProfile\(\{ row: this.teamProfile/);
  for (const file of ['components/StandingsBoard','components/SeasonTeams']) assert.match(read(file), /SeasonProfile\(\{/);
  const profile = read('components/SeasonProfile');
  assert.match(profile, /StandingProfile\(\{/); assert.match(profile, /CompetitorRecord\(\{/);
  assert.match(page, /SeriesFavorites\(\{/); assert.match(page, /OverviewRoundLink\(\{/);
  assert.match(read('components/SeriesHomeWeekend'), /OverviewRoundLink\(\{/);
  for (const kind of ['Race','Team','Driver']) assert.match(read('forms/pages/' + kind + 'Widget'), /WidgetSurface\(\{/);
});
test('offline calendar excerpts preserve every published finisher and group in the common race session', () => {
  const code = ['data/RacingArchive','domain/ArchiveRaceRows'].map(f => read(f).replace(/^import [^;]*;/gm,'').replace(/\bexport /g,'')).join('\n');
  const { previous, rows } = vm.runInNewContext(stripTypeScriptTypes(code + '\n({previous:s=>RacingArchive.previous(s),rows:archiveRaceRows})', { mode:'strip' }));
  for (const series of ['FE','WEC','IndyCar']) {
    for (const round of previous(series)) {
      const result = rows(series, round);
      assert.equal(result.length, (round.classification || round.winners).length);
      for (const row of result) {
        assert.ok(row.position >= 1 && (row.drivers.length || row.team));
        assert.equal(row.pointsPublished, false);
        assert.equal(row.gap, '');
      }
    }
  }
  const wec = rows('WEC', previous('WEC').at(-1));
  assert.deepEqual(Array.from(wec, r=>[r.className,r.position]),[['总排名',1],['总排名',2],['总排名',3],['LMGT3',1],['LMGT3',2],['LMGT3',3]]);
  assert.equal(rows('FE', previous('FE').at(-1))[1].team, 'Mahindra Racing');
});
test('team focus editing preserves series-specific ids and uses one horizontal picker', () => {
  const screen = methods(page, ['widgetTeamChoices'], { teamCardColor: () => '#aaa' });
  const regional = [{ id: '["manufacturers","A","Power"]', name: 'Power', color: '#eee' }];
  Object.assign(screen, { widgetConfig: () => ({ season: 2026 }), teamName: row => row.name,
    teamChipLabel: row => row.name, juniorWidgetRows: () => [{id:'team-junior', name:'Invicta',color:'#ccc'}],
    regionalRows: () => regional, snapshot: {season:2026, teams:[{id:'ferrari', name:'法拉利',color:'#f00'}]} });
  for (const series of six) {
    screen.widgetSeries = series;
    const rows = screen.widgetTeamChoices();
    assert.equal(rows.length, 1, series);
    assert.equal(rows[0].id, series === 'F1' ? 'ferrari' : ['F2','F3'].includes(series) ? 'team-junior' : regional[0].id);
    assert.ok(rows[0].color); assert.ok(rows[0].label);
  }
  screen.widgetSeries = 'F1'; screen.editingF1Snapshot = {season:2025,teams:[]};
  assert.equal(screen.widgetTeamChoices().length, 0);
  assert.match(page, /WidgetTeamRail\(\{ choices: this\.widgetTeamChoices\(\)/);
  assert.match(read('components/WidgetTeamRail'), /@Prop choices:[\s\S]*ForEach\(this\.choices[\s\S]*listDirection\(Axis.Horizontal\)/);
});
test('already installed FE manufacturer widgets suppress an obsolete one-team caption; team cards keep their own label', () => {
  const card = methods(read('forms/components/WidgetSurface'), ['teamCaption']);
  Object.assign(card, {cardSeries:'FE', teamId:JSON.stringify(['manufacturers','','Porsche']), detailLine2:'Porsche Formula E Team'});
  assert.equal(card.teamCaption(),'厂商积分');
  card.teamId=JSON.stringify(['teams','','Porsche Formula E Team']); assert.equal(card.teamCaption(),card.detailLine2);
});

test('the regional weekend uses a session timestamp even when the separate archived timetable is missing', () => {
  const source = read('components/SeriesWeekendSchedule').split('@Component')[0].replace(/^import .*;$/gm, '').replace(/\bexport /g,'');
  const slots = vm.runInNewContext(stripTypeScriptTypes(read('domain/SeriesMeeting').replace(/^import .*;$/gm,'').replace(/\bexport /g,'')+'\n'+source + '\nregionalWeekendSlots', {mode:'strip'}), {
    calendarRoundStatus: () => '', DisplayTime: { format: () => '11/29 00:30', weekday: () => '周日' }
  });
  const event = {date:'2026-11-28',sessions:[{id:'race',label:'正赛',startAtUtc:'2026-11-28T16:30:00Z',status:'scheduled'}]};
  const row = slots(event,'Asia/Shanghai')[0];
  assert.deepEqual([row.dateNumber,row.weekday,row.detail],['29','周日','00:30']);
  delete event.sessions[0].startAtUtc;
  assert.equal(slots(event,'Asia/Shanghai')[0].detail,'2026-11-28');
});
test('fallback calendars give a standalone sprint its own time and never borrow a cancelled race time', () => {
  const screen = methods(read('components/SeriesMeetingView'), ['raceStart']);
  const time = '2026-11-28T15:00:00Z';
  const event = { sessions: [{id:'sprint-race',status:'scheduled'}], raceSchedule:[{id:'sprint-race',startAtUtc:time}] };
  assert.equal(screen.raceStart(event),time);
  event.sessions[0].status='cancelled'; assert.equal(screen.raceStart(event),'');
  event.sessions.push({id:'feature-race',status:'scheduled'});
  assert.equal(screen.raceStart(event),'');
});
test('a late or duplicate refresh result cannot replace another championship’s current sync verdict', () => {
  const screen = methods(page, ['finishHomeRefresh']);
  const messages=[];
  Object.assign(screen,{pageAlive:true,homeSeries:'FE',pendingHomeRefresh:4,overviewRefreshing:true,
    getUIContext:()=>({getPromptAction:()=>({showToast: value=>messages.push(value.message)})})});
  screen.finishHomeRefresh(3,'older');
  assert.equal(screen.overviewRefreshing,true); assert.deepEqual(messages,[]);
  screen.finishHomeRefresh(4,'更新失败，显示上次保存的数据');
  screen.finishHomeRefresh(4,'ignored');
  assert.equal(screen.overviewRefreshing,false); assert.deepEqual(messages,['更新失败，显示上次保存的数据']);
});


test('F1 background sync cannot announce success on an unrelated overview', () => {
  const screen = methods(page, ['overviewFeedback']);
  Object.assign(screen, { homeSeries:'F2', homeSyncMessage:'', feedback:'赛历与积分已与服务器同步', lastF1Feedback:'赛历与积分已与服务器同步' });
  assert.equal(screen.overviewFeedback(),'');
  screen.homeSyncMessage='F2 · 同步失败，显示本地数据';
  assert.equal(screen.overviewFeedback(),screen.homeSyncMessage);
  screen.homeSyncMessage=''; screen.feedback='分享已完成'; assert.equal(screen.overviewFeedback(),'分享已完成');
});
