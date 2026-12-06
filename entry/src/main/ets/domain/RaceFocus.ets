import { RaceWeekend, RaceSession } from './F1Models';
import { RaceSchedule } from './RaceSchedule';

export interface RaceFocusSelection {
  current: RaceWeekend | undefined;
  next: RaceWeekend | undefined;
  selected: RaceWeekend | undefined;
  label: string;
}

/** Shared active-weekend selection for home and desktop cards. */
export class RaceFocus {
  static select(races: RaceWeekend[], now: number, preferNext: boolean = false): RaceFocusSelection {
    let current: RaceWeekend | undefined = undefined;
    let latestStart: number = Number.NEGATIVE_INFINITY;
    for (const race of races) {
      if (race.status === 'cancelled' || race.status === 'completed') { continue; }
      const starts: number[] = (race.sessions || []).map((session: RaceSession): number => Date.parse(session.startAtUtc))
        .filter((value: number): boolean => Number.isFinite(value));
      const raceAt = Date.parse(race.startAtUtc);
      if (Number.isFinite(raceAt)) { starts.push(raceAt); }
      let start: number;
      let until: number;
      if (starts.length > 0) {
        start = Math.min(...starts);
        // This is a UI retention window, never an asserted race duration or live status.
        until = Math.max(...starts) + 12 * 3600000;
      } else if (race.date && /^\d{4}-\d{2}-\d{2}$/.test(race.date)) {
        start = Date.parse(`${race.date}T00:00:00Z`);
        until = start + 86400000;
      } else { continue; }
      if (now >= start && now < until && start > latestStart) { current = race; latestStart = start; }
    }
    const next = RaceSchedule.next(current ? races.filter((race: RaceWeekend): boolean => race.id !== current!.id) : races, now);
    const selected = preferNext && next ? next : current || next;
    return { current: current, next: next, selected: selected,
      label: current && selected?.id === current.id ? '当前比赛周末' : '下一站' };
  }
}
