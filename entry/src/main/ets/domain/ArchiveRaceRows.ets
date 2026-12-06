import { ArchiveRound } from '../data/RacingArchive';
import { SeriesClassificationRow } from './SeriesMeeting';

// The offline excerpt records either explicit positions or one published winner per class.
export function archiveRaceRows(series: string, round: ArchiveRound): SeriesClassificationRow[] {
  if (!['WEC', 'FE', 'IndyCar'].includes(series)) { return []; }
  const ranked = !!round.classification?.length;
  const entries = ranked ? round.classification! : round.winners;
  const rows: SeriesClassificationRow[] = [];
  for (const entry of entries) {
    const rank = entry.match(/^(?:(.+?)\s+)?P(\d+)\s*·\s*(.+)$/i);
    if (ranked && !rank) { continue; }
    const parts = entry.split(/\s*·\s*/);
    const group = rank ? (rank[1] || '') : (series === 'WEC' && parts.length > 1 ? parts[0] : '');
    const identity = rank ? rank[3] : (group ? parts.slice(1).join(' · ') : entry);
    const number = identity.match(/^#(\d+)\s+/);
    const names = identity.replace(/^#\d+\s+/, '').split(/\s+\/\s+/);
    rows.push({ position: rank ? Number(rank[2]) : 1, className: group, number: number?.[1] || '',
      drivers: series === 'WEC' ? [] : [names[0]], team: series === 'WEC' ? names[0] : names[1] || '',
      laps: null, gap: '', points: 0, pointsPublished: false, grid: '', result: '' });
  }
  return rows;
}
