import { RaceSession, RaceWeekend } from './F1Models';

export interface CalendarAction {
  identity: string;
  action: 'keep' | 'add' | 'update' | 'cancel';
  round: number;
  previousRound?: number;
}

export interface CalendarPlan {
  races: RaceWeekend[];
  actions: CalendarAction[];
}

/** Stable identity is the season plus circuit, not the round number. */
export class CalendarRevision {
  static identity(race: RaceWeekend): string {
    const circuit = race.circuitId !== undefined && race.circuitId.length > 0 ? race.circuitId : race.id;
    return `${race.season}:${circuit}`;
  }

  static apply(previous: RaceWeekend[], next: RaceWeekend[], now: number): CalendarPlan {
    const annotated: RaceWeekend[] = [];
    const actions: CalendarAction[] = [];
    const seen: string[] = [];
    const baseline = previous.length > 0;
    for (let index = 0; index < next.length; index++) {
      const race = CalendarRevision.copy(next[index]);
      const identity = CalendarRevision.identity(race);
      seen.push(identity);
      const old = baseline ? CalendarRevision.find(previous, identity) : undefined;
      if (old === undefined) {
        race.status = CalendarRevision.finished(race, now) ? 'completed' : 'scheduled';
        actions.push({ identity: identity, action: baseline ? 'add' : 'keep', round: race.round });
      } else if ((old.date || '') !== (race.date || '') || old.startAtUtc !== race.startAtUtc) {
        race.status = 'rescheduled';
        actions.push({ identity: identity, action: 'update', round: race.round, previousRound: old.round });
      } else if (old.round !== race.round) {
        race.status = CalendarRevision.finished(race, now) ? 'completed' : 'scheduled';
        actions.push({ identity: identity, action: 'update', round: race.round, previousRound: old.round });
      } else {
        race.status = CalendarRevision.finished(race, now) ? 'completed' : 'scheduled';
        actions.push({ identity: identity, action: 'keep', round: race.round });
      }
      annotated.push(race);
    }
    if (baseline) {
      for (let index = 0; index < previous.length; index++) {
        const old = previous[index];
        const identity = CalendarRevision.identity(old);
        if (seen.indexOf(identity) >= 0) { continue; }
        const cancelled = CalendarRevision.copy(old);
        cancelled.status = 'cancelled';
        annotated.push(cancelled);
        actions.push({ identity: identity, action: 'cancel', round: old.round });
      }
    }
    return { races: annotated, actions: actions };
  }

  private static find(races: RaceWeekend[], identity: string): RaceWeekend | undefined {
    for (let index = 0; index < races.length; index++) {
      if (CalendarRevision.identity(races[index]) === identity) { return races[index]; }
    }
    return undefined;
  }

  private static finished(race: RaceWeekend, now: number): boolean {
    const start = Date.parse(race.startAtUtc);
    return Number.isFinite(start) && start <= now;
  }

  private static copy(race: RaceWeekend): RaceWeekend {
    const sessions: RaceSession[] = [];
    for (let index = 0; index < race.sessions.length; index++) {
      const session = race.sessions[index];
      const copy: RaceSession = { id: session.id, label: session.label, type: session.type, startAtUtc: session.startAtUtc };
      if (session.cancelled === true) { copy.cancelled = true; }
      sessions.push(copy);
    }
    const copy: RaceWeekend = {
      id: race.id, name: race.name, country: race.country, circuit: race.circuit,
      round: race.round, season: race.season, startAtUtc: race.startAtUtc, sessions: sessions
    };
    if (race.circuitId !== undefined) { copy.circuitId = race.circuitId; }
    if (race.date !== undefined) { copy.date = race.date; }
    if (race.status !== undefined) { copy.status = race.status; }
    return copy;
  }
}
