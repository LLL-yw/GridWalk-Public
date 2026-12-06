type EvidenceFields = Record<string, Object>;

interface EvidenceEvent {
  id: string;
  date: string;
  status: string;
  classification: EvidenceFields[];
}

interface EvidenceTable {
  table: string;
  className?: string;
  throughEventId?: string;
  rows: EvidenceFields[];
}

export interface EvidenceSeason {
  series: string;
  season: number;
  seasonNumber?: number;
  source?: string;
  events: EvidenceEvent[];
  standings?: EvidenceTable[];
}

const FINISH_FIELDS: string[] = ['number', 'position', 'positionText', 'drivers', 'team', 'className', 'result', 'laps', 'gap', 'time'];
const SCORE_FIELDS: string[] = ['manufacturerPoints', 'manufacturerPointsSource', 'wecRaceHours', 'wecPointsFactor',
  'wecHyperpoleOrder', 'wecHyperpoleSource', 'indyEnginePlaces', 'indyPoleNumber', 'indy500',
  'indyDayOneLeaderNumber', 'indyMileageAwards', 'scheduledLaps', 'greenFlagLaps', 'shortened'];
const ENTRY_FIELDS: string[] = ['engineManufacturer', 'indyEngineEligible', 'wecSeasonEntry', 'wecEligibleDrivers'];
const RESULT_BONUSES: string[] = ['grid', 'points', 'driverPoints', 'roundPoints', 'polePoints', 'fastestLapPoints', 'otherPoints', 'bonusPoints'];

function differentWhenPresent(a: EvidenceFields, b: EvidenceFields, fields: string[]): boolean {
  return fields.some((key: string): boolean => a[key] !== undefined && b[key] !== undefined &&
    JSON.stringify(a[key]) !== JSON.stringify(b[key]));
}

function sameManufacturerFinish(previous: EvidenceEvent, incoming: EvidenceEvent): boolean {
  if (!previous.id || previous.id !== incoming.id || !previous.date || previous.date !== incoming.date ||
    previous.status !== 'completed' || incoming.status !== 'completed' || !previous.classification?.length ||
    previous.classification.length !== incoming.classification?.length ||
    differentWhenPresent(previous as Object as EvidenceFields, incoming as Object as EvidenceFields, SCORE_FIELDS)) { return false; }
  return previous.classification.every((a: EvidenceFields, i: number): boolean => {
    const b = incoming.classification[i];
    return !!a['number'] && Array.isArray(a['drivers']) && !!(a['drivers'] as string[]).length &&
      FINISH_FIELDS.every((key: string): boolean => JSON.stringify(a[key]) === JSON.stringify(b[key])) &&
      !differentWhenPresent(a, b, ENTRY_FIELDS) && !differentWhenPresent(a, b, RESULT_BONUSES);
  });
}

function fillAbsent(previous: EvidenceFields, incoming: EvidenceFields, fields: string[]): boolean {
  let changed = false;
  for (const key of fields) {
    if (incoming[key] === undefined && previous[key] !== undefined) { incoming[key] = previous[key]; changed = true; }
  }
  return changed;
}

function fillManufacturerRace(before: EvidenceEvent, after: EvidenceEvent): boolean {
  let changed = fillAbsent(before as Object as EvidenceFields, after as Object as EvidenceFields, SCORE_FIELDS);
  for (let i = 0; i < before.classification.length; i++) {
    if (fillAbsent(before.classification[i], after.classification[i], ENTRY_FIELDS)) { changed = true; }
  }
  return changed;
}

export function retainManufacturerRace(previous: Object, incoming: Object): boolean {
  const before = previous as EvidenceEvent;
  const after = incoming as EvidenceEvent;
  return sameManufacturerFinish(before, after) && fillManufacturerRace(before, after);
}

function standingSignature(table: EvidenceTable): string {
  return JSON.stringify(table.rows.map((r: EvidenceFields): string =>
    JSON.stringify([r['position'], r['name'], r['points']])).sort());
}

export function restoreManufacturerEvidence(previous: EvidenceSeason, incoming: EvidenceSeason,
  reviewed?: (id: string) => boolean): boolean {
  if (!['wec', 'fe', 'indycar'].includes(previous.series) || previous.series !== incoming.series ||
    previous.season !== incoming.season || previous.seasonNumber !== incoming.seasonNumber ||
    !previous.source || previous.source !== incoming.source) { return false; }
  let changed = false;
  const matched = new Set<string>();
  for (const event of incoming.events) {
    if (reviewed?.(event.id)) { continue; }
    const prior = previous.events.find((e: EvidenceEvent): boolean => e.id === event.id);
    if (prior && sameManufacturerFinish(prior, event)) {
      matched.add(event.id);
      if (fillManufacturerRace(prior, event)) { changed = true; }
    }
  }
  for (const table of previous.standings || []) {
    if (table.table !== 'manufacturers' || !table.rows?.length || !table.throughEventId || !matched.has(table.throughEventId)) { continue; }
    const cutoff = previous.events.find((e: EvidenceEvent): boolean => e.id === table.throughEventId);
    // Both seasons must describe the same completed races through the checkpoint.
    if (!cutoff || previous.events.concat(incoming.events).some((e: EvidenceEvent): boolean =>
      e.status === 'completed' && (!e.date || e.date <= cutoff.date) && !matched.has(e.id))) { continue; }
    const board = incoming.standings?.find((t: EvidenceTable): boolean =>
      t.table === table.table && (t.className || '') === (table.className || ''));
    if (!board) {
      if (!incoming.standings) { incoming.standings = []; }
      incoming.standings.push(table);
      changed = true;
    } else if (board.throughEventId === undefined && Array.isArray(board.rows) && standingSignature(board) === standingSignature(table)) {
      board.throughEventId = table.throughEventId;
      changed = true;
    }
  }
  return changed;
}
