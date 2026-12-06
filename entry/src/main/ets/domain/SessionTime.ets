/** Shared nominal base for timed sessions in all series. */
export interface SessionTime {
  id: string;
  label: string;
  startAtUtc: string;
  endAtUtc?: string;
  /** Only set when cancellation is explicitly confirmed by an official source. */
  cancelled?: boolean;
}

export function recentResultStart(start: string | undefined, now: number): boolean {
  if (!start || !/T.*(?:Z|[+-]\d\d:\d\d)$/i.test(start)) { return false; }
  const age = now - Date.parse(start);
  return age >= 0 && age <= 48 * 3600000;
}
