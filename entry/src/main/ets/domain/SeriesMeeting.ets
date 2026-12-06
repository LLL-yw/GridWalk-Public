import { ManufacturerAward } from './ManufacturerProjection';
import { FiaSheetStamp, FiaSlotId, juniorFiaRevision, newerJuniorFia } from './JuniorFiaRevision';
import { FormulaRaceDistance } from './FormulaPlacePoints';
import { SeasonWindow } from './SeasonWindow';
import { juniorSessionId } from './ProvisionalPoints';

export interface IndyEnginePlaces { name: string; positions: number[]; wonRace?: boolean; wonPole?: boolean; }
export interface IndyMileageAward { name: string; points: number; }

export interface RaceDriverPoints {
  name: string;
  points: number;
}

export interface SeriesClassificationRow {
  driverId?: string;
  positionText?: string;
  q1?: string;
  q2?: string;
  q3?: string;
  position: number;
  number: string;
  drivers: string[];
  team: string;
  className: string;
  laps: number | null;
  gap: string;
  time?: string;
  points: number;
  pointsPublished?: boolean;
  driverPoints?: RaceDriverPoints[];
  engineManufacturer?: string;
  indyEngineEligible?: boolean;
  wecSeasonEntry?: boolean;
  wecEligibleDrivers?: string[];
  grid: string;
  result: string;
  roundPoints?: number;
  bonusPoints?: number;
  polePoints?: number;
  duelPoints?: number;
  fastestLapPoints?: number;
  otherPoints?: number;
  group?: string;
  groupTime?: string;
  superPole?: string;
  quarter?: string;
  semi?: string;
  final?: string;
}

export interface SeriesStandingRow {
  position: number;
  name: string;
  team: string;
  points: number;
  detail: string;
}

export interface SeriesStandingTable {
  table: string;
  className: string;
  rows: SeriesStandingRow[];
  throughEventId?: string;
  source?: string;
}

export interface SeriesSession extends FiaSlotId {
  startAtUtc?: string;
  endAtUtc?: string;
  id: string;
  label: string;
  status: string;
}

export interface ArchivedRaceDate {
  startAtUtc?: string;
  endAtUtc?: string;
  id: string;
  date: string;
  alias?: string;
  localTime?: string;
  timeSource?: string;
}

export interface SeriesEvent extends FiaSheetStamp {
  reviewed?: boolean;
  classificationStatus?: string;
  id: string;
  name: string;
  circuit: string;
  round: number;
  date: string;
  weekendStartDate?: string;
  weekendEndDate?: string;
  raceSchedule?: ArchivedRaceDate[];
  gridSource?: string;
  distance?: FormulaRaceDistance;
  scheduledLaps?: number;
  greenFlagLaps?: number;
  shortened?: boolean;
  manufacturerPoints?: ManufacturerAward[];
  manufacturerPointsSource?: string;
  indyEnginePlaces?: IndyEnginePlaces[];
  indy500?: boolean;
  indyPoleNumber?: string;
  indyDayOneLeaderNumber?: string;
  indyMileageAwards?: IndyMileageAward[];
  wecHyperpoleOrder?: string[];
  wecHyperpoleSource?: string;
  wecRaceHours?: number;
  wecPointsFactor?: number;
  source?: string;
  pointsSource?: string;
  extraPointsSource?: string;
  status: string;
  sessions: SeriesSession[];
  classification: SeriesClassificationRow[];
  qualifyingClassification?: SeriesClassificationRow[];
  qualifyingSource?: string;
}

export interface SeriesMeeting {
  reviewedKeys?: string[];
  withdrawnSessions?: SeriesEvent[];
  series: string;
  season: number;
  seasonNumber?: number;
  source: string;
  license: string;
  coverage: string;
  attribution: string;
  article: string;
  calendarSource?: string;
  sessionDateSource?: string;
  resultRoundIds?: Record<string, string>;
  gap: string;
  events: SeriesEvent[];
  standings: SeriesStandingTable[];
}

