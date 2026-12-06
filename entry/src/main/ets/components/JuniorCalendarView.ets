import { WeekendShareButton } from './WeekendShareButton';
import { WeekendItinerary } from './WeekendItinerary';
import { juniorSessionId } from '../domain/ProvisionalPoints';
import { WeekendSlot } from '../domain/WeekendSessions';
import { detailSheet } from '../common/DetailSheet';
import { DetailSheetBody } from './DetailSheetBody';
import { WeekendCalendarSource } from '../domain/WeekendCalendar';
import { CalendarRoundCard } from './CalendarRoundCard';
import { regionalRoundWinner } from '../domain/RoundWinner';
import { juniorRaceTiming } from '../domain/JuniorRaceTiming';
import { juniorEventRevision } from '../domain/JuniorFiaRevision';
import { calendarRoundStatus } from '../domain/CalendarRoundStatus';
import { WeekendRows, WeekendResults, WeekendTable } from './WeekendResults';
import { historicalJuniorCalendar } from '../data/HistoricalJuniorCalendar';
import { roundPalette } from '../data/RoundPalette';
import { RoundDetailFrame } from './RoundDetailFrame';
import { EventTrackModel } from './EventTrackModel';
import { JuniorCalendar } from '../data/JuniorCalendar';
import { RacingArchive } from '../data/RacingArchive';
import { common } from '@kit.AbilityKit';
import { loadSeriesMeeting } from '../data/SeriesMeetingClient';
import { officialJuniorFinal, SeriesClassificationRow, SeriesEvent, SeriesMeeting, SeriesSession } from '../domain/SeriesMeeting';
import { SeriesMeetingView } from './SeriesMeetingView';
import { JuniorSeries, JuniorRound, JuniorSeason, JuniorSession } from '../domain/JuniorModels';
import { palette, raceTime } from '../common/Theme';
import { DisplayTime } from '../common/DisplayTime';
import { JuniorRaceFocus } from '../domain/JuniorRaceFocus';
import { CalendarReminder, ReminderRecordStatus } from '../domain/CalendarReminder';

import { JUNIOR_VENUE_ALIASES, matchesJuniorVenue } from '../domain/JuniorVenueAliases';

/** A separate, verified calendar. F1 standings and session times are never reused. */
@Component
export struct JuniorCalendarView {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('reload') series: JuniorSeries = 'F2';
  @Prop @Watch('reload') season: number = 2026;
  @Prop dark: boolean = true;
  @Prop detailEvent: string = '';
  @Prop wide: boolean = false;
  @Prop resultsOnly: boolean = false;
  @Prop timeZone: string = '';
  @Prop @Watch('updateFocus') now: number = Date.now();
  @Prop calendarBusy: boolean = false;
  @Prop calendarKeys: string[] = [];
  @Prop sharing: boolean = false;
  @StorageLink('appFontScale') fontScale: number = 1;
  @State readingCalendar: boolean = false;
  @State weekendOpen: boolean = false;
  @State selectedId: string = '';
  @State calendarData: JuniorSeason | undefined = undefined;
  @State focusId: string = '';
  @State focusLabel: string = '';
  @State ended: boolean = false;
  @State meeting: SeriesMeeting | undefined = undefined;
  @State resultsNotice: string = '';
  private resultRevision: number = 0;
  onReminder: (calendar: JuniorSeason, round: JuniorRound, session: JuniorSession) => void = () => {};
  onShare: (calendar: JuniorSeason, round: JuniorRound) => void = () => {};
  onShareEvent?: (source: WeekendCalendarSource) => void;
  onSource: (url: string) => void = () => {};

  aboutToAppear(): void { this.reload(); }
  aboutToDisappear(): void { this.resultRevision++; }


  private async reload(): Promise<void> {
    // Clone once on identity changes, not once per row and per focus lookup.
    this.calendarData = JuniorCalendar.getSeason(this.series, this.season);
    this.weekendOpen = false;
    this.selectedId = '';
    this.updateFocus();
    this.meeting = undefined;
    const revision = ++this.resultRevision;
    this.readingCalendar = !this.calendarData;
    if (!this.calendarData) {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const archived = await historicalJuniorCalendar(context, this.series, this.season).catch((): undefined => undefined);
      if (revision !== this.resultRevision) { return; }
      this.readingCalendar = false;
      this.calendarData = archived;
      this.updateFocus();
    }
    this.resultsNotice = '';
    this.refreshMeeting(revision);
  }

