'use strict';

const fs = require('node:fs');
const path = require('node:path');
const pages = [
  ['drivers', 'https://www.formula1.com/en/drivers'],
  ['teams', 'https://www.formula1.com/en/teams'],
  ['results2025', 'https://www.formula1.com/en/results/2025/drivers'],
  ['results2025teams', 'https://www.formula1.com/en/results/2025/team'],
  ['results2026', 'https://www.formula1.com/en/results/2026/drivers']
];
const cache = path.resolve(__dirname, '../../.cache/media-pages');
fs.mkdirSync(cache, { recursive: true });
async function fetchPages() {
  for (const [name, url] of pages) {
    const response = await fetch(url, { signal: AbortSignal.timeout(25000) });
    if (!response.ok) throw new Error(`${url}: HTTP ${response.status}`);
    const body = await response.text();
    if (!body.includes('media.formula1.com')) throw new Error(`${url}: missing official images`);
    fs.writeFileSync(path.join(cache, `${name}.html`), body);
    console.log(`${name}: ${body.length} characters`);
  }
  fs.writeFileSync(path.join(cache, 'observation.json'), JSON.stringify({
    observedOn: new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Shanghai' }).format(new Date()),
    pages: pages.map(([file, url]) => ({ file: `${file}.html`, url }))
  }, null, 2) + '\n');
}
fetchPages().catch(error => { console.error(error.message); process.exitCode = 1; });
