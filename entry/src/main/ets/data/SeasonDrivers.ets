import { ManufacturerState, projectManufacturers } from '../domain/ManufacturerProjection';
import { feManufacturerAwards } from '../domain/FeManufacturerPoints';
import { indyManufacturerAwards } from '../domain/IndyManufacturerPoints';
import { wecManufacturerAwards } from '../domain/WecManufacturerPoints';
import { PointsSeason, PointsTrend } from '../domain/PointsTrend';
import { RaceAward, ScoringSession, projectSessions, juniorSessionKey } from '../domain/ProvisionalPoints';
import { FiaSheetStamp, juniorEventRevision, juniorFiaRevision, newerJuniorFia } from '../domain/JuniorFiaRevision';
import { formulaPlacePoints, FormulaRaceDistance } from '../domain/FormulaPlacePoints';
import { regionalPlaceAwards } from '../domain/RegionalPlacePoints';
import { wecPlaceAwards } from '../domain/WecPlacePoints';
import { SeriesEvent } from '../domain/SeriesMeeting';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { DriverDirectory, DriverEntry, DirectoryDriver, RankedDriver } from '../domain/DriverDirectory';
import { ChampionshipHistory } from '../domain/ChampionshipHistory';
import { JuniorStandings } from '../domain/JuniorStandings';
import { SeasonWindow } from '../domain/SeasonWindow';
import { F1Store } from './F1Store';
import { JuniorStandingsRepository } from './JuniorStandingsRepository';
import { RegionalWidget, WidgetCompetitor } from '../forms/RegionalWidget';
import { SeriesMeetingCache } from './SeriesMeetingCache';
import { JuniorRoster } from './JuniorRoster';
import { ResultUpdates } from './ResultUpdates';
import { PrivacyAccess } from '../common/PrivacyAccess';

interface SessionEntry { number?: string; position: string; status?: string; laps?: string; polePoints?: number; racePoints?: number; teamKey?: string; driverId?: string; drivers: string; team: string; group: string; }
interface SessionSheet extends FiaSheetStamp { distance?: FormulaRaceDistance; date?: string; sessionKey?: string; round?: number; rows: SessionEntry[]; label: string; source: string; }
interface OfficialObservation { totals: string; day: string; }
export interface SeasonRoster { wecEntries?: WidgetCompetitor[]; manufacturers?: ManufacturerState; observation?: OfficialObservation; drivers: DirectoryDriver[]; teams: WidgetCompetitor[]; projection: string; participating?: boolean; }

export class SeasonDrivers {
  static onChanged?: (series: string, year: number, roster: SeasonRoster) => void;
  private static pending: Map<string, Promise<SeasonRoster>> = new Map();

  static competitor(r: DirectoryDriver): WidgetCompetitor {
    return { id: r.id, kind: 'drivers', group: r.group, name: r.name, position: r.score?.position || 0,
      points: r.score?.points || 0, pending: !r.score, positionLabel: r.score?.positionLabel, provisional: r.score?.provisional, team: r.team, number: r.number, color: r.color, aliases: r.aliases };
  }

  static async cached(context: common.Context, series: string, year: number): Promise<DirectoryDriver[]> {
    return (await SeasonDrivers.cachedRoster(context, series, year)).drivers;
  }

  static async cachedRoster(context: common.Context, series: string, year: number): Promise<SeasonRoster> {
    const record = await SeriesMeetingCache.read(context, 'driver-directory/1/' + series + '/' + year);
    if (!record) { return { drivers: [], teams: [], projection: '' }; }
    if (record.body.startsWith('[')) { return { drivers: JSON.parse(record.body) as DirectoryDriver[], teams: [], projection: '' }; }
    return JSON.parse(record.body) as SeasonRoster;
  }

  private static viewed: Map<string, number> = new Map();

