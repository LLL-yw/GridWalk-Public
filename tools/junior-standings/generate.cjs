// Read previously downloaded, public official HTML; reuse the app parser for validation.
// Usage: node tools/junior-standings/generate.cjs .cache/junior-standings
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');
const { stripTypeScriptTypes } = require('node:module');
const root = path.resolve(__dirname, '../..');
function parser() {
  const context = vm.createContext({});
  for (const file of ['domain/SeasonWindow.ets','domain/JuniorStandings.ets', 'data/JuniorStandingsParser.ets']) {
    const text = fs.readFileSync(path.join(root, 'entry/src/main/ets', file), 'utf8').replace(/^import .*;\r?$/gm, '');
    vm.runInContext(stripTypeScriptTypes(text, { mode: 'strip' }).replace(/\bexport\s+/g, ''), context);
  }
  return vm.runInContext('JuniorStandingsParser', context);
}
function render(source) {
  const archive = require('./archive-2025-source.json');
  const snapshots = source.snapshots.concat(archive.snapshots, require('./historical-season-tables.json'));
  return `// Generated from reviewed official snapshots; see docs/JUNIOR_STANDINGS.md.\n` +
    `import { JuniorSeries } from '../domain/JuniorModels';\n` +
    `import { JuniorStandingsSnapshot } from '../domain/JuniorStandings';\n\n` +
    `const SEEDS: JuniorStandingsSnapshot[] = ${JSON.stringify(snapshots, null, 2)};\n\n` +
    `export class JuniorStandingsSeed {\n` +
    `  static hasHistoricalTable(series: JuniorSeries, season: number): boolean {\n` +
    `    return SEEDS.some((item: JuniorStandingsSnapshot): boolean => item.series === series && item.season === season && item.sourceType === 'championship-season-table');\n  }\n` +
    `  static get(series: JuniorSeries, season: number): JuniorStandingsSnapshot | undefined {\n` +
    `    const found = SEEDS.find((item: JuniorStandingsSnapshot): boolean => item.series === series && item.season === season);\n` +
    `    return found ? JSON.parse(JSON.stringify(found)) as JuniorStandingsSnapshot : undefined;\n  }\n}\n`;
}
function augmentReviewed(source, cacheDirectory) {
  const Parser = parser();
  const snapshots = source.snapshots.map(previous => {
    const series = previous.series;
    const pages = ['drivers', 'teams'].map(kind => {
      const url = `https://www.fiaformula${series.slice(1)}.com/en/standings/${previous.season}/${kind}`;
      const reviewed = source.pages.find(page => page.url === url);
      const html = fs.readFileSync(path.join(cacheDirectory, `${series.toLowerCase()}-${previous.season}-${kind}.html`), 'utf8');
      if (!reviewed || crypto.createHash('sha256').update(html).digest('hex') !== reviewed.sha256) {
        throw new Error(`Previously reviewed page hash does not match: ${url}`);
      }
      return html;
    });
    const next = JSON.parse(JSON.stringify(Parser.parse(...pages, series, previous.season, previous.fetchedAt)));
    const totalsOnly = snapshot => ({ ...snapshot,
      drivers: snapshot.drivers.map(({roundPoints, ...row}) => row), teams: snapshot.teams.map(({roundPoints, ...row}) => row) });
    require('node:assert/strict').deepEqual(totalsOnly(next), totalsOnly(previous), 'Reviewed standings totals/identity changed');
    return next;
  });
  return { ...source, snapshots };
}
if (require.main === module) {
  let source;
  if (process.argv[2] === '--augment-reviewed') {
    if (!process.argv[3]) throw new Error('Specify the directory containing the original reviewed HTML');
    source = augmentReviewed(require('./standings-source.json'), process.argv[3]);
    fs.writeFileSync(path.join(__dirname, 'standings-source.json'), JSON.stringify(source, null, 2) + '\n');
  } else if (process.argv[2]) {
    const Parser = parser();
    source = { verifiedAt: new Date().toISOString(), pages: [], snapshots: [] };
    for (const series of ['F2', 'F3']) {
      const pages = ['drivers', 'teams'].map(kind => {
        const html = fs.readFileSync(path.join(process.argv[2], `${series.toLowerCase()}-2026-${kind}.html`), 'utf8');
        source.pages.push({ url: `https://www.fiaformula${series.slice(1)}.com/en/standings/2026/${kind}`,
          sha256: crypto.createHash('sha256').update(html).digest('hex') });
        return html;
      });
      source.snapshots.push(Parser.parse(...pages, series, 2026, source.verifiedAt));
    }
    fs.writeFileSync(path.join(__dirname, 'standings-source.json'), JSON.stringify(source, null, 2) + '\n');
  } else { source = require('./standings-source.json'); }
  fs.writeFileSync(path.join(root, 'entry/src/main/ets/data/JuniorStandingsSeed.ets'), render(source));
  console.log(source.snapshots.map(item => `${item.series} ${item.season}: R${item.round}, ${item.drivers.length} drivers, ${item.teams.length} teams`).join('\n'));
}
module.exports = { parser, render, augmentReviewed };