interface RawRow {
  positionText?: string;
  q1?: string;
  q2?: string;
  q3?: string;
  position: number;
  drivers: string[];
  team: string;
  className: string;
  number: string;
  laps?: number | null;
  points: number;
  pointsPublished?: boolean;
  driverPoints?: RaceDriverPoints[];
  engineManufacturer?: string;
  indyEngineEligible?: boolean;
  wecSeasonEntry?: boolean;
  wecEligibleDrivers?: string[];
  grid: string;
  gap: string;
  time?: string;
  result: string;
  roundPoints?: number;
  bonusPoints?: number;
  polePoints?: number;
  duelPoints?: number;
  fastestLapPoints?: number;
  otherPoints?: number;
  group?: string;
  groupTime?: string;
  superPole?: string;
  quarter?: string;
  semi?: string;
  final?: string;
}

interface RawEvent extends FiaSheetStamp {
  classificationStatus?: string;
  id: string;
  name: string;
  circuit: string;
  round: number;
  date: string;
  weekendStartDate?: string;
  weekendEndDate?: string;
  raceSchedule?: ArchivedRaceDate[];
  gridSource?: string;
  distance?: FormulaRaceDistance;
  scheduledLaps?: number;
  greenFlagLaps?: number;
  shortened?: boolean;
  manufacturerPoints?: ManufacturerAward[];
  manufacturerPointsSource?: string;
  indyEnginePlaces?: IndyEnginePlaces[];
  indy500?: boolean;
  indyPoleNumber?: string;
  indyDayOneLeaderNumber?: string;
  indyMileageAwards?: IndyMileageAward[];
  wecHyperpoleOrder?: string[];
  wecHyperpoleSource?: string;
  wecRaceHours?: number;
  wecPointsFactor?: number;
  source?: string;
  pointsSource?: string;
  extraPointsSource?: string;
  status: string;
  sessions: SeriesSession[];
  classification: RawRow[];
  qualifyingClassification?: RawRow[];
  qualifyingSource?: string;
}

interface RawStanding {
  position: number;
  name: string;
  team: string;
  points: number;
  detail: string;
}

interface RawTable {
  table: string;
  className: string;
  rows: RawStanding[];
  throughEventId?: string;
  source?: string;
}

interface RawMeeting {
  series: string;
  season: number;
  seasonNumber?: number;
  source: string;
  license: string;
  coverage: string;
  attribution: string;
  article: string;
  calendarSource?: string;
  sessionDateSource?: string;
  resultRoundIds?: Record<string, string>;
  gap: string;
  events: RawEvent[];
  standings: RawTable[];
}

export function wecManufacturerTable(kind: string, group: string, year: number): boolean {
  const category = group.trim().toUpperCase();
  if (year === 2021 && kind === 'teams' && category === 'HYPERCAR') { return true; }
  return kind === 'manufacturers' && ((category === 'HYPERCAR' && year >= 2022) ||
    ((!category || category === 'LMP1') && year >= 2012 && year <= 2017) ||
    (/^(LM)?GT(E)?( (PRO|AM))?$/.test(category) && year >= 2012 && year <= 2022));
}

function readStandings(tables: RawTable[], series: string, year: number, includeWecEntries: boolean = false): SeriesStandingTable[] {
  const result: SeriesStandingTable[] = [];
  for (const table of tables) {
    if (table === null || !Array.isArray(table.rows)) { continue; }
    if (series.toLowerCase() === 'wec' && table.table !== 'drivers' &&
      !(includeWecEntries && table.table === 'teams') && !wecManufacturerTable(table.table, table.className || '', year)) { continue; }
    const rows: SeriesStandingRow[] = [];
    for (const row of table.rows) {
      if (row === null || typeof row.name !== 'string') { continue; }
      rows.push({ position: row.position || rows.length + 1, name: row.name, team: row.team || '',
        points: typeof row.points === 'number' ? row.points : 0, detail: row.detail || '' });
    }
    result.push({ table: table.table || 'drivers', className: table.className || '', rows: rows,
      source: table.source, throughEventId: table.throughEventId });
  }
  return result;
}

export function parseStandingsArchive(body: string, series: string, season: string, includeWecEntries: boolean = false): SeriesStandingTable[] {
  try {
    const archive = JSON.parse(body) as Record<string, RawTable[]>;
    return readStandings(archive[`${series.toLowerCase()}:${season}`] || [], series, Number(season.slice(-4)), includeWecEntries);
  } catch (error) {
    return [];
  }
}

