import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { F1ResultKind, F1ResultSnapshot, F1Results } from '../domain/F1Results';

/** Separate rows from championship totals and widget configuration. */
export class F1ResultsStore {
  private static instance: F1ResultsStore = new F1ResultsStore();
  private database: relationalStore.RdbStore | undefined = undefined;
  private opening: Promise<void> | undefined = undefined;
  private writes: Promise<void> = Promise.resolve();
  static getInstance(): F1ResultsStore { return F1ResultsStore.instance; }
  async initialize(context: common.Context): Promise<void> {
    if (this.database) { return; }
    if (!this.opening) { this.opening = this.open(context); }
    const pending = this.opening;
    try { await pending; } finally { if (this.opening === pending) { this.opening = undefined; } }
  }
  private async open(context: common.Context): Promise<void> {
    const database = await relationalStore.getRdbStore(context, { name: 'harf1.db', securityLevel: relationalStore.SecurityLevel.S1 });
    try {
      await database.executeSql('CREATE TABLE IF NOT EXISTS F1_SESSION_RESULTS (SEASON INTEGER NOT NULL, ROUND INTEGER NOT NULL, KIND TEXT NOT NULL, PAYLOAD TEXT NOT NULL, PRIMARY KEY (SEASON, ROUND, KIND))');
      this.database = database;
    } catch (error) {
      try { await database.close(); } catch (cleanupError) { console.warn('HarF1: result database cleanup failed'); }
      throw error as Error;
    }
  }
  private requireDatabase(): relationalStore.RdbStore {
    if (!this.database) { throw new Error('赛果缓存尚未初始化'); }
    return this.database;
  }
  async read(season: number, round: number, kind: F1ResultKind): Promise<F1ResultSnapshot | undefined> {
    if (!F1Results.supported(season, round, kind)) { throw new Error('不支持的赛果缓存'); }
    const result = await this.requireDatabase().querySql('SELECT PAYLOAD FROM F1_SESSION_RESULTS WHERE SEASON = ? AND ROUND = ? AND KIND = ?', [season, round, kind]);
    try {
      if (!result.goToFirstRow()) { return undefined; }
      const raw = result.getString(result.getColumnIndex('PAYLOAD'));
      if (raw.length > 250000) { return undefined; }
      try {
        const cached = JSON.parse(raw) as F1ResultSnapshot;
        return F1Results.valid(cached) && cached.season === season && cached.round === round && cached.kind === kind ? cached : undefined;
      } catch (error) { return undefined; }
    } finally { result.close(); }
  }
  // Include the live single-session cache when the season archive has not caught up.
  async classifiedSessions(season: number): Promise<F1ResultSnapshot[]> {
    const rows = await this.requireDatabase().querySql(
      "SELECT ROUND, KIND, PAYLOAD FROM F1_SESSION_RESULTS WHERE SEASON = ? AND KIND IN ('race','qualifying')", [season]);
    const sessions: F1ResultSnapshot[] = [];
    try {
      while (rows.goToNextRow()) {
        const raw = rows.getString(rows.getColumnIndex('PAYLOAD'));
        if (raw.length > 250000) { continue; }
        try {
          const item = JSON.parse(raw) as F1ResultSnapshot;
          if (F1Results.valid(item) && item.season === season && item.round === rows.getLong(rows.getColumnIndex('ROUND')) &&
            item.kind === rows.getString(rows.getColumnIndex('KIND'))) { sessions.push(item); }
        } catch { /* Other cached sessions can still be used. */ }
      }
    } finally { rows.close(); }
    return sessions;
  }
  save(snapshot: F1ResultSnapshot): Promise<void> {
    if (!F1Results.valid(snapshot)) { return Promise.reject(new Error('赛果未通过完整性校验')); }
    const payload = JSON.stringify(snapshot);
    if (payload.length > 250000) { return Promise.reject(new Error('赛果缓存过大')); }
    const season = snapshot.season; const round = snapshot.round; const kind = snapshot.kind;
    const operation = this.writes.then(async (): Promise<void> => {
      for (let attempt = 0; attempt < 3; attempt++) {
        let transaction: relationalStore.Transaction | undefined = undefined;
        try {
          transaction = await this.requireDatabase().createTransaction();
          await transaction.execute('INSERT OR REPLACE INTO F1_SESSION_RESULTS (SEASON, ROUND, KIND, PAYLOAD) VALUES (?, ?, ?, ?)', [season, round, kind, payload]);
          await transaction.commit(); return;
        } catch (error) {
          if (transaction) { try { await transaction.rollback(); } catch (cleanupError) { console.warn('HarF1: result transaction rollback failed'); } }
          if ((error as BusinessError).code !== 14800024 || attempt === 2) { throw error as Error; }
          await new Promise<void>((resolve): void => { setTimeout((): void => resolve(), 50 * (attempt + 1)); });
        }
      }
    });
    this.writes = operation.then((): void => {}, (): void => {}); return operation;
  }
}
