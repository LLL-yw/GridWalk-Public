import { RaceAward } from './ProvisionalPoints';
import { SeriesEvent } from './SeriesMeeting';

// FIA WEC Sporting Regulations, Arts. 13.2 and 15.3. The event carries
// eligibility evidence from timing, independently of its championship points.
export function wecRaceScale(hours?: number): number[] {
  return hours === 6 ? [25,18,15,12,10,8,6,4,2,1] :
    hours === 8 || hours === 10 ? [38,27,23,18,15,12,9,6,3,2] :
      hours === 24 ? [50,36,30,24,20,16,12,8,4,2] : [];
}

export function wecPlaceAwards(event: SeriesEvent, year: number): RaceAward[] {
  if (event.status !== 'completed') { return []; }
  const scale = wecRaceScale(event.wecRaceHours);
  const factor = event.wecPointsFactor;
  const rules = year >= 2025 && year <= 2027 && scale.length > 0 && (factor === 1 || factor === 0.5 || factor === 0);
  const ranks = new Map<string, number>();
  const unknown = new Set<string>();
  const awards: RaceAward[] = [];
  const rows = event.classification.slice().sort((a,b): number => a.position - b.position);
  const sorted = rows.every((r,i): boolean => r.position === i + 1);
  for (const row of rows) {
    const group = row.className.toUpperCase();
    const status = row.result.trim().toLowerCase();
    const classified = status === 'classified';
    const validRank = row.positionText === undefined || Number(row.positionText) === row.position;
    if ((classified && (row.wecSeasonEntry === undefined || !validRank)) ||
      (!classified && !/^(retired|not classified|unclassified|disqualified|not started|did not start|did not finish|dnf|dns|dsq|excluded)$/.test(status))) {
      unknown.add(group);
    }
    let place: number | undefined = undefined;
    if (rules && sorted && classified && (group === 'HYPERCAR' || group === 'LMGT3') && row.wecSeasonEntry && !unknown.has(group)) {
      const index = ranks.get(group) || 0;
      place = (scale[index] || 0) * factor!;
      ranks.set(group, index + 1);
    }
    for (const name of row.drivers) {
      const published = row.driverPoints?.find((d): boolean => d.name === name && Number.isFinite(d.points) && d.points >= 0);
      if (published) { awards.push({ name: name, group: row.className, team: row.team, points: published.points }); }
      else if (place !== undefined && row.wecEligibleDrivers?.includes(name)) {
        awards.push({ name: name, group: row.className, team: row.team, points: place, estimated: true });
      }
    }
  }
  return awards;
}
