import { common } from '@kit.AbilityKit';
import { HistoryResult, HistoryRound } from '../domain/ChampionshipHistory';
import { DriverDirectory } from '../domain/DriverDirectory';
import { F1ResultsStore } from '../data/F1ResultsStore';
import { loadF1SeasonResults } from '../data/F1SeasonResults';
import { WidgetViewData } from './WidgetPresenter';

export function classifiedDriverRows(rows: HistoryResult[], name: string, id: string = ''): HistoryResult[] {
  const byId = id ? rows.filter(r => r.id === id) : [];
  if (byId.length || !name) { return byId; }
  const exact = rows.filter(r => r.name === name);
  const possible = exact.length ? exact : rows.filter(r => DriverDirectory.sameDriverName(name, r.name));
  const first = possible[0];
  return first && possible.every(r => r.name === first.name && (!first.id || !r.id || r.id === first.id)) ? possible : [];
}

export async function archiveStats(context: common.Context, view: WidgetViewData, poleEntries: Map<number,HistoryResult[]>, qualifyingLeaders: Map<number,HistoryResult>): Promise<boolean> {
  const year = view.resultSeason;
  if (!year) { return false; }
  let rounds: HistoryRound[] = [];
  await loadF1SeasonResults(context,String(year),false,season => { rounds = season.rounds; });
  if (view.resultThrough && !rounds.some(r => r.number === view.resultThrough && r.sessions.some(s => s.id === 'race' && s.rows.length))) {
    await loadF1SeasonResults(context,String(year),true,season => { rounds = season.rounds; });
  }
  try {
    const store = F1ResultsStore.getInstance();
    await store.initialize(context);
    for (const saved of await store.classifiedSessions(year)) {
      let round = rounds.find(r => r.number === saved.round);
      if (round && round.date && round.date !== saved.date) { continue; }
      if (!round) {
        round = { number: saved.round, date: saved.date, name: saved.raceName, sessions: [], standings: [] };
        rounds.push(round);
      }
      const known = round.sessions.find(s => s.id === saved.kind);
      if (known && known.rows.length >= saved.rows.length) { continue; }
      const rows = saved.rows.map((r): HistoryResult => ({ id: r.driverId, name: r.name, team: r.teamName || r.teamId,
        position: r.positionText || String(r.position || ''), points: r.points, q3: r.q3, status: r.status }));
      if (known) { known.rows = rows; }
      else { round.sessions.push({ id: saved.kind, title: saved.kind, rows: rows }); }
    }
  } catch { /* The season archive is also available on first launch. */ }
  for (const round of rounds) {
    const rows = round.sessions.find(s => s.id === 'qualifying')?.rows || [];
    const race = round.sessions.find(s => s.id === 'race')?.rows || [];
    const leaders = rows.filter(r => Number(r.position) === 1);
    if (leaders.length === 1 && (year >= 2023 || !round.sessions.some(s => s.id === 'sprint'))) {
      qualifyingLeaders.set(round.number, leaders[0]);
    }
    if (rows.length || race.length) { poleEntries.set(round.number, rows.concat(race)); }
  }
  const through = Math.max(view.resultThrough || 0,...rounds.filter(r => r.sessions.some(s => s.id === 'race' && s.rows.length)).map(r => r.number));
  view.resultThrough = through;
  const normalize = (s: string): string => s.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '');
  const target = normalize(view.resultDriverName || view.title || view.entityId);
  const identity = normalize(view.resultDriverId || view.entityId);
  const matchesTeam = (r: HistoryResult): boolean =>
    (!!target && normalize(r.team) === target) || normalize(r.team) === identity ||
      (identity === 'rb' && normalize(r.team) === 'racingbulls');
  let complete = true;
  let podiums = 0; let wins = 0; let scored = 0; let seen = false;
  if (year >= 2006 && view.kind === 'driver') {
    let q3 = 0;
    let allSegments = true;
    const lastQualifying = Math.max(through, ...Array.from(poleEntries.keys()));
    for (let n = 1; n <= lastQualifying; n++) {
      const qualifying = rounds.find(r => r.number === n)?.sessions.find(s => s.id === 'qualifying')?.rows || [];
      const hasTime = (row: HistoryResult): boolean => !!row.q3 && /[0-9]:[0-9]/.test(row.q3);
      const entrant = classifiedDriverRows(qualifying, view.resultDriverName || view.title || '', view.resultDriverId || view.entityId)[0];
      if (entrant && hasTime(entrant)) { q3++; }
      else if (!qualifying.some(hasTime) || (entrant && Number(entrant.position) > 0 && Number(entrant.position) <= 10)) {
        allSegments = false;
      }
    }
    if (q3 > 0 || (lastQualifying > 0 && allSegments)) { view.q3Count = q3; }
  }
  for (let n = 1; n <= through; n++) {
    const round = rounds.find(r => r.number === n);
    const rows = round?.sessions.find(s => s.id === 'race')?.rows || [];
    const finishes = view.kind === 'driver' ? classifiedDriverRows(rows, view.resultDriverName || view.title || '',
      view.resultDriverId || view.entityId) : rows.filter(matchesTeam);
    if (finishes.length) { seen = true; }
    for (let place = 1; place <= 3; place++) {
      const placed = rows.filter(r => Number(r.position) === place);
      const first = placed[0];
      // Historical classifications may credit several drivers in the same car.
      // An unexplained duplicate or a vacant place does not invalidate other places.
      if (!first || (placed.length > 1 && (!first.number || !placed.some(r => r.sharedCar) ||
        !placed.every(r => r.number === first.number && r.team === first.team)))) {
        complete = false;
        continue;
      }
      if (placed.some(r => finishes.includes(r))) {
        podiums++;
        if (place === 1) { wins++; }
      }
    }
    if (finishes.some(r => (r.points || 0) > 0)) { scored++; }
  }
  if (!seen) { return false; }
  if (complete || podiums > 0) { view.podiums = podiums; }
  if (complete) { view.wins = wins; }
  else if (wins > 0) { view.wins = Math.max(wins, view.wins ?? 0); }
  if (complete || scored > 0) { view.pointsFinishes = scored; }
  return true;
}
