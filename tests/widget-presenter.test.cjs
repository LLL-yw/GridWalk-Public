// Pure presentation behavior only: this runner does not render or compile ArkUI.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

function loadPresenter() {
  // Explicit media SDK double: this pure runner never evaluates ArkUI $r resources.
  const F1MediaCatalog = {
    driverKey(season, id) {
      return [2025, 2026].includes(season) && id === 'test-driver' ? `driver:${season}:${id}` : '';
    },
    teamKey(season, id, dark) {
      return [2025, 2026].includes(season) && id === 'test-team' ?
        `team:${season}:${id}:${dark ? 'dark' : 'light'}` : '';
    }
  };
  const context = vm.createContext({ console, F1MediaCatalog });
  for (const filename of ['domain/F1Models.ets', 'domain/DisplayPreferences.ets', 'domain/RaceSchedule.ets', 'domain/RaceFocus.ets',
    'common/DisplayTime.ets', 'common/F1Names.ets', 'forms/WidgetPresenter.ets']) {
    let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
    source = source.replace(/^import .*;\r?$/gm, '');
    source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename });
    source = source.replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
    vm.runInContext(source, context, { filename });
  }
  return vm.runInContext('WidgetPresenter', context);
}

const WidgetPresenter = loadPresenter();
const NOW = Date.parse('2026-10-12T08:00:00Z');
const driver = { id: 'test-driver', name: 'Fixture Driver', code: 'FIX', teamId: 'test-team',
  teamName: 'Fixture Team', color: '#4477AA', position: 2, points: 100, wins: 1 };

function race(id, startAtUtc) {
  return { id, name: `Fixture ${id}`, country: 'Fixture', circuit: 'Fixture Circuit', round: 1,
    season: 2026, startAtUtc, sessions: [] };
}

function snapshot(overrides = {}) {
  return { season: 2026, version: 1, source: 'unit fixture', fetchedAt: '2026-10-12T07:00:00Z',
    isDemo: false, races: [], drivers: [driver], teams: [], ...overrides };
}

function config(overrides = {}) {
  return { formId: '9223372036854775807', kind: 'race', entityId: '', season: 2026,
    theme: 'light', ...overrides };
}

test('fractional driver gaps retain quarter points and remove binary subtraction tails without altering source points',()=>{
 for(const [top,points,expected] of [[10.25,10,'0.25'],[10.3,10.1,'0.2']]){
  const selected={...driver,points};const leader={...driver,id:'leader',position:1,points:top};
  const view=WidgetPresenter.present(snapshot({drivers:[leader,selected]}),config({kind:'driver',entityId:driver.id}),false,NOW);
  assert.equal(view.detailLine2,`距榜首 ${expected} 分`);assert.equal(view.metric,points.toString());assert.equal(selected.points,points);
 }
});

test('dynamic next race selects the earliest future plan, changes over time, and preserves its dynamic config', () => {
  const data = snapshot({ races: [race('later', '2026-10-20T08:00:00Z'),
    race('past', '2026-10-10T08:00:00Z'), { ...race('pending-past', ''), date: '2026-10-10' }, race('next', '2026-10-13T08:00:00Z')] });
  const choice = config();
  const first = WidgetPresenter.present(data, choice, false, NOW);
  assert.equal(first.entityId, 'next');
  assert.equal(first.metric, '1');
  assert.equal(first.metricUnit, '天后');
  assert.equal(first.formId, choice.formId);
  assert.equal(choice.entityId, '');
  const later = WidgetPresenter.present(data, choice, false, Date.parse('2026-10-14T08:00:00Z'));
  assert.equal(later.entityId, 'later');
  const ended = WidgetPresenter.present(data, choice, false, Date.parse('2026-10-21T08:00:00Z'));
  assert.equal(ended.title, '暂无后续赛程');
  assert.equal(ended.metric, '—');
});

