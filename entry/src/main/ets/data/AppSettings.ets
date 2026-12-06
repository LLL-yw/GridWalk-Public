import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';

export type AppSettingValue = string | number | boolean;
export type AppSettingTransform = (previous: AppSettingValue) => AppSettingValue;
interface SettingEntry { key: string; value: AppSettingValue; }
interface SettingsRecord { entries: SettingEntry[]; recovered: boolean; }

/** An immutable read view; asynchronous UI initialization cannot observe a half-save. */
export class AppSettingsSnapshot {
  readonly recovered: boolean;
  private entries: SettingEntry[];
  constructor(record: SettingsRecord) {
    this.recovered = record.recovered;
    this.entries = record.entries.map((entry: SettingEntry): SettingEntry => ({ key: entry.key, value: entry.value }));
  }
  async get(key: string, fallback: AppSettingValue): Promise<AppSettingValue> {
    const found = this.entries.find((entry: SettingEntry): boolean => entry.key === key);
    return found ? found.value : fallback;
  }
}

/** App choices migrate read-only from Preferences to one transactional active/backup pair. */
export class AppSettings {
  private static database: relationalStore.RdbStore | undefined = undefined;
  private static writes: Promise<void> = Promise.resolve();
  private reading: Promise<AppSettingsSnapshot> | undefined = undefined;
  status: string = '';

  async open(context: common.Context): Promise<AppSettingsSnapshot> {
    if (!this.reading) {
      const operation = AppSettings.writes.then(async (): Promise<AppSettingsSnapshot> => {
        await AppSettings.initialize(context);
        return new AppSettingsSnapshot(await AppSettings.loadOrMigrate(context));
      });
      AppSettings.writes = operation.then((): void => {}, (): void => {});
      this.reading = operation;
    }
    const pending = this.reading;
    try {
      const snapshot = await pending;
      this.status = snapshot.recovered ? '设置已从上一份有效记录恢复，请核对外观、赛季、关注和已有日历提醒' : '';
      return snapshot;
    } finally { if (this.reading === pending) { this.reading = undefined; } }
  }

  save(context: common.Context, key: string, value: AppSettingValue, clearKey: string = ''): Promise<void> {
    if ((clearKey && (!AppSettings.validKey(clearKey) || clearKey === key)) || !AppSettings.validKey(key) || !AppSettings.validValue(value)) { return Promise.reject(new Error('设置内容无效')); }
    // Reserve order before awaiting initialization; later choices cannot overtake this one.
    const operation = AppSettings.writes.then(async (): Promise<void> => {
      await AppSettings.initialize(context);
      await AppSettings.loadOrMigrate(context);
      await AppSettings.writeWithRetry(key, value, undefined, clearKey);
      this.status = '';
    });
    AppSettings.writes = operation.then((): void => {}, (): void => {});
    return operation;
  }

  /** Pure synchronous read/modify/write of one scalar inside the existing isolated transaction. */
  modify(context: common.Context, key: string, transform: AppSettingTransform, fallback: AppSettingValue): Promise<AppSettingValue> {
    if (!AppSettings.validKey(key) || !AppSettings.validValue(fallback) || typeof transform !== 'function') {
      return Promise.reject(new Error('设置更新内容无效'));
    }
    const operation = AppSettings.writes.then(async (): Promise<AppSettingValue> => {
      await AppSettings.initialize(context);
      await AppSettings.loadOrMigrate(context);
      const value = await AppSettings.writeWithRetry(key, fallback, transform);
      this.status = ''; return value;
    });
    AppSettings.writes = operation.then((): void => {}, (): void => {});
    return operation;
  }

  private static async initialize(context: common.Context): Promise<void> {
    if (AppSettings.database) { return; }
    const database = await relationalStore.getRdbStore(context, { name: 'harf1.db', securityLevel: relationalStore.SecurityLevel.S1 });
    try {
      await database.executeSql('CREATE TABLE IF NOT EXISTS APP_SETTINGS (ID TEXT PRIMARY KEY, PAYLOAD TEXT NOT NULL)');
      AppSettings.database = database;
    } catch (error) {
      try { await database.close(); } catch (cleanupError) { console.warn('HarF1: settings database cleanup failed.'); }
      throw error as Error;
    }
  }

  private static databaseHandle(): relationalStore.RdbStore {
    if (!AppSettings.database) { throw new Error('设置存储尚未初始化'); }
    return AppSettings.database;
  }

  private static validKey(key: string): boolean {
    return typeof key === 'string' && /^[a-zA-Z][a-zA-Z0-9_]{0,99}$/.test(key) && key !== 'constructor' && key !== 'prototype';
  }
  private static validValue(value: AppSettingValue): boolean {
    return (typeof value === 'string' && value.length <= 600000) || typeof value === 'boolean' ||
      (typeof value === 'number' && Number.isFinite(value));
  }

