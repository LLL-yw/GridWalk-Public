import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { JuniorSeason, JuniorRound, JuniorSession } from '../domain/JuniorModels';

let calendars: Promise<Record<string, JuniorSeason>> | undefined;

export async function historicalJuniorCalendar(context: common.Context, series: string, year: number): Promise<JuniorSeason | undefined> {
  if (!calendars) {
    calendars = context.resourceManager.getRawFileContent('historical-weekends.json')
      .then((bytes: Uint8Array): Record<string, JuniorSeason> =>
        JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, JuniorSeason>)
      .catch((error: Error): Record<string, JuniorSeason> => { calendars = undefined; throw error; });
  }
  const key = series.toLowerCase() + '-' + year;
  const season = (await calendars)[key];
  if (!season) { return undefined; }
  try {
    const bytes = await context.resourceManager.getRawFileContent('historical-session-tables/' + key + '.json');
    const tables = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, JuniorSession[]>;
    const rounds = season.rounds.map((round: JuniorRound): JuniorRound => {
      const extra = tables[round.id] || [];
      const sessions = round.sessions.concat(extra).sort((a: JuniorSession, b: JuniorSession): number =>
        Date.parse(a.startAtUtc) - Date.parse(b.startAtUtc));
      const dates = extra.map((session: JuniorSession): string => session.localDate || round.startDate);
      return { id: round.id, round: round.round, name: round.name, country: round.country,
        circuit: extra[0]?.circuit || round.circuit, circuitId: round.circuitId, timeZone: round.timeZone,
        startDate: [round.startDate].concat(dates).sort()[0], endDate: round.endDate, status: round.status,
        sessions: sessions, sourceUrl: round.sourceUrl };
    });
    return { series: season.series, season: season.season, rounds: rounds, sourceUrl: season.sourceUrl,
      verifiedAt: season.verifiedAt, timingKind: season.timingKind };
  } catch (error) { return season; }
}