test('date-only and undated races retain an unknown start time without claiming the season ended', () => {
  const pending = { ...race('pending', ''), date: '2026-10-13' };
  const view = WidgetPresenter.present(snapshot({ races: [pending] }), config(), false, NOW);
  assert.equal(view.entityId, 'pending');
  assert.equal(view.metricUnit, '时间待定');
  assert.equal(view.metric, '—');
  assert.doesNotMatch(view.title, /已结束/);
  const legacy = WidgetPresenter.present(snapshot({ races: [race('undated', '')] }), config(), false, NOW);
  assert.equal(legacy.metricUnit, '时间待定');
});

test('fixed race reaching its planned time does not claim actual race status', () => {
  const data = snapshot({ races: [race('fixed', '2026-10-12T08:00:00Z'),
    race('future', '2026-10-20T08:00:00Z')] });
  const choice = config({ entityId: 'fixed' });
  for (const now of [NOW, NOW + 3600000, NOW + 86400000]) {
    const view = WidgetPresenter.present(data, choice, false, now);
    assert.equal(view.entityId, 'fixed');
    assert.equal(view.metric, '到时');
    assert.equal(view.metricUnit, '计划时间');
    assert.doesNotMatch(view.metric + view.metricUnit, /已开赛|进行中|已结束/);
    assert.match(view.secondary, /^正赛 10\/12 /);
  }
});

test('race map identity follows the selected weekend and never infers a circuit from display names', () => {
  const next = { ...race('next', '2026-10-13T08:00:00Z'), circuitId: 'americas' };
  const later = { ...race('later', '2026-10-20T08:00:00Z'), circuitId: 'interlagos' };
  const data = snapshot({ races: [later, next] });
  const view = WidgetPresenter.present(data, config(), false, NOW);
  assert.equal(view.entityId, next.id);
  assert.equal(view.circuitId, 'americas');
  assert.equal(JSON.parse(JSON.stringify(view)).circuitId, 'americas');
  const fixed = WidgetPresenter.present(data, config({ entityId: later.id }), false, NOW);
  assert.equal(fixed.circuitId, 'interlagos');
  const changed = WidgetPresenter.present(data, config(), false, Date.parse('2026-10-14T08:00:00Z'));
  assert.equal(changed.circuitId, 'interlagos');
  const noCircuit = { ...race('unmapped', next.startAtUtc), name: 'United States Grand Prix',
    circuit: 'Circuit of the Americas' };
  const unknown = WidgetPresenter.present(snapshot({ races: [noCircuit] }), config(), false, NOW);
  assert.equal(unknown.entityId, 'unmapped');
  assert.equal(unknown.circuitId, '');
});

test('map payload clears for missing races, other seasons, ended calendars and non-race cards', () => {
  const data = snapshot({ races: [{ ...race('next', '2026-10-13T08:00:00Z'), circuitId: 'americas' }] });
  for (const choice of [config({ entityId: 'missing' }), config({ season: 2025 }),
    config({ kind: 'driver', entityId: driver.id }), config({ kind: 'team', entityId: 'test-team' })]) {
    const view = WidgetPresenter.present(data, choice, false, NOW);
    assert.equal(view.circuitId, '');
  }
  const empty = WidgetPresenter.present(snapshot(), config(), false, NOW);
  assert.equal(empty.circuitId, '');
  const ended = WidgetPresenter.present(data, config(), false, Date.parse('2026-10-21T08:00:00Z'));
  assert.equal(ended.circuitId, '');
  assert.equal(WidgetPresenter.present(data, config(), false, NOW).circuitId, 'americas');
});

test('missing driver stays empty instead of substituting a different driver', () => {
  const choice = config({ kind: 'driver', entityId: 'missing-driver' });
  const view = WidgetPresenter.present(snapshot(), choice, false, NOW);
  assert.equal(view.entityId, 'missing-driver');
  assert.equal(view.title, '车手数据未缓存');
  assert.equal(view.metric, '—');
  assert.notEqual(view.title, driver.name);
  assert.equal(view.artworkKey, '');
});

