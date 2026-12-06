// Export the same published calendars that the app uses when it starts offline.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { stripTypeScriptTypes } = require('node:module');
const root = path.resolve(__dirname, '../..');
const source = fs.readFileSync(path.join(root, 'entry/src/main/ets/data/RacingArchive.ets'), 'utf8');
const archive = vm.runInNewContext(stripTypeScriptTypes(source.replace(/\bexport\s+/g, '')) + '\nRacingArchive');
const catalogs = {};
for (const series of ['F2', 'F3', 'WEC', 'FE', 'IndyCar']) {
  const rounds = archive.upcoming(series);
  const year = rounds.at(-1).dates.slice(-10, -6);
  const code = series.toLowerCase();
  catalogs[`${code}/${year}`] = {
    source: rounds[0].source,
    rounds: rounds.map(({ name, dates }) => [name, ...dates.split(' – ')])
  };
}
const output = path.join(root, 'backend/published-calendars.json');
const body = JSON.stringify(catalogs, null, 2) + '\n';
if (process.argv.includes('--check')) {
  if (body !== fs.readFileSync(output, 'utf8').replace(/\r\n/g, '\n')) throw Error('Published calendars differ from app');
} else {
  fs.writeFileSync(output, body);
}
