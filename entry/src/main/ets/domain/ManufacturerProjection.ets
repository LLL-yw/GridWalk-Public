import { PointsSeason, PointsTrend } from './PointsTrend';
import { SeriesEvent } from './SeriesMeeting';
import { WidgetCompetitor } from '../forms/RegionalWidget';

export interface ManufacturerAward { name: string; group: string; points: number; partial?: boolean; }
export interface ManufacturerObservation { signature: string; day: string; }
export interface ManufacturerState {
  labels: Record<string, string>;
  observations: Record<string, ManufacturerObservation>;
}
interface RaceManufacturers { event: SeriesEvent; awards: ManufacturerAward[]; }

function makerName(name: string): string {
  const key = name.trim().toLowerCase().replace(/\s+/g, ' ');
  return key === 'mahindra racing' ? 'mahindra' : key;
}

function boardMatches(official: WidgetCompetitor[], totals: Map<string, number>): boolean {
  if (!official.length || !totals.size) { return false; }
  return official.every((r): boolean => (totals.get(makerName(r.name)) ?? 0) === r.points) &&
    Array.from(totals.entries()).every((pair): boolean => pair[1] === 0 || official.some((r): boolean => makerName(r.name) === pair[0]));
}

// Find the last round already covered by this manufacturer's table, independently of the drivers' table.
function manufacturerCutoff(races: RaceManufacturers[], official: WidgetCompetitor[], group: string,
  trend: PointsSeason | undefined, observation: ManufacturerObservation | undefined): number {
  const marker = official[0]?.throughEventId;
  if (marker && official.every((r): boolean => r.throughEventId === marker)) {
    const i = races.findIndex((r): boolean => r.event.id === marker);
    if (i >= 0) { return i; }
  }
  const table = trend && PointsTrend.table(trend, 'manufacturers', group);
  if (trend && table) {
    for (let i = trend.rounds.length - 1; i >= 0; i--) {
      const totals = new Map<string, number>();
      for (const line of table.rows) {
        const value = line.values[i];
        if (typeof value === 'number') { totals.set(makerName(line.name), value); }
      }
      if (boardMatches(official, totals)) {
        const index = races.findIndex((r): boolean => r.event.id === trend.rounds[i].id);
        if (index >= 0) { return index; }
      }
    }
  }
  const first = races[0]?.event;
  if (!first) { return 0; }
  if (first.round === 1 || first.id === trend?.rounds[0]?.id) {
    if (official.every((r): boolean => r.points === 0)) { return -1; }
    const totals = new Map<string, number>();
    for (let i = 0; i < races.length; i++) {
      const result = races[i].event.manufacturerPoints?.filter((a): boolean => a.group === group) || [];
      if (!official.every((r): boolean => result.some((a): boolean => makerName(a.name) === makerName(r.name)))) { break; }
      for (const a of result) { totals.set(makerName(a.name), (totals.get(makerName(a.name)) || 0) + a.points); }
      if (boardMatches(official, totals)) { return i; }
    }
  }
  const next = observation ? races.findIndex((r): boolean => r.event.date > observation.day) : -1;
  return next < 0 ? races.length : next - 1;
}

export function projectManufacturers(events: SeriesEvent[], competitors: WidgetCompetitor[], year: number,
  trend: PointsSeason | undefined, previous: ManufacturerState | undefined, now: number,
  calculate: (event: SeriesEvent, year: number) => ManufacturerAward[]): ManufacturerState {
  const state: ManufacturerState = { labels: {}, observations: {} };
  const races: RaceManufacturers[] = [];
  const groups = new Set<string>();
  for (const event of events) {
    if (event.status !== 'completed' || !event.date) { continue; }
    const awards = calculate(event, year).slice();
    for (const confirmed of event.manufacturerPoints || []) {
      const index = awards.findIndex((a): boolean => a.group === confirmed.group && makerName(a.name) === makerName(confirmed.name));
      if (index < 0) { awards.push(confirmed); } else { awards[index] = confirmed; }
    }
    awards.forEach((a): void => { groups.add(a.group); });
    races.push({ event: event, awards: awards });
  }
  races.sort((a,b): number => a.event.date.localeCompare(b.event.date) || a.event.round - b.event.round);
  competitors.filter((r): boolean => r.kind === 'manufacturers').forEach((r): void => { groups.add(r.group); });
  for (const group of Array.from(groups)) {
    const board = competitors.filter((r): boolean => r.kind === 'manufacturers' && r.group === group);
    const signature = JSON.stringify(board.map((r): string => JSON.stringify([r.id,r.points,r.throughEventId || ''])).sort());
    if (board.length) {
      const saved = previous?.observations[group];
      state.observations[group] = saved?.signature === signature ? saved :
        { signature: signature, day: new Date(now + 14 * 3600000).toISOString().slice(0,10) };
    }
    const cutoff = manufacturerCutoff(races, board, group, trend, state.observations[group]);
    const labels: string[] = [];
    let partial = false;
    for (const race of races.slice(cutoff + 1)) {
      const awards = race.awards.filter((a): boolean => a.group === group && !!a.name && Number.isFinite(a.points));
      if (!awards.length) { partial = true; continue; }
      if (board.some((r): boolean => !awards.some((a): boolean => makerName(a.name) === makerName(r.name)))) { partial = true; }
      for (const award of awards) {
        let row = board.find((r): boolean => makerName(r.name) === makerName(award.name));
        if (!row) {
          row = { id: JSON.stringify(['manufacturers',group,award.name]), name: award.name, group: group,
            kind: 'manufacturers', position: 0, points: 0 };
          board.push(row); competitors.push(row);
        }
        row.points += award.points;
        if (award.partial) { partial = true; }
      }
      labels.push(race.event.name);
    }
    if (!labels.length) { continue; }
    board.sort((a,b): number => b.points - a.points || a.position - b.position);
    board.forEach((r,i): void => {
      r.provisional = true;
      r.position = i && board[i-1].points === r.points ? board[i-1].position : i + 1;
    });
    state.labels[group] = (labels.length > 3 ? labels[0] + ' 至 ' + labels[labels.length - 1] + '（' + labels.length + ' 场）' : labels.join('、')) + (partial ? ' · 部分分值待确认' : '');
  }
  return state;
}
