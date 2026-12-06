import { FormulaRaceDistance } from './FormulaPlacePoints';
import { ArchiveSeries } from '../data/RacingArchive';

export interface HistoryStanding {
  id: string;
  name: string;
  position: string;
  points: number;
}

export interface HistoryResult {
  id: string;
  name: string;
  position: string;
  team: string;
  points?: number;
  laps?: number;
  time?: string;
  gap?: string;
  q1?: string;
  q2?: string;
  q3?: string;
  status?: string;
  number?: string;
  grid?: string;
  sharedCar?: boolean;
}

export interface HistorySession {
  distance?: FormulaRaceDistance;
  id: string;
  title: string;
  rows: HistoryResult[];
}

export interface CalendarSessionDate {
  title: string;
  start: string;
}

export interface HistoryCalendarRound {
  number: number;
  name: string;
  date: string;
  circuit: string;
  sessions: CalendarSessionDate[];
}

export interface HistoryTable {
  title: string;
  rows: HistoryStanding[];
}

export interface HistoryRound {
  reviewed?: boolean;
  practiceNotes?: Record<string, string>;
  number: number;
  name: string;
  date: string;
  sessions: HistorySession[];
  standings: HistoryTable[];
}

export interface HistorySeason {
  version: number;
  series: ArchiveSeries;
  season: string;
  source: string;
  sourceUrl: string;
  license: string;
  standingsBasis: 'published-archive' | 'derived-points';
  rounds: HistoryRound[];
}

export interface StandingMovement {
  points?: number;
  position?: number;
}

export class ChampionshipHistory {
  static seasons(series: ArchiveSeries, resourceFiles: string[]): string[] {
    const seasonPattern = new RegExp(`^${series.toLowerCase()}-(\\d{4}(?:-\\d{4})?)\\.json$`);
    const years = new Set<string>();
    for (const file of resourceFiles) {
      const match = seasonPattern.exec(file.split('/').pop() || '');
      if (match) { years.add(match[1]); }
    }
    return Array.from(years).sort((first: string, second: string): number => second.localeCompare(first));
  }

  static read(raw: string, series: ArchiveSeries, season: string, allowEmpty: boolean = false): HistorySeason {
    if (raw.length > 2000000 || !/^\d{4}(?:-\d{4})?$/.test(season)) { throw new Error('未收录该历史赛季'); }
    const data = JSON.parse(raw) as HistorySeason;
    if (!data || data.version !== 1 || data.series !== series || data.season !== season || !data.source ||
      (data.standingsBasis !== 'published-archive' && data.standingsBasis !== 'derived-points') ||
      !data.license || !data.sourceUrl.startsWith('https://') || !Array.isArray(data.rounds) || (!allowEmpty && data.rounds.length === 0) ||
      !data.rounds.every((round: HistoryRound, index: number): boolean =>
        round.number > (index === 0 ? 0 : data.rounds[index - 1].number) && !!round.name &&
        /^\d{4}-\d{2}-\d{2}$/.test(round.date) && Array.isArray(round.sessions) && round.sessions.length > 0 &&
        round.sessions.every((session: HistorySession): boolean =>
          !!session.id && !!session.title && Array.isArray(session.rows) && session.rows.length > 0 &&
          session.rows.every((row: HistoryResult): boolean => !!row.id && !!row.name && typeof row.position === 'string')) &&
        Array.isArray(round.standings) &&
        round.standings.every((table: HistoryTable): boolean =>
          !!table.title && Array.isArray(table.rows) && table.rows.length > 0 &&
          new Set<string>(table.rows.map((row: HistoryStanding): string => row.id)).size === table.rows.length &&
          table.rows.every((row: HistoryStanding): boolean =>
            !!row.id && !!row.name && typeof row.position === 'string' && Number.isFinite(row.points))))) {
      throw new Error('历史赛季数据无效');
    }
    return data;
  }

  static keepBundledPractice(remote: HistorySeason, local: HistorySeason): void {
    for (const round of remote.rounds) {
      if (round.reviewed) { continue; }
      const saved = local.rounds.find((item: HistoryRound): boolean => item.number === round.number && item.date === round.date);
      if (!saved) { continue; }
      const missing = saved.sessions.filter((session: HistorySession): boolean =>
        session.rows.length > 0 && !round.sessions.some((item: HistorySession): boolean => item.id === session.id && item.rows.length > 0));
      round.sessions = round.sessions.filter((s: HistorySession): boolean => !missing.some((m: HistorySession): boolean => m.id === s.id)).concat(missing);
      if (!round.practiceNotes) { round.practiceNotes = saved.practiceNotes; }
    }
  }

  static movement(row: HistoryStanding, previous: HistoryTable | undefined): StandingMovement {
    const earlier = previous?.rows.find((item: HistoryStanding): boolean => item.id === row.id);
    if (!earlier) { return {}; }
    const oldRank = Number(earlier.position);
    const newRank = Number(row.position);
    return { points: Math.round((row.points - earlier.points) * 10000) / 10000,
      position: Number.isInteger(oldRank) && Number.isInteger(newRank) && oldRank > 0 && newRank > 0 ? oldRank - newRank : undefined };
  }
}