test('season mismatch never presents the cached season points', () => {
  const choice = config({ kind: 'driver', entityId: driver.id, season: 2025 });
  const view = WidgetPresenter.present(snapshot(), choice, false, NOW);
  assert.equal(view.title, '赛季数据未缓存');
  assert.equal(view.subtitle, '2025 赛季');
  assert.equal(view.metric, '—');
  assert.equal(view.artworkKey, '');
});

test('driver artwork is a serializable season-specific key and unknown seasons keep text without a photo', () => {
  for (const season of [2025, 2026]) {
    const view = WidgetPresenter.present(snapshot({ season }),
      config({ kind: 'driver', entityId: driver.id, season }), false, NOW);
    assert.equal(view.artworkKey, `driver:${season}:test-driver`);
    assert.equal(JSON.parse(JSON.stringify(view)).artworkKey, view.artworkKey);
    assert.equal(view.metric, '100');
  }
  const historic = WidgetPresenter.present(snapshot({ season: 1980 }),
    config({ kind: 'driver', entityId: driver.id, season: 1980 }), false, NOW);
  assert.equal(historic.artworkKey, '');
  assert.equal(historic.metric, '100');
});

test('team logo uses the same resolved theme as its card and does not substitute a missing entity', () => {
  const team = { id: 'test-team', name: 'Fixture Team', position: 1, points: 180, wins: 2, color: '#4477AA' };
  for (const season of [2025, 2026]) {
    const data = snapshot({ season, teams: [team] });
    for (const [theme, systemDark, expectedTheme] of [
      ['light', true, 'light'], ['dark', false, 'dark'], ['system', true, 'dark'], ['system', false, 'light']
    ]) {
      const view = WidgetPresenter.present(data,
        config({ kind: 'team', entityId: team.id, season, theme }), systemDark, NOW);
      assert.equal(view.position, team.position);
      assert.equal(view.wins, team.wins);
      assert.equal(view.artworkKey, `team:${season}:test-team:${expectedTheme}`);
      assert.equal(view.metric, '180');
    }
    const missing = WidgetPresenter.present(data,
      config({ kind: 'team', entityId: 'missing-team', season }), true, NOW);
    assert.equal(missing.artworkKey, '');
    assert.equal(missing.metric, '—');
    const mismatch = WidgetPresenter.present(data,
      config({ kind: 'team', entityId: team.id, season: season + 1 }), true, NOW);
    assert.equal(mismatch.artworkKey, '');
  }
  const raceView = WidgetPresenter.present(snapshot({ races: [race('next', '2026-10-13T08:00:00Z')] }),
    config(), false, NOW);
  assert.equal(raceView.artworkKey, '');
});

test('explicit card themes override system mode, while system cards follow it', () => {
  const data = snapshot();
  const light = WidgetPresenter.present(data, config({ theme: 'light' }), true, NOW);
  const dark = WidgetPresenter.present(data, config({ theme: 'dark' }), false, NOW);
  const systemLight = WidgetPresenter.present(data, config({ theme: 'system' }), false, NOW);
  const systemDark = WidgetPresenter.present(data, config({ theme: 'system' }), true, NOW);
  assert.notEqual(light.backgroundColor, dark.backgroundColor);
  assert.notEqual(light.textColor, dark.textColor);
  assert.equal(systemLight.backgroundColor, light.backgroundColor);
  assert.equal(systemLight.textColor, light.textColor);
  assert.equal(systemDark.backgroundColor, dark.backgroundColor);
  assert.equal(systemDark.textColor, dark.textColor);
  assert.equal(light.dark, false);
  assert.equal(dark.dark, true);
  assert.equal(systemLight.dark, false);
  assert.equal(systemDark.dark, true);
  assert.equal(JSON.parse(JSON.stringify(systemDark)).dark, true);
});

