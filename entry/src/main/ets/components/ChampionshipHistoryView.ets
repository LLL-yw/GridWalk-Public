import { WeekendItinerary } from './WeekendItinerary';
import { DisplayTime } from '../common/DisplayTime';
import { cardMaterial } from '../common/GlassAction';
import { WeekendSlot } from '../domain/WeekendSessions';
import { detailSheet } from '../common/DetailSheet';
import { DetailSheetBody } from './DetailSheetBody';
import { Corners } from '../common/InterfaceStyle';
import { WeekendRows, WeekendResults } from './WeekendResults';
import { StandingsBoard } from './StandingsBoard';
import { SnapshotStatus } from './SnapshotStatus';
import { StandingRowView } from '../domain/StandingRowView';
import { f1DriverArtwork } from '../data/RosterArtwork';
import { RoundDetailFrame } from './RoundDetailFrame';
import { roundPalette } from '../data/RoundPalette';
import { EventTrackModel } from './EventTrackModel';
import { loadF1SeasonResults } from '../data/F1SeasonResults';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { palette, raceTime } from '../common/Theme';
import { CalendarRoundCard } from './CalendarRoundCard';
import { f1RoundWinner } from '../domain/RoundWinner';
import { calendarRoundStatus } from '../domain/CalendarRoundStatus';
import { NameStyle } from '../domain/DisplayPreferences';
import { EntityArtwork } from './EntityArtwork';
import { teamArtwork } from '../data/TeamArtwork';
import { GridWalkHttp } from '../data/GridWalkHttp';
import { ChampionshipHistory, HistoryResult, HistoryRound, HistorySeason, HistorySession,
  CalendarSessionDate, HistoryCalendarRound, HistoryStanding, HistoryTable, StandingMovement } from '../domain/ChampionshipHistory';

@Component
export struct ChampionshipHistoryView {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('loadSeason') calendarYear: string = '';
  @Prop wide: boolean = false;
  @Prop nameStyle: NameStyle = 'zh';
  @Prop dark: boolean = true;
  @Prop offline: boolean = false;
  @Prop now: number = Date.now();
  @Prop timeZone: string = '';
  @StorageLink('appFontScale') fontScale: number = 1;
  @State resultFiles: string[] = [];
  @Prop standingsTab: number = 0;
  @State archive: HistorySeason | undefined = undefined;
  @State calendar: Record<string, HistoryCalendarRound> = {};
  @State archiveRevision: number = 0;
  @State weekendOpen: boolean = false;
  @State roundIndex: number = -1;
  @State scheduleRound: number = 0;
  @State tableIndex: number = 0;
  @State standings: boolean = false;
  @State loading: boolean = false;
  @State errorText: string = '';
  onSource: (url: string) => void = () => {};
  private request: number = 0;

  aboutToAppear(): void { this.loadSeason(); }
  aboutToDisappear(): void { this.request++; }



  private async loadSeason(): Promise<void> {
    const request = ++this.request;
    const season = this.calendarYear;
    this.archive = undefined;
    this.calendar = {};
    this.resultFiles = [];
    this.errorText = '';
    this.weekendOpen = false;
    this.roundIndex = -1;
    this.scheduleRound = 0;
    this.tableIndex = 0;
    this.standings = false;
    this.loading = !!season;
    if (!season) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.loadCalendar(context, season, request);
    this.loadResultFiles(context, season, request);
    const display = (archive: HistorySeason): void => {
      if (request !== this.request) { return; }
      this.loading = false;
      const selected = this.archive?.rounds[this.roundIndex];
      if (selected) {
        this.roundIndex = archive.rounds.findIndex((round: HistoryRound): boolean => round.number === selected.number);
        const choices = this.tableChoices(archive.rounds[this.roundIndex]);
        const title = this.tableChoices(selected)[this.tableIndex]?.value;
        this.tableIndex = Math.max(0, choices.findIndex((choice: SelectOption): boolean => choice.value === title));
        if (choices.length === 0) { this.standings = false; }
      }
      this.archive = archive;
      this.archiveRevision++;
    };
    try {
      await loadF1SeasonResults(context,season,!this.offline,display);
    } catch (error) {
      if (request === this.request && !this.archive) { this.errorText = '读取赛季档案失败，可以重新加载。'; }
    } finally {
      if (request === this.request) { this.loading = false; }
    }
  }