function readClassification(classification: RawRow[]): SeriesClassificationRow[] | undefined {
  const rows: SeriesClassificationRow[] = [];
  for (let rowIndex = 0; rowIndex < classification.length; rowIndex++) {
    const row = classification[rowIndex];
    if (row === null || !Array.isArray(row.drivers) || row.drivers.length === 0 || row.drivers.length > 6) {
      return undefined;
    }
    rows.push({
      bonusPoints: typeof row.bonusPoints === 'number' && Number.isFinite(row.bonusPoints) ? row.bonusPoints : undefined,
      roundPoints: typeof row.roundPoints === 'number' && Number.isFinite(row.roundPoints) ? row.roundPoints : undefined,
      polePoints: typeof row.polePoints === 'number' && Number.isFinite(row.polePoints) ? row.polePoints : undefined,
      duelPoints: typeof row.duelPoints === 'number' && Number.isFinite(row.duelPoints) ? row.duelPoints : undefined,
      fastestLapPoints: typeof row.fastestLapPoints === 'number' && Number.isFinite(row.fastestLapPoints) ? row.fastestLapPoints : undefined,
      otherPoints: typeof row.otherPoints === 'number' && Number.isFinite(row.otherPoints) ? row.otherPoints : undefined,
      positionText: row.positionText, q1: row.q1, q2: row.q2, q3: row.q3,
      group: row.group, groupTime: row.groupTime, superPole: row.superPole, quarter: row.quarter, semi: row.semi, final: row.final,
      position: row.position, number: row.number || '', drivers: row.drivers.slice(), team: row.team || '',
      className: row.className || '', laps: typeof row.laps === 'number' ? row.laps : null,
      engineManufacturer: typeof row.engineManufacturer === 'string' ? row.engineManufacturer : undefined,
      indyEngineEligible: typeof row.indyEngineEligible === 'boolean' ? row.indyEngineEligible : undefined,
      wecSeasonEntry: typeof row.wecSeasonEntry === 'boolean' ? row.wecSeasonEntry : undefined,
      wecEligibleDrivers: Array.isArray(row.wecEligibleDrivers) ? row.wecEligibleDrivers.filter((n: string): boolean => typeof n === 'string') : undefined,
      pointsPublished: typeof row.points === 'number' && Number.isFinite(row.points),
      gap: row.gap || '', time: row.time, points: typeof row.points === 'number' ? row.points : 0,
      grid: row.grid || '', result: row.result || '',
      driverPoints: Array.isArray(row.driverPoints) ? row.driverPoints.filter((score: RaceDriverPoints) =>
        score !== null && typeof score.name === 'string' && Number.isFinite(score.points)) : undefined
    });
  }
  return rows;
}

export function officialJuniorFinal(status?: string, source?: string): boolean {
  return status === 'final' && /^https:\/\/www\.fia\.com\/system\/files\/decision-document\/[^/?]*_f[23]_[^/?]*final[_-]classification[^/?]*\.pdf$/i.test(source || '');
}

export function sameJuniorResult(a: SeriesEvent, b: SeriesEvent): boolean {
  return a.id.includes(':wiki:') !== b.id.includes(':wiki:') &&
    !!a.weekendStartDate && a.weekendStartDate === b.weekendStartDate && a.round === b.round &&
    ((!!a.source && a.source === b.source) || (!!a.weekendEndDate && a.weekendEndDate === b.weekendEndDate)) &&
    (!a.date || !b.date || a.date === b.date) && a.status === b.status &&
    a.sessions.length === 1 && b.sessions.length === 1 && a.sessions[0].id === b.sessions[0].id;
}

