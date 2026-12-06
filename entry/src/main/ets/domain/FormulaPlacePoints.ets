export interface FormulaRaceDistance {
  scheduledLaps?: number;
  completedLaps?: number;
  greenLaps?: number;
  shortened?: boolean;
}

// FIA F1 General Provisions A2.2 and F2/F3 Sporting Regulations 6.3–6.5.
const GRAND_PRIX: number[][] = [
  [6, 4, 3, 2, 1], [13, 10, 8, 6, 5, 4, 3, 2, 1],
  [19, 14, 12, 10, 8, 6, 4, 3, 2, 1], [25, 18, 15, 12, 10, 8, 6, 4, 2, 1]
];
const JUNIOR_SPRINT: number[][] = [[3, 2, 1], [5, 4, 3, 2, 1], [8, 7, 6, 5, 4, 3, 2, 1]];
const F1_SPRINT: number[] = [8, 7, 6, 5, 4, 3, 2, 1];
const F2_SPRINT: number[] = [10, 8, 6, 5, 4, 3, 2, 1];
const F3_SPRINT: number[] = [10, 9, 8, 7, 6, 5, 4, 3, 2, 1];

function distanceBand(distance?: FormulaRaceDistance): number | undefined {
  const laps = distance?.completedLaps;
  const scheduled = distance?.scheduledLaps;
  const green = distance?.greenLaps;
  if ((laps !== undefined && (!Number.isInteger(laps) || laps < 0)) ||
    (scheduled !== undefined && (!Number.isInteger(scheduled) || scheduled < 1)) ||
    (green !== undefined && (!Number.isInteger(green) || green < 0))) { return undefined; }
  if ((laps !== undefined && laps < 2) || (green !== undefined && green < 2)) { return -1; }
  if (scheduled === undefined || laps === undefined) { return distance?.shortened ? undefined : 3; }
  const ratio = laps / scheduled;
  return ratio >= 0.75 ? 3 : ratio >= 0.5 ? 2 : ratio >= 0.25 ? 1 : 0;
}

/** Only called for published classifications. Ordinary-distance estimates are superseded by later race evidence. */
export function formulaPlacePoints(series: string, year: number, session: string, position: string | number,
  status: string = '', distance?: FormulaRaceDistance, tied: number = 1): number | undefined {
  if (year < 2025 || year > 2026 || !['F1', 'F2', 'F3'].includes(series)) { return undefined; }
  const sprint = series === 'F1' ? session === 'sprint' : /^sprint-race(?:-(?:[12]|ii?))?$/.test(session);
  const main = series === 'F1' ? session === 'race' : /^feature-race(?:-(?:[12]|ii?))?$/.test(session);
  if (!main && !sprint) { return undefined; }
  const place = String(position).trim();
  if (/^(?:DNS|DSQ|DQ|EX|NC|DNQ|WD|D|N|W|not classified|excluded|disqualified|did not (?:start|qualify))$/i.test(status.trim()) ||
    /^(?:DNS|DNF|DSQ|DQ|NC|DNQ|WD|D|N|R|W)$/i.test(place)) { return 0; }
  if (!/^[1-9]\d*$/.test(place) || !Number.isInteger(tied) || tied < 1) { return undefined; }
  const band = distanceBand(distance);
  if (band === undefined) { return undefined; }
  if (band < 0 || (series === 'F1' && sprint && band < 2)) { return 0; }
  let scale: number[] = GRAND_PRIX[band];
  if (sprint) {
    scale = series === 'F1' ? F1_SPRINT : band < 3 ? JUNIOR_SPRINT[band] : series === 'F2' ? F2_SPRINT : F3_SPRINT;
  }
  const first = Number(place) - 1;
  let total = 0;
  for (let offset = first; offset < Math.min(first + tied, scale.length); offset++) { total += scale[offset]; }
  return total / tied;
}
