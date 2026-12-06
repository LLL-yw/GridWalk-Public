const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const root = 'entry/src/main';
const context = vm.createContext({ $r: key => key, $rawfile: path => path });
for (const file of ['SeasonWindow', 'SeriesMeeting', 'F1MediaCatalog', 'TeamMarkIndex', 'TeamArtwork', 'TeamMarkResource']) {
  const dir = ['SeasonWindow', 'SeriesMeeting'].includes(file) ? 'domain' : 'data';
  const code = fs.readFileSync(`${root}/ets/${dir}/${file}.ets`, 'utf8').replace(/^import .*;\r?$/gm, '').replace(/\bexport\s+/g, '');
  vm.runInContext(stripTypeScriptTypes(code, { mode: 'strip' }), context);
}
const { seasonLabels, teamArtwork, teamArtworkSource, SeasonWindow, F1MediaCatalog } =
  vm.runInContext('({ seasonLabels, teamArtwork, teamArtworkSource, SeasonWindow, F1MediaCatalog })', context);
const rosters = require('../entry/src/main/resources/rawfile/season-teams.json');
const coverage = require('../tools/media/team-mark-coverage.json');

test('every team contour is selected only on its low-contrast theme and is packaged', () => {
  const { teamMarkResource, MARK_PRESENTATION } = vm.runInContext('({ teamMarkResource, MARK_PRESENTATION })', context);
  const contours = new Set();
  for (const [key, style] of Object.entries(MARK_PRESENTATION)) {
    for (const dark of [false, true]) {
      const path = teamMarkResource(key, dark);
      const needsContour = dark ? ['dark-detail', 'single-ink'].includes(style) : style === 'light-detail';
      assert.equal(path.startsWith('team-contours/'), needsContour, key);
      assert.ok(fs.existsSync(root + '/resources/rawfile/' + path), path);
      if (needsContour) contours.add(path.split('/').pop());
    }
  }
  assert.deepEqual([...contours].sort(), fs.readdirSync(root + '/resources/rawfile/team-contours').sort());
  assert.equal(teamMarkResource('unknown-team', false), undefined);
});

