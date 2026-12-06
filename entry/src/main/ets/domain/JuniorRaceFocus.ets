import { JuniorRound, JuniorSession } from './JuniorModels';

/** Calendar browsing by circuit date; never infers live or finished race status. */
export class JuniorRaceFocus {
  static nextSession(round: JuniorRound, now: number): JuniorSession | undefined {
    return round.sessions.filter((session: JuniorSession): boolean =>
      !session.cancelled && Number.isFinite(Date.parse(session.startAtUtc)) && Date.parse(session.startAtUtc) > now)
      .sort((left: JuniorSession, right: JuniorSession): number =>
        Date.parse(left.startAtUtc) - Date.parse(right.startAtUtc))[0];
  }

  static dateAt(now: number, timeZone: string | undefined): string | undefined {
    if (!timeZone || !Number.isFinite(now)) { return undefined; }
    try {
      const parts = new Intl.DateTimeFormat('en-GB', { timeZone: timeZone,
        year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(new Date(now));
      let year = ''; let month = ''; let day = '';
      for (const part of parts) {
        if (part.type === 'year') { year = part.value; }
        if (part.type === 'month') { month = part.value; }
        if (part.type === 'day') { day = part.value; }
      }
      return year && month && day ? `${year}-${month}-${day}` : undefined;
    } catch (error) { return undefined; }
  }

  static next(rounds: JuniorRound[], now: number): JuniorRound | undefined {
    return rounds.find((round: JuniorRound): boolean => {
      const day = JuniorRaceFocus.dateAt(now, round.timeZone);
      return day !== undefined && day <= round.endDate;
    });
  }

  static label(round: JuniorRound, now: number): string {
    const day = JuniorRaceFocus.dateAt(now, round.timeZone);
    return day !== undefined && day >= round.startDate && day <= round.endDate ? '当前周末' : '下一站';
  }

  static datesEnded(rounds: JuniorRound[], now: number): boolean {
    return rounds.length > 0 && rounds.every((round: JuniorRound): boolean => {
      const day = JuniorRaceFocus.dateAt(now, round.timeZone);
      // For older date-only calendars, wait until the date has passed in every
      // world timezone; absence of a known circuit timezone is not proof of ending.
      return day !== undefined ? day > round.endDate :
        now >= Date.parse(`${round.endDate}T00:00:00Z`) + 2 * 86400000;
    });
  }
}
