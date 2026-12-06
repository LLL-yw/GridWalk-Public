import { SeasonCatalog } from './SeasonCatalog';

export type F1ResultKind = 'race' | 'qualifying' | 'sprint';
export interface F1ResultRow {
  driverId: string; name: string; code: string; teamId: string; teamName: string;
  position?: number; positionText: string; points?: number; grid?: number; laps?: number;
  status: string; time: string; q1: string; q2: string; q3: string; fastestLap: string;
}
export interface F1ResultSnapshot {
  season: number; round: number; kind: F1ResultKind; raceName: string; circuitId: string;
  date: string; fetchedAt: string; sourceUrl: string; rows: F1ResultRow[];
}

export class F1Results {
  static kind(value: string): boolean { return value === 'race' || value === 'qualifying' || value === 'sprint'; }
  static supported(season: number, round: number, kind: string): boolean {
    return SeasonCatalog.get('F1', season) !== undefined && Number.isInteger(round) && round >= 1 && round <= 40 && F1Results.kind(kind);
  }
  static url(season: number, round: number, kind: F1ResultKind): string {
    if (!F1Results.supported(season, round, kind)) { throw new Error('尚未支持该赛季或场次成绩'); }
    return `https://api.jolpi.ca/ergast/f1/${season}/${round}/${kind === 'race' ? 'results' : kind}.json`;
  }
  static label(kind: F1ResultKind): string { return kind === 'race' ? '正赛赛果' : kind === 'qualifying' ? '排位成绩' : '冲刺赛果'; }
  static utc(value: string): boolean {
    return typeof value === 'string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(value) &&
      Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0, 19) === value.slice(0, 19);
  }
  static date(value: string): boolean {
    return typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(Date.parse(value + 'T00:00:00Z')) &&
      new Date(value + 'T00:00:00Z').toISOString().slice(0, 10) === value;
  }
  static valid(snapshot: F1ResultSnapshot, bundled: boolean = false): boolean {
    if (!snapshot || !F1Results.supported(snapshot.season, snapshot.round, snapshot.kind)) { return false; }
    const archive = bundled && /^https:\/\/github\.com\/f1db\/f1db\/releases\/tag\/v\d{4}\.\d+\.\d+$/.test(snapshot.sourceUrl);
    if ((!archive && snapshot.sourceUrl !== F1Results.url(snapshot.season, snapshot.round, snapshot.kind)) ||
      !F1Results.utc(snapshot.fetchedAt) ||
      !F1Results.date(snapshot.date) || Number(snapshot.date.slice(0, 4)) !== snapshot.season ||
      !F1Results.text(snapshot.raceName, 200, true) ||
      !F1Results.id(snapshot.circuitId) || !Array.isArray(snapshot.rows) || snapshot.rows.length < 1 || snapshot.rows.length > 60) { return false; }
    const drivers: Set<string> = new Set(); const positions: Set<number> = new Set();
    for (const row of snapshot.rows) {
      if (!row || !F1Results.id(row.driverId) || drivers.has(row.driverId) || !F1Results.text(row.name, 200, true) ||
        !F1Results.text(row.code, 8) || typeof row.teamId !== 'string' || (row.teamId !== '' && !F1Results.id(row.teamId)) ||
        !F1Results.text(row.teamName, 200, row.teamId !== '') || !F1Results.optionalInteger(row.position, 1, 1000) ||
        (row.position !== undefined && positions.has(row.position)) || !F1Results.optionalInteger(row.grid, 0, 1000) || !F1Results.optionalInteger(row.laps, 0, 2000)) { return false; }
      const text: string[] = [row.positionText, row.status, row.time, row.q1, row.q2, row.q3, row.fastestLap];
      if (text.some((value: string): boolean => typeof value !== 'string' || value.length > 150 || /[\u0000-\u001F\u007F]/.test(value))) { return false; }
      if (row.position !== undefined && /^\d+$/.test(row.positionText) && Number(row.positionText) !== row.position) { return false; }
      if (row.points === undefined) {
        if (snapshot.kind !== 'qualifying' && !archive) { return false; }
      } else if (snapshot.kind === 'qualifying' || typeof row.points !== 'number' ||
        !Number.isFinite(row.points) || row.points < 0 || row.points > 1000) { return false; }
      drivers.add(row.driverId); if (row.position !== undefined) { positions.add(row.position); }
    }
    return true;
  }
  static id(value: string): boolean { return typeof value === 'string' && /^[A-Za-z0-9_-]{1,100}$/.test(value); }
  private static text(value: string, maximum: number, required: boolean = false): boolean {
    return typeof value === 'string' && value.length <= maximum && !/[\u0000-\u001F\u007F]/.test(value) && (!required || !!value.trim());
  }
  private static optionalInteger(value: number | undefined, min: number, max: number): boolean {
    return value === undefined || (Number.isInteger(value) && value >= min && value <= max);
  }
  static status(raw: string): string {
    if (raw === 'Finished') { return '完赛'; }
    if (raw === 'Retired') { return '退赛'; }
    if (raw === 'Disqualified') { return '取消资格'; }
    if (raw === 'Did not start') { return '未起步'; }
    if (raw === 'Not classified') { return '未列入成绩'; }
    const laps = /^\+(\d+) Laps?$/.exec(raw);
    return laps ? `落后 ${laps[1]} 圈` : raw;
  }
}
