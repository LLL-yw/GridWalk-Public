import { JuniorCalendar } from '../data/JuniorCalendar';
import { FiaSheetStamp, juniorEventRevision, juniorFiaRevision, newerJuniorFia } from '../domain/JuniorFiaRevision';
import { SeasonDrivers } from '../data/SeasonDrivers';
import { WidgetCompetitor } from './RegionalWidget';
import { DriverDirectory } from '../domain/DriverDirectory';
import { ResultUpdates } from '../data/ResultUpdates';
import { JuniorRoster } from '../data/JuniorRoster';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { loadSeriesMeeting } from '../data/SeriesMeetingClient';
import { seriesTeamCar, teamCardColor, verifiedJuniorLineup } from '../data/SeriesTeamCar';
import { fePowertrain } from '../domain/FeManufacturerPoints';
import { formulaPlacePoints } from '../domain/FormulaPlacePoints';
import { wecPlaceAwards } from '../domain/WecPlacePoints';
import { wecManufacturerAwards, wecEntryManufacturer } from '../domain/WecManufacturerPoints';
import { SeriesClassificationRow, SeriesEvent, SeriesMeeting } from '../domain/SeriesMeeting';
import { WidgetViewData } from './WidgetPresenter';

interface IndyDriver { name: string; rank: number; points: number; wins: number; poles: number; }
interface IndyBoards { seasons: Record<string, IndyDriver[]>; }

function key(name: string): string {
  const clean = name.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '');
  if (clean.startsWith('hitech')) { return 'hitech'; }
  return clean;
}

function driverKey(name: string): string {
  const parts = name.trim().split(/\s+/);
  return key(parts.length > 1 ? parts[0].slice(0, 1) + parts.slice(1).join('') : name);
}

function owner(series: string, kind: string, year: number, row: SeriesClassificationRow): string {
  if (kind !== 'manufacturers') { return row.team; }
  if (series === 'FE') { return fePowertrain(row.team, year); }
  if (series === 'WEC') { return wecEntryManufacturer(year, row.team, row.number); }
  return series === 'IndyCar' ? row.engineManufacturer || '' : '';
}

interface AwardRow {
  drivers: string; team: string; number: string; position: string; group?: string; time?: string;
  status?: string; racePoints?: number; polePoints?: number;
}
interface AwardSheet extends FiaSheetStamp {
  eventId?: string; round?: number; sessionKey?: string; classificationStatus?: string; source: string; date?: string; rows: AwardRow[];
}

function wecClassPole(event: SeriesEvent, group: string, driver: boolean, sheets: AwardSheet[]): SeriesClassificationRow | undefined {
  const finals = sheets.filter(sheet => sheet.eventId === event.id && sheet.classificationStatus !== 'provisional' &&
    /^https:\/\/files\.alkamelcloud\.com\//i.test(sheet.source) && !/provisional/i.test(sheet.source) &&
    /^hyperpole(?:-2)?(?:-(?:hypercar|lmgt3|lmp2)(?:-lmgt3)?)?$/.test(sheet.sessionKey || '') &&
    sheet.rows.some(row => row.group?.toUpperCase() === group));
  if (finals.length !== 1) { return undefined; }
  const ranks = finals[0].rows.filter(row => Number(row.position) > 0).sort((a,b): number => Number(a.position) - Number(b.position));
  const index = ranks.findIndex(row => row.group?.toUpperCase() === group);
  if (index < 0 || ranks.slice(0, index + 1).some((r,i): boolean => !r.group || Number(r.position) !== i + 1)) { return undefined; }
  const first = ranks[index];
  if (!first.number || !first.team || !first.time || !/^\d+:\d{2}\.\d+$/.test(first.time) ||
    ranks.some((r,i): boolean => i !== index && Number(r.position) === Number(first.position))) { return undefined; }
  const crew = first.drivers.split('/').map(name => name.trim()).filter((name: string): boolean => !!name);
  if (driver && crew.length !== 1) { return undefined; }
  return { position: 1, number: first.number, drivers: crew, team: first.team, className: group,
    laps: null, gap: '', points: 0, grid: '', result: '' };
}

