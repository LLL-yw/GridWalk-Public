import { F1ResultRow } from './F1Results';

export interface ResultComparisonSelection { leftId: string; rightId: string; }
export interface QualifyingDifference { phase: string; left: string; right: string; milliseconds: number; }

/** Metrics from one published session, never a substitute for season totals or live timing. */
export class F1ResultInsights {
  static select(rows: F1ResultRow[], leftId: string, rightId: string, favoriteId: string = ''): ResultComparisonSelection {
    const left = rows.find((row: F1ResultRow): boolean => row.driverId === leftId) ||
      rows.find((row: F1ResultRow): boolean => row.driverId === favoriteId) || rows[0];
    if (!left) { return { leftId: '', rightId: '' }; }
    const right = rows.find((row: F1ResultRow): boolean => row.driverId === rightId && row.driverId !== left.driverId) ||
      rows.find((row: F1ResultRow): boolean => !!left.teamId && row.teamId === left.teamId && row.driverId !== left.driverId) ||
      rows.find((row: F1ResultRow): boolean => row.driverId !== left.driverId);
    return { leftId: left.driverId, rightId: right?.driverId || '' };
  }

  static choose(rows: F1ResultRow[], leftId: string, rightId: string, left: boolean, id: string): ResultComparisonSelection {
    if (!rows.some((row: F1ResultRow): boolean => row.driverId === id)) { return F1ResultInsights.select(rows, leftId, rightId); }
    return F1ResultInsights.select(rows, left ? id : id === leftId ? rightId : leftId,
      left ? id === rightId ? leftId : rightId : id);
  }

  static classification(row: F1ResultRow | undefined): string {
    if (!row) { return '—'; }
    return row.positionText && !/^\d+$/.test(row.positionText) ? row.positionText : row.position?.toString() || '—';
  }

  static gridChange(row: F1ResultRow | undefined): number | undefined {
    if (!row || !Number.isInteger(row.grid) || row.grid! < 1 || !Number.isInteger(row.position) || row.position! < 1 ||
      (row.positionText && !/^\d+$/.test(row.positionText))) { return undefined; }
    return row.grid! - row.position!;
  }

  static lapMillis(raw: string): number | undefined {
    if (typeof raw !== 'string') { return undefined; }
    const match = /^(?:(\d{1,2}):)?(\d{2})\.(\d{3})$/.exec(raw);
    if (!match) { return undefined; }
    const minutes = Number(match[1] || 0); const seconds = Number(match[2]);
    const value = (minutes * 60 + seconds) * 1000 + Number(match[3]);
    return minutes < 10 && seconds < 60 && value > 0 ? value : undefined;
  }

  static qualifying(left: F1ResultRow | undefined, right: F1ResultRow | undefined): QualifyingDifference | undefined {
    if (!left || !right || left.driverId === right.driverId) { return undefined; }
    const a = [left.q3, left.q2, left.q1]; const b = [right.q3, right.q2, right.q1];
    for (let index = 0; index < 3; index++) {
      const first = F1ResultInsights.lapMillis(a[index]); const second = F1ResultInsights.lapMillis(b[index]);
      if (first !== undefined && second !== undefined) {
        return { phase: `Q${3 - index}`, left: a[index], right: b[index], milliseconds: first - second };
      }
    }
    return undefined;
  }
}
