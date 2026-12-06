const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function layoutMethods(file, names) {
  const src = fs.readFileSync('entry/src/main/ets/' + file + '.ets', 'utf8');
  const members = names.map(name => {
    const start = src.indexOf('  private ' + name + '(');
    assert.notEqual(start, -1, name);
    // These layout predicates have no nested blocks.
    return src.slice(start, src.indexOf('\n  }', start) + 4);
  });
  const Type = vm.runInNewContext(stripTypeScriptTypes('(class {' + members.join('\n') + '})', { mode: 'strip' }));
  return new Type();
}

// Panel pixel grids published on consumer.huawei.com/cn/phones/<model>/specs/.
// Device pixel density and the window supplied by HarmonyOS may change with display settings.
// Vary the simulated density instead of claiming a fixed conversion from hardware pixels to vp.
const panels = [
  ['nova14/15', 1084, 2412], ['mate70', 1216, 2688], ['mate70-pro', 1316, 2832],
  ['mate80/80-pro/90/90-pro', 1280, 2832], ['pura80', 1256, 2760],
  ['pura80-pro', 1276, 2848], ['pura90-pro', 1256, 2760], ['pura-x inner', 1320, 2120],
  ['mate-x7 outer', 1080, 2444], ['mate-x7 inner', 2210, 2416],
  ['mate-x6 outer', 1080, 2440], ['mate-x6 inner', 2240, 2440],
  ['mate-xt single', 1008, 2232], ['mate-xt dual', 2048, 2232], ['mate-xt triple', 3184, 2232]
];

test('session leaders and individual qualifying segment leaders keep the clock without gap placeholders', () => {
  const row = layoutMethods('components/ClassificationRow', ['showGaps']);
  const gaps = {leader:'—',interval:'—'};
  for (const position of ['1','01','P1']) { row.entry = {position}; assert.equal(row.showGaps(gaps),false); }
  row.entry = {position:'2'};
  assert.equal(row.showGaps({leader:'+0.407'}),true);
  assert.equal(row.showGaps(gaps),true);
  assert.equal(row.showGaps({...gaps,firstInStage:true}),false);
});

test('standings and season controls keep wide labels, crew names and timing readable', () => {
  const board = layoutMethods('components/StandingsBoard', ['stacked', 'wide', 'displayRows', 'stackedLeader']);
  Object.assign(board, { widthVp: 350, fontScale: 1, projected: [], rows: [{ artworkKey: 'mark', points: 344 }] });
  assert.equal(board.stackedLeader(), false);
  board.rows[0].points = 1234.5;
  assert.equal(board.stackedLeader(), true);

  const row = layoutMethods('components/ClassificationRow', ['inlineTiming']);
  Object.assign(row, { rowWidth: 380, fontScale: 1, entry: { competitors: [{}], timing: '1:48:23.716' } });
  assert.equal(row.inlineTiming(), true);
  row.entry.competitors.push({});
  assert.equal(row.inlineTiming(), false);
  row.entry = { competitors: [{}], timing: 'Not classified after 24 laps' };
  assert.equal(row.inlineTiming(), false);

  const season = layoutMethods('components/SeasonSelector', ['stacked']);
  Object.assign(season, { widthVp: 280, season: '2018-2019', fontScale: 1 });
  assert.equal(season.stacked(), false);
  season.fontScale = 1.6;
  assert.equal(season.stacked(), true);
  season.season = '2018';
  assert.equal(season.stacked(), true);
  Object.assign(season, { widthVp: 320, fontScale: 1.45 });
  assert.equal(season.stacked(), true);
  season.widthVp = 640;
  assert.equal(season.stacked(), false);

  const tabs = layoutMethods('components/SeasonTabs', ['columns', 'tabWidth']);
  Object.assign(tabs, { widthVp: 280, fontScale: 1, labels: ['赛历', '车手', '引擎厂商'] });
  assert.ok(tabs.tabWidth() * 3 + 8 <= 280);
  tabs.fontScale = 1.6;
  assert.equal(tabs.tabWidth(), 138);
  assert.equal(tabs.tabWidth(2), 280);
});

