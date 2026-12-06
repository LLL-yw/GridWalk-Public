import { ManufacturerAward } from './ManufacturerProjection';
import { SeriesClassificationRow, SeriesEvent } from './SeriesMeeting';

const INDY_ENGINE_FINISH: number[] = [50, 40, 35, 32, 30, 28, 26, 24, 22, 20];

function enginePlacePoints(position: number): number {
  return position <= 10 ? INDY_ENGINE_FINISH[position - 1] : Math.max(5, 30 - position);
}

// 2026 INDYCAR 12.6.5 and 16.1.2.3.3. An unknown engine can still occupy its
// place. Counting it there guarantees a lower bound for every confirmed entrant.
export function indyManufacturerAwards(event: SeriesEvent, year: number): ManufacturerAward[] {
  if (year !== 2026 || event.status !== 'completed' || !event.sessions.some((s): boolean => s.id === 'race') ||
    /non[- ]?points|非积分|exhibition|all[- ]star/i.test(event.name)) { return []; }
  const sorted = event.classification.slice().sort((a, b): number => a.position - b.position);
  const totals = new Map<string, number>();
  const counted = new Map<string, number>();
  const uncertainPlaces = new Set<string>();
  const byNumber = new Map<string, SeriesClassificationRow>();
  let removed = 0;
  let uncertain = false;
  let last = 0;
  for (const row of sorted) {
    const pos = row.position;
    if (!Number.isInteger(pos) || pos < 1 || pos > 33 || !row.number ||
      (row.positionText && row.positionText !== String(pos)) ||
      sorted.some((r): boolean => r !== row && (r.position === pos || r.number === row.number))) {
      uncertain = true; continue;
    }
    if (pos !== last + 1) { uncertain = true; }
    last = pos;
    byNumber.set(row.number, row);
    if (row.indyEngineEligible === false) { removed++; continue; }
    if (row.indyEngineEligible !== true || !row.engineManufacturer ||
      /disqualified|excluded|did not (?:start|qualify)|withdrawn|\b(?:dns|dsq|dq|dnq)\b/i.test(row.result)) {
      uncertain = true; continue;
    }
    const maker = row.engineManufacturer;
    const entries = counted.get(maker) || 0;
    if (entries >= 2) { continue; }
    counted.set(maker, entries + 1);
    totals.set(maker, (totals.get(maker) || 0) + enginePlacePoints(pos - removed));
    if (uncertain) { uncertainPlaces.add(maker); }
  }
  // A published engine classification already has ineligible cars removed and
  // can arrive independently of the per-entrant eligibility and bonus details.
  for (const item of event.indyEnginePlaces || []) {
    if (!item.name || item.positions.length < 1 || item.positions.length > 2 ||
      item.positions.some((p, i): boolean => !Number.isInteger(p) || p < 1 || p > 33 || (i > 0 && p <= item.positions[i-1]))) { continue; }
    const certified = item.positions.reduce((sum: number, p: number): number => sum + enginePlacePoints(p), 0);
    totals.set(item.name, item.positions.length === 2 ? certified : Math.max(totals.get(item.name) || 0, certified));
    counted.set(item.name, Math.max(counted.get(item.name) || 0, item.positions.length));
    if (item.positions.length === 2) { uncertainPlaces.delete(item.name); }
  }
  const indy500 = event.indy500 === true || /\bIndianapolis\s+500\b|印地\s*500/i.test(event.name);
  const winner = sorted.find((r): boolean => r.position === 1);
  const bonuses: string[] = [winner?.number || '', event.indyPoleNumber || ''];
  const values = [5, indy500 ? 2 : 1];
  if (indy500) { bonuses.push(event.indyDayOneLeaderNumber || ''); values.push(1); }
  let unknownBonus = false;
  for (let i = 0; i < bonuses.length; i++) {
    const car = byNumber.get(bonuses[i]);
    if (car?.indyEngineEligible === false) { continue; }
    const published = (event.indyEnginePlaces || []).filter((p): boolean =>
      i === 0 ? p.wonRace === true : i === 1 && p.wonPole === true);
    const maker = car?.indyEngineEligible === true ? car.engineManufacturer : undefined;
    const name = maker || (published.length === 1 ? published[0].name : '');
    if (!name || (published.length > 0 && !published.some((p): boolean => p.name === name))) {
      unknownBonus = true; continue;
    }
    totals.set(name, (totals.get(name) || 0) + values[i]);
  }
  if (indy500) {
    for (const item of event.indyMileageAwards || []) {
      if (item.name && Number.isInteger(item.points) && item.points > 0) {
        totals.set(item.name, (totals.get(item.name) || 0) + item.points);
      }
    }
  }
  const awards: ManufacturerAward[] = [];
  totals.forEach((points: number, name: string): void => {
    awards.push({ name: name, group: '', points: points, partial: unknownBonus || indy500 ||
      uncertainPlaces.has(name) || (uncertain && (counted.get(name) || 0) < 2) });
  });
  return awards;
}