  private refreshMeeting(revision: number = this.resultRevision): void {
    if (this.calendarData) {
      const current = (): boolean => revision === this.resultRevision;
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      loadSeriesMeeting(context, this.series, this.season.toString(), current, (meeting: SeriesMeeting): void => {
        this.meeting = meeting;
        if (!this.calendarData) { return; }
        const next = JSON.parse(JSON.stringify(this.calendarData)) as JuniorSeason;
        for (const round of next.rounds) {
          for (const event of meeting.events.concat(meeting.withdrawnSessions || [])) {
            const day = event.weekendEndDate || event.date;
            if (!day || day < round.startDate || day > round.endDate || event.round !== round.round) { continue; }
            if (event.reviewed || meeting.withdrawnSessions?.includes(event)) {
              const withdrawn = !!meeting.withdrawnSessions?.includes(event);
              for (const slot of round.sessions) {
                if (!event.sessions.some(published => juniorSessionId(published.id) === juniorSessionId(slot.id))) { continue; }
                slot.reviewed = true;
                slot.classification = withdrawn ? [] : event.classification;
                slot.cancelled = !withdrawn && event.status === 'cancelled';
                const time = withdrawn ? undefined : event.raceSchedule?.find(t => juniorSessionId(t.id) === juniorSessionId(slot.id));
                slot.startAtUtc = time?.startAtUtc || (!withdrawn ? event.sessions.find(s => juniorSessionId(s.id) === juniorSessionId(slot.id))?.startAtUtc : '') || '';
                if (time?.date || event.date) { slot.localDate = time?.date || event.date; }
              }
              continue;
            }
            for (const time of event.raceSchedule || []) {
              if (!time.startAtUtc) { continue; }
              const session = round.sessions.find(s => juniorSessionId(s.id) === juniorSessionId(time.id));
              if (session && !session.cancelled) { session.startAtUtc = time.startAtUtc; }
            }
          }
        }
        this.calendarData = next;
        this.updateFocus();
      }).then((message: string): void => { if (current()) { this.resultsNotice = message; } });
    }
  }

  private resultsFor(round: JuniorRound): SeriesEvent[] {
    // The FIA and Wikipedia identify the same venue with different names. A
    // round number alone shifts when a race is cancelled or absent upstream.
    if (round.id.includes(':calendar:')) {
      return (this.meeting?.events || []).filter((event: SeriesEvent): boolean =>
        event.status === 'completed' && event.classification.length > 0 &&
        ((!!event.weekendStartDate && round.startDate <= event.weekendStartDate && event.weekendStartDate <= round.endDate) ||
         (!!event.date && round.startDate <= event.date && event.date <= round.endDate)))
        .sort((left: SeriesEvent, right: SeriesEvent): number => left.date.localeCompare(right.date));
    }
    const aliases = JUNIOR_VENUE_ALIASES.get(round.circuitId);
    const venue = aliases ? new RegExp(`(?:^|[^a-z])(?:${aliases})(?:$|[^a-z])`, 'i') : undefined;
    if (RacingArchive.notStarted(round.startDate, this.now)) { return []; }
    return (this.meeting?.events || []).filter((event: SeriesEvent): boolean =>
      event.status === 'completed' && event.classification.length > 0 &&
      (venue ? matchesJuniorVenue(venue, event.id, event.name) :
        event.round === round.round));
  }

