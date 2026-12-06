const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const raw = path.join(__dirname, '../entry/src/main/resources/rawfile');
const dir = path.join(raw, 'practice-archive');
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const seasons = read(path.join(raw, 'historical-weekends.json'));
for (const season of read(path.join(__dirname, '../tools/junior-calendar/calendar-source.json')).seasons) {
  if (season.season === 2025) seasons[season.series.toLowerCase() + '-2025'] = season;
}

test('every archive table belongs to the selected historical weekend and retains its timing source', () => {
  const expected = fs.readdirSync(path.join(raw, 'offline'))
    .filter(file => /^series-(f2|f3|fe|indycar|wec)-.*\.json$/.test(file) && Number(file.slice(-9,-5)) <= 2025)
    .map(file => file.slice('series-'.length)).sort();
  assert.deepEqual(fs.readdirSync(dir).filter(file => Number(file.slice(-9,-5)) <= 2025).sort(), expected);
  for (const file of expected) {
    const key = file.slice(0, -5);
    const data = read(path.join(dir, file));
    const references = seasons[key]?.rounds || read(path.join(raw, 'offline', 'series-' + file)).events;
    const ids = new Set(references.map(r => r.id));
    for (const [id, sessions] of Object.entries(data)) {
      assert.ok(ids.has(id), id);
      assert.ok(sessions.length > 0, id);
      assert.equal(new Set(sessions.map(s => s.sessionKey || s.source)).size, sessions.length, id);
      for (const s of sessions) {
        assert.ok(s.label && s.rows.length && /^https:\/\//.test(s.source), s.source);
        assert.ok(!s.date || /^\d{4}-\d{2}-\d{2}$/.test(s.date), s.date);
        for (const r of s.rows) {
          assert.ok(r.drivers || r.team, s.source);
          assert.equal(typeof r.time, 'string', s.source);
          assert.equal(typeof r.position, 'string', s.source);
        }
      }
    }
  }
});

test('the first F2 and F3 practice results agree with the FIA and championship reports', () => {
  const sakhir = read(path.join(dir, 'f2-2017.json'))['f2:2017:calendar:BHR'][0];
  assert.equal(sakhir.rows.length, 20);
  assert.deepEqual([sakhir.rows[0].drivers,sakhir.rows[0].time,sakhir.rows[0].laps], ['O. Rowland','1:42.221','16']);
  const spain = read(path.join(dir, 'f3-2019.json'))['f3:2019:calendar:CAT'][0];
  assert.equal(spain.rows.length, 30);
  assert.deepEqual([spain.rows[0].drivers,spain.rows[0].time], ['P. Piquet','1:33.255']);
  assert.ok(read(path.join(dir, 'f2-2019.json'))['f2:2019:calendar:SPA'][0].rows.length);
  for (const key of ['f2-2023','f3-2023']) {
    const cancelled = seasons[key].rounds.find(r => r.name === 'Imola');
    assert.equal(read(path.join(dir, key+'.json'))[cancelled.id], undefined);
  }
});

test('legacy timing formats preserve WEC crews, FE fastest laps, and Indianapolis daily coverage', () => {
  const wec = read(path.join(dir, 'wec-2012.json'))['wec:2012:01_SEBRING'];
  const first = wec.find(s => s.label === 'Free Practice 1').rows[0];
  assert.equal(first.position,'1');
  assert.ok(first.drivers && first.time === '1:48.626');
  const fe = read(path.join(dir, 'fe-2014-2015.json'))['fe:2014-2015:1'][0];
  assert.deepEqual([fe.rows[0].position,fe.rows[0].drivers,fe.rows[0].time], ['1','Lucas di Grassi','1:41.937']);
  const indy = read(path.join(dir,'indycar-1997.json'))['indycar:1997:2223'];
  const finalDay = indy.find(s => s.date==='1997-05-22' && s.scope === 'daily');
  assert.equal(finalDay.rows.length,32);
  assert.equal(finalDay.rows.reduce((sum,r) => sum + Number(r.laps),0),644);
});

test('the 2012 Indianapolis practice tables match the individual sessions in the scoring book', () => {
  const sheets = read(path.join(dir, 'indycar-2012.json'))['indycar:2012:3431'];
  const practice = number => sheets.find(sheet => sheet.label === `Practice ${number}`);
  assert.equal(sheets.length, 12);
  assert.ok(sheets.every(sheet => sheet.timeSource.startsWith('https://') && sheet.startAtUtc.slice(0, 10) === sheet.date));
  assert.deepEqual([2, 3, 6, 8].map(number => practice(number).rows.length), [33, 29, 29, 30]);
  const third = practice(3);
  assert.equal(third.startAtUtc, '2012-05-14T16:00:00Z');
  assert.deepEqual(third.rows.slice(0, 2).map(row => [row.drivers, row.time, row.laps, row.gap]), [
    ['Josef Newgarden', '00:40.4519', '47', ''], ['Ryan Hunter-Reay', '00:40.6065', '50', '0.1546']
  ]);
  assert.equal(third.rows.reduce((total, row) => total + Number(row.laps), 0), 1199);
  assert.equal(practice(6).startAtUtc, '2012-05-17T17:08:00Z');
  assert.equal(practice(8).startAtUtc, '2012-05-19T12:02:00Z');
  assert.equal(practice(8).rows.some(row => row.drivers === 'Jean Alesi'), false);
});