  private static decode(raw: string): SettingEntry[] | undefined {
    if (raw.length > 1000000) { return undefined; }
    try {
      const entries = JSON.parse(raw) as SettingEntry[];
      if (!Array.isArray(entries) || entries.length > 128) { return undefined; }
      const keys: Set<string> = new Set();
      for (const entry of entries) {
        if (!entry || !AppSettings.validKey(entry.key) || !AppSettings.validValue(entry.value) || keys.has(entry.key)) { return undefined; }
        keys.add(entry.key);
      }
      return entries;
    } catch (error) { return undefined; }
  }

  private static readResult(result: relationalStore.ResultSet): SettingsRecord | undefined {
    let active: SettingEntry[] | undefined = undefined;
    let previous: SettingEntry[] | undefined = undefined;
    let rows = 0;
    try {
      while (result.goToNextRow()) {
        rows++;
        const id = result.getString(result.getColumnIndex('ID'));
        const entries = AppSettings.decode(result.getString(result.getColumnIndex('PAYLOAD')));
        if (id === 'active') { active = entries; }
        else if (id === 'previous') { previous = entries; }
      }
    } finally { result.close(); }
    if (active) { return { entries: active, recovered: false }; }
    if (previous) { return { entries: previous, recovered: true }; }
    if (rows > 0) { throw new Error('本地设置记录损坏，已停止覆盖，请检查存储'); }
    return undefined;
  }

  private static async loadOrMigrate(context: common.Context): Promise<SettingsRecord> {
    const existing = AppSettings.readResult(await AppSettings.databaseHandle().querySql('SELECT ID, PAYLOAD FROM APP_SETTINGS'));
    if (existing) { return existing; }
    const legacy = await preferences.getPreferences(context, { name: 'harf1_settings' });
    const fields = await legacy.getAll() as Record<string, AppSettingValue>;
    const entries: SettingEntry[] = [];
    for (const key of Object.keys(fields)) {
      if (AppSettings.validKey(key) && AppSettings.validValue(fields[key])) { entries.push({ key: key, value: fields[key] }); }
    }
    const payload = JSON.stringify(entries);
    if (!AppSettings.decode(payload)) { throw new Error('旧设置超出迁移限制，已保留原记录'); }
    // INSERT OR IGNORE keeps a concurrently initialized process's valid active row.
    const transaction = await AppSettings.databaseHandle().createTransaction();
    try {
      await transaction.execute('INSERT OR IGNORE INTO APP_SETTINGS (ID, PAYLOAD) VALUES (?, ?)', ['active', payload]);
      await transaction.commit();
    } catch (error) {
      try { await transaction.rollback(); } catch (cleanupError) { console.warn('HarF1: settings migration rollback failed.'); }
      throw error as Error;
    }
    const migrated = AppSettings.readResult(await AppSettings.databaseHandle().querySql('SELECT ID, PAYLOAD FROM APP_SETTINGS'));
    if (!migrated) { throw new Error('设置迁移未完成，请重试'); }
    return migrated;
  }

  private static async writeWithRetry(key: string, value: AppSettingValue, transform?: AppSettingTransform, clearKey: string = ''): Promise<AppSettingValue> {
    for (let attempt = 0; attempt < 3; attempt++) {
      try { return await AppSettings.commit(key, value, transform, clearKey); }
      catch (error) {
        if ((error as BusinessError).code !== 14800024 || attempt === 2) { throw error as Error; }
        await new Promise<void>((resolve): void => { setTimeout((): void => resolve(), 50 * (attempt + 1)); });
      }
    }
    throw new Error('设置更新未完成');
  }

  private static async commit(key: string, value: AppSettingValue, transform?: AppSettingTransform, clearKey: string = ''): Promise<AppSettingValue> {
    const transaction = await AppSettings.databaseHandle().createTransaction();
    try {
      const previous = AppSettings.readResult(await transaction.querySql('SELECT ID, PAYLOAD FROM APP_SETTINGS'));
      if (!previous) { throw new Error('设置记录尚未就绪'); }
      const existing = previous.entries.find((entry: SettingEntry): boolean => entry.key === key);
      const updated = transform ? transform(existing ? existing.value : value) : value;
      if (!AppSettings.validValue(updated)) { throw new Error('设置更新结果无效'); }
      const next = previous.entries.filter((entry: SettingEntry): boolean => entry.key !== key && entry.key !== clearKey);
      next.push({ key: key, value: updated });
      const payload = JSON.stringify(next);
      if (!AppSettings.decode(payload)) { throw new Error('设置大小超出限制'); }
      await transaction.execute('INSERT OR REPLACE INTO APP_SETTINGS (ID, PAYLOAD) VALUES (?, ?)', ['previous', JSON.stringify(previous.entries)]);
      await transaction.execute('INSERT OR REPLACE INTO APP_SETTINGS (ID, PAYLOAD) VALUES (?, ?)', ['active', payload]);
      await transaction.commit(); return updated;
    } catch (error) {
      try { await transaction.rollback(); } catch (cleanupError) { console.warn('HarF1: settings transaction rollback failed.'); }
      throw error as Error;
    }
  }
}
