import { DriverDirectory } from './DriverDirectory';
import { SeriesClassificationRow } from './SeriesMeeting';

function sameFinisher(a: SeriesClassificationRow, b: SeriesClassificationRow): boolean {
  return a.position > 0 && a.position === b.position &&
    (!a.number || !b.number || a.number === b.number) && a.drivers?.length === 1 && b.drivers?.length === 1 &&
    DriverDirectory.sameDriverName(a.drivers[0], b.drivers[0]);
}

// A change in winner or race distance makes the earlier leader gaps incomparable.
export function juniorRaceTiming(rows: SeriesClassificationRow[], timing: SeriesClassificationRow[]): SeriesClassificationRow[] {
  if (!timing.some(row => !!row.time || !!row.gap)) { return rows; }
  const winner = rows.find(row => row.position === 1);
  const reference = timing.find(row => row.position === 1);
  if (!winner || !reference || !sameFinisher(winner, reference) ||
    (winner.laps && reference.laps && winner.laps !== reference.laps)) { return rows; }
  const elapsed = winner.time || winner.gap;
  const measured = reference.time || reference.gap;
  if (elapsed && measured && elapsed !== measured) { return rows; }
  return rows.map((row: SeriesClassificationRow): SeriesClassificationRow => {
    if (row.gap && (row.position !== 1 || row.time)) { return row; }
    const source = timing.find(other => sameFinisher(row, other));
    if (!source || /\b(?:dnf|dns|dsq|dq|retired|ret|excluded)\b/i.test((row.result || '') + ' ' + (source.result || '')) ||
      row.laps && source.laps && row.laps !== source.laps || !source.gap && !source.time) { return row; }
    const filled = JSON.parse(JSON.stringify(row)) as SeriesClassificationRow;
    filled.gap = row.gap || source.gap;
    filled.time = row.time || source.time;
    if (filled.laps === null || filled.laps === undefined) { filled.laps = source.laps; }
    return filled;
  });
}