test('cover, calendar, standings and result layouts react to Huawei phone window and font changes', () => {
  const page = layoutMethods('pages/Index', ['wideSeasonCalendar', 'showWeekendShortcut']);
  const board = layoutMethods('components/StandingsBoard', ['stacked', 'wide']);
  const row = layoutMethods('components/ClassificationRow', ['inlineTiming', 'subtitleInset']);
  const cover = layoutMethods('components/RaceHero', ['stackedCover']);
  Object.assign(page, { ready: true, smartGripEnabled: true, activeTab: 0, gripMode: 'auto', seasonTab: 0 });
  row.entry = { competitors: [{ artwork: 'portrait' }] };
  const outcomes = new Set();
  for (const [model, short, long] of panels) {
    for (const [w, h] of [[short, long], [long, short]]) {
      for (const density of [2.5, 3, 3.5]) {
        for (const scale of [1, 1.15, 1.3, 2]) {
          const width = w / density, height = h / density;
          const desc = [model, w, h, density, scale].join(' ');
          Object.assign(page, { windowWidth: width, windowHeight: height, fontScale: scale, calendarSeries: 'F1' });
          const widePage = width >= 840 && height >= 640 && scale < 1.3;
          assert.equal(page.wideSeasonCalendar(), widePage, desc);
          assert.equal(page.showWeekendShortcut(), height >= 300, desc);
          page.calendarSeries = 'F3';
          assert.equal(page.wideSeasonCalendar(), widePage, desc);
          const content = Math.min(width, widePage ? 1120 : 720) - 40;
          Object.assign(board, { widthVp: content, fontScale: scale });
          assert.equal(board.wide(), content >= 760 && scale < 1.3, desc);
          assert.equal(board.stacked(), scale >= 1.3 || content < 300 * scale, desc);
          assert.ok(!(board.wide() && board.stacked()), desc);
          Object.assign(row, { rowWidth: content - 24, fontScale: scale });
          assert.equal(row.inlineTiming(), scale < 1.3 && row.rowWidth >= 350 * scale, desc);
          if (scale >= 1.3 || row.rowWidth < 320) assert.equal(row.subtitleInset(), 0, desc);
          Object.assign(cover, { widthVp: width - 40, fontScale: scale });
          if (!cover.stackedCover()) {
            assert.ok((width - 40) * 0.48 - 24 >= 98 * scale && scale < 1.3, desc);
          }
          outcomes.add(board.wide() ? 'wide' : board.stacked() ? 'stacked' : 'regular');
        }
      }
    }
  }
  assert.deepEqual(outcomes, new Set(['regular', 'stacked', 'wide']));
});

test('cover keeps the Qatar map next to the lettering when both fit on a compact phone', () => {
  const cover = layoutMethods('components/RaceHero', ['stackedCover']);
  Object.assign(cover, { widthVp: 280, fontScale: 1 });
  assert.equal(cover.stackedCover(), false);
  cover.fontScale = 1.3;
  assert.equal(cover.stackedCover(), true);
  Object.assign(cover, { widthVp: 240, fontScale: 1 });
  assert.equal(cover.stackedCover(), true);
});

test('floating navigation fits between both screen margins at every tested window width', () => {
  const page = layoutMethods('pages/Index', ['tabBarWidth']);
  page.hasWeekendAction = () => true;
  for (const [name, pixels] of panels) {
    for (const density of [2.5, 3, 3.5]) {
      page.windowWidth = pixels / density;
      for (const scale of [1, 1.3, 2]) {
        page.fontScale = scale;
        for (const target of [320, 400, 500]) {
          const actual = page.tabBarWidth(target);
          assert.ok(actual > 0 && actual + 32 <= page.windowWidth, name);
          for (const activeTab of [0, 1, 2, 3]) {
            page.activeTab = activeTab;
            assert.equal(page.tabBarWidth(target), actual, name);
          }
          assert.ok(actual >= 4 * 44, name);
        }
      }
    }
  }
});

test('the weekend shortcut belongs to the overview and yields to sheets and the calendar dialog', () => {
  const page = layoutMethods('pages/Index', ['showWeekendShortcut']);
  Object.assign(page, { ready: true, smartGripEnabled: true, activeTab: 0, gripMode: 'left', windowHeight: 640 });
  assert.equal(page.showWeekendShortcut(), true);
  for (const flag of ['showDetails', 'showComparison', 'calendarBusy']) {
    page[flag] = true;
    assert.equal(page.showWeekendShortcut(), false);
    page[flag] = false;
  }
  page.activeTab = 1;
  assert.equal(page.showWeekendShortcut(), false);
  Object.assign(page, { activeTab: 0, smartGripEnabled: false });
  assert.equal(page.showWeekendShortcut(), false);
});

test('race hero timing leaves room for both the clock and the full Chinese status', () => {
  const cover = layoutMethods('components/RaceHero', ['stackedTiming']);
  for (const windowWidth of [320, 360, 390, 412, 430, 720]) {
    for (const fontScale of [1, 1.15, 1.3, 1.75, 2]) {
      const cardWidth = windowWidth - 40;
      Object.assign(cover, { widthVp: cardWidth, fontScale });
      const timingWidth = cover.stackedTiming() ? cardWidth - 16 : (cardWidth - 32) * 0.73 - 12;
      const desc = `${windowWidth}vp at ${fontScale}x`;
      assert.ok(timingWidth >= '计划开始时间已到'.length * 16 * fontScale, desc);
      assert.ok(timingWidth >= 108 * fontScale, desc); // MM/DD HH:mm at 19fp
    }
  }
  Object.assign(cover, { widthVp: 280, fontScale: 1 });
  assert.equal(cover.stackedTiming(), false);
  cover.fontScale = 1.3;
  assert.equal(cover.stackedTiming(), true);
});

