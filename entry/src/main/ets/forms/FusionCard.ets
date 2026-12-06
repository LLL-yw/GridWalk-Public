import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { F1CalendarArchive } from '../data/F1CalendarArchive';
import { HistoryCalendarRound } from '../domain/ChampionshipHistory';
import { roundName } from '../data/RoundNames';
import { F1Store } from '../data/F1Store';
import { JuniorCalendar } from '../data/JuniorCalendar';
import { SeriesMeetingCache } from '../data/SeriesMeetingCache';
import { readDirectory, widgetTrackModel } from '../data/EventTrackDirectory';
import { F1Names } from '../common/F1Names';
import { SeriesEvent, meetingSlots } from '../domain/SeriesMeeting';
import { WidgetConfig } from '../domain/F1Models';
import { FusionMeeting, FusionRow, FusionSession, fusionSchedule, fusionSeries } from '../domain/FusionWeekend';
import { RegionalWidget } from './RegionalWidget';
import { WidgetPresenter, WidgetViewData } from './WidgetPresenter';

const preference: string = 'preferences/followed-series';

export class FusionCard {
  static async followed(context: common.Context): Promise<string[]> {
    const record = await SeriesMeetingCache.read(context, preference);
    if (!record) { return ['F1']; }
    const ids = JSON.parse(record.body) as string[];
    return fusionSeries.filter((s: string): boolean => ids.includes(s));
  }

  static async save(context: common.Context, ids: string[]): Promise<void> {
    await SeriesMeetingCache.save(context, preference, { fetched: Date.now(),
      body: JSON.stringify(fusionSeries.filter((s: string): boolean => ids.includes(s))) });
  }

  private static regional(series: string, e: SeriesEvent): FusionMeeting {
    const day = e.weekendEndDate || e.date;
    const sessions = meetingSlots(e).map((r): FusionSession => ({id:r.id,label:r.label,
      start:r.startAtUtc || '',end:r.endAtUtc,status:r.status,day:r.date || r.startAtUtc?.slice(0,10) || day}));
    if (!sessions.length && day) { sessions.push({ id: 'race', label: '正赛', start: '', day: day, status: e.status }); }
    return { series: series, id: e.id, model: '', circuit: e.circuit, venue: roundName(e.name || e.circuit, e.id), endDay: day, sessions: sessions };
  }

  private static archivedCalendar: Promise<Record<string, Record<string, HistoryCalendarRound>>> | undefined = undefined;

  private static async archivedF1(context: common.Context, year: number): Promise<FusionMeeting[]> {
    if (!FusionCard.archivedCalendar) {
      FusionCard.archivedCalendar = context.resourceManager.getRawFileContent('f1-calendar-details.json')
        .then((bytes: Uint8Array): Record<string, Record<string, HistoryCalendarRound>> =>
          JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, Record<string, HistoryCalendarRound>>)
        .catch((error: Error): Record<string, Record<string, HistoryCalendarRound>> => {
          FusionCard.archivedCalendar = undefined;
          throw error;
        });
    }
    const book = await FusionCard.archivedCalendar;
    const season = book[year.toString()] || {};
    return Object.keys(season).map((key: string): FusionMeeting => {
      const r = season[key];
      const name = roundName(r.name, 'F1:' + year + ':' + key);
      return { series: 'F1', id: 'F1:' + year + ':' + key, venue: name === r.name ? r.circuit : name,
        model: '', circuit: r.circuit, endDay: r.date, sessions: r.sessions.map((s): FusionSession => ({
          id: s.title, label: s.title, start: s.start, day: r.date, status: '' })) };
    });
  }

