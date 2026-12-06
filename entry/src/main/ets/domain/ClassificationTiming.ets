export type TimingKind = 'race' | 'sprint' | 'lap';

export interface TimingInput {
  position?: string | number;
  time?: string;
  gap?: string;
  laps?: number | null;
  status?: string;
  stages?: string[];
  stageLabels?: string[];
  group?: string;
}

export interface TimingGaps {
  interval?: string;
  leader: string;
  firstInStage?: boolean;
}

export interface TimingDisplay {
  clock: string;
  gaps: TimingGaps;
  stages?: TimingGaps[];
}

const UNKNOWN = '—';

export function classificationKind(key: string, label: string, qualifying: boolean): TimingKind {
  const name = key + ' ' + label;
  if (qualifying || /qualif|shootout|hyperpole|superpole|practice|warm[ -]?up|(?:^|[- ])fp\d|练习|排位|热身|测试|速度榜/i.test(name)) { return 'lap'; }
  return /sprint|冲刺|短程/i.test(name) ? 'sprint' : 'race';
}

// Use integer microseconds. IndyCar regularly publishes four decimal places.
function ticks(raw: string): number {
  const value = raw.trim().replace(/['’′]/g, ':').replace(',', '.');
  if (!/^\d+(?::[0-5]?\d){0,2}(?:\.\d{1,6})?$/.test(value)) { return NaN; }
  return Math.round(value.split(':').reduce((total: number, part: string): number => total * 60 + Number(part), 0) * 1000000);
}

function precision(raw: string): number {
  return Math.max(3, (raw.match(/[.,](\d+)$/)?.[1] || '').length);
}

function delta(value: number, digits: number): string {
  return Number.isFinite(value) && value >= 0 ? '+' + (value / 1000000).toFixed(digits) : UNKNOWN;
}

function missing(kind: TimingKind): TimingGaps {
  return { interval: kind === 'race' ? undefined : UNKNOWN, leader: UNKNOWN };
}

function excluded(row: TimingInput): boolean {
  return /\b(?:dnf|dns|dsq|dq|dnc|nc|ret|retired|disqualified|not classified|did not (?:start|finish)|withdrawn|excluded)\b|退赛|取消资格|未完赛/i.test(row.status || '') ||
    !Number.isInteger(Number(row.position)) || Number(row.position) < 1;
}

interface RaceClock {
  offset: number;
  lapsDown: number;
  digits: number;
}

function raceClock(row: TimingInput, winner: TimingInput | undefined): RaceClock {
  const gap = (row.gap || '').trim();
  const time = (row.time || '').trim();
  const base = (winner?.time || winner?.gap || '').trim();
  const result: RaceClock = { offset: NaN, lapsDown: NaN, digits: precision(gap || time) };
  if (excluded(row)) { return result; }
  if (Number(row.position) === 1) { return { offset: 0, lapsDown: 0, digits: 3 }; }
  const laps = (gap.match(/^\+?\s*(\d+)\s*(?:laps?|圈)$/i) ||
    (row.status || '').trim().match(/^\+\s*(\d+)\s*laps?$/i) || time.match(/^\+?\s*(\d+)\s*laps?$/i));
  if (laps) { result.lapsDown = Number(laps[1]); }
  else if (/^(?:|ok|running|finished|classified|lapped|暂定成绩)$/i.test(row.status || '') &&
    typeof winner?.laps === 'number' && typeof row.laps === 'number' && winner.laps > row.laps) {
    result.lapsDown = winner.laps - row.laps;
  }
  if (result.lapsDown > 0) { return result; }
  const official = ticks(gap.replace(/^\+\s*/, ''));
  if (Number.isFinite(official)) { result.offset = official; }
  else if (time.startsWith('+')) { result.offset = ticks(time.slice(1)); result.digits = precision(time); }
  else if (base && time) {
    result.offset = ticks(time) - ticks(base);
    result.digits = Math.max(precision(time), precision(base));
  }
  if (Number.isFinite(result.offset) && result.offset >= 0) { result.lapsDown = 0; }
  return result;
}

function separation(current: RaceClock, reference?: RaceClock): string {
  if (!reference) { return UNKNOWN; }
  const laps = current.lapsDown - reference.lapsDown;
  if (laps > 0) { return '+' + laps + ' 圈'; }
  return delta(current.offset - reference.offset, Math.max(current.digits, reference.digits));
}

interface StageLap {
  row: number;
  time: string;
  value: number;
  stage: number;
  label: string;
}

function singleLaps(rows: TimingInput[], displays: TimingDisplay[]): void {
  const winner = rows.find((row: TimingInput): boolean => Number(row.position) === 1 && !excluded(row));
  const best = ticks(winner?.time || '');
  const offsets = new Map<number, number>();
  const digits = new Map<number, number>();
  rows.forEach((row: TimingInput, i: number): void => {
    const rank = Number(row.position);
    const time = (row.time || '').trim();
    const gap = (row.gap || (time.startsWith('+') ? time : '')).trim().replace(/^\+\s*/, '');
    const lap = ticks(time);
    displays[i].clock = lap > 0 || /\bmph$/i.test(time) ? time : UNKNOWN;
    if (excluded(row)) { return; }
    const official = ticks(gap);
    const offset = rank === 1 ? 0 : Number.isFinite(official) ? official : lap > 0 && best > 0 ? lap - best : NaN;
    offsets.set(rank, offset);
    const places = Number.isFinite(official) ? precision(gap) : Math.max(precision(time), precision(winner?.time || ''));
    digits.set(rank, places);
    if (displays[i].clock === UNKNOWN && best > 0 && rank > 1 && Number.isFinite(official)) {
      const seconds = (best + official) / 1000000;
      const decimals = Math.max(places, precision(winner?.time || ''));
      displays[i].clock = Math.floor(seconds / 60) + ':' + (seconds % 60).toFixed(decimals).padStart(decimals + 3, '0');
    }
    if (rank > 1) { displays[i].gaps.leader = delta(offset, places); }
  });
  rows.forEach((row: TimingInput, i: number): void => {
    const rank = Number(row.position);
    const prev = offsets.get(rank - 1);
    const current = offsets.get(rank);
    if (prev !== undefined && current !== undefined && !excluded(row)) {
      displays[i].gaps.interval = delta(current - prev, Math.max(digits.get(rank) || 3, digits.get(rank - 1) || 3));
    }
  });
}

export function classificationTiming(rows: TimingInput[], kind: TimingKind): TimingDisplay[] {
  const displays = rows.map((): TimingDisplay => ({ clock: '', gaps: missing(kind) }));
  if (kind !== 'lap') {
    const winner = rows.find((row: TimingInput): boolean => Number(row.position) === 1 && !excluded(row));
    const byRank = new Map<number, RaceClock>();
    const clocks = rows.map((row: TimingInput): RaceClock => raceClock(row, winner));
    rows.forEach((row: TimingInput, i: number): void => { byRank.set(Number(row.position), clocks[i]); });
    rows.forEach((row: TimingInput, i: number): void => {
      const rank = Number(row.position);
      if (rank === 1 && !excluded(row)) {
        const elapsed = row.time || row.gap || '';
        displays[i].clock = ticks(elapsed) > 0 ? elapsed : '';
        return;
      }
      displays[i].gaps.leader = separation(clocks[i], { offset: 0, lapsDown: 0, digits: 3 });
      if (kind === 'sprint') { displays[i].gaps.interval = separation(clocks[i], byRank.get(rank - 1)); }
    });
    return displays;
  }

  if (!rows.some((row: TimingInput): boolean => !!row.stages?.length)) {
    singleLaps(rows, displays);
    return displays;
  }
  // All entrants in a segment count, including those who advanced beyond it.
  const segments = new Map<string, StageLap[]>();
  const lastStage = rows.map((): number => -1);
  rows.forEach((row: TimingInput, i: number): void => {
    const stages = row.stages || [];
    const split = stages.length > 0;
    const times = split ? stages : [row.time || ''];
    displays[i].clock = split ? UNKNOWN : (row.time || UNKNOWN);
    if (split) { displays[i].stages = times.map((): TimingGaps => missing('lap')); }
    times.forEach((time: string, stage: number): void => {
      const value = ticks(time);
      if (!(value > 0) || excluded(row)) { return; }
      const label = row.stageLabels?.[stage] || '';
      const id = label === '小组' ? label + ':' + (row.group || 'unknown-' + i) : label;
      const laps = segments.get(id) || [];
      laps.push({ row: i, time: time, value: value, stage: stage, label: label });
      segments.set(id, laps);
    });
  });
  segments.forEach((laps: StageLap[]): void => {
    laps.sort((a: StageLap, b: StageLap): number => a.value - b.value || a.row - b.row);
    laps.forEach((lap: StageLap, i: number): void => {
      const first = laps[0];
      const prior = laps[i - 1];
      const gaps: TimingGaps = {
        firstInStage: i === 0,
        interval: prior ? delta(lap.value - prior.value, Math.max(precision(lap.time), precision(prior.time))) : UNKNOWN,
        leader: i ? delta(lap.value - first.value, Math.max(precision(lap.time), precision(first.time))) : UNKNOWN
      };
      const display = displays[lap.row];
      if (display.stages) { display.stages[lap.stage] = gaps; }
      if (lap.stage > lastStage[lap.row]) {
        lastStage[lap.row] = lap.stage;
        display.clock = (lap.label ? lap.label + ' ' : '') + lap.time;
        display.gaps = gaps;
      }
    });
  });
  return displays;
}
