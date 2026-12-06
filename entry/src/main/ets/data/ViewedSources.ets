import { SeriesEvent, SeriesMeeting, SeriesStandingTable, ArchivedRaceDate } from '../domain/SeriesMeeting';

export interface SourceEntry { label: string; url: string; credit: string; }

const viewed: Map<string, SourceEntry[]> = new Map();

export function rememberMeetingSources(series: string, season: string, meeting: SeriesMeeting): void {
  const group = series + ' ' + season;
  const sources = new Map<string, SourceEntry>();
  const add = (label: string, url?: string): void => {
    if (url?.startsWith('https://') && !sources.has(url)) {
      sources.set(url, { label: group + ' · ' + label, url: url, credit: meeting.license });
    }
  };
  add('赛季资料', meeting.article); add('赛果', meeting.source); add('赛历', meeting.calendarSource);
  add('场次时间', meeting.sessionDateSource);
  meeting.standings.forEach((t: SeriesStandingTable) => add('积分 · ' + t.className, t.source));
  meeting.events.forEach((e: SeriesEvent) => {
    add(e.name, e.source); add(e.name + ' · 排位', e.qualifyingSource); add(e.name + ' · 发车位', e.gridSource);
    add(e.name + ' · 积分', e.pointsSource); add(e.name + ' · 积分', e.extraPointsSource);
    add(e.name + ' · 厂商积分', e.manufacturerPointsSource); add(e.name + ' · Hyperpole', e.wecHyperpoleSource);
    (e.raceSchedule || []).forEach((s: ArchivedRaceDate) => add(e.name + ' · 时间表', s.timeSource));
  });
  if (sources.size) {
    viewed.delete(group); viewed.set(group, Array.from(sources.values()));
    if (viewed.size > 12) { viewed.delete(Array.from(viewed.keys())[0]); }
  }
}

export function viewedSources(): SourceEntry[] {
  const result: SourceEntry[] = [];
  Array.from(viewed.values()).reverse().forEach((entries: SourceEntry[]) => result.push(...entries));
  return result;
}
