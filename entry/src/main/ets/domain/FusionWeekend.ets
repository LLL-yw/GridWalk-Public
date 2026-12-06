export interface FusionSession {
  label: string; id: string; start: string; end?: string; day: string; status: string;
}
export interface FusionMeeting {
  series: string; id: string; venue: string; circuit: string; model: string; endDay: string; sessions: FusionSession[];
}
export interface FusionVenue { name: string; series: string[]; }
export interface FusionRow { series: string; label: string; start: string; end: string; day: string; status: string; }
export interface FusionSchedule { venues: FusionVenue[]; rows: FusionRow[]; model: string; circuit: string; nextChange: number; }

export const fusionSeries: string[] = ['F1','F2','F3','WEC','FE','IndyCar'];
const dayMs = 86400000;
function competition(session: FusionSession): boolean {
  const text = (session.id + ' ' + session.label).toLowerCase();
  return session.status !== 'cancelled' && !/practice|练习|練習|warm.?up|暖胎|热身|testing|shakedown|自由练/.test(text) &&
    /qual|sprint|race|feature|hyperpole|duel|shootout|排位|正赛|正賽|主赛|冲刺|衝刺|杆位|决赛|淘汰|比赛/.test(text);
}

// Tuesday to Monday keeps Sunday night races in the Americas with their racing weekend in Beijing.
function weekend(day: string): number {
  const at = Date.parse(day.slice(0,10) + 'T00:00:00Z');
  return at - ((new Date(at).getUTCDay() + 5) % 7) * dayMs;
}

function nextChange(row: FusionRow, now: number): number {
  const state = row.status.toLowerCase();
  if (['completed','finished','final','cancelled','canceled'].includes(state)) { return 0; }
  const start = row.start.includes('T') ? Date.parse(row.start) : NaN;
  if (start > now) { return start; }
  const end = row.end.includes('T') ? Date.parse(row.end) : NaN;
  const dayEnd = Date.parse(row.day.slice(0,10) + 'T00:00:00+08:00') + dayMs;
  const race = /正赛|主赛|冲刺|race|sprint|feature/i.test(row.label) && !/排位|qual|shootout/i.test(row.label);
  const hours = race ? (row.series === 'WEC' ? 26 : 3) : 1.5;
  const deadline = Number.isFinite(end) && (!Number.isFinite(start) || end > start) ? end :
    Number.isFinite(start) ? start + hours * 3600000 : dayEnd;
  if (deadline > now) { return deadline; }
  // An explicitly live or suspended race may outlast the planned finish. Recheck it
  // without letting an abandoned timing feed retain this weekend indefinitely.
  const live = ['live','ongoing','running','in_progress','in-progress','red_flag','suspended'].includes(state);
  return live && now < deadline + dayMs ? Math.min(now + 5 * 60000, deadline + dayMs) : 0;
}

export async function fusionSchedule(meetings: FusionMeeting[], now: number,
  refine?: (rows: FusionRow[]) => Promise<void>): Promise<FusionSchedule> {
  const current = weekend(new Date(now + 8 * 3600000).toISOString());
  const weeks = new Map<number, FusionMeeting[]>();
  for (const meeting of meetings) {
    const week = weekend(meeting.endDay);
    if (!Number.isFinite(week) || week < current || !meeting.sessions.some(competition)) { continue; }
    const group = weeks.get(week) || [];
    group.push(meeting); weeks.set(week, group);
  }
  for (const week of Array.from(weeks.keys()).sort((a,b): number => a - b)) {
    const result = weekSchedule(weeks.get(week)!);
    if (refine) { await refine(result.rows); }
    const changes = result.rows.map((row): number => nextChange(row, now)).filter((t): boolean => t > now);
    if (changes.length) {
      result.nextChange = Math.min(...changes);
      return result;
    }
  }
  return { venues: [], rows: [], model: '', circuit: '', nextChange: 0 };
}

function weekSchedule(meetings: FusionMeeting[]): FusionSchedule {
  const result: FusionSchedule = { venues: [], rows: [], model: '', circuit: '', nextChange: 0 };
  const venues = new Map<string, FusionVenue>();
  const seen = new Set<string>();
  for (const m of meetings
    .sort((a,b): number => fusionSeries.indexOf(a.series) - fusionSeries.indexOf(b.series))) {
    const formula = ['F1','F2','F3'].includes(m.series);
    const venueKey = (formula ? 'formula' : m.series) + '/' + (m.model || m.circuit || m.venue || m.id).toLowerCase();
    let venue = venues.get(venueKey);
    if (!venue) {
      venue = { name: m.venue, series: [] }; venues.set(venueKey, venue);
      if (formula && venues.size === 1) { result.model = m.model; result.circuit = m.circuit; }
    }
    if (!venue.series.includes(m.series)) { venue.series.push(m.series); }
    for (const s of m.sessions.filter(competition)) {
      const day = s.day || m.endDay;
      const key = [m.series, venueKey, s.id, s.start || day].join('|');
      if (seen.has(key)) { continue; }
      seen.add(key);
      result.rows.push({ series: m.series, label: s.label, start: s.start, end: s.end || '', day: day, status: s.status });
    }
  }
  result.venues = Array.from(venues.values());
  if (venues.size !== 1) { result.model = ''; result.circuit = ''; }
  const sortTime = (r: FusionRow): number => {
    const t = r.start.includes('T') ? Date.parse(r.start) : NaN;
    return Number.isFinite(t) ? t : Date.parse(r.day.slice(0,10) + 'T23:59:59+08:00');
  };
  result.rows.sort((a,b): number => sortTime(a) - sortTime(b) || fusionSeries.indexOf(a.series) - fusionSeries.indexOf(b.series));
  return result;
}
