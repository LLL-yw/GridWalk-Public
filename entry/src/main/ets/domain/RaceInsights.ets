import { DriverStanding, RaceSession } from './F1Models';

export interface ComparisonSelection { leftId: string; rightId: string; }
export type SessionScheduleState = 'empty' | 'cancelled' | 'pending' | 'future' | 'elapsed';

export class RaceInsights {
  static comparison(drivers: DriverStanding[], leftId: string, rightId: string, favoriteId: string): ComparisonSelection {
    // Preserve valid manual choices across refresh; repair only missing/duplicate IDs.
    const left = drivers.find((driver: DriverStanding): boolean => driver.id === leftId) ||
      drivers.find((driver: DriverStanding): boolean => driver.id === favoriteId) || drivers[0];
    if (!left) { return { leftId: '', rightId: '' }; }
    const right = drivers.find((driver: DriverStanding): boolean => driver.id === rightId && driver.id !== left.id) ||
      RaceInsights.opponent(drivers, left);
    return { leftId: left.id, rightId: right?.id || '' };
  }

  static sessions(sessions: RaceSession[]): RaceSession[] {
    return sessions.slice().sort((left: RaceSession, right: RaceSession): number => {
      const a = RaceInsights.startAt(left.startAtUtc);
      const b = RaceInsights.startAt(right.startAtUtc);
      if (!Number.isFinite(a) && !Number.isFinite(b)) { return 0; }
      return (Number.isFinite(a) ? a : Number.POSITIVE_INFINITY) - (Number.isFinite(b) ? b : Number.POSITIVE_INFINITY);
    });
  }

  static nextSession(sessions: RaceSession[], now: number): RaceSession | undefined {
    return RaceInsights.sessions(sessions).find((session: RaceSession): boolean => !session.cancelled && RaceInsights.startAt(session.startAtUtc) > now);
  }

  static scheduleState(sessions: RaceSession[], now: number): SessionScheduleState {
    if (sessions.length === 0) { return 'empty'; }
    const active = sessions.filter((session: RaceSession): boolean => !session.cancelled);
    if (active.length === 0) { return 'cancelled'; }
    if (RaceInsights.nextSession(active, now)) { return 'future'; }
    return !Number.isFinite(now) || active.some((session: RaceSession): boolean => !Number.isFinite(RaceInsights.startAt(session.startAtUtc))) ?
      'pending' : 'elapsed';
  }

  private static startAt(raw: string): number {
    const value = Date.parse(raw);
    return typeof raw === 'string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(raw) &&
      Number.isFinite(value) && new Date(value).toISOString().slice(0, 19) === raw.slice(0, 19) ? value : Number.NaN;
  }

  static opponent(drivers: DriverStanding[], selected: DriverStanding): DriverStanding | undefined {
    return drivers.find((driver: DriverStanding): boolean => driver.id !== selected.id && driver.teamId === selected.teamId) ||
      drivers.find((driver: DriverStanding): boolean => driver.id !== selected.id);
  }

  static share(left: number, right: number): number {
    const total = Math.max(0, left) + Math.max(0, right);
    return total > 0 ? Math.max(0, left) / total * 100 : 50;
  }
}
