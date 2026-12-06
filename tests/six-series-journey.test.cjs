const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');
const { stripTypeScriptTypes } = require('node:module');
const { createLayer } = require('./helpers/junior-rdb.cjs');

const choices = [
  ['F1', 'max_verstappen', 'mercedes'],
  ['F2', ['drivers', '', 'Nikola Tsolov'], ['teams', '', 'Campos Racing']],
  ['F3', ['drivers', '', 'Freddie Slater'], ['teams', '', 'Trident']],
  ['WEC', ['drivers', 'Hypercar', 'Hartley Brendon'], ['manufacturers', 'GT', 'PORSCHE']],
  ['FE', ['drivers', '', 'Jake DENNIS'], ['manufacturers', '', 'Porsche']],
  ['IndyCar', ['drivers', '', 'Alex Palou'], ['manufacturers', '', 'Honda']]
];

async function accessSettings(mode, directory, series) {
  const [, driver, team] = choices.find(row => row[0] === series);
  const layer = createLayer({ directory });
  try {
    const source = fs.readFileSync('entry/src/main/ets/data/AppSettings.ets', 'utf8').replace(/^import .*;\r?$/gm, '');
    vm.runInContext(stripTypeScriptTypes(source, { mode: 'strip' }).replace(/\bexport\s+/g, ''), layer.context);
    const store = vm.runInContext('new AppSettings()', layer.context);
    const encoded = value => series + ' · ' + JSON.stringify(value);
    if (mode === 'write') {
      await store.save({}, 'homeSeries', series);
      await store.save({}, 'calendarSeries', series);
      if (series === 'F1') {
        await store.save({}, 'driver', driver, 'supportedDriver');
        await store.save({}, 'team', team, 'supportedTeam');
      } else {
        await store.save({}, 'supportedDriver', encoded(driver));
        await store.save({}, 'supportedTeam', encoded(team));
      }
    } else {
      const saved = await store.open({});
      assert.equal(await saved.get('homeSeries', ''), series);
      assert.equal(await saved.get('calendarSeries', ''), series);
      if (series === 'F1') {
        assert.equal(await saved.get('driver', ''), driver);
        assert.equal(await saved.get('team', ''), team);
        assert.equal(await saved.get('supportedDriver', ''), '');
        assert.equal(await saved.get('supportedTeam', ''), '');
      } else {
        assert.equal(await saved.get('supportedDriver', ''), encoded(driver));
        assert.equal(await saved.get('supportedTeam', ''), encoded(team));
      }
    }
  } finally {
    layer.close();
  }
}

if (process.argv[2] === 'write' || process.argv[2] === 'read') {
  accessSettings(...process.argv.slice(2)).catch(error => {
    console.error(error);
    process.exitCode = 1;
  });
} else {
  require('node:test')('six series retain home, season and both favorites across independent SQLite processes', t => {
    const root = path.resolve('.cache/junior-rdb-tests');
    fs.mkdirSync(root, { recursive: true });
    const directory = fs.mkdtempSync(path.join(root, 'restart-'));
    t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
    // Return from a manufacturer championship to F1 as an existing install would.
    for (const series of [...choices.map(row => row[0]), 'F1']) {
      for (const mode of ['write', 'read']) {
        const child = spawnSync(process.execPath, [__filename, mode, directory, series], { encoding: 'utf8', timeout: 10000 });
        assert.equal(child.status, 0, [series, mode, child.error?.message, child.stderr].filter(Boolean).join(' '));
      }
    }
  });
}
