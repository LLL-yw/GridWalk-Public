import { RaceAward } from './ProvisionalPoints';
import { SeriesClassificationRow, SeriesEvent } from './SeriesMeeting';

export const FE_FINISH: number[] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];
const INDY_TOP_TEN: number[] = [50, 40, 35, 32, 30, 28, 26, 24, 22, 20];

// FIA Formula E 2025-26 arts. 6.4-6.5 and 2026-27 arts. 3.5-3.6.
export function feScale(event: SeriesEvent): number | undefined {
  const laps = event.classification.find((r: SeriesClassificationRow): boolean => r.position === 1)?.laps;
  if (laps === null || laps === undefined || !Number.isInteger(laps) || laps < 0) { return undefined; }
  if (laps < 2) { return 0; }
  const scheduled = event.scheduledLaps;
  if (!scheduled || !Number.isInteger(scheduled) || scheduled < 1) { return undefined; }
  if (laps >= scheduled) { return 1; }
  if (event.greenFlagLaps === undefined) { return undefined; }
  if (event.greenFlagLaps < 2) { return 0; }
  if (laps >= scheduled * 0.75) { return 1; }
  return laps > 2 ? 0.5 : undefined;
}

function feAward(row: SeriesClassificationRow, scale: number | undefined): number | undefined {
  if (row.roundPoints !== undefined) { return row.roundPoints; }
  const classified = !/not classified|disqualified|excluded|did not start|did not qualify|\b(?:dns|dsq|dnq|nc)\b/i.test(row.result);
  let base: number | undefined = row.pointsPublished ? row.points : undefined;
  if (base === undefined) {
    if (!classified || row.position > FE_FINISH.length) { base = 0; }
    else if (scale !== undefined) { base = FE_FINISH[row.position - 1] * scale; }
  }
  if (base === undefined) { return undefined; }
  // Only confirmed awards are added. A pole start or the fastest on-track lap alone is insufficient.
  return base + (row.polePoints || 0) + (row.duelPoints || 0) + (row.fastestLapPoints || 0) + (row.otherPoints || 0);
}

// INDYCAR rule 12.6.2. Retirement still scores by final position. Non-starter eligibility
// is decided by INDYCAR, and relief-driver or qualifying bonuses require a published award.
function indyAward(row: SeriesClassificationRow): number | undefined {
  if (row.pointsPublished) { return row.points; }
  if (/disqualified|excluded|did not (?:start|qualify)|withdr[ae]w|withdrawn|\b(?:dns|dsq|dnq|dq)\b/i.test(row.result)) { return undefined; }
  if (row.position > 33) { return undefined; }
  return row.position <= 10 ? INDY_TOP_TEN[row.position - 1] : Math.max(5, 30 - row.position);
}

export function regionalPlaceAwards(series: string, season: number, event: SeriesEvent): RaceAward[] {
  if ((series !== 'FE' && series !== 'IndyCar') || event.status !== 'completed' || !event.sessions.some((s): boolean => s.id === 'race') ||
    /non[- ]?points|非积分|exhibition|all[- ]star/i.test(event.name)) { return []; }
  const fe = series === 'FE';
  const currentRules = fe ? season === 2026 || season === 2027 : series === 'IndyCar' && season === 2026;
  const scale = fe && currentRules ? feScale(event) : undefined;
  const awards: RaceAward[] = [];
  for (const r of event.classification) {
    if (r.drivers.length !== 1) { continue; }
    let points = fe ? r.roundPoints : r.pointsPublished ? r.points : undefined;
    const estimated = points === undefined && !r.pointsPublished;
    if (fe && points === undefined && r.pointsPublished) { points = feAward(r, undefined); }
    if (points === undefined && currentRules && Number.isInteger(r.position) && r.position > 0 &&
      (!r.positionText || r.positionText === String(r.position)) &&
      event.classification.filter((other: SeriesClassificationRow): boolean => other.position === r.position).length === 1) {
      points = fe ? feAward(r, scale) : indyAward(r);
    }
    if (points !== undefined && Number.isFinite(points)) {
      awards.push({ name: r.drivers[0], group: '', team: r.team, points: points, estimated: estimated });
    }
  }
  return awards;
}
