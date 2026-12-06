import { SeasonWindow } from './SeasonWindow';
import { JuniorSeries } from './JuniorModels';

export interface JuniorStanding {
  id: string;
  position: number;
  name: string;
  code: string;
  points: number;
  color: string;
  /** Published points per round, only when their sum matches the same official total. */
  provisional?: boolean;
  roundPoints?: number[];
}

export interface JuniorStandingsSnapshot {
  series: JuniorSeries;
  season: number;
  round: number;
  coveredSessions?: string[];
  fetchedAt: string;
  sourceUrl: string;
  sourceType?: string;
  teamSourceUrl?: string;
  verifiedAt?: string;
  publishedAt?: string;
  drivers: JuniorStanding[];
  teams: JuniorStanding[];
}

export class JuniorStandings {
  static isArchive(snapshot: JuniorStandingsSnapshot | undefined): boolean {
    return snapshot?.sourceType === 'fia-final-document' || snapshot?.sourceType === 'championship-season-table';
  }

  static archiveUrl(series: JuniorSeries, kind: string): string {
    if ((series !== 'F2' && series !== 'F3') || (kind !== 'drivers' && kind !== 'teams')) {
      throw new Error('不支持的年终档案');
    }
    if (series === 'F2') {
      return `https://www.fia.com/sites/default/files/2025_24_uae_f2_r2_timing_${kind === 'drivers' ? 'drivers' : 'teams'}championship_v01.pdf`;
    }
    return `https://www.fia.com/system/files/decision-document/2025_monza_event_-_f3_${kind === 'drivers' ? 'driver' : 'team'}_championship_-_monza_2025.pdf`;
  }
  static url(series: JuniorSeries, season: number, kind: string): string {
    if ((series !== 'F2' && series !== 'F3') || !SeasonWindow.contains(series, season) ||
      (kind !== 'drivers' && kind !== 'teams')) {
      throw new Error('不支持的积分榜');
    }
    return `https://www.fiaformula${series === 'F2' ? '2' : '3'}.com/en/standings/${season}/${kind}`;
  }

  static valid(snapshot: JuniorStandingsSnapshot, series: JuniorSeries, season: number): boolean {
    if ((series !== 'F2' && series !== 'F3') || !SeasonWindow.contains(series, season)) { return false; }
    if (!snapshot || snapshot.series !== series || snapshot.season !== season ||
      !Number.isInteger(snapshot.round) || snapshot.round < 1 || snapshot.round > 20 ||
      !Number.isFinite(Date.parse(snapshot.fetchedAt))) { return false; }
    if (snapshot.sourceType === 'championship-season-table') {
      const title = series === 'F2' ? 'Formula_2_Championship' : 'FIA_Formula_3_Championship';
      const url = 'https://en.wikipedia.org/wiki/' + season + '_' + title;
      // Older bundled tables cite the season article. The revised 2017 team
      // total also has a directly verified FIA end-of-season classification.
      const fiaTeams2017 = series === 'F2' && season === 2017 &&
        snapshot.teamSourceUrl === 'https://www.fia.com/sites/default/files/2017_20_uae_f2_r2_timing_teamschampionship_v01.pdf';
      if (snapshot.sourceUrl !== url || (snapshot.teamSourceUrl !== url && !fiaTeams2017)) { return false; }
    } else if (JuniorStandings.isArchive(snapshot)) {
      if (season !== 2025 || snapshot.round !== (series === 'F2' ? 14 : 10) ||
        snapshot.sourceUrl !== JuniorStandings.archiveUrl(series, 'drivers') ||
        snapshot.teamSourceUrl !== JuniorStandings.archiveUrl(series, 'teams') ||
        !snapshot.verifiedAt || !Number.isFinite(Date.parse(snapshot.verifiedAt)) ||
        snapshot.publishedAt !== (series === 'F2' ? '2025-12-07' : '2025-09-07')) { return false; }
    } else if (snapshot.sourceType || snapshot.sourceUrl !== JuniorStandings.url(series, season, 'drivers')) { return false; }
    return JuniorStandings.validRows(snapshot.drivers, 20, 50, snapshot.round, JuniorStandings.isArchive(snapshot)) &&
      JuniorStandings.validRows(snapshot.teams, 10, 11, snapshot.round, JuniorStandings.isArchive(snapshot));
  }

  private static validRows(rows: JuniorStanding[], minimum: number, maximum: number, round: number, archive: boolean): boolean {
    if (!Array.isArray(rows) || rows.length < minimum || rows.length > maximum) { return false; }
    const ids: string[] = [];
    let previous: number = Number.POSITIVE_INFINITY;
    let previousPosition: number = 0;
    for (let index = 0; index < rows.length; index++) {
      const row = rows[index];
      if (!row || typeof row.id !== 'string' || !row.id || ids.includes(row.id) ||
        !Number.isInteger(row.position) || row.position <= previousPosition || row.position > 99 ||
        (index === 0 && row.position !== 1) || typeof row.name !== 'string' || !row.name.trim() ||
        typeof row.code !== 'string' || !Number.isFinite(row.points) || row.points < 0 ||
        row.points > previous || typeof row.color !== 'string' || !/^#[0-9a-fA-F]{6}$/.test(row.color)) {
        return false;
      }
      ids.push(row.id);
      if (row.roundPoints !== undefined && (archive || !Array.isArray(row.roundPoints) || row.roundPoints.length !== round ||
        row.roundPoints.some((points: number): boolean => !Number.isFinite(points) || points < 0) ||
        Math.abs(row.roundPoints.reduce((sum: number, points: number): number => sum + points, 0) - row.points) > 0.000001)) { return false; }
      previous = row.points;
      previousPosition = row.position;
    }
    return true;
  }
}
