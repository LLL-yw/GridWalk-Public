const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');

const raw = path.resolve(__dirname, '../entry/src/main/resources/rawfile');
const load = (file) => JSON.parse(fs.readFileSync(path.join(raw, file)));
const runtime = vm.createContext({ util: { TextDecoder: class {
  decodeToString(bytes) { return bytes.toString('utf8'); }
} } });
for (const file of ['domain/SeasonWindow', 'domain/SeriesMeeting', 'domain/JuniorVenueAliases',
  'domain/ProvisionalPoints', 'domain/JuniorRaceFocus', 'data/HistoricalJuniorCalendar']) {
  const code = fs.readFileSync(path.resolve(__dirname, '../entry/src/main/ets', file + '.ets'), 'utf8');
  vm.runInContext(stripTypeScriptTypes(code.replace(/^import .*;\r?$/gm, '')).replace(/\bexport\s+/g, ''), runtime);
}
const api = vm.runInContext('({historicalJuniorCalendar, parseSeriesMeeting, feSeasonNumber, seasonLabels})', runtime);

test('Madrid keeps its sprint when Barcelona shares its country, and a numbered result finds its same-day feature', async () => {
  const view = fs.readFileSync(path.resolve(__dirname, '../entry/src/main/ets/components/JuniorCalendarView.ets'), 'utf8');
  const methods = view.slice(view.indexOf('  private resultsFor('), view.indexOf('  private sessionRows('));
  const calendar = vm.runInContext(stripTypeScriptTypes('new (class {' + methods + '})()'), runtime);
  vm.runInContext('const RacingArchive = {notStarted: () => false}', runtime);
  calendar.meeting = load('offline/series-f3-2026.json');
  const current = JSON.parse(fs.readFileSync(path.resolve(__dirname, '../tools/junior-calendar/calendar-source.json'))).seasons
    .find(s => s.series === 'F3' && s.season === 2026);
  for (const venue of ['barcelona','madrid']) {
    const round = current.rounds.find(r => r.id === 'f3-2026-' + venue);
    const sprint = round.sessions.find(s => s.id === 'sprint-race');
    const found = calendar.sessionEvent(round, sprint);
    assert.equal(found.id, venue === 'barcelona' ? 'f3:2026:wiki:CAT:sprint-race' : 'f3:2026:madrid:sprint-race');
  }
  calendar.meeting = load('offline/series-f2-2021.json');
  const monaco = load('historical-weekends.json')['f2-2021'].rounds.find(r => r.id.endsWith(':MON'));
  assert.equal(calendar.sessionEvent(monaco, monaco.sessions.find(s => s.id === 'feature-race')).id,
    'f2:2021:grand-prix-de-monaco:race-3');
});
const assets = { resourceManager: { getRawFileContent: (file) => fs.promises.readFile(path.join(raw, file)) } };

test('every archived championship opens with real results and matching circuit geometry offline', () => {
  const tracks = load('event-tracks/index.json');
  for (const series of ['F2','F3','FE','WEC','IndyCar']) {
    for (const season of api.seasonLabels(series, Date.UTC(2026, 10)).filter(s => +s.slice(-4) <= 2025)) {
      const json = load('offline/series-' + series.toLowerCase() + '-' + season + '.json');
      const meeting = api.parseSeriesMeeting(JSON.stringify(json), series === 'FE' ? api.feSeasonNumber(season) : undefined);
      assert.equal(meeting?.season, +season.slice(-4), series + ' ' + season);
      assert.ok(meeting.events.some(e => e.classification.length), series + ' ' + season);
      for (const event of meeting.events.filter(e => e.classification.length)) {
        const alias = [series.toLowerCase(), season, event.date.slice(0,10), event.name.trim().toLowerCase()].join(':');
        const model = tracks.models[tracks.events[event.id] || tracks.events[tracks.aliases[alias]]];
        assert.match(model?.face || '', /^#[0-9a-f]{6}$/i, event.id);
      }
    }
  }
});

test('all junior archive weekends retain their own sessions, results, split qualifying and cancellations', async () => {
  for (const [key, calendar] of Object.entries(load('historical-weekends.json'))) {
    const season = await api.historicalJuniorCalendar(assets, calendar.series, calendar.season);
    const { events } = load('offline/series-' + key + '.json');
    for (const event of events.filter(e => e.classification.length)) {
      const matches = season.rounds.filter(r => (r.startDate <= event.date && event.date <= r.endDate) ||
        (r.startDate <= event.weekendStartDate && event.weekendStartDate <= r.endDate));
      assert.equal(matches.length, 1, event.id);
    }
    for (const round of season.rounds) {
      if (round.status === 'cancelled') { assert.equal(round.sessions.length, 0); continue; }
      const timed = round.sessions.filter(s => s.classification?.length);
      assert.ok(timed.some(s => s.id.startsWith('qualifying')), round.id);
      assert.equal(new Set(round.sessions.map(s => s.id)).size, round.sessions.length, round.id);
      assert.ok(round.sessions.every((s,i,a) => !i || Date.parse(a[i-1].startAtUtc) <= Date.parse(s.startAtUtc)));
      for (const s of timed) {
        assert.ok(s.classification.some(row => row.position === 1), round.id);
        assert.ok(s.sourceUrl.startsWith('https://'));
      }
    }
  }
  const season = await api.historicalJuniorCalendar(assets, 'F2', 2017);
  const bahrain = season.rounds[0];
  assert.equal(bahrain.startDate, '2017-04-14');
  assert.deepEqual(Array.from(bahrain.sessions, s => s.id), ['practice','qualifying','feature-race','sprint-race']);
  assert.equal(bahrain.sessions[0].startAtUtc, '2017-04-14T08:30:00Z');
  assert.equal(bahrain.sessions[0].sourceUrl, 'https://www.fia.com/news/sakhir-will-host-fia-formula-2-championship-debut');
  assert.equal(bahrain.sessions[1].classification[0].drivers[0], 'Charles Leclerc');
  assert.equal(bahrain.sessions[1].classification[0].time, '1:38.907');
  assert.equal(season.rounds.find(r => r.id.endsWith(':MON')).sessions.filter(s => s.id.startsWith('qualifying')).length, 2);
});
