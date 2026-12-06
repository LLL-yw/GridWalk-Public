import { F1ResultKind, F1ResultRow, F1Results } from '../domain/F1Results';

interface ResultDriver { driverId: string; givenName: string; familyName: string; code?: string; }
interface ResultConstructor { constructorId: string; name: string; }
interface ResultTime { time?: string; }
interface ResultFastestLap { Time?: ResultTime; }
interface ResultCircuit { circuitId: string; }
interface RawResult {
  Driver: ResultDriver; Constructor?: ResultConstructor; position?: string; positionText?: string; points?: string;
  grid?: string; laps?: string; status?: string; Time?: ResultTime; Q1?: string; Q2?: string; Q3?: string;
  FastestLap?: ResultFastestLap;
}
interface ResultRace {
  season: string; round: string; raceName: string; date: string; Circuit: ResultCircuit;
  Results?: RawResult[]; QualifyingResults?: RawResult[]; SprintResults?: RawResult[];
}
interface ResultTable { season: string; round?: string; Races: ResultRace[]; }
interface ResultMetadata { series: string; limit: string; offset: string; total: string; RaceTable: ResultTable; }
interface ResultEnvelope { MRData: ResultMetadata; }
export interface F1ResultPage {
  total: number; offset: number; limit: number; raceName: string; circuitId: string; date: string; rows: F1ResultRow[];
}

export class F1ResultsParser {
  static parse(body: string, season: number, round: number, kind: F1ResultKind, offset: number): F1ResultPage {
    if (!F1Results.supported(season, round, kind) || !body || body.length > 1000000) { throw new Error('赛果请求或响应大小无效'); }
    let parsed: ResultEnvelope;
    try { parsed = JSON.parse(body) as ResultEnvelope; } catch (error) { throw new Error('Jolpica：赛果响应不是有效 JSON'); }
    const data = parsed?.MRData; const table = data?.RaceTable;
    if (!data || data.series !== 'f1' || !table || F1ResultsParser.integer(table.season, 1950, 2100) !== season ||
      (table.round !== undefined && F1ResultsParser.integer(table.round, 1, 40) !== round) || !Array.isArray(table.Races) || table.Races.length > 1) {
      throw new Error('Jolpica：赛果系列、年份或站次不匹配');
    }
    const total = F1ResultsParser.integer(data.total, 0, 60); const limit = F1ResultsParser.integer(data.limit, 1, 1000);
    const actualOffset = F1ResultsParser.integer(data.offset, 0, 60);
    if (actualOffset !== offset) { throw new Error('Jolpica：赛果分页偏移无效'); }
    if (table.Races.length === 0) {
      if (total !== 0 || offset !== 0) { throw new Error('Jolpica：赛果缺少页面'); }
      return { total: 0, offset: 0, limit: limit, raceName: '', circuitId: '', date: '', rows: [] };
    }
    const race = table.Races[0];
    if (!race || F1ResultsParser.integer(race.season, 1950, 2100) !== season || F1ResultsParser.integer(race.round, 1, 40) !== round ||
      !race.Circuit || !F1Results.id(race.Circuit.circuitId) || !F1Results.date(race.date)) { throw new Error('Jolpica：赛果赛事资料不匹配'); }
    const raw = kind === 'race' ? race.Results : kind === 'qualifying' ? race.QualifyingResults : race.SprintResults;
    if (!Array.isArray(raw) || raw.length > limit || offset + raw.length > total || (total > 0 && raw.length === 0)) { throw new Error('Jolpica：赛果列表不完整'); }
    const rows = raw.map((row: RawResult): F1ResultRow => F1ResultsParser.row(row, kind));
    return { total: total, offset: offset, limit: limit, raceName: F1ResultsParser.text(race.raceName, true),
      circuitId: race.Circuit.circuitId, date: race.date, rows: rows };
  }
  private static row(row: RawResult, kind: F1ResultKind): F1ResultRow {
    if (!row?.Driver || !F1Results.id(row.Driver.driverId) || (row.Constructor && !F1Results.id(row.Constructor.constructorId))) { throw new Error('Jolpica：赛果缺少对象身份'); }
    const position = row.position === undefined || row.position === '' ? undefined : F1ResultsParser.integer(row.position, 0, 1000);
    return { driverId: row.Driver.driverId, name: `${F1ResultsParser.text(row.Driver.givenName, true)} ${F1ResultsParser.text(row.Driver.familyName, true)}`,
      code: F1ResultsParser.text(row.Driver.code), teamId: row.Constructor?.constructorId || '',
      teamName: F1ResultsParser.text(row.Constructor?.name, row.Constructor !== undefined),
      position: position === 0 ? undefined : position, positionText: F1ResultsParser.text(row.positionText),
      points: kind === 'qualifying' ? undefined : F1ResultsParser.points(row.points),
      grid: row.grid === undefined ? undefined : F1ResultsParser.integer(row.grid, 0, 1000),
      laps: row.laps === undefined ? undefined : F1ResultsParser.integer(row.laps, 0, 2000),
      status: F1ResultsParser.text(row.status), time: F1ResultsParser.text(row.Time?.time),
      q1: F1ResultsParser.text(row.Q1), q2: F1ResultsParser.text(row.Q2), q3: F1ResultsParser.text(row.Q3),
      fastestLap: F1ResultsParser.text(row.FastestLap?.Time?.time) };
  }
  private static integer(raw: string, minimum: number, maximum: number): number {
    if (typeof raw !== 'string' || !/^\d+$/.test(raw)) { throw new Error('Jolpica：赛果数字字段无效'); }
    const value = Number(raw);
    if (!Number.isSafeInteger(value) || value < minimum || value > maximum) { throw new Error('Jolpica：赛果数字超出范围'); }
    return value;
  }
  private static points(raw: string | undefined): number {
    if (typeof raw !== 'string' || !/^\d+(\.\d+)?$/.test(raw) || !Number.isFinite(Number(raw)) || Number(raw) > 1000) { throw new Error('Jolpica：本场积分无效'); }
    return Number(raw);
  }
  private static text(raw: string | undefined, required: boolean = false): string {
    if (raw === undefined && !required) { return ''; }
    if (typeof raw !== 'string' || raw.length > 200 || /[\u0000-\u001F\u007F]/.test(raw) || (required && !raw.trim())) { throw new Error('Jolpica：赛果文本字段无效'); }
    return raw.trim();
  }
}
