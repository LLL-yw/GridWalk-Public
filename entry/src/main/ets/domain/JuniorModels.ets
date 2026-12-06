import { SeriesClassificationRow } from './SeriesMeeting';
import { SessionTime } from './SessionTime';

export type JuniorSeries = 'F2' | 'F3';

export interface JuniorSession extends SessionTime {
  reviewed?: boolean;
  note?: string;
  localDate?: string;
  circuit?: string;
  classification?: SeriesClassificationRow[];
  sourceUrl?: string;
}

export interface JuniorRound {
  id: string;
  round: number;
  name: string;
  country: string;
  circuit: string;
  circuitId: string;
  status?: string;
  /** Calendar dates at the circuit, not UTC instants. */
  startDate: string;
  endDate: string;
  /** Official track-time payload; absent for older calendars with dates only. */
  timeZone?: string;
  /** Reviewed event-heading difference; does not replace the practice start date. */
  publishedEventStartDate?: string;
  sessions: JuniorSession[];
  sourceUrl: string;
}

export interface JuniorSeason {
  series: JuniorSeries;
  season: number;
  /** Last manual verification date; this is not a background sync timestamp. */
  verifiedAt: string;
  sourceUrl: string;
  rounds: JuniorRound[];
  timingKind?: 'fia-timetable-archive';
}