  static async onVisit(context: common.Context, series: string, year: number, network: boolean,
    show: (roster: SeasonRoster) => void): Promise<void> {
    const scope = series + '/' + year;
    let local: SeasonRoster | undefined;
    try { local = await SeasonDrivers.cachedRoster(context, series, year); } catch { /* Rebuild an unavailable cache. */ }
    const usable = !!local && (local.drivers.length > 0 || local.teams.length > 0);
    if (local && usable) { show(local); }
    const age = Date.now() - (SeasonDrivers.viewed.get(scope) || 0);
    if (usable && (!network || (age >= 0 && age < 60000))) { return; }
    const next = await SeasonDrivers.read(context, series, year, network);
    if (next.drivers.length || next.teams.length) {
      show(next);
      if (network && PrivacyAccess.networkAllowed()) { SeasonDrivers.viewed.set(scope, Date.now()); }
    }
  }

  static read(context: common.Context, series: string, year: number, network: boolean = false): Promise<SeasonRoster> {
    const scope = series + '/' + year + '/';
    const key = scope + String(network);
    const live = SeasonDrivers.pending.get(scope + 'true');
    const existing = live || SeasonDrivers.pending.get(key);
    if (existing) { return existing; }
    const local = SeasonDrivers.pending.get(scope + 'false');
    const collect = (): Promise<SeasonRoster> => SeasonDrivers.collect(context, series, year, network && PrivacyAccess.networkAllowed());
    const operation = local ? local.then(collect, collect) : collect();
    SeasonDrivers.pending.set(key, operation);
    operation.then((): void => { SeasonDrivers.pending.delete(key); }, (): void => { SeasonDrivers.pending.delete(key); });
    return operation;
  }

  private static constructorKey(name: string): string {
    const chassis = name.toLowerCase().split(/:| [–—] /)[0].replace(/ f1 team$/, '').replace(/[^a-z0-9]/g, '');
    return chassis === 'racingbulls' ? 'rb' : chassis;
  }

  private static teamProjection(series: string, teams: WidgetCompetitor[], applied: ScoringSession[], firstRound: boolean = false): void {
    if (!applied.length) { return; }
    if (!teams.length && firstRound) {
      for (const session of applied) {
        for (const award of session.awards) {
          if (award.team && !teams.some((t): boolean => t.name === award.team)) {
            teams.push({ id: award.team, name: award.team, group: '', kind: 'teams', points: 0, position: 0 });
          }
        }
      }
    }
    const gains = new Map<string, number>();
    for (const s of applied) {
      for (const a of s.awards) {
        if (!a.points) { continue; }
        const key = a.team.trim().toLowerCase();
        const row = teams.find((t: WidgetCompetitor): boolean => t.name.toLowerCase() === key || t.id === key || !!t.aliases?.includes(a.team) ||
          (!!a.teamRef && (t.id === a.teamRef || !!t.aliases?.includes(a.teamRef))) ||
          (series === 'F1' && SeasonDrivers.constructorKey(t.id) === SeasonDrivers.constructorKey(key)));
        if (!row) { return; }
        gains.set(row.id, (gains.get(row.id) || 0) + a.points);
      }
    }
    if (!gains.size) { return; }
    teams.forEach((t: WidgetCompetitor): void => { t.points += gains.get(t.id) || 0; t.provisional = true; });
    teams.sort((a: WidgetCompetitor, b: WidgetCompetitor): number => b.points - a.points || a.position - b.position);
    teams.forEach((t: WidgetCompetitor, i: number): void => { t.position = i && t.points === teams[i-1].points ? teams[i-1].position : i+1; });
  }

  private static raceAwards(series: string, year: number, event: SeriesEvent): RaceAward[] {
    if (series === 'WEC') { return wecPlaceAwards(event, year); }
    if (series === 'FE' || series === 'IndyCar') { return regionalPlaceAwards(series, year, event); }
    const awards: RaceAward[] = [];
    const session = juniorSessionKey(event.round, event.id.split(':').pop() || '').split('/')[1];
    const distance: FormulaRaceDistance = event.distance || { scheduledLaps: event.scheduledLaps, greenLaps: event.greenFlagLaps,
      completedLaps: event.classification.find((r): boolean => r.position === 1)?.laps ?? undefined, shortened: event.shortened };
    for (const r of event.classification) {
      if (r.drivers.length !== 1) { continue; }
      const place = r.positionText || r.position;
      const points = r.pointsPublished ? r.points : formulaPlacePoints(series, year, session, place, r.result, distance,
        event.classification.filter((other): boolean => (other.positionText || other.position) === place).length);
      if (points !== undefined) { awards.push({ name: r.drivers[0], team: r.team, group: '', points: points, finish: String(place), knownDistance: !!distance.scheduledLaps && distance.completedLaps !== undefined,
        standardDistance: !distance.scheduledLaps || distance.completedLaps === undefined, estimated: !r.pointsPublished }); }
    }
    return awards;
  }

