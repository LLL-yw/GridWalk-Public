import { ManufacturerAward } from './ManufacturerProjection';
import { FE_FINISH, feScale } from './RegionalPlacePoints';
import { SeriesClassificationRow, SeriesEvent } from './SeriesMeeting';

// FIA season entry lists by team, including customer powertrains. S13 introduces GEN4.
// https://results.formulae.fia.com/notice-board
export function fePowertrain(team: string, year: number): string {
  const key = team.trim().toLowerCase().replace(/\s+/g, ' ');
  switch (key) {
    case 'tag heuer porsche formula e team': return year <= 2025 ? 'PORSCHE' : '';
    case 'porsche formula e team': return year >= 2026 ? 'PORSCHE' : '';
    case 'andretti formula e': return year === 2027 ? 'NISSAN' : 'PORSCHE';
    case 'cupra kiro': return year >= 2025 ? 'PORSCHE' : '';
    case 'fusion formula e team': return year === 2027 ? 'PORSCHE' : '';
    case 'jaguar tcs racing': return 'JAGUAR';
    case 'envision racing': return year <= 2026 ? 'JAGUAR' : '';
    case 'paysafe envision formula e team':
    case 'fortescue zero racing': return year === 2027 ? 'JAGUAR' : '';
    case 'nissan formula e team': return 'NISSAN';
    case 'neom mclaren formula e team': return year <= 2025 ? 'NISSAN' : '';
    case 'ds penske': return year <= 2026 ? 'STELLANTIS' : '';
    case 'maserati msg racing': return year <= 2025 ? 'STELLANTIS' : '';
    case 'citroen racing':
    case 'citroën racing': return year >= 2026 ? 'STELLANTIS' : '';
    case 'opel gse formula e team': return year === 2027 ? 'STELLANTIS' : '';
    case 'abt cupra formula e team': return year === 2024 ? 'MAHINDRA' : '';
    case 'mahindra racing': return year === 2024 || year === 2027 ? 'MAHINDRA' : 'MAHINDRA RACING';
    case 'ert formula e team': return year === 2024 ? 'ERT' : '';
    case 'lola yamaha abt formula e team': return year === 2025 || year === 2026 ? 'LOLA' : '';
    case 'lola formula e team': return year === 2027 ? 'LOLA' : '';
    default: return '';
  }
}

// S10 Manufacturers' Trophy used the first two actual finishers plus the awarded pole and fastest lap.
// S11–12 championship art. 6.3 and S13 art. 3.3 remove a make's third and subsequent cars before scoring.
export function feManufacturerAwards(event: SeriesEvent, year: number): ManufacturerAward[] {
  if (year < 2024 || year > 2027 || event.status !== 'completed' || !event.sessions.some((s): boolean => s.id === 'race' && s.status === 'completed')) { return []; }
  const trophy = year === 2024;
  const rows = event.classification.slice().sort((a: SeriesClassificationRow, b: SeriesClassificationRow): number => a.position - b.position);
  const winner = rows[0];
  if (!winner || winner.position !== 1) { return []; }
  let scale = feScale(event);
  if (scale === undefined && winner.pointsPublished) {
    if (winner.points === 25) { scale = 1; }
    if (winner.points === 12.5) { scale = 0.5; }
  }
  const totals = new Map<string, number>();
  const counts = new Map<string, number>();
  let partial = false;
  let eligible = 0;
  let expectedPosition = 1;
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    if (eligible >= 10) { break; }
    if (row.position !== expectedPosition ||
      (i + 1 < rows.length && rows[i + 1].position === row.position)) { partial = true; break; }
    expectedPosition++;
    if (/^(?:not classified|not started|disqualified|excluded|did not (?:start|qualify)|dns|dsq|dq|nc|dnq)$/i.test(row.result)) { continue; }
    if (row.positionText && row.positionText !== String(row.position)) { partial = true; break; }
    // The Wikipedia fallback stores the printed time or gap in the result field.
    if (!/^(?:classified|finished|(?:\d+:){1,2}\d{2}(?:\.\d{1,3})?|\+\s*\d+(?:\.\d+)?(?:\s+laps?)?)$/i.test(row.result)) { partial = true; break; }
    const make = fePowertrain(row.team, year);
    if (!make) { partial = true; break; }
    const count = counts.get(make) || 0;
    counts.set(make, count + 1);
    if (!trophy && count >= 2) { continue; }
    eligible++;
    if (count >= 2) { continue; }
    const place = trophy ? row.position : eligible;
    const base = scale === undefined ? undefined : (FE_FINISH[place - 1] || 0) * scale;
    if (base === undefined) { partial = true; continue; }
    totals.set(make, (totals.get(make) || 0) + base);
  }
  if (eligible < 10 && rows.length < 10) { partial = true; }
  for (const row of rows) {
    const make = fePowertrain(row.team, year);
    if (!make) {
      if (trophy && (row.polePoints || row.fastestLapPoints)) { partial = true; }
      continue;
    }
    if (!partial && !totals.has(make)) { totals.set(make, 0); }
    if (trophy) {
      const qualifying = event.qualifyingClassification?.find((q: SeriesClassificationRow): boolean =>
        q.number === row.number && q.drivers[0] === row.drivers[0]);
      const pole = row.polePoints ?? qualifying?.polePoints;
      if (pole === undefined || row.fastestLapPoints === undefined) { partial = true; }
      const bonus = (pole || 0) + (row.fastestLapPoints || 0);
      if (bonus) { totals.set(make, (totals.get(make) || 0) + bonus); }
    }
  }
  const awards: ManufacturerAward[] = [];
  totals.forEach((points: number, name: string): void => {
    awards.push({ name: name, points: points, group: '', partial: partial });
  });
  return awards;
}