function regionalPole(event: SeriesEvent, series: string, group: string, driver: boolean, sheets: AwardSheet[]): SeriesClassificationRow | undefined {
  const qualifying = event.qualifyingClassification || [];
  if (series === 'FE') {
    const awarded = event.classification.filter(r => (r.polePoints || 0) > 0);
    if (awarded.length) { return awarded.length === 1 ? awarded[0] : undefined; }
    const first = qualifying.filter(r => r.position === 1);
    return event.qualifyingSource && first.length === 1 ? first[0] : undefined;
  }
  if (series === 'IndyCar' && event.indyPoleNumber) {
    return event.classification.find(r => r.number === event.indyPoleNumber) ||
      qualifying.find(r => r.number === event.indyPoleNumber);
  }
  const number = event.wecHyperpoleOrder?.[0];
  if (series !== 'WEC' || !group) { return undefined; }
  if (group !== 'HYPERCAR' || !number || !event.wecHyperpoleSource) { return wecClassPole(event, group, driver, sheets); }
  const qualifier = event.qualifyingSource === event.wecHyperpoleSource ?
    qualifying.find(r => r.number === number && r.className.toUpperCase() === group) : undefined;
  if (driver) { return qualifier?.drivers.length === 1 ? qualifier : undefined; }
  return event.classification.find(r => r.number === number && r.className.toUpperCase() === group) || qualifier;
}

function sessionCode(event: SeriesEvent): string {
  const slot = event.sessions?.length === 1 ? event.sessions[0].id : '';
  const id = /^(feature|sprint)-race(?:-[12i]+)?$/.test(slot) ? slot : event.id.split(':').pop()!;
  return event.round + '/' + id.replace(/-iii$/, '-3').replace(/-ii$/, '-2').replace(/-i$/, '-1');
}

async function awardSheets(context: common.Context, series: string, season: string): Promise<AwardSheet[]> {
  let body = '{}';
  try {
    const raw = await context.resourceManager.getRawFileContent('practice-archive/' + series.toLowerCase() + '-' + season + '.json');
    body = new util.TextDecoder().decodeToString(raw);
  } catch { /* Current season sheets can exist only in the shared cache. */ }
  let sheets: AwardSheet[] = [];
  const rounds = series === 'F2' || series === 'F3' ? JuniorCalendar.getSeason(series, Number(season))?.rounds || [] : [];
  const show = (value: string): void => {
    const events = JSON.parse(value) as Record<string,AwardSheet[]>;
    sheets = [];
    for (const id of Object.keys(events)) {
      const round = rounds.find(r => r.id === id);
      for (const sheet of events[id]) {
        if (series === 'WEC' && !sheet.sessionKey?.startsWith('hyperpole')) { continue; }
        sheet.eventId = id;
        if (round && !sheet.round) { sheet.round = round.round; }
        sheets.push(sheet);
      }
    }
  };
  show(body);
  await ResultUpdates.load(context, 'practice/' + series.toLowerCase() + '/' + season, body, false, show,
    (value: string): boolean => Object.values(JSON.parse(value) as Record<string,AwardSheet[]>).every(rows => Array.isArray(rows)));
  return sheets;
}

