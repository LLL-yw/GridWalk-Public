import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { RaceWeekend } from '../domain/F1Models';
import { ArchiveRound } from './RacingArchive';
import { JolpicaDataSource } from './JolpicaDataSource';
import { CalendarRevision } from '../domain/CalendarRevision';

export interface F1CalendarSnapshot {
  season: number;
  fetchedAt: number;
  races: RaceWeekend[];
}

/** Calendar-only cache. Neither a planned calendar nor an empty standings table can replace race results. */
export class F1CalendarArchive {
  private static pending: Map<number, Promise<F1CalendarSnapshot>> = new Map();
  private static opening: Promise<relationalStore.RdbStore> | undefined = undefined;

  private static async database(context: common.Context): Promise<relationalStore.RdbStore> {
    if (!F1CalendarArchive.opening) {
      F1CalendarArchive.opening = F1CalendarArchive.open(context);
    }
    const pending = F1CalendarArchive.opening;
    try { return await pending; }
    catch (error) {
      if (F1CalendarArchive.opening === pending) { F1CalendarArchive.opening = undefined; }
      throw error as Error;
    }
  }

  private static async open(context: common.Context): Promise<relationalStore.RdbStore> {
    const store = await relationalStore.getRdbStore(context, { name: 'harf1.db', securityLevel: relationalStore.SecurityLevel.S1 });
    try {
      await store.executeSql('CREATE TABLE IF NOT EXISTS F1_CALENDAR_ARCHIVE (SEASON INTEGER PRIMARY KEY, PAYLOAD TEXT NOT NULL)');
      await store.executeSql('CREATE TABLE IF NOT EXISTS F1_CALENDAR_REVISION (SEASON INTEGER NOT NULL, FETCHED_AT INTEGER NOT NULL, PAYLOAD TEXT NOT NULL, PRIMARY KEY (SEASON, FETCHED_AT))');
      return store;
    } catch (error) {
      try { await store.close(); } catch (closeError) { console.warn('GridWalk: calendar store cleanup failed'); }
      throw error as Error;
    }
  }

  private static valid(snapshot: F1CalendarSnapshot, season: number): boolean {
    return snapshot !== null && typeof snapshot === 'object' && snapshot.season === season &&
      Number.isFinite(snapshot.fetchedAt) && snapshot.fetchedAt > 0 &&
      Array.isArray(snapshot.races) && snapshot.races.length > 0 && snapshot.races.length <= 40 &&
      snapshot.races.every((race: RaceWeekend, index: number): boolean =>
        !!race && race.season === season && race.round === index + 1 && typeof race.name === 'string' &&
        typeof race.startAtUtc === 'string' && typeof race.date === 'string' &&
        /^\d{4}-\d{2}-\d{2}$/.test(race.date) && race.date.slice(0, 4) === season.toString() &&
        (!race.startAtUtc || Number.isFinite(Date.parse(race.startAtUtc))) && Array.isArray(race.sessions));
  }

  static async read(context: common.Context, season: number): Promise<F1CalendarSnapshot | undefined> {
    const store = await F1CalendarArchive.database(context);
    const result = await store.querySql('SELECT PAYLOAD FROM F1_CALENDAR_ARCHIVE WHERE SEASON = ?', [season]);
    try {
      if (!result.goToFirstRow()) { return undefined; }
      const payload = result.getString(0);
      if (payload.length > 250000) { return undefined; }
      try {
        const snapshot = JSON.parse(payload) as F1CalendarSnapshot;
        return F1CalendarArchive.valid(snapshot, season) ? snapshot : undefined;
      } catch (error) { return undefined; }
    } finally { result.close(); }
  }

  static async refresh(context: common.Context, season: number): Promise<F1CalendarSnapshot> {
    let operation = F1CalendarArchive.pending.get(season);
    if (!operation) {
      operation = F1CalendarArchive.fetch(context, season);
      F1CalendarArchive.pending.set(season, operation);
    }
    try { return await operation; }
    finally {
      if (F1CalendarArchive.pending.get(season) === operation) { F1CalendarArchive.pending.delete(season); }
    }
  }

  private static async fetch(context: common.Context, season: number): Promise<F1CalendarSnapshot> {
    const races = await new JolpicaDataSource().loadCalendar(season);
    const snapshot: F1CalendarSnapshot = { season: season, fetchedAt: Date.now(), races: races };
    if (!F1CalendarArchive.valid(snapshot, season)) { throw new Error('赛历未发布或站次不完整'); }
    const store = await F1CalendarArchive.database(context);
    const previous = await F1CalendarArchive.read(context, season);
    if (typeof CalendarRevision !== 'undefined' && previous) {
      const revised = CalendarRevision.apply(previous.races, races, Date.now()).races
        .filter((race: RaceWeekend): boolean => race.status !== 'cancelled');
      if (revised.length === races.length) { snapshot.races = revised; }
    }
    const payload = JSON.stringify(snapshot);
    if (payload.length > 250000) { throw new Error('赛历缓存过大'); }
    const transaction = await store.createTransaction();
    try {
      if (previous && JSON.stringify(previous.races) !== JSON.stringify(snapshot.races)) {
        await transaction.execute('INSERT OR IGNORE INTO F1_CALENDAR_REVISION (SEASON, FETCHED_AT, PAYLOAD) VALUES (?, ?, ?)',
          [season, previous.fetchedAt, JSON.stringify(previous)]);
      }
      await transaction.execute('INSERT OR REPLACE INTO F1_CALENDAR_ARCHIVE (SEASON, PAYLOAD) VALUES (?, ?)', [season, payload]);
      await transaction.commit();
      return snapshot;
    } catch (error) {
      try { await transaction.rollback(); } catch (cleanupError) { console.warn('GridWalk: calendar rollback failed'); }
      throw error as Error;
    }
  }

  static rounds(snapshot: F1CalendarSnapshot): ArchiveRound[] {
    return snapshot.races.map((race: RaceWeekend): ArchiveRound => ({
      round: race.round, name: race.name, dates: race.date || '', winners: [], startAtUtc: race.startAtUtc, sessions: race.sessions,
      source: `https://api.jolpi.ca/ergast/f1/${snapshot.season}/${race.round}/races.json`
    }));
  }
}