export function parseSeriesMeeting(body: string, expectedFeSeason?: number, includeWecEntries: boolean = false, reviewed: string[] = []): SeriesMeeting | undefined {
  try {
    const raw = JSON.parse(body) as RawMeeting;
    if (expectedFeSeason !== undefined && (raw?.series !== 'fe' || raw.seasonNumber !== expectedFeSeason ||
      raw.season !== FE_FIRST_END_YEAR + expectedFeSeason - 1)) { return undefined; }
    if (raw === null || typeof raw.series !== 'string' || !Number.isInteger(raw.season) ||
      typeof raw.gap !== 'string' || !Array.isArray(raw.events) || raw.events.length > 80) {
      return undefined;
    }
    const events: SeriesEvent[] = [];
    const seen: string[] = [];
    for (let index = 0; index < raw.events.length; index++) {
      const event = raw.events[index];
      if (event === null || typeof event.id !== 'string' || seen.indexOf(event.id) >= 0 ||
        typeof event.name !== 'string' || !Number.isInteger(event.round)) {
        return undefined;
      }
      seen.push(event.id);
      const rows = readClassification(event.classification || []);
      const qualifying = readClassification(event.qualifyingClassification || []);
      if (!rows || !qualifying) { return undefined; }
      const parsed: SeriesEvent = {
        id: event.id, name: event.name, circuit: event.circuit || '', round: event.round,
        date: event.date || '', weekendStartDate: event.weekendStartDate, weekendEndDate: event.weekendEndDate,
        raceSchedule: event.raceSchedule?.filter((race: ArchivedRaceDate): boolean =>
          !!race && typeof race.id === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(race.date) &&
          !(raw.series === 'wec' && (race.id === 'qualifying' || race.id === 'qualifying-after-hyperpole') &&
            /^https:\/\/files\.alkamelcloud\.com\/wec\/results\/.*\/90_[^/]*Classification[^/]*\.(?:csv|pdf)$/i.test(race.timeSource || ''))),
        distance: event.distance,
        scheduledLaps: Number.isInteger(event.scheduledLaps) && event.scheduledLaps! > 0 ? event.scheduledLaps : undefined,
        greenFlagLaps: Number.isInteger(event.greenFlagLaps) && event.greenFlagLaps! >= 0 ? event.greenFlagLaps : undefined,
        shortened: typeof event.shortened === 'boolean' ? event.shortened : undefined,
        manufacturerPoints: Array.isArray(event.manufacturerPoints) ? event.manufacturerPoints.filter((a: ManufacturerAward): boolean =>
          !!a && typeof a.name === 'string' && !!a.name.trim() && typeof a.group === 'string' && Number.isFinite(a.points)) : undefined,
        manufacturerPointsSource: event.manufacturerPointsSource,
        indyEnginePlaces: Array.isArray(event.indyEnginePlaces) ? event.indyEnginePlaces.filter((r: IndyEnginePlaces): boolean =>
          !!r && typeof r.name === 'string' && Array.isArray(r.positions) && r.positions.every((n: number): boolean =>
            Number.isInteger(n) && n > 0 && n <= 33)).map((r: IndyEnginePlaces): IndyEnginePlaces => ({
              name: r.name, positions: r.positions, wonRace: r.wonRace === true, wonPole: r.wonPole === true
            })) : undefined,
        indy500: typeof event.indy500 === 'boolean' ? event.indy500 : undefined, indyPoleNumber: event.indyPoleNumber, indyDayOneLeaderNumber: event.indyDayOneLeaderNumber,
        indyMileageAwards: Array.isArray(event.indyMileageAwards) ? event.indyMileageAwards.filter((a: IndyMileageAward): boolean =>
          !!a && typeof a.name === 'string' && !!a.name.trim() && Number.isFinite(a.points)) : undefined,
        wecHyperpoleOrder: Array.isArray(event.wecHyperpoleOrder) && event.wecHyperpoleOrder.every((n: string): boolean =>
          typeof n === 'string') ? event.wecHyperpoleOrder : undefined,
        wecHyperpoleSource: event.wecHyperpoleSource,
        wecRaceHours: event.wecRaceHours, wecPointsFactor: event.wecPointsFactor,
        status: event.status !== 'cancelled' && rows.length && (event.classificationStatus === 'final' || event.classificationStatus === 'provisional') ?
          'completed' : event.status || 'scheduled', classificationStatus: event.classificationStatus ||
          (rows.some(r => r.result.includes('暂定成绩')) ? 'provisional' : undefined), gridSource: event.gridSource, pointsSource: event.pointsSource,
        source: event.source, calendarSource: event.calendarSource, fiaDocument: event.fiaDocument, fiaPublishedAt: event.fiaPublishedAt,
        extraPointsSource: event.extraPointsSource,
        sessions: Array.isArray(event.sessions) ? event.sessions : [],
        qualifyingClassification: qualifying, qualifyingSource: event.qualifyingSource, classification: rows
      };
      const alias = (raw.series === 'f2' || raw.series === 'f3') && parsed.classification.length ?
        events.findIndex((other: SeriesEvent): boolean => sameJuniorResult(parsed, other)) : -1;
      if (reviewed.includes(parsed.id)) { parsed.reviewed = true; }
      if (alias < 0) { events.push(parsed); }
      else if (!events[alias].reviewed) {
        const currentFinal = officialJuniorFinal(parsed.classificationStatus, parsed.source);
        const previousFinal = officialJuniorFinal(events[alias].classificationStatus, events[alias].source);
        const scope = 'series/' + raw.series + '/' + raw.season;
        const currentRevision = parsed.fiaDocument ? juniorFiaRevision(scope, parsed.id, parsed) : undefined;
        const previous = events[alias];
        const previousRevision = previous.fiaDocument ? juniorFiaRevision(scope, previous.id, previous) : undefined;
        const prefer = currentRevision ? !previousRevision || newerJuniorFia(currentRevision, previousRevision) :
          !previousRevision && (currentFinal !== previousFinal ? currentFinal : parsed.classification.length > previous.classification.length);
        if (parsed.reviewed || prefer) {
          events[alias] = parsed;
        }
      }
    }
    if (raw.series === 'indycar') {
      // Older official dropdowns enumerate the finale first. Keep the source IDs for opening results.
      events.sort((first: SeriesEvent, second: SeriesEvent): number =>
        (first.date || '9999').localeCompare(second.date || '9999') || first.round - second.round);
    }
    return {
      series: raw.series, season: raw.season, seasonNumber: raw.seasonNumber, source: raw.source || '', license: raw.license || '',
      coverage: raw.coverage || '', attribution: raw.attribution || '', article: raw.article || '', resultRoundIds: raw.resultRoundIds,
      gap: raw.gap, events: events, calendarSource: raw.calendarSource, sessionDateSource: raw.sessionDateSource,
      standings: readStandings(raw.standings || [], raw.series, raw.season, includeWecEntries)
    };
  } catch (error) {
    return undefined;
  }
}