  private async loadCalendar(context: common.UIAbilityContext, season: string, request: number): Promise<void> {
    try {
      const bytes = await context.resourceManager.getRawFileContent('f1-calendar-details.json');
      if (request !== this.request) { return; }
      const seasons = JSON.parse(new util.TextDecoder().decodeToString(bytes)) as Record<string, Record<string, HistoryCalendarRound>>;
      this.calendar = seasons[season] || {};
      this.archiveRevision++;
    } catch (error) {
      // The results archive itself still supplies every classified round and its race date.
    }
  }

  private details(round: HistoryRound): HistoryCalendarRound | undefined {
    const details = this.calendar[round.number.toString()];
    return details?.date === round.date ? details : undefined;
  }

  private unclassifiedRounds(): HistoryCalendarRound[] {
    const classified = new Set<number>((this.archive?.rounds || []).map((round: HistoryRound) => round.number));
    return Object.keys(this.calendar).map((key: string) => this.calendar[key])
      .filter((round: HistoryCalendarRound) => !classified.has(round.number))
      .sort((a: HistoryCalendarRound, b: HistoryCalendarRound) => a.number - b.number);
  }

  private async loadResultFiles(context: common.UIAbilityContext, season: string, request: number): Promise<void> {
    try {
      const files = await context.resourceManager.getRawFileList('offline');
      if (this.request === request) {
        this.resultFiles = files.map((file: string): string => file.split('/').pop() || '')
          .filter((file: string): boolean => file.startsWith(`result-${season}-`));
      }
    } catch (error) { /* The season archive itself can still display its published results. */ }
  }

  private hasResultFile(round: HistoryRound, kind: string): boolean {
    return this.resultFiles.includes(`result-${this.calendarYear}-${round.number}-${kind}.json`);
  }

  private tableChoices(round: HistoryRound): SelectOption[] {
    if (this.standings) { return round.standings.map((table: HistoryTable): SelectOption => ({ value: table.title })); }
    const choices = round.sessions.map((session: HistorySession): SelectOption => ({ value: session.title }));
    if (this.hasResultFile(round, 'qualifying') && !round.sessions.some((session: HistorySession): boolean =>
      session.id === 'qualifying')) { choices.push({ value: '排位与详细成绩' }); }
    return choices;
  }

  private previous(title: string): HistoryTable | undefined {
    return this.archive?.rounds[this.roundIndex - 1]?.standings.find((table: HistoryTable): boolean => table.title === title);
  }

  private movement(row: HistoryStanding, title: string): string {
    const change: StandingMovement = ChampionshipHistory.movement(row, this.previous(title));
    if (this.roundIndex === 0) { return this.archive?.rounds[0]?.number === 1 ? '赛季首站' : '缺少前站榜单'; }
    if (change.points === undefined) { return '上站无记录'; }
    const points = change.points > 0 ? `+${change.points}` : change.points.toString();
    const rank = change.position === undefined ? '' : change.position > 0 ? ` · 上升 ${change.position}` :
      change.position < 0 ? ` · 下降 ${-change.position}` : ' · 名次持平';
    return `较上站 ${points} 分${rank}`;
  }

