const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const raw = path.join(__dirname, '../entry/src/main/resources/rawfile');
const read = file => JSON.parse(fs.readFileSync(path.join(raw, file)));

test('replacing an open results request keeps the new weekend loading until its own response arrives', async () => {
  const vm = require('node:vm');
  const { stripTypeScriptTypes } = require('node:module');
  const source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/components/WeekendResults.ets'), 'utf8');
  const reset = source.slice(source.indexOf('  private reset()'), source.indexOf('  private async readF1()'));
  const open = source.slice(source.indexOf('  private async open()'), source.indexOf('  @Builder', source.indexOf('  private async open()')));
  const view = vm.runInNewContext(stripTypeScriptTypes('class Results {' + reset + open + '} new Results()'));
  const completions = [];
  Object.assign(view, { series: 'F1', revision: 0, inline: true,
    readF1: () => new Promise(resolve => completions.push(resolve)) });
  const first = view.open();
  view.reset();
  assert.equal(completions.length, 2);
  completions[0]();
  await first;
  assert.equal(view.loading, true);
  completions[1]();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(view.loading, false);
});

test('opening and refreshing F1 results decodes each accepted season body once and retains packaged sessions', async () => {
  const vm = require('node:vm');
  const { stripTypeScriptTypes } = require('node:module');
  const source = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/components/WeekendResults.ets'), 'utf8');
  const method = source.slice(source.indexOf('  private async readF1()'), source.indexOf('  private async load()'));
  const doc = { rounds: [{ number: 1, date: '2025-03-16', sessions: [
    { id: 'practice', title: '练习', rows: [{ name: 'A', position: 1 }] },
    { id: 'race', title: '正赛', rows: [{ name: 'B', position: 1 }] }
  ] }] };
  const local = JSON.stringify(doc);
  const updated = JSON.stringify({ rounds: [{ ...doc.rounds[0], sessions: [doc.rounds[0].sessions[1]] }] });
  const reads = [];
  const shared = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/data/F1SeasonResults.ets'), 'utf8')
    .replace(/^import .*;$/gm,'').replace('export async','async');
  const harness = vm.runInNewContext(stripTypeScriptTypes(shared + '\nclass View {' + method + '}\nnew View()'), {
    util: { TextDecoder: class { decodeToString(bytes) { return Buffer.from(bytes).toString('utf8'); } } },
    ChampionshipHistory: {
      read(value) { reads.push(value); return JSON.parse(value); },
      keepBundledPractice(season, bundled) { season.rounds[0].sessions.push(bundled.rounds[0].sessions[0]); }
    }, ResultUpdates: { async load(ctx, scope, body, network, show, valid) {
      assert.equal(body, local);
      assert.ok(valid(local));
      show(local);
      assert.ok(valid(updated));
      show(updated);
    } }
  });
  Object.assign(harness, { revision: 0, season: '2025', roundNumber: 1,
    getUIContext: () => ({ getHostContext: () => ({ resourceManager: {
      getRawFileContent: async () => Buffer.from(local)
    } }) }) });
  await harness.readF1();
  assert.deepEqual(reads, [local, updated]);
  assert.deepEqual(Array.from(harness.f1, table => table.key), ['race', 'practice']);
});

test('every standalone F1 sprint qualifying session through 2026 is available offline', () => {
  for (const year of [2023, 2024, 2025, 2026]) {
    const weekends = read('racing-history/f1-' + year + '.json').rounds
      .filter(r => r.sessions.some(s => s.id === 'sprint'));
    assert.equal(weekends.length, 6);
    for (const round of weekends) {
      const sq = round.sessions.find(s => s.id === 'sprint-qualifying');
      assert.ok(sq.rows.length >= 20);
      assert.ok(sq.rows.some(r => r.q1 && r.q2 && r.q3));
    }
  }
});

test('every completed contemporary junior weekend has separate practice and qualifying sheets', () => {
  const calendar = require('../tools/junior-calendar/calendar-source.json').seasons;
  for (const c of calendar.filter(s => [2025,2026].includes(s.season))) {
    const archive = read('practice-archive/' + c.series.toLowerCase() + '-' + c.season + '.json');
    for (const r of c.rounds.filter(r => r.endDate <= '2026-11-25' && r.status !== 'cancelled')) {
      const sheets = archive[r.id];
      assert.ok(sheets.some(s => /practice/i.test(s.label) && s.rows.length), r.id);
      const q = sheets.filter(s => s.sessionKey?.startsWith('qualifying'));
      assert.ok(q.length && q.every(s => s.rows.length >= 10), r.id);
      assert.equal(new Set(q.map(s => s.sessionKey)).size, q.length, r.id);
    }
  }
  const f3 = read('practice-archive/f3-2026.json')['f3-2026-monza'];
  assert.deepEqual(f3.filter(s => s.sessionKey?.startsWith('qualifying')).map(s => s.rows.length), [15,15]);
  assert.ok(f3.find(s => s.sessionKey === 'qualifying-a').rows.some(r => r.position === 'DSQ'));
  const f2 = read('practice-archive/f2-2026.json')['f2-2026-monte-carlo'];
  assert.deepEqual(f2.filter(s => s.sessionKey?.startsWith('qualifying')).map(s => s.rows.length), [11,11]);
});

test('settings preserves the original links used for amended sprint and split qualifying tables', () => {
  const groups = read('source-library/index.json');
  function sourceURLs(name) {
    return read('source-library/' + groups.find(g => g.name === name).file).map(e => e.url);
  }
  assert.ok(sourceURLs('F1 2025').includes('https://github.com/f1db/f1db/releases/tag/v2026.20.0'));
  for (const s of read('practice-archive/f3-2026.json')['f3-2026-monza']) {
    assert.ok(sourceURLs('F3 2026').includes(s.source));
  }
});