test('real points cards show the reported standings round and reserve provenance for Settings', () => {
  const data = snapshot({ source: 'Jolpica F1 · verified season summary', standingsRound: 5 });
  const pointsCard = WidgetPresenter.present(data, config({ kind: 'driver', entityId: driver.id }), false, NOW);
  assert.equal(pointsCard.isDemo, false);
  assert.equal(pointsCard.badge, '缓存');
  assert.match(pointsCard.footer, /^R05 · 更新 /);
  assert.doesNotMatch(pointsCard.footer, /Jolpica|verified|演示/);
  assert.equal(pointsCard.metric, '100');
  const raceCard = WidgetPresenter.present(data, config(), false, NOW);
  assert.match(raceCard.footer, /^更新 /);
  assert.doesNotMatch(raceCard.footer, /R05/);
});

test('footer does not infer a standings round or describe a different season with current metadata', () => {
  const pointsChoice = config({ kind: 'driver', entityId: driver.id });
  const noRound = WidgetPresenter.present(snapshot({ source: 'Jolpica F1',
    races: [race('past', '2026-10-10T08:00:00Z')] }), pointsChoice, false, NOW);
  assert.match(noRound.footer, /^更新 /);
  assert.doesNotMatch(noRound.footer, /R\d/);
  const demo = WidgetPresenter.present(snapshot({ source: 'Jolpica F1', isDemo: true }), pointsChoice, false, NOW);
  assert.match(demo.footer, /^演示 · 更新 /);
  assert.equal(demo.badge, '演示');
  assert.doesNotMatch(demo.footer, /Jolpica/);
  const differentSeason = WidgetPresenter.present(snapshot({ source: 'Jolpica F1', standingsRound: 5 }),
    config({ ...pointsChoice, season: 2025 }), false, NOW);
  assert.equal(differentSeason.footer, '等待此赛季数据');
  assert.equal(differentSeason.metric, '—');
});

test('legacy four-argument cards default to Chinese names while original names remain selectable', () => {
  const norris = { ...driver, id: 'norris', name: 'Lando Norris', teamId: 'mclaren', teamName: 'McLaren' };
  const data = snapshot({ drivers: [norris], teams: [{ id: 'mclaren', name: 'McLaren', position: 1,
    points: 180, wins: 2, color: '#FF8700' }] });
  const driverConfig = config({ kind: 'driver', entityId: 'norris' });
  const chinese = WidgetPresenter.present(data, driverConfig, false, NOW);
  assert.equal(chinese.title, '诺里斯');
  assert.equal(chinese.subtitle, 'McLaren');
  const original = WidgetPresenter.present(data, driverConfig, false, NOW,
    { nameStyle: 'original', timeZone: 'UTC' });
  assert.equal(original.title, 'Lando Norris');
  assert.equal(original.subtitle, 'McLaren');
  assert.equal(original.entityId, 'norris');
  const team = WidgetPresenter.present(data, config({ kind: 'team', entityId: 'mclaren' }), false, NOW);
  assert.equal(team.title, 'McLaren');
  assert.equal(team.metric, '180');
});