  private sessionEvent(round: JuniorRound, session: JuniorSession): SeriesEvent | undefined {
    if (session.classification?.length && !/race/.test(session.id)) { return undefined; }
    const races = this.resultsFor(round);
    const exact = races.filter((event: SeriesEvent): boolean => event.sessions.some((entry: SeriesSession): boolean =>
      juniorSessionId(entry.id) === juniorSessionId(session.id)));
    if (exact.length === 1) { return exact[0]; }
    if (!/race/i.test(session.id)) { return undefined; }
    const day = JuniorRaceFocus.dateAt(Date.parse(session.startAtUtc), round.timeZone);
    const otherKeys = round.sessions.filter((entry: JuniorSession): boolean => entry.id !== session.id)
      .map((entry: JuniorSession): string => juniorSessionId(entry.id));
    const sameDay = races.filter((event: SeriesEvent): boolean => !!day && event.date === day &&
      !event.sessions.some((entry: SeriesSession): boolean => otherKeys.includes(juniorSessionId(entry.id))));
    const racesOnDay = round.sessions.filter((entry: JuniorSession): boolean => /race/i.test(entry.id) &&
      JuniorRaceFocus.dateAt(Date.parse(entry.startAtUtc), round.timeZone) === day &&
      (entry.id === session.id || !races.some((event: SeriesEvent): boolean => event.sessions.some((published: SeriesSession): boolean =>
        juniorSessionId(published.id) === juniorSessionId(entry.id)))));
    return sameDay.length === 1 && racesOnDay.length === 1 ? sameDay[0] : undefined;
  }

  private sessionRows(round: JuniorRound, session: JuniorSession): SeriesClassificationRow[] {
    if (session.reviewed) { return session.classification || []; }
    const result = this.sessionEvent(round, session);
    const official = result?.classification || [];
    if (result?.reviewed || (result?.source && officialJuniorFinal(result.classificationStatus, result.source))) { return official; }
    return session.classification?.length ? juniorRaceTiming(session.classification, official) : official;
  }

  private otherResults(round: JuniorRound): SeriesEvent[] {
    const ids = round.sessions.map((session: JuniorSession): string => this.sessionEvent(round, session)?.id || '');
    return this.resultsFor(round).filter((event: SeriesEvent): boolean => !ids.includes(event.id));
  }

  private bundledWinners(round: JuniorRound): string[] {
    if (this.meeting?.withdrawnSessions?.some(e => e.round === round.round) ||
      this.meeting?.events.some(e => e.reviewed && e.round === round.round)) { return []; }
    return Date.parse(`${round.endDate}T23:59:59-12:00`) < this.now ?
      RacingArchive.juniorWinners(this.series, this.season, round.round) : [];
  }

  private roundStatus(round: JuniorRound): string {
    if (round.status === 'cancelled') { return '已取消'; }
    const races = round.sessions.filter(s => /race/.test(s.id) && !s.cancelled);
    const last = races.slice().sort((a, b) => (b.startAtUtc || '').localeCompare(a.startAtUtc || ''))[0];
    const finished = races.length > 0 && races.every(s => this.sessionRows(round, s).length > 0);
    return calendarRoundStatus(round.status || '', finished, round.endDate, last?.startAtUtc || '', this.now);
  }

  private updateFocus(): void {
    const round = JuniorRaceFocus.next(this.rounds(), this.now);
    this.focusId = round?.id || '';
    this.focusLabel = round ? JuniorRaceFocus.label(round, this.now) : '';
    this.ended = JuniorRaceFocus.datesEnded(this.rounds(), this.now);
  }

  private calendar(): JuniorSeason | undefined {
    return this.calendarData;
  }

  private rounds(): JuniorRound[] {
    return this.calendar()?.rounds || [];
  }


  private wasAdded(round: JuniorRound, session: JuniorSession): boolean {
    return this.recordStatus(round, session) === 'exact';
  }

  private recordStatus(round: JuniorRound, session: JuniorSession): ReminderRecordStatus {
    return CalendarReminder.recordStatus(this.series, this.season, round.id, session, this.calendarKeys);
  }

  private requestReminder(round: JuniorRound, session: JuniorSession): void {
    if (this.calendarData && !this.calendarBusy) { this.onReminder(this.calendarData, round, session); }
  }

  private share(round: JuniorRound): void {
    if (this.calendarData && !this.sharing) { this.onShare(this.calendarData, round); }
  }

  private dayLabel(date: string): string {
    const parts = date.split('-');
    return `${Number(parts[1])}月${Number(parts[2])}日`;
  }

