// Absence of a result is not evidence that an old race is still running.
export function calendarRoundStatus(status: string, final: boolean, day: string, start: string, now: number): string {
  if (status === 'cancelled' || status === 'canceled') { return '已取消'; }
  if (final || status === 'completed' || status === 'finished') { return ''; }
  if (status === 'postponed') { return '已延期'; }
  if (status === 'rescheduled') { return '已改期'; }
  const startMs = Date.parse(start);
  if (Number.isFinite(startMs) && startMs > now) { return '未完赛'; }
  // The earliest possible midnight for a venue-only date is UTC+14.
  const earliest = /^\d{4}-\d{2}-\d{2}$/.test(day) ? Date.parse(day + 'T00:00:00+14:00') : NaN;
  if (!Number.isFinite(startMs) && earliest > now) { return '未完赛'; }
  if (/^(?:live|in-progress|running|started|suspended)$/.test(status) &&
    (Number.isFinite(startMs) ? now - startMs <= 48 * 3600000 :
      Number.isFinite(earliest) && now - earliest < 72 * 3600000)) { return '未完赛'; }
  return '';
}
