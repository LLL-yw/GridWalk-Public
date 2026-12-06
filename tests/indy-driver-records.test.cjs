const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const raw = 'entry/src/main/resources/rawfile/';
const boards = JSON.parse(fs.readFileSync(raw + 'indycar-driver-standings.json', 'utf8'));
test('season-specific driver ranks determine IndyCar engine leaders', () => {
  assert.equal(boards.source, 'https://www.indycar.com/standings/{season}');
  for (const [year, rows] of Object.entries(boards.seasons)) {
    assert.ok(rows.length >= 20, year);
    assert.equal(new Set(rows.map(r => r.name)).size, rows.length, year);
    for (const row of rows) {
      assert.ok(row.engine && Number.isInteger(row.rank) && row.rank > 0 && Number.isInteger(row.points), year);
    }
  }
  const year = boards.seasons['2026'];
  const order = (a,b) => a.rank-b.rank;
  assert.deepEqual(['Honda','Chevrolet'].map(engine => year.filter(r => r.engine === engine).sort(order)[0])
    .map(r => [r.name, r.team]), [['Alex Palou','Chip Ganassi Racing'], ['Christian Lundgaard','Arrow McLaren']]);
});
