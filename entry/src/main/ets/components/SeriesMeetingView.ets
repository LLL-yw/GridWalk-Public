import { RoundDetailFrame } from './RoundDetailFrame';
import { roundPalette } from '../data/RoundPalette';
import { WeekendShareButton } from './WeekendShareButton';
import { WeekendResults, WeekendRows, WeekendTable } from './WeekendResults';
import { archiveRaceRows } from '../domain/ArchiveRaceRows';
import { SeasonTabs } from './SeasonTabs';
import { detailSheet } from '../common/DetailSheet';
import { SheetEntrance } from './SheetEntrance';
import { DetailSheetBody } from './DetailSheetBody';
import { roundName } from '../data/RoundNames';
import { WeekendCalendarSource } from '../domain/WeekendCalendar';
import { CalendarRoundCard } from './CalendarRoundCard';
import { regionalRoundWinner } from '../domain/RoundWinner';
import { calendarRoundStatus } from '../domain/CalendarRoundStatus';
import { ClassificationEntry, ClassificationRow, ResultCompetitor } from './ClassificationRow';
import { rosterArtwork } from '../data/RosterArtwork';
import { Typography } from '../common/Typography';
import { regionalWeekendSlots, regionalWeekendTables, SeriesWeekendSchedule } from './SeriesWeekendSchedule';
import { WeekendItinerary } from './WeekendItinerary';
import { WeekendSlot } from '../domain/WeekendSessions';
import { DisplayTime } from '../common/DisplayTime';
import { RaceSession } from '../domain/F1Models';
import { EventTrackModel } from './EventTrackModel';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { LengthMetrics } from '@kit.ArkUI';
import { EntityArtwork } from './EntityArtwork';
import { teamArtwork, teamArtworkSource } from '../data/TeamArtwork';
import { StandingsBoard } from './StandingsBoard';
import { SnapshotStatus } from './SnapshotStatus';
import { StandingRowView } from '../domain/StandingRowView';
import { palette } from '../common/Theme';
import { loadSeriesMeeting } from '../data/SeriesMeetingClient';
import { wecTeamEntry } from '../domain/WecAffiliation';
import { ArchiveBook, ArchiveStanding, ArchiveRound, ArchiveSeries, RacingArchive, RegionalSeries } from '../data/RacingArchive';
import { ArchivedRaceDate, RaceDriverPoints, SeriesClassificationRow, SeriesEvent, SeriesMeeting, SeriesStandingRow, SeriesStandingTable,
  archiveRaceLabel, eventDateLabel, parseSeriesMeeting, parseStandingsArchive, restoreJuniorRaceDates,
  statusLabel, wecManufacturerTable } from '../domain/SeriesMeeting';

interface StandingTablesProps { detail?: SeriesEvent;
  tables: SeriesStandingTable[];
  nextId: string;
}

interface SelectedStandingProps {
  table?: SeriesStandingTable;
}

interface SelectedStandingTable {
  table: SeriesStandingTable;
}

@Component
export struct SeriesMeetingView {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @StorageLink('appFontScale') fontScale: number = 1;
  @Prop @Watch('seriesChanged') series: string = 'FE';
  @Prop dark: boolean = true;
  @Prop @Watch('resetTable') initialStanding: string = '';
  @Prop @Watch('seriesChanged') fixedSeason: string = '';
  @Prop wide: boolean = false;
  @Prop calendarOnly: boolean = false;
  @Prop resultsOnly: boolean = false;
  @Prop detailEvent: string = '';
  @Prop now: number = Date.now();
  @Prop timeZone: string = '';
  @Prop @Watch('modeChanged') standingsOnly: boolean = false;
  @Prop @Watch('resetTable') driverStandings: boolean = true;
  @Prop @Watch('resetTable') manufacturerTab: boolean = false;
  @Prop @Watch('resetTable') wecTeamTab: boolean = false;
  onShare?: (source: WeekendCalendarSource) => void;
  onSource: (url: string) => void = () => {};
  @State season: string = '';
  @State meeting: SeriesMeeting | undefined = undefined;
  @State eventRevision: number = 0;
  @State message: string = '';
  @State busy: boolean = false;
  @State weekendOpen: boolean = false;
  @State selectedEvent: SeriesEvent | undefined = undefined;
  @State selectedFallback: ArchiveRound | undefined = undefined;
  @State bundledStandings: SeriesStandingTable[] = [];
  @State standingsIndex: number = 0;
  private alive: boolean = true;
  private requestRevision: number = 0;
  private juniorArchive?: SeriesMeeting;