  @Builder
  private row(position: string, title: string, caption: string, artworkKey: string, portrait: boolean) {
    Row({ space: 12 }) {
      Text(position).fontSize(14).fontWeight(FontWeight.Medium).fontColor(palette(this.dark, this.accentChoice).accent).constraintSize({ minWidth: 27 })
      if (artworkKey) { EntityArtwork({ artworkKey: artworkKey, portrait: portrait, artworkSize: 36, dark: this.dark }) }
      Column({ space: 4 }) {
        Text(title).fontSize(16).fontColor(palette(this.dark).text).width('100%')
        if (caption) {
          Text(caption).fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.padding(12).width('100%').attributeModifier(cardMaterial(this.dark, true))
  }

  private historySlots(sessions: CalendarSessionDate[]): WeekendSlot[] {
    return sessions.map((s: CalendarSessionDate): WeekendSlot => {
      const timed = s.start.includes('T');
      return { key: s.title, label: s.title, startAtUtc: timed ? s.start : undefined, calendarDate: timed ? undefined : s.start,
        dateNumber: timed ? raceTime(s.start, this.timeZone).split(' ')[0].split('/')[1] : s.start.slice(8, 10),
        weekday: timed ? DisplayTime.weekday(s.start, this.timeZone) : DisplayTime.weekday(s.start, 'UTC'),
        detail: timed ? raceTime(s.start, this.timeZone) : s.start };
    });
  }

  @LocalBuilder
  private resultTimetable(rows: WeekendRows) {
    WeekendItinerary({ slots: rows.slots, dark: this.dark, zone: DisplayTime.zoneLabel(this.timeZone), onSelect: rows.select })
  }

  @Builder
  private selectedRound(round: HistoryRound) {
    RoundDetailFrame({ dark: this.dark, colors: roundPalette(this.details(round)?.circuit || '', round.name) }) {
    EventTrackModel({ eventKey: 'F1:' + this.calendarYear + ':' + round.number, heading: round.name, venue: this.details(round)?.circuit || '',
      eyebrow: 'F1 · ' + this.calendarYear + ' · 第 ' + round.number + ' 站', dates: round.date, dark: this.dark })
    WeekendResults({ now: this.now, offline: this.offline, itinerary: this.resultTimetable, series: 'F1', season: this.calendarYear, eventKey: 'F1:' + this.calendarYear + ':' + round.number,
      schedule: this.historySlots(this.details(round)?.sessions || []),
      roundNumber: round.number, raceDate: round.date, timeZone: this.timeZone, live: this.hasResultFile(round, 'qualifying'), dark: this.dark })
    }
    if (round.standings.length) {
      Button(this.standings ? '收起赛后积分' : '赛后积分变化').height(44).width('100%')
        .backgroundColor(palette(this.dark).elevated).fontColor(palette(this.dark).text)
        .onClick(() => { this.tableIndex = 0; this.standings = !this.standings; })
    }
    if (this.standings && this.tableChoices(round).length > 1) {
      Select(this.tableChoices(round)).selected(this.tableIndex).height(44)
        .value(this.tableChoices(round)[this.tableIndex].value).onSelect((index: number) => { this.tableIndex = index; })
    }
    if (this.standings && round.standings.length > 0) {
      if (this.archive?.standingsBasis === 'derived-points') {
        Text('积分为推算值').fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
      }
      if (Number(this.calendarYear) < 1958) {
        Text('当时尚未设立车队总榜。').fontSize(12).fontColor(palette(this.dark).secondary).width('100%')
      }
      ForEach(round.standings[this.tableIndex].rows, (item: HistoryStanding) => {
        this.row(item.position, item.name, `${item.points} 分 · ${this.movement(item, round.standings[this.tableIndex].title)}`,
          round.standings[this.tableIndex].title === '车队' ?
            teamArtwork('F1', Number(this.calendarYear), item.name.split(' – ')[0]) :
            f1DriverArtwork(Number(this.calendarYear), item.id, item.name), round.standings[this.tableIndex].title === '车手')
      }, (item: HistoryStanding) => `${round.date}:${this.tableIndex}:${item.id}`)
    }
  }

  private lastStandingRound(): HistoryRound | undefined {
    const rounds = this.archive?.rounds || [];
    const title = this.standingsTab === 1 ? '车手' : '车队';
    for (let i = rounds.length - 1; i >= 0; i--) {
      if (rounds[i].standings.some((t: HistoryTable): boolean => t.title === title && t.rows.length > 0)) { return rounds[i]; }
    }
    return undefined;
  }

  @Builder
  private seasonStandings(round: HistoryRound) {
    StandingsBoard({ titleKey: 'f1|' + this.calendarYear + (this.standingsTab === 1 ? '|drivers|' : '|teams|'),
          titleRound: round.number, identity: 'F1:' + this.calendarYear + ':' + this.standingsTab, dark: this.dark,
      noun: this.standingsTab === 1 ? '车手' : '车队',
      rows: (round.standings.find((t: HistoryTable): boolean => t.title === (this.standingsTab === 1 ? '车手' : '车队'))?.rows || [])
        .map((r: HistoryStanding): StandingRowView => ({
          id: r.id, position: Number(r.position) || 0, positionLabel: /^\d+$/.test(r.position) ? undefined : r.position,
          points: r.points, name: r.name, subtitle: '', code: '',
          portrait: this.standingsTab === 1, color: palette(this.dark, this.accentChoice).accent,
          artworkKey: this.standingsTab === 1 ? f1DriverArtwork(Number(this.calendarYear), r.id, r.name) :
            teamArtwork('F1', Number(this.calendarYear), r.name.split(' – ')[0])
        })) })
    SnapshotStatus({ caption: '积分截至第 ' + round.number + ' 站 · ' + round.name, dark: this.dark })
  }

  @Builder
  private weekendSheet() {
    DetailSheetBody() {
      if (this.archive && this.archive.rounds[this.roundIndex]) {
        this.selectedRound(this.archive.rounds[this.roundIndex])
      } else {
        ForEach(this.unclassifiedRounds().filter((r: HistoryCalendarRound): boolean => r.number === this.scheduleRound), (round: HistoryCalendarRound) => {
          EventTrackModel({ eventKey: 'F1:' + this.calendarYear + ':' + round.number, heading: round.name,
            venue: round.circuit, dates: round.date, dark: this.dark })
          WeekendResults({ now: this.now, offline: this.offline, itinerary: this.resultTimetable, series: 'F1', season: this.calendarYear,
            eventKey: 'F1:' + this.calendarYear + ':' + round.number, roundNumber: round.number, raceDate: round.date,
            readArchive: round.sessions.some(s => s.start.includes('T') && Date.parse(s.start) <= this.now),
            schedule: this.historySlots(round.sessions), timeZone: this.timeZone, dark: this.dark })
        }, (round: HistoryCalendarRound) => this.calendarYear + ':' + round.number)
      }
    }
  }

  build() {
    Column({ space: 10 }) {
      if (this.loading) {
        Text('正在读取赛历…').fontSize(14).fontColor(palette(this.dark).secondary)
      } else if (this.archive) {
        if (this.standingsTab !== 0) {
          if (this.lastStandingRound()) { this.seasonStandings(this.lastStandingRound()!) }
          else { Text('该赛季没有这项积分记录。').fontColor(palette(this.dark).secondary).fontSize(13) }
        } else {
        GridRow({ columns: this.wide ? 2 : 1, gutter: 16 }) {
          ForEach(this.archive.rounds, (round: HistoryRound, index: number) => {
            GridCol() {
            CalendarRoundCard({ eventKey: 'F1:' + this.calendarYear + ':' + round.number, number: round.number, title: round.name, sprint: round.sessions.some((s: HistorySession): boolean => s.id === 'sprint'), circuit: this.details(round)?.circuit || '',
              date: round.date.slice(5).replace('-', '/'), startAtUtc: this.details(round)?.sessions.find((s: CalendarSessionDate): boolean => s.title === '正赛')?.start || '',
              timeZone: this.timeZone, winner: f1RoundWinner(round, this.nameStyle),
              dark: this.dark,
              description: `第 ${round.number} 站，${round.name}，${round.date}，查看分站`,
              onOpen: () => {
                this.scheduleRound = 0;
                this.roundIndex = index;
                this.weekendOpen = true;
                this.tableIndex = 0;
                this.standings = false;
              } })
            }
          }, (round: HistoryRound) => `${this.calendarYear}:${round.number}:${this.archiveRevision}`)
          ForEach(this.unclassifiedRounds(), (round: HistoryCalendarRound) => {
            GridCol() {
            CalendarRoundCard({ eventKey: 'F1:' + this.calendarYear + ':' + round.number, number: round.number, title: round.name, sprint: round.sessions.some((s: CalendarSessionDate): boolean => s.title.includes('冲刺')), circuit: round.circuit,
              date: round.date.slice(5).replace('-', '/'), startAtUtc: round.sessions.find((s: CalendarSessionDate): boolean => s.title === '正赛')?.start || '',
              timeZone: this.timeZone, status: calendarRoundStatus('', false, round.date, '', this.now),
              dark: this.dark,
              description: `第 ${round.number} 站，${round.name}，${round.date}，查看赛程`,
              onOpen: () => {
                this.roundIndex = -1;
                this.scheduleRound = round.number;
                this.weekendOpen = true;
              } })
            }
          }, (round: HistoryCalendarRound) => `${this.calendarYear}:schedule:${round.number}:${this.archiveRevision}`)
        }.width('100%')
        }
      } else if (this.errorText) {
        Text(this.errorText).fontSize(14).fontColor(palette(this.dark).secondary)
        Button('重新加载').height(44).onClick(() => this.loadSeason())
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
      .bindSheet($$this.weekendOpen, this.weekendSheet, detailSheet(this.dark, 'F1 · 比赛周末'))
  }
}
