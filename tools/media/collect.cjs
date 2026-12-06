'use strict';

// Assets are discovered in downloaded official HTML, never constructed from IDs.
// Input HTML is kept in the ignored cache; manifest preserves exact observed URLs.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../..');
const manifestPath = path.join(__dirname, 'manifest.json');
const previousAssets = fs.existsSync(manifestPath) ? JSON.parse(fs.readFileSync(manifestPath, 'utf8')).assets : [];
const previous = new Map(previousAssets.filter(asset => asset.downloaded).map(asset => [asset.key, asset]));
const observationPath = path.join(root, '.cache/media-pages/observation.json');
const observedOn = fs.existsSync(observationPath) ? JSON.parse(fs.readFileSync(observationPath, 'utf8')).observedOn :
  new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Shanghai' }).format(new Date());
const drivers = {
  lannor01: 'norris', oscpia01: 'piastri', maxver01: 'max_verstappen',
  chalec01: 'leclerc', lewham01: 'hamilton', georus01: 'russell', andant01: 'antonelli',
  alealb01: 'albon', carsai01: 'sainz', feralo01: 'alonso', lanstr01: 'stroll',
  piegas01: 'gasly', fracol01: 'colapinto', jacdoo01: 'doohan',
  isahad01: 'hadjar', lialaw01: 'lawson', yuktsu01: 'tsunoda', arvlin01: 'lindblad',
  estoco01: 'ocon', olibea01: 'bearman', nichul01: 'hulkenberg', gabbor01: 'bortoleto',
  serper01: 'perez', valbot01: 'bottas'
};
const teams = {
  mclaren: 'mclaren', ferrari: 'ferrari', mercedes: 'mercedes', redbullracing: 'red_bull',
  williams: 'williams', astonmartin: 'aston_martin', haasf1team: 'haas',
  alpine: 'alpine', racingbulls: 'rb', kicksauber: 'sauber', audi: 'audi', cadillac: 'cadillac'
};
const pages = [
  { file: 'drivers.html', url: 'https://www.formula1.com/en/drivers', season: 2026 },
  { file: 'teams.html', url: 'https://www.formula1.com/en/teams', season: 2026 },
  { file: 'results2025.html', url: 'https://www.formula1.com/en/results/2025/drivers', season: 2025 },
  { file: 'results2025teams.html', url: 'https://www.formula1.com/en/results/2025/team', season: 2025 },
  { file: 'results2026.html', url: 'https://www.formula1.com/en/results/2026/drivers', season: 2026 }
];
const assets = new Map();
for (const page of pages) {
  const html = fs.readFileSync(path.join(root, '.cache/media-pages', page.file), 'utf8');
  const links = [...html.matchAll(/https:\/\/media\.formula1\.com\/image\/upload\/[^"<>\s\\]+/g)].map(m => m[0]);
  for (const observedUrl of links) {
    const parts = observedUrl.match(/\/(v\d+)\/(common\/f1\/(2025|2026)\/([^/]+)\/(?:([^/]+)\/)?[^/]+\.webp)$/);
    if (!parts || Number(parts[3]) !== page.season) continue;
    const [, version, publicPath, year, teamCode, driverCode] = parts;
    const isDriver = Boolean(driverCode) && publicPath.endsWith('right.webp');
    const isTeam = !driverCode && publicPath.endsWith('logowhite.webp');
    const id = isDriver ? drivers[driverCode] : isTeam ? teams[teamCode] : undefined;
    if (!id) continue;
    const kind = isDriver ? 'driver' : 'team';
    const key = `f1_${kind}_${year}_${id}`;
    if (assets.has(key)) continue;
    // Only change the documented Cloudinary rendition, retaining discovered asset/version.
    // Omit website fallback directive so a missing photo cannot become an anonymous silhouette.
    const rendition = isDriver ? 'c_crop,g_north,w_1.0,h_0.35/c_fit,w_300,h_300/c_lpad,w_320,h_320,b_transparent' : 'c_fit,w_320,h_128';
    const originalUrl = `https://media.formula1.com/image/upload/${rendition}/q_auto/${version}/${publicPath}`;
    const colourUrl = originalUrl.replace(/logowhite\.webp$/, 'logo.webp');
    const downloadUrl = isTeam && previous.get(key)?.downloadUrl === colourUrl ? colourUrl : originalUrl;
    assets.set(key, { key, kind, season: Number(year), id, officialTeamCode: teamCode,
      officialDriverCode: driverCode || null, page: page.url, observedUrl, downloadUrl,
      observedOn, file: `${key}.webp` });
  }
}
const entries = [...assets.values()].sort((a, b) => a.key.localeCompare(b.key));
const manifest = { source: 'Formula 1 official public website and media CDN',
  observedOn, rights: 'Copyright and trademarks remain with their respective rights holders. Local prototype use only; no redistribution licence is asserted.',
  transform: 'Official CDN renditions with website fallback removed. Portraits use c_crop,g_north,w_1.0,h_0.35/c_fit,w_300,h_300/c_lpad,w_320,h_320,b_transparent. Team marks use c_fit,w_320,h_128 and the verified colour edition when available.',
  assets: entries };
fs.writeFileSync(path.join(__dirname, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
console.log(JSON.stringify(entries.reduce((a, e) => { const k = `${e.season}-${e.kind}`; a[k] = (a[k] || 0) + 1; return a; }, {})));
