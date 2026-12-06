import { SessionTime } from './SessionTime';
import { WeekendShareSource } from './WeekendShare';
import { CalendarReminder, ReminderSource } from './CalendarReminder';

export interface WeekendCalendarSource extends WeekendShareSource, ReminderSource {
  circuitId?: string;
  startDate?: string;
  endDate?: string;
}
export interface WeekendCalendarFile { content: string; events: number; skipped: number; }

/** RFC 5545 UTC start markers. No invented session durations or calendar mutation. */
export class WeekendCalendar {
  static build(source: WeekendCalendarSource, now: number, leadMinutes: number = 10): WeekendCalendarFile {
    if (!CalendarReminder.leadOptions().includes(leadMinutes)) { throw new Error('提醒提前时间无效'); }
    if (source.demo) { throw new Error('演示场次不能导出真实日历'); }
    if (source.historical) { throw new Error('历史计划赛程不能导出未来提醒'); }
    if (!['F1', 'F2', 'F3', 'FE', 'WEC', 'IndyCar'].includes(source.series) || !Number.isInteger(source.season) || source.season < 1950 ||
      source.season > 2100 || !source.weekendId || !source.name || !Number.isFinite(now) ||
      !Number.isFinite(new Date(now).getTime()) || new Date(now).getUTCFullYear() < 1950 ||
      new Date(now).getUTCFullYear() > 2100 || source.sessions.length > 100) { throw new Error('周末资料不完整'); }
    const stable = typeof source.circuitId === 'string' && source.circuitId.length > 0;
    const ordered = source.sessions.filter((session: SessionTime): boolean => !session.cancelled &&
      WeekendCalendar.validUtc(session.startAtUtc) && Date.parse(session.startAtUtc) > now)
      .slice().sort((a: SessionTime, b: SessionTime): number => Date.parse(a.startAtUtc) - Date.parse(b.startAtUtc));
    const cancelled = stable ? source.sessions.filter((session: SessionTime): boolean => session.cancelled === true &&
      WeekendCalendar.validUtc(session.startAtUtc)) : [];

    const stamp = WeekendCalendar.utc(new Date(now).toISOString());
    const lines: string[] = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//GridWalk//Weekend Start Times//ZH', 'CALSCALE:GREGORIAN'];
    let allDay = 0;
    if (!ordered.length && !cancelled.length) {
      const start = source.startDate || '';
      const end = source.endDate || start;
      if (source.sessions.length || !WeekendCalendar.validUtc(start + 'T00:00:00Z') ||
        !WeekendCalendar.validUtc(end + 'T00:00:00Z') || end < start || start < new Date(now).toISOString().slice(0, 10)) {
        throw new Error('没有可导出的未来场次');
      }
      const exclusive = new Date(Date.parse(end + 'T00:00:00Z') + 86400000).toISOString().slice(0, 10);
      lines.push('BEGIN:VEVENT', `UID:${source.series.toLowerCase()}.${source.season}.${WeekendCalendar.component(source.weekendId)}.weekend@harf1.local`,
        `DTSTAMP:${stamp}`, 'DTSTART;VALUE=DATE:' + start.replace(/-/g, ''), 'DTEND;VALUE=DATE:' + exclusive.replace(/-/g, ''),
        'SUMMARY:' + WeekendCalendar.escape(source.series + ' · ' + source.name),
        'LOCATION:' + WeekendCalendar.escape(source.circuit), 'DESCRIPTION:' + WeekendCalendar.escape('赛场日期 · ' + source.provenance),
        'TRANSP:TRANSPARENT', 'END:VEVENT');
      allDay = 1;
    }
    const identities: Set<string> = new Set();
    for (const session of ordered) {
      if (!session.id || !session.label || identities.has(session.id)) { throw new Error('场次身份缺失或重复'); }
      identities.add(session.id);
      WeekendCalendar.event(lines, source, session, stamp, false);
      const summary = `${source.series} ${source.season} · ${source.name} · ${session.label}`;
      lines.push('BEGIN:VALARM', `TRIGGER:-PT${leadMinutes}M`, 'ACTION:DISPLAY',
        `DESCRIPTION:${WeekendCalendar.escape(summary)}`, 'END:VALARM', 'END:VEVENT');
    }
    for (const session of cancelled) {
      WeekendCalendar.event(lines, source, session, stamp, true);
      lines.push('END:VEVENT');
    }
    lines.push('END:VCALENDAR');
    const content = lines.map((line: string): string => WeekendCalendar.fold(line)).join('\r\n') + '\r\n';
    if (content.length > 200000) { throw new Error('赛历文件过大'); }
    return { content: content, events: ordered.length + cancelled.length + allDay,
      skipped: source.sessions.length - ordered.length - cancelled.length };
  }


  private static event(lines: string[], source: WeekendCalendarSource, session: SessionTime,
    stamp: string, cancelled: boolean): void {
    const token = source.circuitId && source.circuitId.length > 0 ? source.circuitId : source.weekendId;
    const summary = `${source.series} ${source.season} · ${source.name} · ${session.label}`;
    const description = `GridWalk 计划开始时刻，未提供场次时长。\n来源：${source.provenance}\n` +
      `计划可能改期，本文件不是订阅，不会自动同步；同一赛道标识重复导入可更新时间，已取消场次带取消状态。\n` +
      source.notes.join('\n');
    lines.push('BEGIN:VEVENT', `UID:${source.series.toLowerCase()}.${source.season}.` +
      `${WeekendCalendar.component(token)}.${WeekendCalendar.component(session.id)}@harf1.local`,
      `DTSTAMP:${stamp}`, `DTSTART:${WeekendCalendar.utc(session.startAtUtc)}`,
      `SUMMARY:${WeekendCalendar.escape(summary)}`, `LOCATION:${WeekendCalendar.escape(source.circuit)}`,
      `DESCRIPTION:${WeekendCalendar.escape(description)}`,
      cancelled ? 'STATUS:CANCELLED' : 'STATUS:CONFIRMED', 'TRANSP:TRANSPARENT');
  }

  static fingerprint(sessions: SessionTime[]): string {
    return JSON.stringify(sessions.map((session: SessionTime): string => JSON.stringify([session.id, session.label,
      WeekendCalendar.validUtc(session.startAtUtc) ? new Date(session.startAtUtc).toISOString() : session.startAtUtc,
      session.cancelled === true])).sort());
  }

  private static validUtc(value: string): boolean {
    return /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(value) &&
      Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0, 19) === value.slice(0, 19);
  }

  private static utc(value: string): string {
    return new Date(value).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}Z$/, 'Z');
  }

  private static component(value: string): string { return encodeURIComponent(value).replace(/\./g, '%2E'); }

  private static escape(value: string): string {
    return value.replace(/\\/g, '\\\\').replace(/\r\n|\r|\n/g, '\\n').replace(/;/g, '\\;').replace(/,/g, '\\,')
      .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '');
  }

  private static fold(line: string): string {
    const parts: string[] = []; let current = ''; let bytes = 0;
    // Iterate Unicode code points so a fold never splits a surrogate pair or UTF-8 sequence.
    for (const point of line) {
      const code = point.charCodeAt(0);
      const size = point.length === 2 ? 4 : code < 0x80 ? 1 : code < 0x800 ? 2 : 3;
      if (bytes + size > 75) { parts.push(current); current = ' '; bytes = 1; }
      current += point; bytes += size;
    }
    parts.push(current); return parts.join('\r\n');
  }
}