test('race sessions and provenance share the selected zone without changing UTC data or routing', () => {
  const weekend = { ...race('austin', '2026-10-15T00:30:00Z'), circuitId: 'americas',
    name: 'United States Grand Prix', country: 'United States', circuit: 'Circuit of the Americas',
    sessions: [{ id: 'quali', type: 'qualifying', label: '排位赛', startAtUtc: '2026-10-14T22:00:00Z' }] };
  const data = snapshot({ races: [weekend], fetchedAt: '2026-10-14T16:12:00Z' });
  const before = JSON.stringify(data);
  const chinese = WidgetPresenter.present(data, config(), false, NOW,
    { nameStyle: 'zh', timeZone: 'Asia/Shanghai' });
  assert.equal(chinese.title, '奥斯汀站');
  assert.equal(chinese.subtitle, '第 1 站 · 美国 · 北京');
  assert.equal(chinese.secondary, '正赛 10/15 08:30');
  assert.equal(chinese.detailLine1, '美洲赛道');
  assert.equal(chinese.detailLine2, '排位 10/15 06:00');
  assert.match(chinese.footer, /更新 10\/15 00:12$/);
  const original = WidgetPresenter.present(data, config(), false, NOW,
    { nameStyle: 'original', timeZone: 'America/New_York' });
  assert.equal(original.title, weekend.name);
  assert.match(original.subtitle, /United States · 纽约$/);
  assert.equal(original.secondary, '正赛 10/14 20:30');
  assert.equal(original.detailLine1, weekend.circuit);
  assert.equal(original.detailLine2, '排位 10/14 18:00');
  assert.match(original.footer, /更新 10\/14 12:12$/);
  assert.equal(original.entityId, weekend.id);
  assert.equal(JSON.stringify(data), before);
});

test('timezone labels survive absent qualifying times and a selected preference never crosses seasons', () => {
  const data = snapshot({ races: [race('next', '2026-10-15T00:30:00Z')] });
  const view = WidgetPresenter.present(data, config(), false, NOW,
    { nameStyle: 'zh', timeZone: 'Asia/Tokyo' });
  assert.equal(view.detailLine2, '日本时间');
  assert.match(view.subtitle, /东京$/);
  assert.equal(view.secondary, '正赛 10/15 09:30');
  const mismatch = WidgetPresenter.present(data, config({ season: 2025 }), false, NOW,
    { nameStyle: 'original', timeZone: 'UTC' });
  assert.equal(mismatch.title, '赛季数据未缓存');
  assert.equal(mismatch.metric, '—');
  assert.equal(mismatch.footer, '等待此赛季数据');
});

test('complete practice weekend is chronological without source mutation or duplicate race rows', () => {
  const weekend = race('standard', '2026-10-18T19:00:00Z');
  weekend.sessions = [
    { id: 'race', label: '正赛', type: 'race', startAtUtc: weekend.startAtUtc },
    { id: 'fp3', label: '练习赛 3', type: 'practice', startAtUtc: '2026-10-17T17:00:00Z' },
    { id: 'fp1', label: '练习赛 1', type: 'practice', startAtUtc: '2026-10-16T17:00:00Z' },
    { id: 'quali', label: '排位赛', type: 'qualifying', startAtUtc: '2026-10-17T21:00:00Z' },
    { id: 'fp2', label: '练习赛 2', type: 'practice', startAtUtc: '2026-10-16T21:00:00Z' }
  ];
  const data = snapshot({ races: [weekend] });
  const before = JSON.stringify(data);
  for (const kind of ['race', 'sessions']) {
    const view = WidgetPresenter.present(data, config({ kind }), false, NOW, { nameStyle: 'zh', timeZone: 'UTC' });
    const serialized = JSON.parse(JSON.stringify(view));
    assert.deepEqual(serialized.sessionLabels, ['练习赛 1', '练习赛 2', '练习赛 3', '排位赛', '正赛']);
    assert.deepEqual(serialized.sessionTimes, ['10/16 17:00', '10/16 21:00', '10/17 17:00', '10/17 21:00', '10/18 19:00']);
    view.sessionLabels[0] = 'changed';
  }
  assert.equal(JSON.stringify(data), before);
});