  private weekendLabel(round: JuniorRound): string {
    if (round.startDate === round.endDate) {
      return this.dayLabel(round.startDate);
    }
    const start = round.startDate.split('-');
    const end = round.endDate.split('-');
    if (start[0] === end[0] && start[1] === end[1]) {
      return `${Number(start[1])}月${Number(start[2])}–${Number(end[2])}日`;
    }
    return `${this.dayLabel(round.startDate)}–${this.dayLabel(round.endDate)}`;
  }


  private weekendTables(round: JuniorRound): WeekendTable[] {
    const tables = round.sessions.map((s: JuniorSession): WeekendTable => {
      const event = this.sessionEvent(round, s);
      return { key: s.id, label: s.label, qualifying: /qualifying|排位/i.test(s.id + ' ' + s.label), rows: this.sessionRows(round, s),
        provisional: event?.classificationStatus === 'provisional', reviewed: s.reviewed || event?.reviewed,
        fiaRevision: event?.fiaDocument ? juniorEventRevision(event) : undefined };
    });
    this.otherResults(round).forEach((e: SeriesEvent) => {
      tables.push({ key: e.id, label: e.sessions[0]?.label || e.name, rows: e.classification, provisional: e.classificationStatus === 'provisional', reviewed: e.reviewed,
        fiaRevision: e.fiaDocument ? juniorEventRevision(e) : undefined });
    });
    return tables;
  }

  @Builder
  private weekendResults(round: JuniorRound) {
    WeekendResults({ onRefreshSeason: () => this.refreshMeeting(), itinerary: this.itinerary, series: this.series, season: this.season.toString(), eventKey: round.id,
      tables: this.weekendTables(round), dark: this.dark, schedule: this.slots(round), now: this.now,
      reminderBusy: this.calendarBusy, onReminder: (key: string) => {
        const session = round.sessions.find((s: JuniorSession): boolean => s.id === key);
        if (session) { this.requestReminder(round, session); }
      } })
  }

  @LocalBuilder
  private itinerary(rows: WeekendRows) {
    WeekendItinerary({ slots: rows.slots, dark: this.dark, zone: DisplayTime.zoneLabel(this.timeZone), accent: palette(this.dark, this.accentChoice).accent, busy: this.calendarBusy,
      onSelect: rows.select, onRemind: rows.remind })
  }

  private slots(round: JuniorRound): WeekendSlot[] {
    return round.sessions.map((s: JuniorSession): WeekendSlot => ({
      key: s.id, label: s.label, startAtUtc: s.startAtUtc, cancelled: s.cancelled || round.status === 'cancelled',
      dateNumber: DisplayTime.format(s.startAtUtc, this.timeZone).split(' ')[0].split('/')[1],
      weekday: DisplayTime.weekday(s.startAtUtc, this.timeZone),
      detail: DisplayTime.format(s.startAtUtc, this.timeZone).split(' ')[1] || '时间待定', note: s.note,
      reminder: !s.cancelled && Date.parse(s.startAtUtc) > this.now ? (this.recordStatus(round, s) === 'changed' ?
        '核对旧提醒' : this.wasAdded(round, s) ? '曾添加提醒' : '日历提醒') : ''
    }));
  }

  @Builder
  private roundDetails(round: JuniorRound) {
    RoundDetailFrame({ dark: this.dark, colors: roundPalette(round.circuitId, round.country) }) {
      EventTrackModel({ eventKey: this.series + ':' + this.season + ':round:' + round.round, dark: this.dark,
          heading: round.name, venue: round.circuit, eyebrow: this.series + ' · ' + this.season + ' · 第 ' + round.round + ' 站',
          dates: this.weekendLabel(round) + (round.status === 'cancelled' ? ' · 已取消' : '') })
      this.weekendResults(round)
      if (!this.resultsFor(round).length && this.bundledWinners(round).length > 0) {
        Text('随包分站冠军').fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(palette(this.dark).text).width('100%')
        ForEach(this.bundledWinners(round), (winner: string) => {
          Text(winner).fontSize(13).fontColor(palette(this.dark).secondary).width('100%')
        }, (winner: string) => winner)
      }
      WeekendShareButton({ dark: this.dark, sharing: this.sharing, onShare: () => this.share(round) })
    }
  }

