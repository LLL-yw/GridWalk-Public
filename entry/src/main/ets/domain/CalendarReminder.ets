import { RaceWeekend, RaceSession } from './F1Models';
import { SessionTime } from './SessionTime';
export type ReminderRecordStatus = 'none' | 'exact' | 'changed';

export interface ReminderDraft {
  title: string;
  startTime: number;
  endTime: number;
  reminderTime: number[];
  description: string;
}

export interface ReminderSource {
  series: string;
  season: number;
  weekendId: string;
  name: string;
  circuit: string;
  demo: boolean;
  provenance: string;
}

export class CalendarReminder {
  static leadOptions(): number[] { return [5, 10, 15, 30, 60]; }
  static normalizeLead(value: number): number { return CalendarReminder.leadOptions().includes(value) ? value : 10; }
  static key(race: RaceWeekend, session: RaceSession): string {
    return CalendarReminder.keyFor('F1', race.season, race.id, session);
  }

  static keyFor(series: string, season: number, weekendId: string, session: SessionTime): string {
    // Preserve existing F1 records; juniors receive an explicit namespace.
    return `${series === 'F1' ? '' : series + ':'}${season}:${weekendId}:${session.id}:${CalendarReminder.utcIdentity(session.startAtUtc)}`;
  }

  private static utcIdentity(raw: string): string {
    return CalendarReminder.validUtc(raw) ? new Date(raw).toISOString().replace('.000Z', 'Z') : raw;
  }

  private static validUtc(raw: string): boolean {
    return /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(raw) &&
      Number.isFinite(Date.parse(raw)) && new Date(raw).toISOString().slice(0, 19) === raw.slice(0, 19);
  }

  static recordStatus(series: string, season: number, weekendId: string, session: SessionTime | undefined,
    keys: string[]): ReminderRecordStatus {
    if (!session || !CalendarReminder.validUtc(session.startAtUtc)) { return 'none'; }
    const prefix = `${series === 'F1' ? '' : series + ':'}${season}:${weekendId}:${session.id}:`;
    const current = CalendarReminder.utcIdentity(session.startAtUtc);
    let changed = false;
    for (const saved of keys) {
      if (!saved.startsWith(prefix)) { continue; }
      const oldTime = saved.slice(prefix.length);
      if (!CalendarReminder.validUtc(oldTime)) { continue; }
      if (CalendarReminder.utcIdentity(oldTime) === current) { return 'exact'; }
      changed = true;
    }
    return changed ? 'changed' : 'none';
  }

  /** Removes this logical session's valid local history only; never touches a system calendar event. */
  static withoutSession(series: string, season: number, weekendId: string, sessionId: string, keys: string[]): string[] {
    if (!['F1', 'F2', 'F3', 'FE', 'WEC', 'IndyCar'].includes(series) || !Number.isInteger(season) || season < 1950 || season > 2100 || !weekendId || !sessionId) { return keys.slice(); }
    const prefix = `${series === 'F1' ? '' : series + ':'}${season}:${weekendId}:${sessionId}:`;
    return keys.filter((key: string): boolean => !key.startsWith(prefix) || !CalendarReminder.validUtc(key.slice(prefix.length)));
  }

  static draft(race: RaceWeekend, session: RaceSession, name: string, demo: boolean,
    now: number, source: string): ReminderDraft {
    return CalendarReminder.draftFor({ series: 'F1', season: race.season, weekendId: race.id,
      name: name, circuit: race.circuit, demo: demo, provenance: source }, session, now);
  }

  static draftFor(source: ReminderSource, session: SessionTime, now: number, leadMinutes: number = 10): ReminderDraft {
    if (!CalendarReminder.leadOptions().includes(leadMinutes)) { throw new Error('提醒提前时间无效'); }
    if (source.demo) { throw new Error('演示场次不能添加真实日历提醒'); }
    if (session.cancelled) { throw new Error('已取消的场次不能添加开赛提醒'); }
    if (!['F1', 'F2', 'F3', 'FE', 'WEC', 'IndyCar'].includes(source.series) || !Number.isInteger(source.season) ||
      source.season < 1950 || source.season > 2100 || !source.weekendId || !source.name ||
      !session.id || !session.label || !Number.isFinite(now)) { throw new Error('场次资料不完整'); }
    const start = Date.parse(session.startAtUtc);
    if (!CalendarReminder.validUtc(session.startAtUtc) || start <= now) {
      throw new Error('仅支持已公布且尚未到计划时间的场次');
    }
    return { title: `${source.series} ${source.season} · ${source.name} · ${session.label}`, startTime: start,
      // Calendar requires an end. A clearly described reminder marker is not a race duration.
      endTime: start + 15 * 60000, reminderTime: [leadMinutes],
      description: `GridWalk 开赛提醒\n${source.circuit}\n计划 UTC：${session.startAtUtc}\n` +
        `日历占位为 15 分钟，不代表比赛时长。建议提前 ${leadMinutes} 分钟提醒，请在保存前确认提醒与时间。\n` +
        `来源：${source.provenance}\n赛事可能改期，已添加日程不会自动随 App 同步，请核对官方赛程并在系统日历中修改。` };
  }

  static savedKeys(raw: string): string[] {
    try {
      const value = JSON.parse(raw) as string[];
      if (!Array.isArray(value)) { return []; }
      const keys = value.filter((key: string): boolean => typeof key === 'string' && key.length < 500).slice(-1000)
        .map((key: string): string => key.replace(/:\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/,
          (suffix: string): string => `:${CalendarReminder.utcIdentity(suffix.slice(1))}`));
      return keys.filter((key: string, index: number): boolean => keys.lastIndexOf(key) === index);
    } catch (error) { return []; }
  }
}