export function classNames(meeting: SeriesMeeting, eventId: string): string[] {
  const names: string[] = [];
  for (let index = 0; index < meeting.events.length; index++) {
    const event = meeting.events[index];
    if (event.id !== eventId) { continue; }
    for (let rowIndex = 0; rowIndex < event.classification.length; rowIndex++) {
      const name = event.classification[rowIndex].className || '总成绩';
      if (names.indexOf(name) < 0) { names.push(name); }
    }
  }
  return names;
}

const FE_FIRST_END_YEAR: number = 2015;

export function feSeasonNumber(label: string): number {
  const years = label.split('-');
  const end = Number(years[1]);
  if (!/^\d{4}-\d{4}$/.test(label) || Number(years[0]) !== end - 1 || end < FE_FIRST_END_YEAR) {
    throw new Error('Formula E 赛季无效');
  }
  return end - FE_FIRST_END_YEAR + 1;
}

export function seasonLabels(series: string, now: number): string[] {
  if (series === 'F2' || series === 'F3') {
    return SeasonWindow.years(series, now).map((year: number): string => year.toString());
  }
  const last = SeasonWindow.lastYear(now);
  const labels: string[] = [];
  if (series === 'WEC') {
    for (let year = last; year >= 2021; year--) { labels.push(`${year}`); }
    labels.push('2019-2020');
    labels.push('2018-2019');
    for (let year = 2017; year >= 2012; year--) { labels.push(`${year}`); }
    return labels;
  }
  if (series === 'FE') {
    for (let end = last; end >= FE_FIRST_END_YEAR; end--) { labels.push(`${end - 1}-${end}`); }
    return labels;
  }
  for (let year = last; year >= 1996; year--) { labels.push(`${year}`); }
  return labels;
}

