import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { JuniorSeries } from '../domain/JuniorModels';
import { JuniorStandings, JuniorStandingsSnapshot } from '../domain/JuniorStandings';
import { JuniorStandingsSeed } from './JuniorStandingsSeed';

/** One authoritative cache shared by App and form processes, with isolated transactions. */
export class JuniorStandingsStore {
  private static instance: JuniorStandingsStore = new JuniorStandingsStore();
  private database: relationalStore.RdbStore | undefined = undefined;
  private opening: Promise<void> | undefined = undefined;
  private writes: Promise<void> = Promise.resolve();
  private migrated: Set<string> = new Set();

  static getInstance(): JuniorStandingsStore { return JuniorStandingsStore.instance; }

  async initialize(context: common.Context): Promise<void> {
    if (this.database) { return; }
    if (!this.opening) { this.opening = this.open(context); }
    const operation = this.opening;
    try { await operation; }
    finally { if (this.opening === operation) { this.opening = undefined; } }
  }

  private async open(context: common.Context): Promise<void> {
    const database = await relationalStore.getRdbStore(context, { name: 'harf1.db', securityLevel: relationalStore.SecurityLevel.S1 });
    try {
      await database.executeSql('CREATE TABLE IF NOT EXISTS JUNIOR_STANDINGS (SERIES TEXT NOT NULL, SEASON INTEGER NOT NULL, PAYLOAD TEXT NOT NULL, PRIMARY KEY (SERIES, SEASON))');
      this.database = database;
    } catch (error) {
      try { await database.close(); } catch (cleanupError) { console.warn('HarF1: junior database cleanup failed.'); }
      throw error as Error;
    }
  }

  private requireDatabase(): relationalStore.RdbStore {
    if (!this.database) { throw new Error('积分共享存储尚未初始化'); }
    return this.database;
  }

  private static decode(result: relationalStore.ResultSet, series: JuniorSeries, season: number): JuniorStandingsSnapshot | undefined {
    try {
      if (!result.goToFirstRow()) { return undefined; }
      const raw = result.getString(result.getColumnIndex('PAYLOAD'));
      if (raw.length > 250000) { return undefined; }
      try {
        const value = JSON.parse(raw) as JuniorStandingsSnapshot;
        return JuniorStandings.valid(value, series, season) && !JuniorStandings.isArchive(value) ? value : undefined;
      } catch (error) { return undefined; }
    } finally { result.close(); }
  }

  async read(series: JuniorSeries, season: number): Promise<JuniorStandingsSnapshot | undefined> {
    const result = await this.requireDatabase().querySql('SELECT PAYLOAD FROM JUNIOR_STANDINGS WHERE SERIES = ? AND SEASON = ?', [series, season]);
    return JuniorStandingsStore.decode(result, series, season);
  }

  /** Import only validated legacy records; never mutate/delete the old namespace. */
  async migrateLegacy(context: common.Context, series: JuniorSeries, season: number): Promise<void> {
    const key = `${series}_${season}`;
    if (season !== 2026 || this.migrated.has(key)) { return; }
    // Once a valid shared record exists it is authoritative, including after restart.
    if (await this.read(series, season)) { this.migrated.add(key); return; }
    const legacy = await preferences.getPreferences(context, { name: 'harf1_junior_standings' });
    const raw = await legacy.get(key, '') as string;
    if (typeof raw === 'string' && raw.length > 0 && raw.length <= 250000) {
      let snapshot: JuniorStandingsSnapshot | undefined = undefined;
      try { snapshot = JSON.parse(raw) as JuniorStandingsSnapshot; } catch (error) { /* Ignore corrupt old records. */ }
      const seed = JuniorStandingsSeed.get(series, season);
      if (snapshot && JuniorStandings.valid(snapshot, series, season) && !JuniorStandings.isArchive(snapshot) &&
        (!seed || snapshot.round >= seed.round)) {
        await this.save(snapshot, true);
      }
    }
    this.migrated.add(key);
  }

  save(snapshot: JuniorStandingsSnapshot, importing: boolean = false): Promise<void> {
    if (!snapshot || !JuniorStandings.valid(snapshot, snapshot.series, snapshot.season) || JuniorStandings.isArchive(snapshot)) {
      return Promise.reject(new Error('不能保存无效或只读的积分档案'));
    }
    const payload = JSON.stringify(snapshot);
    if (payload.length > 250000) { return Promise.reject(new Error('积分缓存超出大小限制')); }
    const copy = JSON.parse(payload) as JuniorStandingsSnapshot;
    const operation = this.writes.then((): Promise<void> => this.saveWithRetry(copy, payload, importing));
    this.writes = operation.then((): void => {}, (): void => {});
    return operation;
  }

  private async saveWithRetry(snapshot: JuniorStandingsSnapshot, payload: string, importing: boolean): Promise<void> {
    for (let attempt = 0; attempt < 3; attempt++) {
      try { await this.saveTransaction(snapshot, payload, importing); return; }
      catch (error) {
        if ((error as BusinessError).code !== 14800024 || attempt === 2) { throw error as Error; }
        await new Promise<void>((resolve): void => { setTimeout((): void => resolve(), 50 * (attempt + 1)); });
      }
    }
  }

  private async saveTransaction(snapshot: JuniorStandingsSnapshot, payload: string, importing: boolean): Promise<void> {
    const transaction = await this.requireDatabase().createTransaction();
    try {
      const result = await transaction.querySql('SELECT PAYLOAD FROM JUNIOR_STANDINGS WHERE SERIES = ? AND SEASON = ?', [snapshot.series, snapshot.season]);
      const previous = JuniorStandingsStore.decode(result, snapshot.series, snapshot.season);
      if (previous && (previous.round > snapshot.round || (importing && previous.round === snapshot.round &&
        Date.parse(previous.fetchedAt) >= Date.parse(snapshot.fetchedAt)))) {
        if (!importing) { throw new Error('官网返回较早站次，已保留较新的积分'); }
      } else {
        await transaction.execute('INSERT OR REPLACE INTO JUNIOR_STANDINGS (SERIES, SEASON, PAYLOAD) VALUES (?, ?, ?)',
          [snapshot.series, snapshot.season, payload]);
      }
      await transaction.commit();
    } catch (error) {
      try { await transaction.rollback(); } catch (cleanupError) { console.warn('HarF1: junior transaction rollback failed.'); }
      throw error as Error;
    }
  }
}