test('recent WEC manufacturer badges resolve to the official evidence for that season', () => {
  const archive = require('../entry/src/main/resources/rawfile/regional-season-standings.json');
  for (const year of [2024, 2025, 2026]) {
    const table = archive[`wec:${year}`].find(t => t.table === 'manufacturers' && t.className === 'HYPERCAR');
    for (const row of table.rows) {
      assert.ok(teamArtwork('wecmaker', year, row.name), `${year} ${row.name}`);
      const source = teamArtworkSource('wecmaker', year, row.name);
      if (year === 2024) assert.match(source, /^https:\/\/press\.fiawec\.com\/.*#page=33$/);
      else assert.equal(source, `https://www.fiawec.com/en/season/${year}`);
    }
  }
});

test('shared badges link to the season evidence when the source changes', () => {
  assert.equal(teamArtwork('F1', 1983, 'Williams'), teamArtwork('F1', 1984, 'Williams'));
  assert.match(teamArtworkSource('F1', 1984, 'Williams'), /#page=46$/);
  assert.notEqual(teamArtworkSource('F1', 1983, 'Williams'), teamArtworkSource('F1', 1984, 'Williams'));
  assert.equal(teamArtwork('F2', 2019, 'Sauber Junior Team by Charouz'), teamArtwork('F3', 2019, 'Sauber Junior Team by Charouz'));
  assert.match(teamArtworkSource('F3', 2019, 'Sauber Junior Team by Charouz'), /fiaformula3\.com/);
  assert.equal(teamArtworkSource('F1', 2026, 'Unknown'), '');
});

test('every recorded season of the six series opens an offline roster with era-specific team marks', () => {
  const now = Date.UTC(2026, 10, 24);
  for (const series of ['F1', 'F2', 'F3', 'FE', 'WEC', 'IndyCar']) {
    const seasons = series === 'F1' ? SeasonWindow.years('F1', now).map(String) : seasonLabels(series, now);
    for (const season of seasons.filter(label => Number(label.slice(-4)) <= 2026)) {
      const key = series.toLowerCase() + '/' + season;
      const names = rosters[key];
      assert.ok(names?.length, key);
      const missing = names.filter(name => {
        const mark = teamArtwork(series, Number(season.slice(-4)), name);
        if (!mark) return true;
        if (mark.startsWith('team-marks/')) assert.ok(fs.existsSync(`${root}/resources/rawfile/${mark}`), mark);
        else assert.ok(F1MediaCatalog.resource(mark), mark);
        return false;
      });
      if (series !== 'IndyCar' && series !== 'WEC' && Number(season.slice(-4)) >= 1980) {
        assert.deepEqual(missing, [], key);
      }
      assert.equal(coverage[key].matched, names.length - missing.length, key);
      assert.deepEqual(missing.sort(), coverage[key].missing.slice().sort(), key);
    }
  }
});

test('WEC online and offline standings keep driver points and share a single dated badge per scoring manufacturer', () => {
  const archive = require('../entry/src/main/resources/rawfile/regional-season-standings.json');
  const { parseStandingsArchive, parseSeriesMeeting, wecManufacturerTable } =
    vm.runInContext('({ parseStandingsArchive, parseSeriesMeeting, wecManufacturerTable })', context);
  for (const [key, original] of Object.entries(archive).filter(([key]) => key.startsWith('wec:'))) {
    const season = key.slice(4);
    const year = Number(season.slice(-4));
    const local = parseStandingsArchive(JSON.stringify({ [key]: original }), 'WEC', season);
    const online = parseSeriesMeeting(JSON.stringify({ series: 'wec', season: year, gap: '', events: [], standings: original }));
    assert.deepEqual(local, online.standings);
    assert.equal(local.filter(t => t.table === 'drivers').length, original.filter(t => t.table === 'drivers').length);
    const marks = new Map();
    for (const table of local.filter(t => t.table !== 'drivers')) {
      assert.ok(wecManufacturerTable(table.table, table.className, year));
      for (const row of table.rows) {
        const mark = teamArtwork('wecmaker', year, row.name);
        assert.ok(mark && fs.existsSync(`${root}/resources/rawfile/${mark}`), `${key} ${row.name}`);
        const name = row.name.toLowerCase();
        if (marks.has(name)) assert.equal(marks.get(name), mark);
        marks.set(name, mark);
      }
    }
    assert.ok(marks.size > 0, key);
    assert.equal(new Set(marks.values()).size, marks.size, key);
    if (year >= 2024) assert.ok(local.every(t => t.className !== 'LMGT3' || t.table === 'drivers'));
  }
  assert.equal(wecManufacturerTable('manufacturers', 'LMP2', 2022), false);
  assert.equal(wecManufacturerTable('teams', 'HYPERCAR', 2024), false);
  assert.equal(wecManufacturerTable('teams', 'HYPERCAR', 2021), true);
});

test('each recorded IndyCar calendar year has sourced engine badges, including the Long Beach exception', () => {
  const engines = require('../entry/src/main/resources/rawfile/indycar-engines.json');
  const years = Object.keys(rosters).filter(k => k.startsWith('indycar/')).map(k => k.split('/')[1]).sort();
  assert.deepEqual(Object.keys(engines).sort(), years);
  for (const [year, season] of Object.entries(engines)) {
    assert.match(season.source, /^https:\/\//);
    assert.ok(season.names.length);
    for (const name of season.names) {
      const mark = teamArtwork('indyengine', Number(year), name);
      assert.match(mark, /^team-marks\/engine_/);
      assert.ok(fs.existsSync(`${root}/resources/rawfile/${mark}`));
    }
  }
  assert.deepEqual(engines['1997'].names, ['Infiniti', 'Oldsmobile']);
  assert.deepEqual(engines['2008'].names, ['Cosworth', 'Honda']);
  assert.deepEqual(engines['2012'].names, ['Chevrolet', 'Honda', 'Lotus']);
  assert.deepEqual(engines['2026'].names, ['Chevrolet', 'Honda']);
  assert.equal(teamArtwork('indyengine', 2013, 'Lotus'), '');
});

test('WEC marks Le Mans-only entrants within the season roster and consolidates confirmed aliases', () => {
  const guests = require('../entry/src/main/resources/rawfile/wec-le-mans-entrants.json');
  for (const key of Object.keys(rosters).filter(k => k.startsWith('wec/'))) {
    const names = guests[key.slice(4)];
    assert.equal(new Set(names).size, names.length);
    assert.ok(names.every(name => rosters[key].includes(name)), key);
  }
  assert.equal(guests['2026'].length, 20);
  assert.ok(guests['2026'].includes('Cadillac WTR'));
  assert.ok(!guests['2026'].includes('Cadillac Hertz Team Jota'));
  assert.ok(rosters['wec/2012'].includes('Status Grand Prix'));
  assert.ok(!rosters['wec/2012'].includes('Status GP'));
  assert.ok(!rosters['wec/2017'].includes('86 GULF RACING'));
});

test('the 2002 F1 opener uses all 11 team marks and keeps adjacent seasons and series distinct', () => {
  const round = require('../entry/src/main/resources/rawfile/racing-history/f1-2002.json').rounds[0];
  const teams = new Set(round.sessions.find(s => s.id === 'race').rows.map(row => row.team));
  assert.equal(teams.size, 11);
  assert.equal(new Set([...teams].map(name => teamArtwork('F1', 2002, name)).filter(Boolean)).size, 11);
  assert.notEqual(teamArtwork('F1', 2002, 'Jordan'), teamArtwork('F1', 2003, 'Jordan'));
  assert.notEqual(teamArtwork('F1', 2002, 'Williams'), teamArtwork('F1', 2026, 'Williams'));
  assert.equal(teamArtwork('FE', 2002, 'Jaguar'), '');
  assert.equal(teamArtwork('F1', 1950, 'Unknown historical entrant'), '');
});
