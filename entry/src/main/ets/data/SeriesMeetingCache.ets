import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';

interface ArchiveRows { format: number; rows: Record<string,Object>; }

export interface MeetingRecord {
  body: string;
  fetched: number;
}

export class SeriesMeetingCache {
  private static opening: Promise<relationalStore.RdbStore> | undefined;

  private static async open(context: common.Context): Promise<relationalStore.RdbStore> {
    const db = await relationalStore.getRdbStore(context, { name: 'harf1.db', securityLevel: relationalStore.SecurityLevel.S1 });
    await db.executeSql('CREATE TABLE IF NOT EXISTS SERIES_MEETINGS (id TEXT PRIMARY KEY, fetched INTEGER NOT NULL, body TEXT NOT NULL)');
    return db;
  }

  private static async database(context: common.Context): Promise<relationalStore.RdbStore> {
    const opening = SeriesMeetingCache.opening || SeriesMeetingCache.open(context);
    SeriesMeetingCache.opening = opening;
    try { return await opening; } catch (error) {
      if (SeriesMeetingCache.opening === opening) { SeriesMeetingCache.opening = undefined; }
      throw error as Error;
    }
  }

  private static async readArchive(db: relationalStore.RdbStore | relationalStore.Transaction, key: string): Promise<string> {
    const cursor = await db.querySql('SELECT id,body FROM SERIES_MEETINGS WHERE id=? OR (id>=? AND id<?) ORDER BY id',
      [key,key+'/',key+'0']);
    const rows: Record<string,Object> = {};
    let legacy = '';
    try {
      while (cursor.goToNextRow()) {
        const id = cursor.getString(0);
        if (id === key) { legacy = cursor.getString(1); }
        else { rows[id.slice(key.length+1)] = JSON.parse(cursor.getString(1)) as Object; }
      }
    } finally { cursor.close(); }
    const archive: ArchiveRows = {format:2,rows:rows};
    return Object.keys(rows).length ? JSON.stringify(archive) : legacy;
  }

  static async read(context: common.Context, key: string): Promise<MeetingRecord | undefined> {
    const db = await SeriesMeetingCache.database(context);
    if (key.startsWith('result-updates/v1/')) {
      const body = await SeriesMeetingCache.readArchive(db,key);
      return body ? {body:body,fetched:0} : undefined;
    }
    const result = await db.querySql('SELECT fetched, body FROM SERIES_MEETINGS WHERE id=?', [key]);
    try {
      if (!result.goToFirstRow()) { return undefined; }
      return { fetched: result.getLong(0), body: result.getString(1) };
    } finally { result.close(); }
  }

  static async save(context: common.Context, key: string, record: MeetingRecord): Promise<void> {
    if (record.fetched <= 0 || !Number.isSafeInteger(record.fetched) || record.body.length > 2000000) { return; }
    const db = await SeriesMeetingCache.database(context);
    await db.executeSql('INSERT INTO SERIES_MEETINGS (id, fetched, body) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET fetched=excluded.fetched, body=excluded.body WHERE excluded.fetched>=SERIES_MEETINGS.fetched',
      [key, record.fetched, record.body]);
  }

  static async replacePatch(context: common.Context, key: string, previous: string, body: string): Promise<boolean> {
    const db = await SeriesMeetingCache.database(context);
    const tx = await db.createTransaction();
    try {
      const current = await SeriesMeetingCache.readArchive(tx,key);
      if (current !== previous) { await tx.rollback(); return false; }
      const old = JSON.parse(previous || '{}') as ArchiveRows;
      const next = JSON.parse(body) as ArchiveRows;
      for (const id of Object.keys(next.rows)) {
        const row = JSON.stringify(next.rows[id]);
        if (old.format !== 2 || JSON.stringify(old.rows[id]) !== row) {
          await tx.execute('INSERT OR REPLACE INTO SERIES_MEETINGS (id,fetched,body) VALUES (?,0,?)',[key+'/'+id,row]);
        }
      }
      if (old.format === 2) {
        for (const id of Object.keys(old.rows)) {
          if (!next.rows[id]) { await tx.execute('DELETE FROM SERIES_MEETINGS WHERE id=?',[key+'/'+id]); }
        }
      }
      await tx.execute('DELETE FROM SERIES_MEETINGS WHERE id=?',[key]);
      await tx.commit();
      return true;
    } catch (error) { await tx.rollback(); throw error as Error; }
  }
}