export function restoreJuniorRaceDates(meeting: SeriesMeeting, archive: SeriesMeeting): void {
  if (meeting === archive || meeting.series !== archive.series || meeting.season !== archive.season) { return; }
  for (const event of meeting.events) {
    if (event.reviewed || event.status !== 'completed' || event.raceSchedule?.length) { continue; }
    const parts = event.id.split(':');
    const venueId = parts.slice(2, -1).join(':');
    const code = archive.resultRoundIds?.[venueId] || (parts[2] === 'wiki' ? parts[3] : '');
    const round = archive.events.find((item: SeriesEvent): boolean => item.id === event.id ||
      (!!event.weekendStartDate && item.weekendStartDate === event.weekendStartDate) ||
      (!!code && item.id.endsWith(':calendar:' + code)) ||
      (!!event.date && !!item.weekendStartDate && !!item.weekendEndDate &&
      item.weekendStartDate <= event.date && event.date <= item.weekendEndDate));
    if (!round?.raceSchedule?.length) { continue; }
    event.round = round.round;
    event.weekendStartDate = round.weekendStartDate;
    event.weekendEndDate = round.weekendEndDate;
    const ids = event.sessions.map((session: SeriesSession): string => juniorSessionId(session.id));
    event.raceSchedule = round.id === event.id ? round.raceSchedule :
      round.raceSchedule.filter((race: ArchivedRaceDate): boolean =>
        (ids.includes(juniorSessionId(race.id)) || (!!race.alias && ids.includes(juniorSessionId(race.alias)))) &&
        (ids.length !== 1 || !event.date || race.date === event.date));
    if (ids.length === 1 && event.raceSchedule.length === 1 && !event.date) { event.date = event.raceSchedule[0].date; }
  }
  if (!meeting.sessionDateSource) { meeting.sessionDateSource = archive.sessionDateSource; }
}

const ARCHIVE_RACE_NAMES: Record<string, string> = {
  'race': '正赛', 'fp1':'练习赛 1', 'fp2':'练习赛 2', 'fp3':'练习赛 3', 'practice':'练习赛', 'practice1':'练习赛 1', 'practice2':'练习赛 2', 'practice3':'练习赛 3', 'qualifying':'排位赛', 'sprint':'冲刺赛', 'feature-race': '主赛', 'sprint-race': '冲刺赛', 'sprint-race-1': '冲刺赛 1', 'sprint-race-2': '冲刺赛 2',
  'race-1': '第一场', 'race-2': '第二场', 'race-3': '第三场'
};

export interface MeetingSlot extends ArchivedRaceDate { label: string; status: string; }
export function meetingSlots(event: SeriesEvent): MeetingSlot[] {
  const rows = new Map<string,MeetingSlot>();
  for (const t of event.raceSchedule || []) {
    rows.set(t.id,{id:t.id,date:t.date,label:t.alias || ARCHIVE_RACE_NAMES[t.id] || t.id,
      startAtUtc:t.startAtUtc,endAtUtc:t.endAtUtc,localTime:t.localTime,status:event.status});
  }
  for (const s of event.sessions) {
    const t = rows.get(s.id);
    rows.set(s.id,{id:s.id,label:s.label || t?.label || s.id,status:s.status || event.status,
      date:t?.date || (s.id === 'race' ? event.date : ''),localTime:t?.localTime,
      startAtUtc:s.startAtUtc || t?.startAtUtc,endAtUtc:s.endAtUtc || t?.endAtUtc});
  }
  const list = Array.from(rows.values());
  const known = list.filter(r => !!r.startAtUtc && Number.isFinite(Date.parse(r.startAtUtc)))
    .sort((a,b): number => Date.parse(a.startAtUtc!) - Date.parse(b.startAtUtc!));
  let index = 0;
  return list.map(r => r.startAtUtc && Number.isFinite(Date.parse(r.startAtUtc)) ? known[index++] : r);
}

export function archiveRaceLabel(race: ArchivedRaceDate): string {
  const time = race.localTime ? ' · 计划 ' + race.localTime + '（赛道当地时间）' : '';
  return (ARCHIVE_RACE_NAMES[race.id] || race.id) + '  ' + race.date + time;
}

export function eventDateLabel(event: SeriesEvent): string {
  if (event.date) { return event.date; }
  const race = event.raceSchedule?.find(row => !!row.date && event.sessions.some(s => s.id === row.id && /race/.test(s.id)));
  if (race) { return race.date; }
  const start = event.weekendStartDate || '';
  const end = event.weekendEndDate || '';
  return start && end && start !== end ? `${start} – ${end}` : start || end;
}

export function statusLabel(status: string): string {
  if (status === 'completed') { return '已完赛'; }
  if (status === 'cancelled') { return '已取消'; }
  if (status === 'rescheduled') { return '已改期'; }
  return '计划中';
}