test('sprint timetable includes sprint qualifying and sprint without inventing extra practice', () => {
  const weekend = { ...race('sprint', '2026-10-18T19:00:00Z'), sessions: [
    { id: 'fp1', label: '练习赛 1', type: 'practice', startAtUtc: '2026-10-16T16:00:00Z' },
    { id: 'sq', label: '冲刺排位', type: 'sprintQualifying', startAtUtc: '2026-10-16T20:00:00Z' },
    { id: 'sprint', label: '冲刺赛', type: 'sprint', startAtUtc: '2026-10-17T16:00:00Z' },
    { id: 'quali', label: '排位赛', type: 'qualifying', startAtUtc: '2026-10-17T20:00:00Z' }
  ] };
  for (const kind of ['race', 'sessions']) {
    const view = WidgetPresenter.present(snapshot({ races: [weekend] }), config({ kind }), false, NOW);
    assert.deepEqual(Array.from(view.sessionLabels), ['练习赛 1', '冲刺排位', '冲刺赛', '排位赛', '正赛']);
    assert.equal(view.sessionTimes.length, 5);
  }
});

test('unpublished times remain pending and legacy calendars add only the known race timestamp', () => {
  const weekend = { ...race('pending', ''), date: '2026-10-18', sessions: [
    { id: 'fp1', label: '练习赛 1', type: 'practice', startAtUtc: '' },
    { id: 'sq', label: '冲刺排位', type: 'sprintQualifying', startAtUtc: '2026-10-16T21:00:00Z' }
  ] };
  const view = WidgetPresenter.present(snapshot({ races: [weekend] }), config({ kind: 'sessions' }), false, NOW,
    { nameStyle: 'zh', timeZone: 'Asia/Shanghai' });
  assert.deepEqual(Array.from(view.sessionLabels), ['冲刺排位', '练习赛 1', '正赛']);
  assert.deepEqual(Array.from(view.sessionTimes), ['10/17 05:00', '待定', '待定']);
  const legacy = WidgetPresenter.present(snapshot({ races: [race('legacy', '2026-10-18T19:00:00Z')] }),
    config({ kind: 'sessions' }), false, NOW);
  assert.deepEqual(Array.from(legacy.sessionLabels), ['正赛']);
});

test('compact timetable always follows the next weekend and clears at season end or mismatch', () => {
  const data = snapshot({ standingsRound: 17, races: [race('next', '2026-10-13T08:00:00Z'),
    race('later', '2026-10-20T08:00:00Z')] });
  const choice = config({ kind: 'sessions', entityId: 'later' });
  const view = WidgetPresenter.present(data, choice, false, NOW);
  assert.equal(view.entityId, 'next');
  assert.equal(choice.entityId, 'later');
  assert.equal(view.metric, '');
  assert.equal(view.circuitId, '');
  assert.equal(view.artworkKey, '');
  assert.doesNotMatch(view.footer, /R17/);
  assert.equal(WidgetPresenter.present(data, choice, false, Date.parse('2026-10-14T00:00:00Z')).entityId, 'later');
  const ended = WidgetPresenter.present(data, config({ kind: 'sessions' }), false, Date.parse('2026-10-21T00:00:00Z'));
  assert.equal(ended.title, '暂无后续赛程');
  for (const result of [ended, WidgetPresenter.present(data, config({ kind: 'sessions', season: 2025 }), false, NOW),
    WidgetPresenter.present(data, config({ kind: 'driver', entityId: driver.id }), false, NOW)]) {
    assert.equal(result.sessionLabels.length, 0);
    assert.equal(result.sessionTimes.length, 0);
  }
});

test('compact timetable converts every session using the chosen zone across midnight', () => {
  const weekend = { ...race('next', '2026-10-18T00:30:00Z'), sessions: [
    { id: 'fp1', type: 'practice', label: '练习赛 1', startAtUtc: '2026-10-16T01:00:00Z' }
  ] };
  const view = WidgetPresenter.present(snapshot({ races: [weekend] }), config({ kind: 'sessions' }), false, NOW,
    { nameStyle: 'zh', timeZone: 'America/New_York' });
  assert.match(view.subtitle, /纽约时间$/);
  assert.deepEqual(Array.from(view.sessionTimes), ['10/15 21:00', '10/17 20:30']);
});

