import { JuniorStandingsSeed } from '../data/JuniorStandingsSeed';
import { F1DataMode, RacingSeries } from './F1Models';
import { SeasonWindow } from './SeasonWindow';

export type SeasonCapability = 'calendar' | 'standings' | 'timeCard' | 'scoreCard';
export type SeasonAvailability = 'remote' | 'bundled' | 'empty';
export interface SeasonSupport {
  series: RacingSeries;
  year: number;
  calendar: 'remote' | 'published-plan' | 'historical-plan' | 'unavailable';
  standings: 'jolpica' | 'official-web' | 'season-archive' | 'fia-archive' | 'unavailable';
  timeCard: boolean;
  scoreCard: boolean;
  availability: SeasonAvailability;
}
export interface F1Selection { mode: F1DataMode; season: number; }

/** Every year in the shared window is selectable. Missing bundles stay empty. */
export class SeasonCatalog {
  static get(series: RacingSeries, year: number, now: number = Date.now()): SeasonSupport | undefined {
    if (!SeasonWindow.contains(series, year, now)) { return undefined; }
    if (series === 'F1') {
      return { series: series, year: year, calendar: 'remote', standings: 'jolpica',
        timeCard: true, scoreCard: true, availability: 'remote' };
    }
    if (JuniorStandingsSeed.hasHistoricalTable(series, year)) {
      return { series: series, year: year, calendar: 'historical-plan', standings: 'season-archive',
        timeCard: true, scoreCard: true, availability: 'bundled' };
    }
    if (SeasonWindow.bundledJunior(series, year)) {
      const historical = year <= 2025;
      return {
        series: series, year: year,
        calendar: historical ? 'historical-plan' : 'published-plan',
        standings: historical ? 'fia-archive' : 'official-web',
        timeCard: true, scoreCard: true, availability: 'bundled'
      };
    }
    return { series: series, year: year, calendar: 'unavailable', standings: 'official-web',
      timeCard: true, scoreCard: true, availability: 'empty' };
  }

  static years(series: RacingSeries, capability: SeasonCapability = 'calendar', now: number = Date.now()): number[] {
    return SeasonWindow.years(series, now).filter((year: number): boolean => {
      const entry = SeasonCatalog.get(series, year, now);
      if (entry === undefined) { return false; }
      if (capability === 'calendar' || capability === 'standings') { return true; }
      return capability === 'timeCard' ? entry.timeCard : entry.scoreCard;
    });
  }

  static f1Selection(raw: string, allowDemo: boolean = true, now: number = Date.now()): F1Selection | undefined {
    if (allowDemo && raw === 'demo:2026') { return { mode: 'demo', season: 2026 }; }
    const match = /^remote:(\d{4})$/.exec(raw);
    const year = match ? Number(match[1]) : 0;
    return SeasonCatalog.get('F1', year, now) ? { mode: 'remote', season: year } : undefined;
  }

  static f1Selections(allowDemo: boolean = true, now: number = Date.now()): F1Selection[] {
    const selections: F1Selection[] = allowDemo ? [{ mode: 'demo', season: 2026 }] : [];
    for (const year of SeasonCatalog.years('F1', 'calendar', now)) {
      selections.push({ mode: 'remote', season: year });
    }
    return selections;
  }
}
