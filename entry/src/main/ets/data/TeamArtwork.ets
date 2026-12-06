import { F1MediaCatalog } from './F1MediaCatalog';
import { TEAM_MARKS, TEAM_MARK_SOURCES } from './TeamMarkIndex';

const makerArt: Record<string, string> = {
  'porsche': 'team-marks/maker_wec_2025_porsche.webp', 'mahindra': 'team-marks/official_2026_fe_mahindraracing.webp',
  'mahindraracing': 'team-marks/official_2026_fe_mahindraracing.webp', 'ert': 'team-marks/wiki_1f637231eafa23ce.webp',
  'jaguar': 'fe-manufacturers/jaguar.webp', 'nissan': 'fe-manufacturers/nissan.webp',
  'lola': 'fe-manufacturers/lola.webp', 'stellantis': 'fe-manufacturers/stellantis.webp'
};
const makerSources: Record<string, string> = {
  'jaguar': 'https://www.jaguar.com/content/dam/jdx/future-jaguar/international/Jaguar-Logo.svg',
  'nissan': 'https://www.nissan-global.com/library/assets/img/hd_logo.svg',
  'lola': 'https://www.lola-cars.co.uk/img/logo.svg',
  'stellantis': 'https://www.stellantis.com/content/dam/stellantis-corporate/assets/stell-logo-blue.svg'
};
function teamMarkKey(series: string, year: number, team: string): string {
  const name = team.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '');
  return `${series.toLowerCase()}:${year}:${name}`;
}

export function teamArtwork(series: string, year: number, team: string): string {
  if (!team || !Number.isInteger(year)) { return ''; }
  if (series.toLowerCase() === 'f1') {
    const id = team.toLowerCase().trim().split(':')[0].replace(/[ -]/g, '_');
    const official = F1MediaCatalog.teamKey(year, id === 'kick_sauber' ? 'sauber' : id);
    if (official) { return official; }
  }
  const slug = team.toLowerCase().replace(/[^a-z0-9]/g, '');
  if (series.toLowerCase() === 'femaker') { return makerArt[slug] || ''; }
  return TEAM_MARKS[teamMarkKey(series, year, team)] || '';
}

export function teamArtworkSource(series: string, year: number, team: string): string {
  const artwork = teamArtwork(series, year, team);
  if (!artwork) { return ''; }
  if (artwork.startsWith('fe-manufacturers/')) { return makerSources[team.toLowerCase()] || ''; }
  return TEAM_MARK_SOURCES[teamMarkKey(series, year, team)] || TEAM_MARK_SOURCES[artwork] ||
    (artwork.startsWith('f1_team_') ? `https://www.formula1.com/en/results/${year}/team` : '');
}
