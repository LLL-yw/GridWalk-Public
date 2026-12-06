import { SeasonWindow } from '../domain/SeasonWindow';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { resourceManager } from '@kit.LocalizationKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { DriverStanding, RaceSession, RaceWeekend, SeasonSnapshot, TeamStanding, WidgetConfig, WidgetKind, WidgetTheme, WidgetSeries } from '../domain/F1Models';
import { DisplayPreferences, DisplaySettings } from '../domain/DisplayPreferences';

const DATABASE_NAME: string = 'harf1.db';
const SNAPSHOT_KEY: string = 'active';
const DISPLAY_PREFERENCES_KEY: string = 'display';
const RESIZE_SOURCE_TTL: number = 10 * 60 * 1000;
const FOCUS_SOURCE_SQL: string = "SELECT W.FORM_ID, W.KIND, W.ENTITY_ID, W.SEASON, W.THEME, COALESCE(S.SERIES, 'F1') AS SERIES FROM WIDGET_CONFIG W " +
  "LEFT JOIN WIDGET_SERIES S ON S.FORM_ID = W.FORM_ID WHERE W.FORM_ID = ? AND W.KIND = ? AND W.ENTITY_ID <> '' " +
  'UNION ALL SELECT FORM_ID, KIND, ENTITY_ID, SEASON, THEME, SERIES FROM WIDGET_RESIZE_SOURCE WHERE FORM_ID = ? AND KIND = ? ' +
  'AND REMOVED_AT >= ? AND NOT EXISTS (SELECT 1 FROM WIDGET_CONFIG WHERE FORM_ID = ?) LIMIT 1';

interface SqlWrite {
  sql: string;
  args: relationalStore.ValueType[];
}

/**
 * App and FormExtensionAbility open the same application database independently.
 * Each form has its own row, so updating one card cannot overwrite other cards.
 * API 23 target: isolated createTransaction is used instead of beginTransaction,
 * whose legacy API explicitly does not support multiple processes.
 */
export class F1Store {
  private static instance: F1Store = new F1Store();
  private database: relationalStore.RdbStore | undefined = undefined;
  private resources?: resourceManager.ResourceManager;
  private bundledSnapshots: Map<number, SeasonSnapshot> = new Map();
  private initialization: Promise<void> | undefined = undefined;
  private writeQueue: Promise<void> = Promise.resolve();

  private constructor() {}

  static getInstance(): F1Store {
    return F1Store.instance;
  }

  async initialize(context: common.Context): Promise<void> {
    if (this.database !== undefined) {
      return;
    }
    if (this.initialization === undefined) {
      this.initialization = this.openDatabase(context);
    }
    const pending: Promise<void> = this.initialization;
    try {
      await pending;
    } finally {
      if (this.initialization === pending) {
        this.initialization = undefined;
      }
    }
  }