test('a stacked race cover and footer use content-height Columns', () => {
  const src = fs.readFileSync('entry/src/main/ets/components/RaceHero.ets', 'utf8');
  // A vertical Flex consumed the viewport and pushed the timing offscreen on 320vp phones.
  assert.match(src, /if \(this\.stackedCover\(\)\) \{\s*Column\(\) \{ this\.coverPanels\(\)/);
  assert.match(src, /if \(this\.stackedTiming\(\)\) \{\s*Column\(\) \{ this\.timingFields\(\)/);
});

test('weekend card adapts to its own column width and user font scale', () => {
  const panel = layoutMethods('components/WeekendPanel', ['stackedFields']);
  for (const [widthVp, fontScale, stacked] of [
    [280, 1, false], [280, 1.15, true], [240, 1, true],
    [350, 1.15, false], [350, 1.3, true], [620, 2, true]
  ]) {
    Object.assign(panel, { widthVp, fontScale });
    assert.equal(panel.stackedFields(), stacked, `${widthVp}vp at ${fontScale}x`);
  }
  const weekend = fs.readFileSync('entry/src/main/ets/components/WeekendPanel.ets', 'utf8');
  assert.match(weekend, /alignItems: ItemAlign\.Baseline[\s\S]*?Text\(sessionTitle\(session\.label\)\)[\s\S]*?Text\(raceTime\(session\.startAtUtc/);
  assert.doesNotMatch(weekend, /\.height\(44\)/, 'reminder and share labels need room to grow');
});

test('season menus preserve cross-year labels', () => {
  const menu = layoutMethods('components/SeasonSelector', ['decade', 'decades', 'years']);
  menu.seasons = ['2021', '2019-2020', '2018-2019', '2017'];
  assert.deepEqual([...menu.decades()], [2020, 2010]);
  assert.deepEqual([...menu.years(2010)], ['2019-2020', '2018-2019', '2017']);
});

test('season calendar sorts reverse-date IndyCar results without changing the source or inventing rounds', () => {
  const view = layoutMethods('components/SeriesMeetingView', ['calendarEvents']);
  view.series = 'IndyCar';
  view.meeting = { events: [{ date: '2026-09-06' }, { date: '' }, { date: '2026-03-01' }] };
  assert.deepEqual([...view.calendarEvents()].map(row => row.date), ['2026-03-01', '2026-09-06', '']);
  assert.equal(view.meeting.events[0].date, '2026-09-06');
  view.series = 'FE';
  assert.equal(view.calendarEvents(), view.meeting.events);
});

test('an open regional weekend survives cache replacement and adopts only an unambiguous live match', () => {
  const view = layoutMethods('components/SeriesMeetingView', ['displayedEvent']);
  const saved = { id: 'fe:14:1', date: '2027-01-16', classification: [] };
  const current = { ...saved, classification: [{ position: 1 }] };
  view.selectedEvent = saved;
  view.meeting = { events: [] };
  assert.equal(view.displayedEvent(), saved);
  view.meeting.events = [current];
  assert.equal(view.displayedEvent(), current);
  view.selectedEvent = undefined;
  view.selectedFallback = { dates: saved.date };
  assert.equal(view.displayedEvent(), current);
  view.meeting.events.push({ ...current, id: 'second-race' });
  assert.equal(view.displayedEvent(), undefined);
});

test('calendar rows keep both local dates legible across month and season boundaries', () => {
  const card = layoutMethods('components/CalendarRoundCard', ['compactDate']);
  for (const [date, label] of [
    ['2026-03-06 – 2026-03-08', '03/06–08'], ['2026-12-31 – 2027-01-02', '12/31–01/02'],
    ['2026-03-06', '03/06'], ['03/06', '03/06'], ['', '']
  ]) {
    card.date = date;
    assert.equal(card.compactDate(), label);
  }
});

test('calendar accessibility retains the selected venue and the same start time shown on screen', () => {
  const card = layoutMethods('components/CalendarRoundCard', ['accessibleLabel']);
  Object.assign(card, {description:'卡塔尔大奖赛，查看分站',venueName:'卢赛尔国际赛道',startClock:() => '19:30'});
  assert.equal(card.accessibleLabel(),'卡塔尔大奖赛，查看分站，卢赛尔国际赛道，19:30');
  Object.assign(card,{description:'',preserveNames:true,title:'Silverstone',sprint:true,date:'05/13',status:'分站 ›',
    venueName:'',circuit:'Silverstone Circuit',winner:'Giuseppe Farina',startClock:() => ''});
  assert.equal(card.accessibleLabel(),'Silverstone，冲刺周末，05/13，分站 ›，Silverstone Circuit，胜者 · Giuseppe Farina');
});