  aboutToAppear(): void {
    this.alive = true;
    this.seriesChanged();
  }

  aboutToDisappear(): void { this.alive = false; this.requestRevision++; }

  private seriesChanged(): void {
    this.season = this.fixedSeason;
    this.meeting = undefined;
    this.weekendOpen = false;
    this.selectedEvent = undefined;
    this.selectedFallback = undefined;
    this.bundledStandings = [];
    this.resetTable();
    this.reload();
  }

  private async reload(force: boolean = false): Promise<void> {
    const revision = ++this.requestRevision;
    const season = this.season;
    const series = this.series;
    const junior = series === 'F2' || series === 'F3';
    if (this.juniorArchive?.series !== series.toLowerCase() || this.juniorArchive?.season !== Number(season)) {
      this.juniorArchive = undefined;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.busy = true;
    this.message = '';
    if (this.standingsOnly) { this.loadBundledStandings(series, season, revision); }
    if (!this.standingsOnly && (!this.meeting?.events.length || (junior && !this.juniorArchive))) {
      this.loadBundledCalendar(series, season, revision);
    }
    const current = (): boolean => this.alive && revision === this.requestRevision;
    const message = await loadSeriesMeeting(context, series, season, current, (meeting: SeriesMeeting): void => {
      if (this.standingsOnly || meeting.reviewedKeys?.length || meeting.events.length > 0 || !this.meeting?.events.length) {
        if (this.juniorArchive) { restoreJuniorRaceDates(meeting, this.juniorArchive); }
        this.meeting = meeting;
        this.eventRevision++;
      }
    }, true, !force, series === 'WEC' && this.standingsOnly);
    if (current()) { this.message = message; this.busy = false; }
  }

  private async loadBundledCalendar(series: string, season: string, revision: number): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const junior = series === 'F2' || series === 'F3';
      const bytes = await context.resourceManager.getRawFileContent(junior ? 'junior-calendar-dates.json' : 'regional-calendars.json');
      if (!this.alive || revision !== this.requestRevision || this.meeting?.reviewedKeys?.length || (!junior && this.meeting?.events.length)) { return; }
      const archive = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, object>;
      const bundled = archive[`${series.toLowerCase()}-${season}`];
      if (bundled) {
        const parsed = parseSeriesMeeting(JSON.stringify(bundled));
        if (!parsed) { return; }
        if (junior) { this.juniorArchive = parsed; }
        if (junior && this.meeting?.events.length) {
          restoreJuniorRaceDates(this.meeting, parsed);
        } else {
          this.meeting = parsed;
        }
        this.eventRevision++;
      }
    } catch (error) {
      // A build without the bundled archive can still load the selected season from the server.
    }
  }

  private async loadBundledStandings(series: string, season: string, revision: number): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const bytes = await context.resourceManager.getRawFileContent('regional-season-standings.json');
      if (this.alive && revision === this.requestRevision) {
        this.bundledStandings = parseStandingsArchive(new util.TextDecoder().decodeToString(bytes), series, season, series === 'WEC');
      }
    } catch (error) {
      // The online table is still available when the bundled record cannot be read.
    }
  }

  private standingTables(): SeriesStandingTable[] {
    const matches = (table: SeriesStandingTable): boolean => {
      if (this.driverStandings) { return table.table === 'drivers'; }
      if (this.series === 'IndyCar') { return table.table !== 'drivers' && table.table !== 'teams'; }
      if (this.series === 'FE') { return table.table === (this.manufacturerTab ? 'manufacturers' : 'teams'); }
      if (this.series === 'WEC') { return this.wecTeamTab ? table.table === 'teams' :
        wecManufacturerTable(table.table, table.className, Number(this.season.slice(-4))); }
      return table.table !== 'drivers';
    };
    const live = this.meeting?.standings.filter(matches) || [];
    const bundled = this.bundledStandings.filter(matches);
    const tables = live.map((table: SeriesStandingTable): SeriesStandingTable => table.rows.length ? table :
      bundled.find((item: SeriesStandingTable): boolean => item.table === table.table &&
        item.className === table.className && item.rows.length > 0) || table);
    const missing = bundled.filter((table: SeriesStandingTable): boolean =>
      !live.some((item: SeriesStandingTable): boolean => item.table === table.table && item.className === table.className));
    if (tables.length || missing.length) { return tables.concat(missing); }
    if (this.driverStandings) {
      const groups = new Set<string>();
      this.meeting?.events.forEach((event: SeriesEvent): void => {
        if (event.status === 'completed') {
          event.classification.forEach((row): void => { groups.add(this.series === 'WEC' ? row.className : ''); });
        }
      });
      if (groups.size) { return Array.from(groups).map((group: string): SeriesStandingTable =>
        ({ table: 'drivers', className: group, rows: [] })); }
    }
    if (!this.driverStandings && this.meeting?.events?.some((event: SeriesEvent): boolean => event.status === 'completed') &&
      ((this.series === 'FE' && this.manufacturerTab) || (this.series === 'WEC' && !this.wecTeamTab && Number(this.season) >= 2025))) {
      return [{ table: 'manufacturers', className: this.series === 'WEC' ? 'HYPERCAR' : '', rows: [] }];
    }
    // The static INDYCAR book is a 2026 excerpt. Other years use their own race archive.
    if (this.series !== 'IndyCar' || this.season !== '2026') { return []; }
    return RacingArchive.standings('IndyCar').map((book: ArchiveBook): SeriesStandingTable => ({
      table: book.title === '引擎厂商' ? 'manufacturers' : 'drivers', className: '随包节选', source: book.source,
      rows: book.rows.map((r: ArchiveStanding): SeriesStandingRow => ({
        position: r.position, name: r.name, points: r.points, team: '', detail: r.subtitle || ''
      }))
    })).filter(matches);
  }

  private displayTables(): SeriesStandingTable[] {
    return this.standingsOnly ? this.standingTables() : this.meeting?.standings || [];
  }

  private selectedTable(tables: SeriesStandingTable[] = this.displayTables()): SeriesStandingTable | undefined {
    return tables[this.tableIndex(tables)];
  }

  private modeChanged(): void {
    this.weekendOpen = false;
    this.selectedEvent = undefined;
    this.selectedFallback = undefined;
    this.resetTable();
    if (this.alive) { this.reload(); }
  }

  private resetTable(): void { this.standingsIndex = -1; }

  private tableIndex(tables: SeriesStandingTable[]): number {
    if (this.standingsIndex >= 0 && this.standingsIndex < tables.length) { return this.standingsIndex; }
    const match = tables.findIndex((table: SeriesStandingTable): boolean =>
      JSON.stringify([table.table, table.className]) === this.initialStanding);
    return Math.max(0, match);
  }

  private standingLabel(table: SeriesStandingTable): string {
    if (this.series === 'WEC' && wecManufacturerTable(table.table, table.className, Number(this.season.slice(-4)))) {
      return `${table.className || 'LMP1'} ${table.table === 'teams' ? '厂商及车队榜' : '制造商榜'}`;
    }
    const kind = table.table === 'drivers' ? '车手榜' : (table.table === 'manufacturers' ? '厂商榜' : '车队榜');
    return table.className ? `${table.className} ${kind}` : kind;
  }

  @Builder
  private tablePicker($$: StandingTablesProps) {
    if ($$.tables.length > 0) {
      if ($$.tables.length > 1) {
        SeasonTabs({ labels: $$.tables.map((table: SeriesStandingTable): string => this.standingLabel(table)),
          selected: this.tableIndex($$.tables), dark: this.dark, onSelect: (index: number) => { this.standingsIndex = index; } })
      } else if (!this.standingsOnly) {
        Text(this.standingLabel(this.selectedTable($$.tables)!)).fontSize(14).fontColor(palette(this.dark).secondary)
      }
    }
  }

  @Builder
  private selectedStandings($$: SelectedStandingProps) {
    if ($$.table) { this.standingRows({ table: $$.table }); }
  }

  @Builder
  private standingRows($$: SelectedStandingTable) {
    StandingsBoard({ titleKey: this.series + '|' + this.season + '|' + $$.table.table + '|' + ($$.table.className === '随包节选' ? '' : $$.table.className || ''),
          identity: `${this.series}:${this.season}:${$$.table.table}:${$$.table.className}`,
        rows: this.boardRows($$.table), dark: this.dark, noun: this.standingNoun($$.table) })
    if ($$.table.throughEventId && this.roundCaption($$.table.throughEventId)) {
      SnapshotStatus({ caption: this.roundCaption($$.table.throughEventId), syncing: this.busy, dark: this.dark })
    }
  }

  private roundCaption(id: string): string {
    const event = this.meeting?.events.find((e: SeriesEvent): boolean => e.id === id);
    return event && event.round > 0 ? `${this.season} · 积分截至第 ${event.round} 站` : '';
  }

  private standingNoun(table: SeriesStandingTable): string {
    if (table.table === 'drivers') { return '车手'; }
    if (table.table === 'manufacturers') { return '制造商'; }
    return this.series === 'WEC' ? '参赛单位' : '车队';
  }

  private boardRows(table: SeriesStandingTable): StandingRowView[] {
    return table.rows.map((row: SeriesStandingRow, index: number): StandingRowView => {
      const artwork = this.standingArtwork(table, row);
      if (this.series === 'WEC' && table.table === 'teams') {
        const entry = wecTeamEntry(table.className, row);
        return { id: entry.id, originalName: entry.name, number: entry.number, name: entry.name, position: entry.position,
          points: entry.points, subtitle: [entry.number ? '#' + entry.number : '', table.className].filter((v): boolean => !!v).join(' · '),
          code: '', color: palette(this.dark, this.accentChoice).accent, artworkKey: artwork, portrait: false };
      }
      return {
        id: `${row.name}:${index}`, position: row.position, name: row.name, points: row.points,
        subtitle: [row.team === row.name ? '' : row.team, row.detail].filter((part: string) => !!part).join(' · '),
        code: '', color: palette(this.dark, this.accentChoice).accent, artworkKey: artwork,
        teamMark: table.table === 'drivers' ? teamArtwork(this.series, Number(this.season.slice(-4)), row.team) : '',
        portrait: table.table === 'drivers'
      };
    });
  }

  private standingArtwork(table: SeriesStandingTable, row: SeriesStandingRow): string {
    const year = Number(this.season.slice(-4));
    if (table.table === 'drivers') {
      return rosterArtwork(this.series, this.season, row.name);
    }
    if (this.series === 'WEC') {
      return wecManufacturerTable(table.table, table.className, year) ? teamArtwork('wecmaker', year, row.name) : '';
    }
    if (table.table === 'manufacturers' && this.series === 'FE') { return teamArtwork('femaker', year, row.name); }
    if (table.table === 'manufacturers' && this.series === 'IndyCar') {
      return teamArtwork('indyengine', year, row.name);
    }
    return teamArtwork(this.series, year, table.table === 'teams' || this.series === 'FE' ? row.name : row.team);
  }

  private calendarEvents(): SeriesEvent[] {
    const events = this.meeting?.events || [];
    if (this.series !== 'IndyCar') { return events; }
    // INDYCAR's results feed assigns list indices in reverse date order.
    return events.slice().sort((a: SeriesEvent, b: SeriesEvent): number =>
      (a.date || a.weekendStartDate || '9999').localeCompare(b.date || b.weekendStartDate || '9999'));
  }

  private nextEventId(): string {
    const today = new Date().toISOString().slice(0, 10);
    return this.calendarEvents().find((event: SeriesEvent): boolean => event.status !== 'cancelled' &&
      event.status !== 'completed' && (event.weekendEndDate || event.date) >= today)?.id || '';
  }

  private raceStart(event: SeriesEvent): string {
    const race = event.sessions.find((s): boolean => ['race', 'feature-race', 'race-2'].includes(s.id)) ||
      event.sessions.find((s): boolean => /^(sprint-race|sprint|race-1)$/.test(s.id));
    if (race?.status === 'cancelled') { return ''; }
    return race?.startAtUtc || event.raceSchedule?.find(s => s.id === (race?.id || 'race') && !!s.startAtUtc)?.startAtUtc ||
      event.raceSchedule?.find(s => /^(feature-race|race)(?:-[123])?$/.test(s.id) && !!s.startAtUtc)?.startAtUtc || '';
  }

  private raceLocalTime(event: SeriesEvent): string {
    const time = event.raceSchedule?.find(s => /race|sprint|feature/.test(s.id) && !!s.localTime)?.localTime;
    return time ? time + ' 当地' : '';
  }

  private calendarFallback(): ArchiveRound[] {
    const series = this.series as ArchiveSeries;
    const next = RacingArchive.upcoming(series);
    const nextYear = next[next.length - 1]?.dates.slice(0, 4);
    if (nextYear === this.season.slice(-4)) { return next; }
    if (series !== 'WEC' && series !== 'FE' && series !== 'IndyCar') { return []; }
    const last = RacingArchive.previous(series as RegionalSeries);
    return last[last.length - 1]?.dates.slice(0, 4) === this.season.slice(-4) ? last : [];
  }

  private missingCalendarRounds(): ArchiveRound[] {
    const events = this.meeting?.events || [];
    if (events.length === 0) { return this.calendarFallback(); }
    return this.calendarFallback().filter((round: ArchiveRound): boolean =>
      RacingArchive.notStarted(round.dates, Date.now()) && !events.some((event: SeriesEvent): boolean =>
        event.date === round.dates.slice(0, 10) || (event.round === round.round && event.status === 'scheduled')));
  }

  private shareEvent(event: SeriesEvent): void {
    const start = event.weekendStartDate || event.date;
    const end = event.weekendEndDate || event.date || start;
    this.onShare?.({ series: this.series, season: Number(this.season.slice(-4)), seasonLabel: this.season, round: event.round,
      weekendId: event.id, name: roundName(event.name, event.id), circuit: event.circuit, dates: eventDateLabel(event),
      startDate: start, endDate: end, demo: false, historical: event.status !== 'scheduled' || end < new Date().toISOString().slice(0, 10),
      provenance: event.source || this.meeting?.calendarSource || this.meeting?.article || '', sessions: [],
      notes: (event.raceSchedule || []).map((race: ArchivedRaceDate): string => archiveRaceLabel(race)) });
  }

  @Builder
  private eventDetails(event: SeriesEvent) {
    RoundDetailFrame({ dark: this.dark, colors: roundPalette(event.circuit, event.name) }) {
    EventTrackModel({ eventKey: event.id,
      heading: event.name, venue: event.circuit, dates: eventDateLabel(event),
      classifiedLaps: event.classification.reduce((laps: number, row: SeriesClassificationRow): number => Math.max(laps, row.laps || 0), 0),
      eyebrow: this.series + ' · ' + this.season + (this.series === 'IndyCar' ? '' : ' · 第 ' + event.round + ' 站'),
      alternateKey: this.series.toLowerCase() + ':' + this.season + ':' + (event.date || '').slice(0, 10) + ':' + event.name.trim().toLowerCase(),
      dark: this.dark })
    SeriesWeekendSchedule({ now: this.now, onRefreshSeason: () => this.reload(true), timeZone: this.timeZone, event: event, series: this.series, season: this.season, dark: this.dark })
    if (this.onShare) {
      WeekendShareButton({ dark: this.dark, onShare: () => this.shareEvent(event) })
    }
    }
  }

  private displayedEvent(): SeriesEvent | undefined {
    if (this.selectedEvent) {
      return this.meeting?.events.find((event: SeriesEvent): boolean => event.id === this.selectedEvent?.id) || this.selectedEvent;
    }
    const round = this.selectedFallback;
    if (!round) { return undefined; }
    const start = round.dates.slice(0, 10);
    const end = round.dates.slice(-10);
    const matches = (this.meeting?.events || []).filter((event: SeriesEvent): boolean =>
      (event.weekendStartDate || event.date) === start && (event.weekendEndDate || event.date) === end);
    return matches.length === 1 ? matches[0] : undefined;
  }

  private archiveSlots(round: ArchiveRound): WeekendSlot[] {
    return (round.sessions || []).map((session: RaceSession): WeekendSlot => {
      const dateTime = DisplayTime.format(session.startAtUtc, this.timeZone).split(' ');
      return { key: session.id, label: session.label, dateNumber: dateTime[0].split('/')[1],
        weekday: DisplayTime.weekday(session.startAtUtc, this.timeZone), detail: dateTime[1], startAtUtc: session.startAtUtc, cancelled: session.cancelled };
    });
  }

  @Builder
  private archiveItinerary(rows: WeekendRows) {
    WeekendItinerary({ slots: rows.slots, dark: this.dark, onSelect: rows.select,
      zone: rows.slots.some((s: WeekendSlot): boolean => !!s.startAtUtc) ? DisplayTime.zoneLabel(this.timeZone) : '' })
  }

  private archiveTables(round: ArchiveRound): WeekendTable[] {
    if (RacingArchive.notStarted(round.dates, Date.now())) { return []; }
    const rows = archiveRaceRows(this.series, round);
    return rows.length ? [{ key: 'race', label: '正赛 · 随包节选', rows: rows }] : [];
  }

  @Builder
  private fallbackDetails(round: ArchiveRound) {
    RoundDetailFrame({ dark: this.dark, colors: roundPalette('', round.name) }) {
    EventTrackModel({ eventKey: this.series.toLowerCase() + ':' + this.season + ':calendar:' + round.name, heading: round.name,
      alternateKey: this.series + ':' + this.season.slice(-4) + ':round:' + round.round,
      eyebrow: this.series + ' · ' + this.season, dates: round.dates, dark: this.dark })
    WeekendResults({ itinerary: this.archiveItinerary, series: this.series, season: this.season,
      eventKey: this.series.toLowerCase() + ':' + this.season + ':calendar:' + round.name, readArchive: false,
      schedule: this.archiveSlots(round), tables: this.archiveTables(round), timeZone: this.timeZone, dark: this.dark })
    }
  }

  @Builder
  private weekendSheet() {
    SheetEntrance() {
      DetailSheetBody() {
        if (this.displayedEvent()) {
          this.eventDetails(this.displayedEvent()!)
        } else if (this.selectedFallback) {
          this.fallbackDetails(this.selectedFallback)
        }
      }
    }
  }

  build() {
    this.meetingContent({ detail: this.detailEvent ? this.calendarEvents().find(e => e.id === this.detailEvent) : undefined, tables: this.displayTables(), nextId: this.nextEventId() })
  }

  @Builder
  private meetingContent($$: StandingTablesProps) {
    Column({ space: 10 }) {
      if (this.standingsOnly) { this.tablePicker($$) }
      if (this.busy && (this.standingsOnly ? $$.tables.length === 0 : !this.meeting?.events.length)) {
        Text(this.standingsOnly ? '正在读取积分榜' : '正在读取赛果')
          .fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
      }
      if (this.message.length > 0) {
        Text(this.message).fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
        Button('重试').height(44).fontSize(13).fontColor(palette(this.dark, this.accentChoice).accent)
          .backgroundColor(palette(this.dark).surface).onClick(() => this.reload(true))
      }
      if (this.standingsOnly) {
        this.selectedStandings({ table: this.selectedTable($$.tables) });
        if ($$.tables.length === 0 && !this.busy && this.message.length === 0) {
          Text(this.series === 'FE' && this.manufacturerTab ? '该赛季暂无厂商积分记录。' : '这个赛季还没有可展示的积分榜。').fontSize(13).fontColor(palette(this.dark).secondary)
        }
      } else if (this.detailEvent) {
        if ($$.detail) {
          if (this.resultsOnly) {
            WeekendResults({ series: this.series, season: this.season, eventKey: $$.detail.id, dark: this.dark,
              now: this.now, onRefreshSeason: () => this.reload(true), schedule: regionalWeekendSlots($$.detail, this.timeZone, this.now),
              tables: regionalWeekendTables($$.detail), timeZone: this.timeZone })
          } else { this.eventDetails($$.detail) }
        }
        if (!this.calendarEvents().some((event: SeriesEvent): boolean => event.id === this.detailEvent)) {
          if (this.calendarFallback().some((r: ArchiveRound): boolean => this.series + ':' + r.dates + ':' + r.round === this.detailEvent)) {
            ForEach(this.calendarFallback().filter((r: ArchiveRound): boolean => this.series + ':' + r.dates + ':' + r.round === this.detailEvent),
              (r: ArchiveRound) => { this.fallbackDetails(r) }, (r: ArchiveRound) => r.dates + ':' + r.round)
          } else {
            Text('分站资料暂未收录').fontColor(palette(this.dark).secondary)
          }
        }
      } else {
        if (this.meeting !== undefined && this.meeting.events.length === 0 && this.missingCalendarRounds().length === 0) {
          Text('这一年还没有可展示的分站。').fontSize(14).fontColor(palette(this.dark).secondary).width('100%')
        }
        if (this.meeting !== undefined) {
          GridRow({ columns: this.wide ? 2 : 1, gutter: 16 }) {
            ForEach(this.calendarEvents(), (event: SeriesEvent) => {
              GridCol() {
                CalendarRoundCard({ eventKey: event.id, number: this.series === 'IndyCar' ? 0 : event.round, title: event.name, circuit: event.circuit,
                  date: eventDateLabel(event), winner: regionalRoundWinner(this.series, [event]), timeZone: this.timeZone,
                  startAtUtc: this.raceStart(event), localClock: this.raceLocalTime(event), dark: this.dark, upcoming: event.id === $$.nextId,
                  status: calendarRoundStatus(event.status, event.classificationStatus === 'final', event.date || event.weekendEndDate || '', this.raceStart(event), this.now),
                  onOpen: () => { this.selectedEvent = event; this.selectedFallback = undefined; this.weekendOpen = true; } })
              }
            }, (event: SeriesEvent) => `${this.eventRevision}:${event.id}`)
          }.width('100%')
          if (!this.calendarOnly && this.meeting.standings.length > 0) {
            Text('积分榜').fontSize(16).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text).width('100%')
            this.tablePicker($$);
            this.selectedStandings({ table: this.selectedTable($$.tables) });
          }
        }
        GridRow({ columns: this.wide ? 2 : 1, gutter: 16 }) {
          ForEach(this.missingCalendarRounds(), (round: ArchiveRound) => {
            GridCol() {
            CalendarRoundCard({ eventKey: this.series.toLowerCase() + ':' + this.season + ':calendar:' + round.name, number: round.round, title: round.name, date: round.dates, startAtUtc: round.startAtUtc || round.sessions?.find(s => /race/.test(s.id) && !s.cancelled)?.startAtUtc || '', timeZone: this.timeZone, dark: this.dark,
              status: calendarRoundStatus('', !!round.winners.length, round.dates.slice(-10), round.startAtUtc || '', this.now),
              winner: round.winners[0] || '',
              description: round.name + '，' + round.dates,
              onOpen: () => {
                this.selectedEvent = undefined;
                this.selectedFallback = round;
                this.weekendOpen = true;
              } })
            }
          }, (round: ArchiveRound) => `${this.season}:${round.round}`)
        }.width('100%')
      }
      if (!this.detailEvent && !this.standingsOnly && this.meeting?.gap) {
        Text(this.meeting.gap).fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
      .bindSheet($$this.weekendOpen, this.weekendSheet, detailSheet(this.dark, this.series + ' · 比赛周末'))
  }

}