test('system card color reads ApplicationContext independently of UIAbility override and survives read failure', () => {
  const resourceManager = { ColorMode: { DARK: 0, LIGHT: 1 } };
  const sandbox = vm.createContext({ resourceManager, console: { warn() {} } });
  const filename = 'forms/WidgetAppearance.ets';
  let source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets', filename), 'utf8');
  source = source.replace(/^import .*;\r?$/gm, '');
  source = stripTypeScriptTypes(source, { mode: 'strip', sourceUrl: filename });
  source = source.replace(/\bexport\s+(?=(?:class|function|const|let)\b)/g, '');
  vm.runInContext(source, sandbox, { filename });
  const WidgetAppearance = vm.runInContext('WidgetAppearance', sandbox);

  let appMode = resourceManager.ColorMode.LIGHT;
  let failRead = false;
  let applicationReads = 0;
  const uiAbility = {
    // Accessing either UIAbility color source would violate independent card appearance.
    get config() { throw new Error('Must not read UIAbility override'); },
    get resourceManager() { throw new Error('Must not read UIAbility resources'); },
    getApplicationContext() {
      return { resourceManager: { getConfigurationSync() {
        applicationReads += 1;
        if (failRead) throw new Error('Resource configuration unavailable');
        return { colorMode: appMode };
      } } };
    }
  };
  assert.equal(WidgetAppearance.isSystemDark(uiAbility), false);
  appMode = resourceManager.ColorMode.DARK;
  assert.equal(WidgetAppearance.isSystemDark(uiAbility), true);
  failRead = true;
  assert.doesNotThrow(() => {
    assert.equal(WidgetAppearance.isSystemDark(uiAbility), false);
  });
  assert.equal(applicationReads, 3);
});

test('native UIAbility and FormExtension font configurations share a bounded scale with safe fallback',()=>{
  const sandbox=vm.createContext({});
  for(const filename of ['forms/WidgetLayout.ets','forms/WidgetAppearance.ets']){
    const source=fs.readFileSync(path.join(__dirname,'../entry/src/main/ets',filename),'utf8').replace(/^import .*;\r?$/gm,'');
    vm.runInContext(stripTypeScriptTypes(source,{mode:'strip'}).replace(/\bexport\s+/g,''),sandbox);
  }
  const Appearance=vm.runInContext('WidgetAppearance',sandbox);
  assert.equal(Appearance.systemTextScale({config:{fontSizeScale:2}}),2);
  assert.equal(Appearance.systemTextScale({config:{fontSizeScale:1.45}}),1.45);
  assert.equal(Appearance.systemTextScale({config:{fontSizeScale:3}}),2);
  assert.equal(Appearance.systemTextScale({config:{}}),1);
  assert.equal(Appearance.systemTextScale({get config(){throw Error('unavailable');}}),1);
});

test('team poster uses the selected season and current racers for the two numbers', () => {
  const data = JSON.parse(fs.readFileSync(path.join(__dirname, '../entry/src/main/resources/rawfile/offline/home-2026.json')));
  for (const team of data.teams) {
    const view = WidgetPresenter.present(data, config({ kind:'team', entityId:team.id }));
    const numbers = data.drivers.filter(d => d.teamId === team.id && !d.provisional).slice(0,2).map(d => d.number);
    assert.equal(numbers.length,2);
    assert.deepEqual(Array.from(view.driverNumbers),numbers);
  }
  const racer = data.drivers.find(d => d.teamId === 'ferrari');
  data.drivers = [{...racer, number:'90', provisional:true}, {...racer, number:'', teamId:'old', spells:[{teamId:'ferrari'}]}, {...racer,number:'16'}];
  const card = WidgetPresenter.present(data, config({kind:'team',entityId:'ferrari'}));
  assert.deepEqual(Array.from(card.driverNumbers), ['16']);
  delete data.drivers[2].number;
  assert.deepEqual(Array.from(WidgetPresenter.present(data,config({kind:'team',entityId:'ferrari'})).driverNumbers),[]);
});