  private static afterOfficial(series: string, year: number, events: SeriesEvent[], rows: DirectoryDriver[]): SeriesEvent[] {
    const races = events.filter((e: SeriesEvent): boolean => e.status === 'completed')
      .sort((a: SeriesEvent, b: SeriesEvent): number => a.date.localeCompare(b.date) || a.round - b.round);
    if (!races.length || !races.every((e: SeriesEvent): boolean => !!e.date)) { return []; }
    const ranked = rows.filter((r: DirectoryDriver): boolean => !!r.score);
    // At the start of a new season the first classified round establishes the zero baseline.
    if (!ranked.some((r: DirectoryDriver): boolean => !!r.score?.points)) {
      return races[0].round === 1 ? races : [];
    }
    const sums = new Map<string,number>();
    for (let i = 0; i < races.length; i++) {
      const awards = SeasonDrivers.raceAwards(series, year, races[i]);
      if (!awards.length) { return []; }
      for (const a of awards) {
        const row = DriverDirectory.match(rows, a.group, a.name);
        if (!row) { return []; }
        sums.set(row.id, (sums.get(row.id) || 0) + a.points);
      }
      if (rows.every((r: DirectoryDriver): boolean => (sums.get(r.id) || 0) === (r.score?.points || 0))) {
        return races.slice(i + 1);
      }
    }
    return [];
  }

  private static checkpoint(trend: PointsSeason, rows: DirectoryDriver[], index: number): boolean {
    const verified = new Set<string>();
    for (const table of trend.tables) {
      if (table.kind !== 'drivers') { continue; }
      for (const line of table.rows) {
        const total = line.values[index];
        if (total === null) { continue; }
        const driver = DriverDirectory.match(rows, table.className || '', line.name);
        if (!driver?.score || driver.score.points !== total) { return false; }
        verified.add(driver.id);
      }
    }
    return verified.size > 0 && rows.every((r: DirectoryDriver): boolean => !r.score?.points || verified.has(r.id));
  }

  private static wecArchiveAwards(trend: PointsSeason, id: string): RaceAward[] {
    const index = trend.rounds.findIndex((r): boolean => r.id === id);
    if (index < 0) { return []; }
    const awards: RaceAward[] = [];
    for (const table of trend.tables) {
      if (table.kind !== 'drivers' || !table.source?.startsWith('https://www.fia.com/')) { continue; }
      for (const line of PointsTrend.rows(trend, 'drivers', table.className)) {
        const total = line.values[index];
        if (total === null) { continue; }
        const before = index ? line.values[index - 1] : 0;
        if (before === null && line.values.slice(0, index).some((v): boolean => v !== null)) { return []; }
        const change = total - (before || 0);
        if (change < 0) { return []; }
        awards.push({ name: line.name, group: table.className, points: change, team: '' });
      }
    }
    return awards;
  }