  private static async meetings(context: common.Context, series: string, year: number): Promise<FusionMeeting[]> {
    if (series === 'F1') {
      const snapshot = await F1Store.getInstance().readSnapshot(year).catch(() => undefined);
      const saved = await F1CalendarArchive.read(context,year).catch(() => undefined);
      const races = saved && (!snapshot || snapshot.isDemo || saved.fetchedAt >= Date.parse(snapshot.fetchedAt)) ?
        saved.races : (snapshot && !snapshot.isDemo ? snapshot.races : []);
      if (!races.length) { return FusionCard.archivedF1(context,year); }
      return races.filter((r): boolean => r.status !== 'cancelled').map((r): FusionMeeting => {
        const day = r.date || r.startAtUtc.slice(0,10);
        const final = r.status === 'completed' || (!!snapshot && !snapshot.isDemo && snapshot.races.some((other): boolean =>
          other.round === r.round && other.circuitId === r.circuitId && other.status === 'completed'));
        const status = final ? 'completed' : r.status || '';
        const sessions: FusionSession[] = r.sessions.map((s): FusionSession => ({
          id: s.type || s.id, label: s.label, start: s.startAtUtc, end: s.endAtUtc,
          day: s.startAtUtc.slice(0,10) || day, status: s.cancelled ? 'cancelled' : status }));
        if (!sessions.some((s: FusionSession): boolean => s.id === 'race')) {
          sessions.push({ id: 'race', label: '正赛', start: r.startAtUtc, day: day, status: status });
        }
        return { series: series, id: 'F1:' + year + ':' + r.round, venue: F1Names.race(r.circuitId,r.name).replace(/大奖赛$/, ''),
          circuit: r.circuitId || r.circuit, model: '', endDay: day, sessions: sessions };
      });
    }
    if (series === 'F2' || series === 'F3') {
      const data = JuniorCalendar.getSeason(series,year);
      if (data) {
        return data.rounds.filter((r): boolean => r.status !== 'cancelled').map((r): FusionMeeting => ({
          series: series, id: series + ':' + year + ':round:' + r.round, venue: r.name.replace(/站$/, ''), circuit: r.circuitId || r.circuit,
          model: '', endDay: r.endDate, sessions: r.sessions.map((s): FusionSession => ({
            id: s.id, label: s.label, start: s.startAtUtc, end: s.endAtUtc, day: s.localDate || s.startAtUtc.slice(0,10) || r.endDate,
            status: s.cancelled ? 'cancelled' : '' })) }));
      }
    }
    const data = await RegionalWidget.read(context,series,year,false,true);
    return data.events.filter((e: SeriesEvent): boolean => e.status !== 'cancelled').map((e: SeriesEvent): FusionMeeting => FusionCard.regional(series,e));
  }

  static async view(context: common.UIAbilityContext | common.FormExtensionContext, config: WidgetConfig, now: number,
    dark: boolean, timing: (candidate: WidgetViewData) => Promise<void>): Promise<WidgetViewData> {
    const view = WidgetPresenter.empty(config,dark);
    const follows = await FusionCard.followed(context);
    const year = new Date(now).getUTCFullYear();
    const work: Promise<FusionMeeting[]>[] = [];
    const years = [year, year + 1];
    if (new Date(now).getUTCMonth() === 0) { years.unshift(year - 1); }
    for (const s of follows) {
      for (const y of years) { work.push(FusionCard.meetings(context,s,y).catch((): FusionMeeting[] => [])); }
    }
    const events: FusionMeeting[] = [];
    for (const list of await Promise.all(work)) { events.push(...list); }
    try {
      const book = await readDirectory(context);
      events.forEach((e: FusionMeeting): void => { e.model = widgetTrackModel(book, e.id); });
    } catch { /* Keep locations and session times when a layout is unavailable. */ }
    const schedule = await fusionSchedule(events,now,async (rows: FusionRow[]): Promise<void> => {
      view.fusionSeries = rows.map((r): string => r.series);
      view.sessionStarts = rows.map((r): string => r.start);
      view.sessionEnds = rows.map((r): string => r.end);
      view.sessionStates = rows.map((r): string => r.status);
      await timing(view);
      rows.forEach((r: FusionRow, i: number): void => {
        r.end = view.sessionEnds?.[i] || r.end;
        r.status = view.sessionStates?.[i] || r.status;
      });
    });
    view.nextScheduleChange = schedule.nextChange;
    view.title = schedule.venues.length ? schedule.venues.map((v): string => v.name).join(' / ') :
      (follows.length ? '赛程待公布' : '请选择关注的系列赛');
    view.fusionVenues = schedule.venues.map((v): string => v.name);
    view.fusionGroups = schedule.venues.map((v): string => v.series.join(' / '));
    view.fusionSeries = schedule.rows.map((r): string => r.series);
    view.trackModel = schedule.model; view.circuitId = schedule.circuit;
    view.sessionLabels = schedule.rows.map((r): string => r.label);
    view.sessionStarts = schedule.rows.map((r): string => r.start);
    view.sessionEnds = schedule.rows.map((r): string => r.end || '');
    view.sessionStates = schedule.rows.map((r): string => r.status);
    view.sessionTimes = schedule.rows.map((r): string => {
      if (!r.start || !r.start.includes('T') || !Number.isFinite(Date.parse(r.start))) { return r.day; }
      const iso = new Date(Date.parse(r.start) + 8 * 3600000).toISOString();
      return iso.slice(5,10).replace('-', '/') + ' ' + iso.slice(11,16);
    });
    view.metric = ''; view.metricUnit = ''; view.subtitle = '北京时间';
    view.sessionClock = now;
    return view;
  }
}