  @Builder
  private roundRow(round: JuniorRound) {
    Column() {
      CalendarRoundCard({ eventKey: this.series + ':' + this.season + ':round:' + round.round, number: round.round, title: round.name, circuit: round.circuit,
        country: round.country, winner: round.status === 'cancelled' ? '' :
          regionalRoundWinner(this.series, this.resultsFor(round)) || this.bundledWinners(round).join('\n'),
        date: round.startDate === round.endDate ? round.startDate : round.startDate + ' – ' + round.endDate,
        startAtUtc: round.sessions.find((s: JuniorSession): boolean => /^(feature-race|race)(?:-[123])?$/.test(s.id) && !!s.startAtUtc && !s.cancelled)?.startAtUtc || '',
        timeZone: this.timeZone, upcoming: round.id === this.focusId, dark: this.dark,
        status: this.roundStatus(round),
        description: round.name + '，' + this.weekendLabel(round),
        onOpen: () => { this.selectedId = round.id; this.weekendOpen = true; } })
    }.width('100%')
  }

  @Builder
  private weekendSheet() {
    DetailSheetBody() {
      ForEach(this.rounds().filter((r: JuniorRound): boolean => r.id === this.selectedId), (round: JuniorRound) => {
        this.roundDetails(round)
      }, (round: JuniorRound) => round.id)
    }
  }

  build() {
    Column({ space: 16 }) {
      if (this.detailEvent) {
        ForEach(this.rounds().filter((r: JuniorRound): boolean => r.id === this.detailEvent), (round: JuniorRound) => {
          if (this.resultsOnly) {
            WeekendResults({ onRefreshSeason: () => this.refreshMeeting(), series: this.series, season: this.season.toString(), eventKey: round.id, dark: this.dark,
              tables: this.weekendTables(round), schedule: this.slots(round), now: this.now, timeZone: this.timeZone })
          } else { this.roundDetails(round) }
        }, (r: JuniorRound): string => r.id)
        if (!this.readingCalendar && !this.rounds().some((r: JuniorRound): boolean => r.id === this.detailEvent)) {
          SeriesMeetingView({ now: this.now, wide: this.wide, timeZone: this.timeZone, series: this.series, fixedSeason: this.season.toString(),
            detailEvent: this.detailEvent, resultsOnly: this.resultsOnly, dark: this.dark, calendarOnly: true, onSource: this.onSource, onShare: this.onShareEvent })
        }
      } else if (this.rounds().length > 0) {
        GridRow({ columns: this.wide && this.fontScale < 1.3 ? 2 : 1, gutter: 16 }) {
          ForEach(this.rounds(), (round: JuniorRound) => {
            GridCol() { this.roundRow(round) }
              .backgroundColor(Color.Transparent)
          }, (round: JuniorRound) => round.id)
        }.width('100%')
        if (this.ended) {
          Text('本季赛历日期已结束').fontSize(13).fontColor(palette(this.dark).secondary)
            .width('100%')
        }
        Column({ space: 5 }) {
          if (this.calendar()?.timingKind === 'fia-timetable-archive') {
            Text('历史公布的计划时间，不代表实际发车或完赛；已核验的异常另行标注。')
              .fontSize(11).fontColor(palette(this.dark).secondary)
          }
          Text('周末日期为赛场当地日历日期，场次时间按所选时区显示。')
            .fontSize(11).fontColor(palette(this.dark).secondary)
        }.alignItems(HorizontalAlign.Start).width('100%')
      } else if (this.readingCalendar) {
        Text('正在读取赛历').fontSize(13).fontColor(palette(this.dark).secondary)
      } else {
        SeriesMeetingView({ now: this.now, wide: this.wide, timeZone: this.timeZone, series: this.series, fixedSeason: this.season.toString(), dark: this.dark,
          calendarOnly: true, onSource: this.onSource, onShare: this.onShareEvent })
      }
      if (this.resultsNotice) {
        Text(this.resultsNotice).fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
      }
    }.alignItems(HorizontalAlign.Start).width('100%')
      .bindSheet($$this.weekendOpen, this.weekendSheet, detailSheet(this.dark, this.series + ' · 比赛周末'))
  }
}
