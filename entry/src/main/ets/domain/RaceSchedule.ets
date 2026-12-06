import { RaceWeekend } from './F1Models';

export class RaceSchedule {
  /** Choose a published future plan without inventing midnight for a date-only race. */
  static next(races: RaceWeekend[], now: number = Date.now()): RaceWeekend | undefined {
    const today: number = Date.parse(`${new Date(now).toISOString().slice(0, 10)}T00:00:00Z`);
    let candidate: RaceWeekend | undefined = undefined;
    let candidateAt: number = Number.POSITIVE_INFINITY;
    let undated: RaceWeekend | undefined = undefined;
    for (const race of races) {
      if (race.status === 'cancelled' || race.status === 'completed') { continue; }
      const start: number = Date.parse(race.startAtUtc);
      if (Number.isFinite(start)) {
        if (start >= now && start < candidateAt) {
          candidate = race; candidateAt = start;
        }
      } else if (race.startAtUtc === '') {
        const date: number = race.date === undefined ? Number.NaN : Date.parse(`${race.date}T00:00:00Z`);
        if (Number.isFinite(date)) {
          if (date >= today && date < candidateAt) {
            candidate = race; candidateAt = date;
          }
        } else if (undated === undefined || race.round < undated.round) {
          undated = race;
        }
      }
    }
    // Legacy cards can lack both date and time; report unknown instead of ended.
    return candidate === undefined ? undated : candidate;
  }
}