  private async openDatabase(context: common.Context): Promise<void> {
    const config: relationalStore.StoreConfig = {
      name: DATABASE_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const database: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
    try {
      await database.executeSql('CREATE TABLE IF NOT EXISTS SEASON_SNAPSHOT (ID TEXT PRIMARY KEY, PAYLOAD TEXT NOT NULL)');
      await database.executeSql('CREATE TABLE IF NOT EXISTS WIDGET_CONFIG (FORM_ID TEXT PRIMARY KEY, KIND TEXT NOT NULL, ENTITY_ID TEXT NOT NULL, SEASON INTEGER NOT NULL, THEME TEXT NOT NULL)');
      // Additive metadata: legacy rows remain intact and read as F1 through COALESCE.
      await database.executeSql('CREATE TABLE IF NOT EXISTS WIDGET_SERIES (FORM_ID TEXT PRIMARY KEY, SERIES TEXT NOT NULL)');
      await database.executeSql('CREATE TABLE IF NOT EXISTS WIDGET_RESIZE_SOURCE (FORM_ID TEXT PRIMARY KEY, KIND TEXT NOT NULL, ENTITY_ID TEXT NOT NULL, SEASON INTEGER NOT NULL, THEME TEXT NOT NULL, SERIES TEXT NOT NULL, REMOVED_AT INTEGER NOT NULL)');
      await database.executeSql('CREATE TABLE IF NOT EXISTS WIDGET_DELIVERY (FORM_ID TEXT PRIMARY KEY, SIGNATURE TEXT NOT NULL)');
      await database.executeSql('CREATE TABLE IF NOT EXISTS WIDGET_FOCUS_RENDER (CHOICE TEXT PRIMARY KEY, PAYLOAD TEXT NOT NULL)');
      await database.executeSql('CREATE TABLE IF NOT EXISTS DISPLAY_PREFERENCES (ID TEXT PRIMARY KEY, PAYLOAD TEXT NOT NULL)');
      this.database = database;
      this.resources = context.resourceManager;
    } catch (error) {
      try {
        await database.close();
      } catch (cleanupFailure) {
        console.error('HarF1: failed to close a database after schema initialization failed.');
      }
      throw error as Error;
    }
  }

  private requireDatabase(): relationalStore.RdbStore {
    if (this.database === undefined) {
      throw new Error('F1Store must be initialized with an Ability context before use.');
    }
    return this.database;
  }

  async readSnapshot(season?: number): Promise<SeasonSnapshot | undefined> {
    if (season === undefined) {
      const active = await this.readSnapshotByKey(SNAPSHOT_KEY);
      return this.displaySnapshot(active, active?.season || SeasonWindow.currentSeason(Date.now()));
    }
    if (!Number.isInteger(season) || season < 1950) {
      throw new Error('Select a valid, explicit cached season.');
    }
    const cached: SeasonSnapshot | undefined = await this.readSnapshotByKey(`season:${season}`);
    if (cached !== undefined && cached.season === season) {
      return this.displaySnapshot(cached, season);
    }
    // Existing databases may only have the active row. Reading an archive never
    // changes active, and another year's active snapshot must not fill this card.
    const legacy: SeasonSnapshot | undefined = await this.readSnapshotByKey(SNAPSHOT_KEY);
    return this.displaySnapshot(legacy?.season === season ? legacy : undefined, season);
  }

  private async displaySnapshot(cached: SeasonSnapshot | undefined, season: number): Promise<SeasonSnapshot | undefined> {
    const bundled = await this.bundledSnapshot(season);
    if (!bundled) { return cached?.isDemo ? undefined : cached; }
    if (cached && !cached.isDemo) {
      const received = Date.parse(cached.fetchedAt);
      if ((cached.standingsRound || 0) > (bundled.standingsRound || 0) ||
        (Number.isFinite(received) && received >= Date.parse(bundled.fetchedAt))) { return cached; }
    }
    // Keep the installed snapshot immutable, including when forms and the page share this process.
    return JSON.parse(JSON.stringify(bundled)) as SeasonSnapshot;
  }

  private async bundledSnapshot(season: number): Promise<SeasonSnapshot | undefined> {
    if (!this.resources) { return undefined; }
    const existing = this.bundledSnapshots.get(season);
    if (existing) { return existing; }
    try {
      const bytes = await this.resources.getRawFileContent('offline/home-' + season + '.json');
      const snapshot = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as SeasonSnapshot;
      if (isValidSnapshot(snapshot) && !snapshot.isDemo && snapshot.season === season && Number.isFinite(Date.parse(snapshot.fetchedAt))) {
        this.bundledSnapshots.set(season, snapshot);
        return snapshot;
      }
      return undefined;
    } catch (error) { return undefined; }
  }

  private async readSnapshotByKey(key: string): Promise<SeasonSnapshot | undefined> {
    const result: relationalStore.ResultSet = await this.requireDatabase().querySql(
      'SELECT PAYLOAD FROM SEASON_SNAPSHOT WHERE ID = ?', [key]);
    try {
      if (!result.goToFirstRow()) {
        return undefined;
      }
      const payload: string = result.getString(result.getColumnIndex('PAYLOAD'));
      try {
        const snapshot: SeasonSnapshot = JSON.parse(payload) as SeasonSnapshot;
        return isValidSnapshot(snapshot) ? snapshot : undefined;
      } catch (error) {
        console.warn('HarF1: ignored malformed snapshot cache.');
        return undefined;
      }
    } finally {
      result.close();
    }
  }

  async saveSnapshot(snapshot: SeasonSnapshot): Promise<void> {
    if (!isValidSnapshot(snapshot)) {
      throw new Error('Cannot persist an invalid season snapshot.');
    }
    // One row is one small season summary, not lap telemetry or a complete archive.
    const payload: string = JSON.stringify(snapshot);
    if (payload.length > 250000) {
      throw new Error('Season summary exceeds the cache payload limit.');
    }
    const sql: string = 'INSERT OR REPLACE INTO SEASON_SNAPSHOT (ID, PAYLOAD) VALUES (?, ?)';
    const writes: SqlWrite[] = [
      { sql: sql, args: [SNAPSHOT_KEY, payload] },
      { sql: sql, args: [`season:${snapshot.season}`, payload] }
    ];
    // Both rows belong to one transaction. A failed archive write must also
    // roll back active, so App and restored cards cannot observe a partial save.
    await this.enqueueWrites(writes, true);
  }

  /** Default/offline demo must never replace a real active or annual snapshot. */
  async seedDemoSnapshot(snapshot: SeasonSnapshot): Promise<void> {
    if (!isValidSnapshot(snapshot) || !snapshot.isDemo || snapshot.season !== 2026) { throw new Error('Only the demo fixture may be seeded'); }
    await this.enqueueWrite('INSERT OR IGNORE INTO SEASON_SNAPSHOT (ID, PAYLOAD) VALUES (?, ?)',
      [`season:${snapshot.season}`, JSON.stringify(snapshot)]);
  }

  /** Read the shared row each time so the App and form process see the same choices. */
  async readDisplayPreferences(): Promise<DisplayPreferences | undefined> {
    const result: relationalStore.ResultSet = await this.requireDatabase().querySql(
      'SELECT PAYLOAD FROM DISPLAY_PREFERENCES WHERE ID = ?', [DISPLAY_PREFERENCES_KEY]);
    try {
      if (!result.goToFirstRow()) {
        return undefined;
      }
      const payload: string = result.getString(result.getColumnIndex('PAYLOAD'));
      try {
        const value: DisplayPreferences = JSON.parse(payload) as DisplayPreferences;
        return hasDisplayPreferenceFields(value) ? DisplaySettings.normalize(value) : undefined;
      } catch (error) {
        console.warn('HarF1: ignored malformed display preferences.');
        return undefined;
      }
    } finally {
      result.close();
    }
  }

  async saveDisplayPreferences(value: DisplayPreferences): Promise<void> {
    if (!hasDisplayPreferenceFields(value)) {
      throw new Error('Cannot persist invalid display preferences.');
    }
    const normalized: DisplayPreferences = DisplaySettings.normalize(value);
    await this.enqueueWrite('INSERT OR REPLACE INTO DISPLAY_PREFERENCES (ID, PAYLOAD) VALUES (?, ?)',
      [DISPLAY_PREFERENCES_KEY, JSON.stringify(normalized)]);
  }

  async readWidgetConfig(formId: string): Promise<WidgetConfig | undefined> {
    const result: relationalStore.ResultSet = await this.requireDatabase().querySql(
      "SELECT W.FORM_ID, W.KIND, W.ENTITY_ID, W.SEASON, W.THEME, COALESCE(S.SERIES, 'F1') AS SERIES " +
      'FROM WIDGET_CONFIG W LEFT JOIN WIDGET_SERIES S ON W.FORM_ID = S.FORM_ID WHERE W.FORM_ID = ?', [formId]);
    try {
      if (!result.goToFirstRow()) {
        return undefined;
      }
      const config: WidgetConfig = this.configFromRow(result);
      return isValidWidgetConfig(config) ? config : undefined;
    } finally {
      result.close();
    }
  }

  async listWidgetConfigs(): Promise<WidgetConfig[]> {
    const result: relationalStore.ResultSet = await this.requireDatabase().querySql(
      "SELECT W.FORM_ID, W.KIND, W.ENTITY_ID, W.SEASON, W.THEME, COALESCE(S.SERIES, 'F1') AS SERIES " +
      'FROM WIDGET_CONFIG W LEFT JOIN WIDGET_SERIES S ON W.FORM_ID = S.FORM_ID ORDER BY W.FORM_ID');
    const configs: WidgetConfig[] = [];
    try {
      while (result.goToNextRow()) {
        const config: WidgetConfig = this.configFromRow(result);
        if (isValidWidgetConfig(config)) {
          configs.push(config);
        }
      }
      return configs;
    } finally {
      result.close();
    }
  }

  async saveWidgetConfig(config: WidgetConfig): Promise<void> {
    if (!isValidWidgetConfig(config)) {
      throw new Error('Cannot persist an invalid widget configuration.');
    }
    await this.enqueueWrites([
      { sql: 'INSERT OR REPLACE INTO WIDGET_CONFIG (FORM_ID, KIND, ENTITY_ID, SEASON, THEME) VALUES (?, ?, ?, ?, ?)',
        args: [config.formId, config.kind, config.entityId, config.season, config.theme] },
      { sql: 'INSERT OR REPLACE INTO WIDGET_SERIES (FORM_ID, SERIES) VALUES (?, ?)', args: [config.formId, config.series || 'F1'] }
    ]);
  }

  /** Seed extension defaults atomically, preserving an App-selected configuration. */
  async ensureWidgetConfig(config: WidgetConfig, inheritFocus: boolean = false): Promise<void> {
    if (!isValidWidgetConfig(config)) {
      throw new Error('Cannot persist an invalid widget configuration.');
    }
    const writes: SqlWrite[] = [
      // Give an existing legacy row its implicit F1 metadata before seeding a
      // new default. A new provider Want must never reinterpret an old card.
      { sql: "INSERT OR IGNORE INTO WIDGET_SERIES (FORM_ID, SERIES) SELECT FORM_ID, 'F1' FROM WIDGET_CONFIG WHERE FORM_ID = ?",
        args: [config.formId] },
      { sql: 'INSERT OR IGNORE INTO WIDGET_CONFIG (FORM_ID, KIND, ENTITY_ID, SEASON, THEME) VALUES (?, ?, ?, ?, ?)',
        args: [config.formId, config.kind, config.entityId, config.season, config.theme] },
      { sql: 'INSERT OR IGNORE INTO WIDGET_SERIES (FORM_ID, SERIES) VALUES (?, ?)', args: [config.formId, config.series || 'F1'] }
    ];
    // Desktop enumeration can seed an empty row before the resize Want arrives. A concurrent explicit edit always wins.
    if (inheritFocus && (config.kind === 'driver' || config.kind === 'team') && config.entityId) {
      const empty = "FORM_ID = ? AND KIND = ? AND ENTITY_ID = ''";
      writes.push({ sql: 'UPDATE WIDGET_SERIES SET SERIES = ? WHERE FORM_ID IN (SELECT FORM_ID FROM WIDGET_CONFIG WHERE ' + empty + ')',
        args: [config.series || 'F1', config.formId, config.kind] });
      writes.push({ sql: 'UPDATE WIDGET_CONFIG SET ENTITY_ID = ?, SEASON = ?, THEME = ? WHERE ' + empty,
        args: [config.entityId, config.season, config.theme, config.formId, config.kind] });
    }
    await this.enqueueWrites(writes);
  }

  async readFocusSource(formId: string, kind: WidgetKind): Promise<WidgetConfig | undefined> {
    const result = await this.requireDatabase().querySql(FOCUS_SOURCE_SQL,
      [formId, kind, formId, kind, Date.now() - RESIZE_SOURCE_TTL, formId]);
    try {
      if (!result.goToFirstRow()) { return undefined; }
      const config = this.configFromRow(result);
      return isValidWidgetConfig(config) ? config : undefined;
    } finally { result.close(); }
  }

  private focusKey(config: WidgetConfig): string {
    return JSON.stringify([config.series || 'F1', config.season, config.kind, config.entityId, config.theme]);
  }

  async lastDelivery(formId: string): Promise<string> {
    const rows = await this.requireDatabase().querySql('SELECT SIGNATURE FROM WIDGET_DELIVERY WHERE FORM_ID = ?', [formId]);
    try { return rows.goToFirstRow() ? rows.getString(0) : ''; } finally { rows.close(); }
  }

  async markDelivery(formId: string, signature: string): Promise<void> {
    await this.enqueueWrites([{ sql: 'INSERT OR REPLACE INTO WIDGET_DELIVERY VALUES (?, ?)', args: [formId, signature] }]);
  }

  async rememberFocus(config: WidgetConfig, payload: string): Promise<void> {
    await this.enqueueWrites([
      { sql: 'INSERT OR REPLACE INTO WIDGET_FOCUS_RENDER (CHOICE, PAYLOAD) VALUES (?, ?)', args: [this.focusKey(config), payload] },
      { sql: 'DELETE FROM WIDGET_FOCUS_RENDER WHERE rowid IN (SELECT rowid FROM WIDGET_FOCUS_RENDER ORDER BY rowid DESC LIMIT -1 OFFSET 512)', args: [] }
    ]);
  }

  // onAddForm must return its first binding synchronously, including after a provider restart.
  readFocusRender(context: common.Context, formId: string, kind: WidgetKind, allowRemoved: boolean): string | undefined {
    // API 23 can read synchronously once initialize() has opened the shared store.
    if (!this.database && typeof relationalStore.getRdbStoreSync !== 'function') { return undefined; }
    const database = this.database || relationalStore.getRdbStoreSync(context,
      { name: DATABASE_NAME, securityLevel: relationalStore.SecurityLevel.S1 });
    try {
      const rows = database.querySqlSync(FOCUS_SOURCE_SQL, [formId, kind, formId, kind,
        allowRemoved ? Date.now() - RESIZE_SOURCE_TTL : Number.MAX_SAFE_INTEGER, formId]);
      let config: WidgetConfig;
      try {
        if (!rows.goToFirstRow()) { return undefined; }
        config = this.configFromRow(rows);
      } finally { rows.close(); }
      const view = database.querySqlSync('SELECT PAYLOAD FROM WIDGET_FOCUS_RENDER WHERE CHOICE = ?', [this.focusKey(config)]);
      try { return view.goToFirstRow() ? view.getString(0) : undefined; } finally { view.close(); }
    } finally {
      if (database !== this.database) { database.close().catch((): void => {}); }
    }
  }

  async deleteWidgetConfig(formId: string): Promise<void> {
    const now = Date.now();
    await this.enqueueWrites([
      // The old renderer may be released before the replacement finishes opening the database.
      { sql: 'DELETE FROM WIDGET_RESIZE_SOURCE WHERE REMOVED_AT < ?', args: [now - RESIZE_SOURCE_TTL] },
      { sql: 'INSERT OR REPLACE INTO WIDGET_RESIZE_SOURCE (FORM_ID, KIND, ENTITY_ID, SEASON, THEME, SERIES, REMOVED_AT) ' +
        "SELECT W.FORM_ID, W.KIND, W.ENTITY_ID, W.SEASON, W.THEME, COALESCE(S.SERIES, 'F1'), ? FROM WIDGET_CONFIG W " +
        "LEFT JOIN WIDGET_SERIES S ON S.FORM_ID = W.FORM_ID WHERE W.FORM_ID = ? AND W.KIND IN ('driver','team') AND W.ENTITY_ID <> ''",
        args: [now, formId] },
      { sql: 'DELETE FROM WIDGET_DELIVERY WHERE FORM_ID = ?', args: [formId] },
      { sql: 'DELETE FROM WIDGET_CONFIG WHERE FORM_ID = ?', args: [formId] },
      { sql: 'DELETE FROM WIDGET_SERIES WHERE FORM_ID = ?', args: [formId] }
    ]);
  }

  private configFromRow(result: relationalStore.ResultSet): WidgetConfig {
    const config: WidgetConfig = {
      formId: result.getString(result.getColumnIndex('FORM_ID')),
      kind: result.getString(result.getColumnIndex('KIND')) as WidgetKind,
      entityId: result.getString(result.getColumnIndex('ENTITY_ID')),
      season: result.getLong(result.getColumnIndex('SEASON')),
      theme: result.getString(result.getColumnIndex('THEME')) as WidgetTheme
    };
    const series = result.getString(result.getColumnIndex('SERIES'));
    if (series !== 'F1') { config.series = series as WidgetSeries; }
    return config;
  }

  private enqueueWrite(sql: string, args: relationalStore.ValueType[]): Promise<void> {
    const write: SqlWrite = { sql: sql, args: args };
    return this.enqueueWrites([write]);
  }

  private enqueueWrites(writes: SqlWrite[], preserveLegacy: boolean = false): Promise<void> {
    const operation: Promise<void> = this.writeQueue.then(async (): Promise<void> => {
      const batch: SqlWrite[] = [];
      if (preserveLegacy) {
        // Archive the old active-only database before its first source switch.
        // INSERT OR IGNORE must never replace a newer existing annual archive.
        const previous: SeasonSnapshot | undefined = await this.readSnapshotByKey(SNAPSHOT_KEY);
        if (previous !== undefined) {
          batch.push({ sql: 'INSERT OR IGNORE INTO SEASON_SNAPSHOT (ID, PAYLOAD) VALUES (?, ?)',
            args: [`season:${previous.season}`, JSON.stringify(previous)] });
        }
      }
      for (const write of writes) { batch.push(write); }
      await this.writeWithRetry(batch);
    });
    // A failed write must be observable to its caller without blocking future writes.
    this.writeQueue = operation.catch((error: BusinessError): void => {
      console.error(`HarF1 database write failed: ${error.code}`);
    });
    return operation;
  }

  private async writeWithRetry(writes: SqlWrite[]): Promise<void> {
    for (let attempt: number = 0; attempt < 3; attempt++) {
      try {
        await this.writeTransaction(writes);
        return;
      } catch (error) {
        const failure: BusinessError = error as BusinessError;
        if (failure.code !== 14800024 || attempt === 2) {
          throw error as Error;
        }
        // A short bounded retry handles another process briefly holding its transaction.
        await new Promise<void>((resolve): void => {
          setTimeout((): void => resolve(), 50 * (attempt + 1));
        });
      }
    }
  }

  private async writeTransaction(writes: SqlWrite[]): Promise<void> {
    const transaction: relationalStore.Transaction = await this.requireDatabase().createTransaction();
    try {
      for (let index: number = 0; index < writes.length; index++) {
        const write: SqlWrite = writes[index];
        await transaction.execute(write.sql, write.args);
      }
      await transaction.commit();
    } catch (error) {
      try {
        await transaction.rollback();
      } catch (cleanupFailure) {
        console.error('HarF1: transaction cleanup failed.');
      }
      throw error as Error;
    }
  }
}

function hasDisplayPreferenceFields(value: DisplayPreferences): boolean {
  return value !== null && value !== undefined && typeof value.nameStyle === 'string' &&
    typeof value.timeZone === 'string';
}

export function isValidWidgetConfig(config: WidgetConfig): boolean {
  return config !== null && config !== undefined && typeof config.formId === 'string' && config.formId.length > 0 &&
    ((config.kind === 'fusion' && !config.series && config.entityId === '') || config.kind === 'race' || config.kind === 'sessions' || config.kind === 'driver' || config.kind === 'team') &&
    (config.series === undefined || config.series === 'F1' ||
      ((config.series === 'WEC' || config.series === 'FE' || config.series === 'IndyCar') &&
        config.season >= (config.series === 'WEC' ? 2012 : config.series === 'FE' ? 2015 : 1996) &&
        !(config.series === 'WEC' && config.season === 2018) && config.season <= SeasonWindow.lastYear(Date.now()) &&
        ((config.kind === 'sessions' || config.kind === 'race') ? config.entityId === '' : !!config.entityId)) ||
      ((config.series === 'F2' || config.series === 'F3') &&
        ((config.kind === 'race' && config.entityId === '') || config.kind === 'sessions' || ((config.kind === 'driver' || config.kind === 'team') &&
          typeof config.entityId === 'string' && config.entityId.length > 0)) &&
        SeasonWindow.contains(config.series, config.season))) &&
    typeof config.entityId === 'string' && (config.kind !== 'sessions' || config.entityId === '') &&
    Number.isInteger(config.season) && config.season >= 1950 &&
    (config.theme === 'light' || config.theme === 'dark' || config.theme === 'system');
}

export function isValidSnapshot(snapshot: SeasonSnapshot): boolean {
  if (snapshot === null || snapshot === undefined || !Number.isInteger(snapshot.season) || snapshot.season < 1950 ||
    typeof snapshot.source !== 'string' || snapshot.source.length === 0 ||
    !isValidUtc(snapshot.fetchedAt) || snapshot.fetchedAt.length === 0 ||
    typeof snapshot.isDemo !== 'boolean' || !Number.isInteger(snapshot.version) || snapshot.version < 1 ||
    !Array.isArray(snapshot.races) || !Array.isArray(snapshot.drivers) || !Array.isArray(snapshot.teams)) {
    return false;
  }
  if (snapshot.standingsRound !== undefined &&
    (!Number.isInteger(snapshot.standingsRound) || snapshot.standingsRound < 0)) {
    return false;
  }
  for (let index: number = 0; index < snapshot.races.length; index++) {
    const race: RaceWeekend = snapshot.races[index];
    if (race === null || race === undefined || typeof race.id !== 'string' || typeof race.name !== 'string' ||
      typeof race.country !== 'string' || typeof race.circuit !== 'string' || race.season !== snapshot.season ||
      !Number.isInteger(race.round) || race.round < 1 || !isValidUtc(race.startAtUtc) || !Array.isArray(race.sessions)) {
      return false;
    }
    if (race.circuitId !== undefined && (typeof race.circuitId !== 'string' || race.circuitId.length === 0)) {
      return false;
    }
    if (race.date !== undefined && (typeof race.date !== 'string' ||
      !/^\d{4}-\d{2}-\d{2}$/.test(race.date) || !isValidUtc(`${race.date}T00:00:00Z`))) {
      return false;
    }
    for (let sessionIndex: number = 0; sessionIndex < race.sessions.length; sessionIndex++) {
      const session: RaceSession = race.sessions[sessionIndex];
      if (session === null || session === undefined || typeof session.id !== 'string' || typeof session.label !== 'string' ||
        typeof session.type !== 'string' || !isValidUtc(session.startAtUtc)) {
        return false;
      }
    }
  }
  for (let index: number = 0; index < snapshot.drivers.length; index++) {
    const driver: DriverStanding = snapshot.drivers[index];
    if (driver === null || driver === undefined || typeof driver.id !== 'string' || typeof driver.name !== 'string' ||
      typeof driver.code !== 'string' || typeof driver.teamId !== 'string' || typeof driver.teamName !== 'string' ||
      typeof driver.color !== 'string' || !validStandingNumbers(driver.position, driver.points, driver.wins)) {
      return false;
    }
  }
  for (let index: number = 0; index < snapshot.teams.length; index++) {
    const team: TeamStanding = snapshot.teams[index];
    if (team === null || team === undefined || typeof team.id !== 'string' || typeof team.name !== 'string' ||
      typeof team.color !== 'string' || !validStandingNumbers(team.position, team.points, team.wins)) {
      return false;
    }
  }
  return true;
}

function validStandingNumbers(position: number, points: number, wins: number): boolean {
  return Number.isInteger(position) && position >= 1 && Number.isFinite(points) && points >= 0 &&
    Number.isInteger(wins) && wins >= 0;
}

function isValidUtc(value: string): boolean {
  if (typeof value !== 'string') {
    return false;
  }
  if (value === '') {
    return true;
  }
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(value) || !Number.isFinite(Date.parse(value))) {
    return false;
  }
  // Date.parse can normalize invalid dates (for example 30 February).
  return new Date(value).toISOString().slice(0, 19) === value.slice(0, 19);
}