  private static async collect(context: common.Context, series: string, year: number, network: boolean): Promise<SeasonRoster> {
    const started = Date.now();
    const saved = await SeasonDrivers.cachedRoster(context, series, year);
    const prior = saved.drivers;
    const label = RegionalWidget.label(series, year);
    const slug = series.toLowerCase();
    const ranked: RankedDriver[] = [];
    const entries: DriverEntry[] = [];
    let teams: WidgetCompetitor[] = [];
    let wecEntries = saved.wecEntries;
    let covered: string[] | undefined = undefined;
    let baseline = -1;
    let historyRound = -1;
    let historyScores: RankedDriver[] = [];
    const byRound = new Map<number, RankedDriver[]>();
    let historyTeams: WidgetCompetitor[] = [];
    let classified: SeriesEvent[] = [];
    let manufacturerTrend: PointsSeason | undefined = undefined;
    let verifiedTrend: PointsSeason | undefined = undefined;
    let observation: OfficialObservation | undefined = undefined;
    let feTeamBaseline = false;
    const scoring = new Map<string, ScoringSession>();
    let raw = '{}';
    const f1 = series === 'F1';
    try {
      const file = f1 ? 'racing-history/f1-' : 'practice-archive/' + slug + '-';
      raw = new util.TextDecoder().decodeToString(await context.resourceManager.getRawFileContent(file + label + '.json'));
    } catch { /* A new season can begin before a baseline ships. */ }
    const finalPoles = new Set<string>();
    const ingest = (body: string): void => {
    let reviewedSheets: string[] = [];
      if (f1) {
        const history = ChampionshipHistory.read(body, 'F1', label);
        for (const round of history.rounds) {
          const table = round.standings.find((t): boolean => t.title === '车手');
          if (table && round.number >= historyRound) {
            historyRound = round.number;
            const constructors = round.standings.find((t): boolean => t.title === '车队');
            historyTeams = (constructors?.rows || []).map((r): WidgetCompetitor => ({ id: r.id, name: r.name,
              group: '', kind: 'teams', position: Number(r.position) || 0, positionLabel: /^\d+$/.test(r.position) ? undefined : r.position, points: r.points }));
            historyScores = table.rows.map((r): RankedDriver => ({ id: r.id, name: r.name, points: r.points, position: Number(r.position) || 0, positionLabel: /^\d+$/.test(r.position) ? undefined : r.position }));
            byRound.set(round.number, historyScores);
          }
          for (const s of round.sessions) {
            if (s.id === 'race' || s.id === 'sprint') {
              const awards: RaceAward[] = [];
              for (const r of s.rows) {
                const points = Number.isFinite(r.points) ? r.points : formulaPlacePoints(series, year, s.id, r.position,
                  r.status || '', s.distance, s.rows.filter((other): boolean => other.position === r.position).length);
                if (points !== undefined) { awards.push({ name: r.name, team: r.team, group: '', points: points,
                  standardDistance: !s.distance?.scheduledLaps || s.distance.completedLaps === undefined, estimated: !Number.isFinite(r.points) }); }
              }
              const key = round.number + '/' + s.id;
              scoring.set(key, { id: key, round: round.number, label: s.title, awards: awards });
            }
            for (const r of s.rows) { entries.push({ name: r.name, team: r.team, number: r.number, date: round.date }); }
          }
        }
        return;
      }
      const events = JSON.parse(body) as Record<string, SessionSheet[]>;
      for (const id of Object.keys(events)) {
        for (const sheet of events[id]) {
          if ((series === 'F2' || series === 'F3') && sheet.round && sheet.sessionKey &&
            /^feature-race(?:-[12])?(?:-provisional)?-pole$/.test(sheet.sessionKey) && sheet.rows.length === 1 &&
            sheet.rows[0].polePoints === 2 && sheet.source.startsWith('https://www.fia.com/system/files/decision-document/')) {
            const pole = sheet.rows[0];
            const provisional = sheet.sessionKey.endsWith('-provisional-pole');
            const key = juniorSessionKey(sheet.round, sheet.sessionKey.replace('-provisional-pole', '-pole'));
            if (provisional && finalPoles.has(key)) { continue; }
            if (!provisional) { finalPoles.add(key); }
            scoring.set(key, { id: key, round: sheet.round, label: sheet.label,
              awards: [{ name: pole.drivers, group: '', team: pole.team, points: 2 }] });
          }
          if ((series === 'F2' || series === 'F3') && sheet.round && sheet.sessionKey &&
            /^(feature|sprint)-race(?:-[12])?$/.test(sheet.sessionKey)) {
            const key = juniorSessionKey(sheet.round, sheet.sessionKey);
            const awards: RaceAward[] = [];
            for (const r of sheet.rows) {
              const points = Number.isFinite(r.racePoints) ? r.racePoints : formulaPlacePoints(series, year, sheet.sessionKey,
                r.position, r.status || '', sheet.distance, sheet.rows.filter((other): boolean => other.position === r.position).length);
              if (points !== undefined) { awards.push({ name: r.drivers, team: r.team, teamRef: r.teamKey, group: '', points: points, finish: r.position, knownDistance: !!sheet.distance?.scheduledLaps && sheet.distance.completedLaps !== undefined,
                standardDistance: !sheet.distance?.scheduledLaps || sheet.distance.completedLaps === undefined, estimated: !Number.isFinite(r.racePoints) }); }
            }
            const prior = scoring.get(key);
            const revision = sheet.fiaDocument ? juniorFiaRevision('practice/' + slug + '/' + label, id, sheet) : undefined;
            const reviewed = reviewedSheets.includes(id);
            if (reviewed || !prior?.reviewed && (!prior?.fiaRevision || (revision && newerJuniorFia(revision, prior.fiaRevision)))) {
              scoring.set(key, { id: key, round: sheet.round, label: sheet.label, awards: awards, fiaRevision: revision, reviewed: reviewed });
            }
          }
          for (const row of sheet.rows) {
            for (const name of row.drivers.split(/\s*\/\s*/)) { entries.push({ name: name, ref: row.driverId, number: row.number, date: sheet.date, team: row.team, group: series === 'WEC' ? row.group : '' }); }
          }
        }
      }
    };
    let effective = raw;
    try {
      await ResultUpdates.load(context, (f1 ? 'history/' : 'practice/') + slug + '/' + label, raw, network,
        (body: string, reviewed: string[] = []): void => { effective = body; reviewedSheets = reviewed; }, (body: string): boolean => {
          if (f1) { return ChampionshipHistory.read(body, 'F1', label).rounds.length > 0; }
          const events = JSON.parse(body) as Record<string, SessionSheet[]>;
          return Object.keys(events).every((id: string): boolean => Array.isArray(events[id]) &&
            events[id].every((s: SessionSheet): boolean => !!s.label && s.source.startsWith('https://') && Array.isArray(s.rows) &&
              s.rows.every((r: SessionEntry): boolean => typeof r.drivers === 'string')));
        });
    } catch { /* Keep verified local sessions when the incremental feed is unavailable. */ }
    try { if (effective !== '{}') { ingest(effective); } } catch { /* A missing archive must not hide the official standings. */ }
    if (f1) {
      const store = F1Store.getInstance();
      await store.initialize(context);
      const snapshot = await store.readSnapshot(year);
      if (snapshot && !snapshot.isDemo && (snapshot.standingsRound || 0) >= historyRound &&
        (year === SeasonWindow.currentSeason(Date.now()) || historyRound < 0)) {
        baseline = snapshot.standingsRound ?? -1;
        teams = snapshot.teams.map((r): WidgetCompetitor => ({ id: r.id, name: r.name, kind: 'teams', group: '', points: r.points, position: r.position }));
        for (const r of snapshot.drivers) { ranked.push({ id: r.id, name: r.name, position: r.position, points: r.points, team: r.teamName, number: r.number, color: r.color }); }
      }
      else { baseline = historyRound; ranked.push(...historyScores); teams = historyTeams; }
    } else {
      try {
        const meeting = await RegionalWidget.read(context, series, year, network, false, series === 'WEC');
        classified = meeting.events;
        for (const event of meeting.events) {
          for (const r of event.classification.concat(event.qualifyingClassification || [])) {
            for (const name of r.drivers) { entries.push({ name: name, date: event.date || event.weekendEndDate, number: r.number, team: r.team, group: series === 'WEC' ? r.className : '' }); }
          }
        }
        if (series !== 'F2' && series !== 'F3') {
          teams = meeting.competitors.filter((r: WidgetCompetitor): boolean => r.kind !== 'drivers');
          if (series === 'WEC') {
            wecEntries = teams.filter((r): boolean => r.kind === 'teams');
            teams = teams.filter((r): boolean => r.kind === 'manufacturers' ||
              (year === 2021 && r.group.toUpperCase() === 'HYPERCAR'));
          }
          for (const r of meeting.competitors) { if (r.kind === 'drivers') { ranked.push({ id: r.id, name: r.name, group: r.group, points: r.points, position: r.position }); } }
        }
      } catch { /* Missing season tables do not invalidate session entries. */ }
      if (series === 'F2' || series === 'F3') {
        try {
          const registered = await JuniorRoster.read(context, series, year, network);
          for (const entrant of registered) {
            entries.push({ name: entrant.name, team: entrant.team, number: entrant.number, date: new Date().toISOString().slice(0, 10) });
          }
        } catch { /* Session entry sheets also carry substitutions. */ }
        const repo = new JuniorStandingsRepository();
        await repo.initialize(context);
        let snapshot = await repo.read(series, year);
        if (network && year === SeasonWindow.currentSeason(Date.now()) && !JuniorStandings.isArchive(snapshot)) {
          try { snapshot = await repo.refresh(series, year); } catch { /* Retain the last published scores. */ }
        }
        if (snapshot) {
          baseline = snapshot.round; covered = snapshot.coveredSessions;
          snapshot.drivers.forEach((r): void => { ranked.push({ color: r.color, id: r.id, name: r.name, points: r.points, position: r.position }); });
          teams = snapshot.teams.map((r): WidgetCompetitor => ({ id: JSON.stringify(['teams', '', r.name]),
            name: r.name, aliases: [r.id], group: '', kind: 'teams', position: r.position, points: r.points }));
        }
      }
    }
    if (baseline < 0 && !ranked.length && (f1 || series === 'F2' || series === 'F3') &&
      (Array.from(scoring.values()).some((session: ScoringSession): boolean => session.round === 1) ||
        classified.some((event: SeriesEvent): boolean => event.round === 1 && event.status === 'completed'))) { baseline = 0; }
    const drivers = DriverDirectory.build(ranked, entries, prior, series === 'F2' || series === 'F3' || series === 'FE');
    if (f1 && scoring.has(baseline + '/race') && scoring.has(baseline + '/sprint')) {
      // An F1 standings response can already carry this round number after Saturday's sprint.
      const before = byRound.get(baseline - 1);
      const sprint = scoring.get(baseline + '/sprint')!;
      if ((before || baseline === 1) && sprint.awards.some((a): boolean => a.points > 0)) {
        const saturday = DriverDirectory.build(before || [], entries);
        projectSessions(saturday, baseline - 1, [sprint]);
        if (drivers.every((d): boolean => (d.score?.points || 0) ===
          (DriverDirectory.match(saturday, d.group, d.name)?.score?.points || 0))) { covered = [sprint.id]; }
      }
    }
    const manufacturerEvents = classified;
    if (!f1 && series !== 'F2' && series !== 'F3') {
      // A standing already seen before race day cannot include the new race.
      // Keep the first observation of identical totals even when upstream omits its round watermark.
      const totals = JSON.stringify(ranked.map((r): string => JSON.stringify([r.group || '', r.id, r.points])).sort());
      if (ranked.length) {
        observation = saved.observation?.totals === totals ? saved.observation :
          { totals: totals, day: new Date(started + 14 * 3600000).toISOString().slice(0, 10) };
      }
      try {
        const trend = PointsTrend.read(new util.TextDecoder().decodeToString(await context.resourceManager.getRawFileContent(
          'points-trends/' + slug + '-' + label + '.json')), series, label);
        manufacturerTrend = trend;
        if (trend) {
          let index = trend.rounds.length - 1;
          while (index >= 0 && !SeasonDrivers.checkpoint(trend, drivers, index)) { index--; }
          const last = trend.rounds[index]?.id;
          const marker = classified.find((e: SeriesEvent): boolean => e.id === last);
          if (marker) {
            verifiedTrend = trend;
            if (series === 'FE') {
              const currentTeams = teams.filter((t): boolean => t.kind === 'teams');
              const table = PointsTrend.table(trend, 'teams', '');
              feTeamBaseline = !!table && currentTeams.length > 0 && currentTeams.every((t): boolean =>
                table.rows.some((line): boolean => line.name.toLowerCase() === t.name.toLowerCase() && line.values[index] === t.points)) &&
                table.rows.every((line): boolean => !line.values[index] || currentTeams.some((t): boolean => t.name.toLowerCase() === line.name.toLowerCase()));
            }
            baseline = 0;
            const known = new Set<string>(trend.rounds.slice(0, index + 1).map((r): string => r.id));
            classified = classified.filter((e: SeriesEvent): boolean => !known.has(e.id) && !!e.date && e.date > marker.date && !!marker.date);
          }
        }
      } catch { /* A new season may have no packaged points history. */ }
      if (baseline < 0) {
        const proven = SeasonDrivers.afterOfficial(series, year, classified, drivers);
        classified = proven.length ? proven : classified.filter((e): boolean => !!observation && e.date > observation.day);
        baseline = 0;
      }
    }
    for (const e of classified) {
      if (e.status !== 'completed' || e.round < baseline || !e.classification.length || baseline < 0) { continue; }
      const archive = series === 'WEC' && verifiedTrend ? SeasonDrivers.wecArchiveAwards(verifiedTrend, e.id) : [];
      const awards = archive.length ? archive : SeasonDrivers.raceAwards(series, year, e);
      const session = e.id.split(':').pop() || '';
      const key = series === 'F2' || series === 'F3' ? juniorSessionKey(e.round, session) : e.id;
      const roundIndex = verifiedTrend?.rounds.findIndex((r): boolean => r.id === e.id) ?? -1;
      const sheet = scoring.get(key);
      if (sheet) {
        // The two feeds may publish at different times. A confirmed zero also replaces a place estimate.
        for (const award of awards) {
          const driver = DriverDirectory.match(drivers, award.group, award.name);
          if (!driver) { continue; }
          const prior = sheet.awards.find((a: RaceAward): boolean => DriverDirectory.match(drivers, a.group, a.name)?.id === driver.id);
          if (prior?.estimated && prior.finish === award.finish && (!award.estimated || (!prior.knownDistance && award.knownDistance))) { prior.points = award.points; prior.estimated = award.estimated; prior.knownDistance = award.knownDistance; prior.standardDistance = award.standardDistance; }
          else if (!prior && !award.estimated) { sheet.awards.push(award); }
        }
      } else if (awards.length) {
        scoring.set(key, { id: key, round: roundIndex >= 0 ? roundIndex + 1 : e.round, label: e.name, awards: awards });
      }
    }
    const applied: ScoringSession[] = [];
    // The season board displays published tables for closed seasons.
    const closed = series !== 'IndyCar' && year < SeasonWindow.currentSeason(Date.now());
      if ((series === 'F2' || series === 'F3') && (sheet?.reviewed || e.reviewed || sheet?.fiaRevision || e.fiaDocument)) {
        const published = e.fiaDocument ? juniorEventRevision(e) : undefined;
        if (!sheet?.reviewed && (e.reviewed || (published && (!sheet?.fiaRevision || newerJuniorFia(published, sheet.fiaRevision))))) {
          scoring.set(key, { id: key, round: e.round, label: e.name, awards: awards, fiaRevision: published, reviewed: e.reviewed });
        }
        if (sheet?.reviewed || e.reviewed || sheet?.fiaRevision || published) { continue; }
      }
    const projection = closed ? '' : projectSessions(drivers, baseline, Array.from(scoring.values()), covered, applied);
    if (series === 'F1' || series === 'F2' || series === 'F3') { SeasonDrivers.teamProjection(series, teams, applied, baseline === 0 && !ranked.length); }
    if (feTeamBaseline) { SeasonDrivers.teamProjection(series, teams.filter((t): boolean => t.kind === 'teams'), applied); }
    const factoryRules = series === 'FE' ? feManufacturerAwards : series === 'IndyCar' ? indyManufacturerAwards :
      series === 'WEC' ? wecManufacturerAwards : undefined;
    const manufacturers = factoryRules && !closed ? projectManufacturers(manufacturerEvents, teams, year, manufacturerTrend,
      saved.manufacturers, started, factoryRules) : undefined;
    const result: SeasonRoster = { wecEntries: wecEntries, manufacturers: manufacturers, observation: observation, drivers: drivers, teams: teams, projection: projection, participating: entries.length > 0 };
    if ((drivers.length || teams.length) && JSON.stringify(result) !== JSON.stringify(saved)) {
      await SeriesMeetingCache.save(context, 'driver-directory/1/' + series + '/' + year,
        { fetched: started, body: JSON.stringify(result) });
      SeasonDrivers.onChanged?.(series, year, result);
    }
    return result;
  }
}
