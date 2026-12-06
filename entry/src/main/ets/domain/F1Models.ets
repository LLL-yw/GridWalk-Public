import { SessionTime } from './SessionTime';

/** All event timestamps are ISO 8601 strings in UTC. Empty means unpublished. */
export interface DriverTeamSpell {
  teamId: string;
  teamName: string;
  rounds: number[];
}

export interface DriverStanding {
  id: string;
  name: string;
  code: string;
  teamId: string;
  teamName: string;
  color: string;
  position: number;
  points: number;
  wins: number;
  provisional?: boolean;
  /** Latest published number. Absent when the source does not provide one. */
  number?: string;
  /** Every team this driver represented. Empty rounds mean the standings row had no per-round split. */
  spells?: DriverTeamSpell[];
}

export interface TeamStanding {
  id: string;
  name: string;
  color: string;
  position: number;
  points: number;
  wins: number;
}

export interface RaceSession extends SessionTime {
  type: string;
}

export interface RaceWeekend {
  id: string;
  name: string;
  country: string;
  circuit: string;
  /** Stable circuit ID used for a verified outline; absent in older cached snapshots. */
  circuitId?: string;
  /** Published UTC calendar date is retained even when start time is unknown. */
  date?: string;
  round: number;
  season: number;
  startAtUtc: string;
  sessions: RaceSession[];
  /** Set when a later calendar is compared with the previous one. */
  status?: 'scheduled' | 'rescheduled' | 'cancelled' | 'completed';
}

export interface SeasonSnapshot {
  season: number;
  version: number;
  source: string;
  fetchedAt: string;
  isDemo: boolean;
  /** Completed round shared by driver and constructor tables; absent for legacy/demo data. */
  standingsRound?: number;
  races: RaceWeekend[];
  drivers: DriverStanding[];
  teams: TeamStanding[];
}

export type WidgetKind = 'fusion' | 'race' | 'sessions' | 'driver' | 'team';
export type WidgetTheme = 'light' | 'dark' | 'system';
export type RacingSeries = 'F1' | 'F2' | 'F3';

export type WidgetSeries = RacingSeries | 'FE' | 'WEC' | 'IndyCar';

export interface WidgetConfig {
  /** Form IDs must remain strings: their numeric value can exceed safe integers. */
  formId: string;
  kind: WidgetKind;
  entityId: string;
  season: number;
  theme: WidgetTheme;
  /** Missing on legacy cards means F1. Juniors support time and standings cards. */
  series?: WidgetSeries;
}

export type F1DataMode = 'demo' | 'remote';

/** A remote adapter must return an explicitly selected season, never /current. */
export interface F1DataSource {
  loadSnapshot(season: number): Promise<SeasonSnapshot>;
}