export class SeriesTeamPoster {
  static async fill(context: common.Context, view: WidgetViewData): Promise<void> {
    if (!view.posterSeries || !view.posterLabel) { return; }
    let sheets: AwardSheet[] = [];
    if (view.posterSeries === 'F2' || view.posterSeries === 'F3' || view.posterSeries === 'WEC') {
      try { sheets = await awardSheets(context, view.posterSeries, view.posterLabel); } catch { /* Season feed remains available. */ }
    }
    let foundMeeting = false;
    try {
      await loadSeriesMeeting(context, view.posterSeries, view.posterLabel, (): boolean => true,
        (meeting: SeriesMeeting): void => {
          foundMeeting = true; SeriesTeamPoster.apply(view, meeting.events, sheets);
          const kind = view.kind === 'driver' ? 'drivers' : view.posterKind || 'teams';
          const match = view.kind === 'driver' ? driverKey : key;
          for (const table of meeting.standings || []) {
            if (table.table !== kind || table.className !== (view.posterGroup || '') || view.posterEntryNumber) { continue; }
            const row = table.rows.find(r => r.position === view.position && r.points === Number(view.metric) &&
              match(r.name) === match(view.title));
            if (!row || row.position <= 1) { continue; }
            const ahead = table.rows.filter(r => r.position > 0 && r.position < row.position)
              .sort((a,b): number => b.position - a.position)[0];
            if (ahead && ahead.points >= row.points) { view.gapAhead = Number((ahead.points - row.points).toFixed(6)); }
          }
        }, false);
    } catch { /* Keep the official standing and team mark when race data is unavailable. */ }
    if (!foundMeeting && sheets.length) { SeriesTeamPoster.apply(view, [], sheets); }
    if ((view.position || 0) > 1 && (view.wins || 0) <= 0 && (view.podiums || 0) <= 0 && (view.poles || 0) <= 0) {
      try {
        const roster = await SeasonDrivers.cachedRoster(context, view.posterSeries, Number(view.posterLabel.slice(-4)));
        const kind = view.kind === 'driver' ? 'drivers' : view.posterKind || 'teams';
        const candidates = kind === 'drivers' ? roster.drivers.map(d => SeasonDrivers.competitor(d)) :
          kind === 'teams' && view.posterSeries === 'WEC' ? roster.wecEntries || [] : roster.teams;
        const peers = candidates.filter((r: WidgetCompetitor): boolean => r.kind === kind && r.group === (view.posterGroup || '') &&
          !r.pending && r.position > 0);
        const row = peers.find(r => r.position === view.position && r.points === Number(view.metric) &&
          (!view.posterEntryNumber || r.number === view.posterEntryNumber) &&
          (kind === 'drivers' ? DriverDirectory.sameDriverName(r.name,view.title) : key(r.name) === key(view.title)));
        if (row) {
          const ahead = peers.filter(r => r.position < row.position).sort((a,b): number => b.position - a.position)[0];
          if (ahead && ahead.points >= row.points) { view.gapAhead = Number((ahead.points - row.points).toFixed(6)); }
        }
      } catch { /* A directory without this standings revision cannot supply its points gap. */ }
    }
    if (view.kind === 'driver' && view.posterSeries === 'IndyCar') {
      try {
        const bytes = await context.resourceManager.getRawFileContent('indycar-driver-standings.json');
        const seasons = (JSON.parse(new util.TextDecoder().decodeToString(bytes)) as IndyBoards).seasons;
        const candidates = seasons[view.posterLabel]?.filter(d => d.points === Number(view.metric) && d.rank === view.position &&
          DriverDirectory.sameDriverName(d.name, view.title)) || [];
        if (candidates.length === 1) {
          const row = candidates[0];
          if ((view.wins ?? -1) < 0) { view.wins = row.wins; }
          if ((view.poles ?? -1) < 0) { view.poles = row.poles; }
        }
      } catch { /* A different standings revision keeps the verified meeting totals. */ }
    }
    if (view.posterSeries === 'F2' || view.posterSeries === 'F3') {
      try {
        const roster = await JuniorRoster.read(context, view.posterSeries, Number(view.posterLabel), true);
        if (view.kind === 'driver') {
          const driver = roster.filter(r => DriverDirectory.sameDriverName(r.name, view.title));
          if (driver.length === 1) { view.driverNumber = driver[0].number; }
          return;
        }
        const entrants = roster.filter((r): boolean => key(r.team) === key(view.title))
          .sort((a,b): number => Number(a.number) - Number(b.number));
        if (entrants.length) {
          view.driverNames = entrants.map((r): string => r.name);
          const order = view.posterDriverOrder || [];
          for (const name of order) {
            const matches = entrants.filter(r => DriverDirectory.sameDriverName(r.name, name));
            if (matches.length === 1) { view.driverNumbers = [matches[0].number]; break; }
          }
        }
      } catch { /* Preserve the lineup from the latest local classification. */ }
    }
  }

  static apply(view: WidgetViewData, input: SeriesEvent[], sheets: AwardSheet[] = []): void {
    const series = view.posterSeries || '';
    const year = Number((view.posterLabel || '').slice(-4));
    const selected = key(view.title);
    if (!series || !year || !selected) { return; }
    const junior = series === 'F2' || series === 'F3';
    const kind = view.posterKind || 'teams';
    const group = (view.posterGroup || '').toUpperCase();
    if (!junior && view.kind !== 'driver') {
      view.accentColor = teamCardColor(selected) || '#63859A';
    }
    const driverMatches = (name: string): boolean => DriverDirectory.sameDriverName(name, view.title);
    const entryNumber = series === 'WEC' && kind === 'teams' && view.kind === 'team' ? view.posterEntryNumber : '';
    const matches = (row: SeriesClassificationRow): boolean =>
      (!group || row.className.toUpperCase() === group) && (!entryNumber || row.number === entryNumber) &&
      (view.kind === 'driver' ? row.drivers.some(driverMatches) : key(owner(series, kind, year, row)) === selected);
    const results = input.slice();
    const poleSheets = new Map<string,AwardRow>();
    const polePriority = new Map<string,number>();
    for (const sheet of (junior ? sheets : [])) {
      if (!sheet.round || !sheet.sessionKey || !sheet.rows.length) { continue; }
      const isQualifying = sheet.sessionKey === 'qualifying';
      const raceKey = isQualifying ? 'feature-race' : sheet.sessionKey.replace(/(?:-provisional)?-pole$/, '');
      const code = sheet.round + '/' + raceKey;
      const index = results.findIndex(e => sessionCode(e) === code);
      const existing = results[index];
      if (existing?.status === 'cancelled' || existing?.reviewed) { continue; }
      const officialWeekend = sheet.source.startsWith('https://www.fiaformula' + series.slice(1) + '.com/en/racing/');
      const liveTiming = sheet.source === 'https://www.fiaformula' + series.slice(1) + '.com/livetiming/index.html';
      const provisional = sheet.classificationStatus === 'provisional' || liveTiming;
      const revision = sheet.fiaDocument && sheet.eventId ? juniorFiaRevision('practice/' + series.toLowerCase() + '/' + year, sheet.eventId, sheet) : undefined;
      if (/^feature-race(?:-[12])?(?:-provisional)?-pole$/.test(sheet.sessionKey) && sheet.rows.length === 1 &&
        sheet.rows[0].polePoints === 2 && sheet.source.startsWith('https://www.fia.com/system/files/decision-document/')) {
        const priority = provisional || sheet.sessionKey.endsWith('-provisional-pole') ? 2 : 3;
        if (priority >= (polePriority.get(code) || 0)) {
          poleSheets.set(code, sheet.rows[0]); polePriority.set(code, priority);
        }
      } else if (isQualifying && officialWeekend && !polePriority.has(code) &&
        !results.some(e => e.round === sheet.round && /feature-race-[12]$/.test(sessionCode(e)))) {
        const first = sheet.rows.filter(r => r.position === '1');
        if (first.length === 1) { poleSheets.set(code, first[0]); polePriority.set(code, 1); }
      } else if (/^(feature|sprint)-race(?:-[12])?$/.test(sheet.sessionKey) && (revision || officialWeekend || liveTiming)) {
        const previous = existing?.fiaDocument ? juniorEventRevision(existing) : undefined;
        if (previous && (!revision || !newerJuniorFia(revision, previous))) { continue; }
        const hasResults = !!existing?.classification.length;
        const hasProvisional = existing?.classificationStatus === 'provisional' ||
          existing?.classification.some(r => r.result?.includes('暂定成绩'));
        if (!revision && hasResults && !hasProvisional && !existing?.source?.startsWith('https://en.wikipedia.org/') &&
          (provisional || existing?.source !== sheet.source)) { continue; }
        const rows = sheet.rows.map((r): SeriesClassificationRow => {
          const entrant = existing?.classification.find(old => old.number === r.number &&
            old.drivers.some(name => DriverDirectory.sameDriverName(name, r.drivers)));
          return { drivers: [r.drivers], team: r.team || entrant?.team || '', number: r.number, position: Number(r.position) || 0,
            positionText: r.position, className: '', laps: null, gap: '', points: r.racePoints || 0,
            pointsPublished: r.racePoints !== undefined, grid: entrant?.grid || '', result: r.status || '' };
        });
        const event: SeriesEvent = { id: existing?.id || series.toLowerCase() + ':' + year + ':' + (revision?.venue || sheet.round) + ':' + sheet.sessionKey,
          name: existing?.name || '', circuit: existing?.circuit || '', round: sheet.round, date: sheet.date || existing?.date || '',
          status: 'completed', classificationStatus: provisional ? 'provisional' : 'final', sessions: existing?.sessions || [{id: sheet.sessionKey, label: sheet.sessionKey, status: 'completed'}],
          classification: rows, source: sheet.source, fiaDocument: sheet.fiaDocument, fiaPublishedAt: sheet.fiaPublishedAt, calendarSource: existing?.calendarSource,
          gridSource: existing?.gridSource, distance: existing?.distance };
        if (index >= 0) { results[index] = event; } else { results.push(event); }
      }
    }
    const classificationDate = (event: SeriesEvent): string => {
      if (event.date || !junior) { return event.date; }
      const scheduled = event.raceSchedule?.find(r => event.sessions?.some(s => s.id === r.id));
      return scheduled?.date || event.weekendEndDate || '';
    };
    let races = results.filter((e: SeriesEvent): boolean => e.status !== 'cancelled')
      .slice().sort((a: SeriesEvent, b: SeriesEvent): number => a.round - b.round || classificationDate(a).localeCompare(classificationDate(b)));
    if (view.posterCutoff) {
      const end = races.findIndex((e: SeriesEvent): boolean => e.id === view.posterCutoff);
      races = end >= 0 ? races.slice(0, end + 1) : [];
    } else if (view.posterRound) {
      const round = view.posterRound;
      const covered = view.posterSessions;
      races = races.filter((e: SeriesEvent): boolean => e.round < round || (e.round === round &&
        (!covered || covered.includes(sessionCode(e)))));
    }
    let last = races.length - 1;
    while (last >= 0 && races[last].status !== 'completed') { last--; }
    const completed = races.slice(0, last + 1);
    let verified = completed.length > 0;
    let poleCoverage = completed.length > 0;
    const rounds = new Set<number>(completed.map(e => e.round));
    const endRound = view.posterRound || completed[last]?.round || 0;
    for (let round = 1; round <= endRound; round++) {
      if (!rounds.has(round) && !input.some(e => e.round === round && e.status === 'cancelled')) { verified = false; poleCoverage = false; }
    }
    let knownPoles = junior || series === 'IndyCar' || series === 'FE' || (series === 'WEC' && !!group);
    let wins = 0;
    let podiums = 0;
    let scored = 0;
    let pointsKnown = true;
    let poles = 0;
    let seen = false;
    let numbers: string[] = [];
    let names: string[] = [];
    const earned = new Map<string, number>();
    let photoTeam = selected;
    if (series === 'FE' && kind === 'manufacturers') { view.detailLine2 = '厂商积分'; }
    for (const event of completed) {
      const field = event.classification.filter((row: SeriesClassificationRow): boolean =>
        !group || row.className.toUpperCase() === group);
      const entrants = field.filter(matches);
      if (entrants.length) { seen = true; }
      if (series === 'WEC' && kind === 'manufacturers' && view.kind !== 'driver') {
        const award = wecManufacturerAwards(event, year, true).find(a => key(a.name) === selected);
        if (!award || award.partial) { pointsKnown = false; }
        else if (award.points > 0) { scored++; }
      } else if (series === 'WEC' && view.kind === 'driver') {
        const award = wecPlaceAwards(event, year).find(a => driverMatches(a.name));
        if (!award && entrants.length) { pointsKnown = false; }
        else if (award && award.points > 0) { scored++; }
      } else {
        let earnedFinish = false;
        let missing = false;
        for (const row of entrants) {
          const points = junior ? formulaPlacePoints(series, year, event.id.split(':').pop() || '', row.positionText || row.position, row.result || '', event.distance) :
            row.pointsPublished || row.points > 0 ? row.points - (row.bonusPoints || 0) : undefined;
          if (points === undefined) { missing = true; }
          else if (points > 0) { earnedFinish = true; }
        }
        if (earnedFinish) { scored++; } else if (missing) { pointsKnown = false; }
      }
      let lineup = entrants;
      if (series === 'FE' && kind === 'manufacturers' && entrants.length) {
        // Represent a powertrain by one actual entrant and that same entrant's cars.
        const teams = Array.from(new Set<string>(entrants.map(row => row.team))).sort();
        const home = teams.find(team => key(team).startsWith(selected));
        const photoEntrant = home || teams[0];
        photoTeam = key(photoEntrant);
        lineup = entrants.filter(row => row.team === photoEntrant);
      }
      if (junior && lineup.length) {
        const drivers: string[] = [];
        const ordered = lineup.slice().sort((a,b): number => Number(a.number) - Number(b.number) || a.position - b.position);
        for (const entry of ordered) {
          for (const driver of entry.drivers) {
            if (driver.trim() && !drivers.includes(driver.trim())) { drivers.push(driver.trim()); }
          }
        }
        names = drivers;
        for (const row of ordered) {
          for (const driver of row.drivers) {
            const id = driverKey(driver);
            earned.set(id, (earned.get(id) || 0) + (row.points || 0));
          }
        }
        const order = (view.posterDriverOrder || []).map(driverKey);
        const ranked = ordered.filter(row => row.number && row.drivers.length).sort((a,b): number => {
          const left = driverKey(a.drivers[0]); const right = driverKey(b.drivers[0]);
          const li = order.indexOf(left); const ri = order.indexOf(right);
          return (li < 0 ? 999 : li) - (ri < 0 ? 999 : ri) || (earned.get(right) || 0) - (earned.get(left) || 0);
        });
        if (ranked.length) { numbers = [ranked[0].number]; }
      }
      const current = lineup.map((row: SeriesClassificationRow): string => row.number)
        .filter((n: string, i: number, ns: string[]): boolean => /^\d{1,3}$/.test(n) && ns.indexOf(n) === i)
        .sort((a: string,b: string): number => Number(a) - Number(b));
      if (!junior && current.length) { numbers = current; }
      if (event.status !== 'completed') { poleCoverage = false; verified = false; continue; }
      // WEC publishes overall positions; its podiums are awarded within each class.
      const classPodium = series === 'WEC' && !!group;
      const ranked = field.filter(r => r.position > 0 && (!classPodium || r.result.toLowerCase() === 'classified'))
        .sort((a,b): number => a.position - b.position);
      const podium = classPodium ? ranked.slice(0,3) : ranked.filter(r => r.position <= 3);
      const lastPlace = podium.length ? podium[podium.length - 1].position : 0;
      const positions = new Set<number>(event.classification.filter(r => r.position > 0 && r.position <= lastPlace).map(r => r.position));
      const podiumKnown = podium.length === 3 && new Set<number>(podium.map(r => r.position)).size === 3 &&
        (!classPodium || positions.size === lastPlace);
      if (!podiumKnown) { verified = false; }
      if (series === 'IndyCar' && view.kind !== 'driver' && kind === 'manufacturers' && podium.some((r: SeriesClassificationRow): boolean => !r.engineManufacturer)) { verified = false; }
      if (series === 'FE' && kind === 'manufacturers' && podium.some(r => !fePowertrain(r.team, year))) { verified = false; }
      if (podiumKnown) {
        for (const row of podium.filter(matches)) { podiums++; if (row === podium[0]) { wins++; } }
      }
      if (junior) {
        // Only the feature grid awards pole. The sprint grid is reversed.
        if (/feature-race/.test(event.id)) {
          const pole = event.gridSource ? field.filter(r => Number(r.grid) === 1) : [];
          const code = sessionCode(event);
          if (poleSheets.has(code) && (polePriority.get(code) === 3 || pole.length !== 1)) { continue; }
          if (pole.length !== 1) { knownPoles = false; } else {
            poleSheets.delete(code);
            if (matches(pole[0])) { poles++; }
          }
        } else if (!/sprint-race/.test(event.id)) { knownPoles = false; }
      }
    }
    if (!junior) {
      for (const event of races) {
        const pole = regionalPole(event, series, group, view.kind === 'driver', sheets);
        if (pole && (kind !== 'manufacturers' || owner(series, kind, year, pole))) {
          if (matches(pole)) { seen = true; poles++; }
        } else if (event.status === 'completed') { knownPoles = false; }
      }
    }
    for (const award of poleSheets.values()) {
      if (view.kind === 'driver' ? driverMatches(award.drivers) : key(award.team) === selected) { seen = true; poles++; }
    }
    if (view.kind === 'driver') {
      if (!view.driverNumber && numbers.length === 1) { view.driverNumber = numbers[0]; }
    } else {
      view.driverNumbers = numbers.slice(0, 2);
      const registered = junior ? verifiedJuniorLineup(series, year, endRound, selected) : [];
      const known = registered.map((name: string): string => key(name));
      view.driverNames = registered.length > names.length && names.every((name: string): boolean => known.includes(key(name))) ?
        registered : names;
      view.carPhoto = seriesTeamCar(series, year, photoTeam, view.driverNumbers);
    }
    view.wins = seen && (verified || wins > 0) ? wins : -1;
    view.pointsFinishes = seen && verified && pointsKnown ? scored : -1;


    view.podiums = seen && (verified || podiums > 0) ? podiums : -1;
    view.poles = seen && ((poleCoverage && knownPoles) || poles > 0) ? poles : -1;
  }
}

