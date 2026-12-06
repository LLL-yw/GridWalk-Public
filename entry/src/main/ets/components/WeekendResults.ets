import { glassAction } from '../common/GlassAction';
import { detailSheet } from '../common/DetailSheet';
import { contentReveal } from '../common/InterfaceStyle';
import { WeekendSlot, weekendSlots, sessionTitle } from '../domain/WeekendSessions';
import { classificationKind } from '../domain/ClassificationTiming';
import { juniorSessionId } from '../domain/ProvisionalPoints';
import { juniorRaceTiming } from '../domain/JuniorRaceTiming';
import { SheetEntrance } from './SheetEntrance';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { palette } from '../common/Theme';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { loadF1SeasonResults } from '../data/F1SeasonResults';
import { ResultUpdates } from '../data/ResultUpdates';
import { SeriesClassificationRow } from '../domain/SeriesMeeting';
import { SeriesResultRows } from './SeriesResultRows';
import { ChampionshipHistory, HistorySeason, HistorySession, HistoryRound, HistoryResult } from '../domain/ChampionshipHistory';
import { NameStyle } from '../domain/DisplayPreferences';
import { RaceSession } from '../domain/F1Models';
import { recentResultStart } from '../domain/SessionTime';
import { FiaSheetStamp, JuniorFiaRevision, juniorFiaRevision, newerJuniorFia } from '../domain/JuniorFiaRevision';
import { F1ResultsView } from './F1ResultsView';

export interface WeekendTable {
  fiaRevision?: JuniorFiaRevision;
  reviewed?: boolean;
  key: string;
  label: string;
  calendarDate?: string;
  startAtUtc?: string;
  rows: SeriesClassificationRow[];
  qualifying?: boolean;
  officialTiming?: boolean;
  provisional?: boolean;
}
interface ResultMenu {
  tables: WeekendTable[];
  options: SelectOption[];
  index: number;
  waiting?: WeekendSlot;
}
export interface WeekendRows {
  slots: WeekendSlot[];
  select: (slot: WeekendSlot) => void;
  remind: (key: string) => void;
}

interface ResultSheetProps { menu: ResultMenu; }

interface PracticeRow {
  position: string;
  number: string;
  drivers: string;
  team: string;
  group: string;
  laps: string;
  time: string;
  gap: string;
  racePoints?: number;
  polePoints?: number;
  speedMph?: string;
  status?: string;
}
interface PracticeSession extends FiaSheetStamp {
  label: string;
  date: string;
  startAtUtc?: string;
  timeSource?: string;
  scope?: string;
  classificationStatus?: string;
  sessionKey?: string;
  source: string;
  rows: PracticeRow[];
}


@Component
export struct WeekendResults {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop series: string = '';
  @Prop season: string = '';
  @Prop @Watch('reset') eventKey: string = '';
  @BuilderParam itinerary?: (rows: WeekendRows) => void;
  @Prop schedule: WeekendSlot[] = [];
  @Prop reminderBusy: boolean = false;
  @Prop readArchive: boolean = true;
  onRefreshSeason: () => void = () => {};
  onReminder: (key: string) => void = () => {};
  @Prop tables: WeekendTable[] = [];
  @Prop roundNumber: number = 0;
  @Prop raceDate: string = '';
  @Prop raceSessions: RaceSession[] = [];
  @Prop circuitId: string = '';
  @Prop timeZone: string = '';
  @Prop dark: boolean = true;
  @Prop inline: boolean = false;
  @Prop live: boolean = false;
  @Prop @Watch('onClock') offline: boolean = false;
  @StorageProp('appForeground') @Watch('onClock') appForeground: boolean = true;
  @Prop favoriteId: string = '';
  @Prop nameStyle: NameStyle = 'zh';
  @Prop @Watch('onClock') now: number = Date.now();
  @StorageLink('appFontScale') fontScale: number = 1;
  @State private opened: boolean = false;
  @State private loading: boolean = false;
  @State private selection: string = '';
  @State private requestedSlot?: WeekendSlot = undefined;
  @State private archived: WeekendTable[] = [];
  @State private f1: WeekendTable[] = [];
  private revision: number = 0;
  aboutToAppear(): void { this.open(); }
  aboutToDisappear(): void { this.revision++; }
  private reset(): void {
    this.revision++;
    this.opened = false;
    this.loading = false;
    this.selection = '';
    this.requestedSlot = undefined;
    this.f1 = [];
    this.archived = [];
    this.open();
  }
  private async readF1(): Promise<void> {
    const revision = this.revision;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const present = (season: HistorySeason): void => {
      if (revision !== this.revision) { return; }
      const race = season.rounds.find((r: HistoryRound): boolean => r.number === this.roundNumber && (r.reviewed || !this.raceDate || r.date === this.raceDate.slice(0, 10)));
      if (!race) { this.f1 = []; return; }
      this.f1 = race.sessions.map((s: HistorySession): WeekendTable => ({
        key: s.id, label: s.title, qualifying: s.id.includes('qualifying') || s.id.includes('shootout'), reviewed: race.reviewed,
        rows: s.rows.map((r: HistoryResult): SeriesClassificationRow => ({position: Number(r.position) || 0,
          positionText: r.position, driverId: r.id, drivers: [r.name], team: r.team, className: '', number: r.number || '',
          time: r.time, gap: r.gap || '', laps: r.laps === undefined ? null : r.laps, points: r.points || 0, pointsPublished: r.points !== undefined,
          result: [r.status || '', r.sharedCar ? '共享赛车' : ''].filter((v: string): boolean => !!v).join(' · '),
          grid: r.grid || '', q1: r.q1, q2: r.q2, q3: r.q3 }))
      }));
    };
    try {
      await loadF1SeasonResults(context, this.season, !this.offline, present, !this.opened && !this.inline);
    } catch { /* Keep the last presented classification. */ }
  }
  private async load(): Promise<void> {
    const revision = this.revision;

    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      let body = '{}';
      try {
        const bytes = await context.resourceManager.getRawFileContent('practice-archive/' + (this.series.toLowerCase() + '-' + this.season) + '.json');
        body = new util.TextDecoder().decodeToString(bytes);
      } catch (error) { /* The first results for a new season arrive through the update feed. */ }
      const key = this.eventKey;
      let shared = '';
      if (key.startsWith('indycar:')) {
        const aliases = await context.resourceManager.getRawFileContent('practice-weekend-aliases.json');
        shared = (JSON.parse(new util.TextDecoder().decodeToString(aliases)) as Record<string,string>)[key] || '';
      }
      if (this.revision !== revision) { return; }
      const show = (value: string, reviewed: string[] = []): void => {
        if (this.revision !== revision) { return; }
        const events = JSON.parse(value) as Record<string,PracticeSession[]>;

        const actual = (events[key] || reviewed.includes(key)) ? key : shared;
        const tables = this.practiceTables(events[actual] || []);
        if (reviewed.includes(actual)) { tables.forEach((table: WeekendTable): void => { table.reviewed = true; }); }
        this.archived = tables;
      };
      if (!this.archived.length) { show(body); }
      const valid = (value: string): boolean => {
        const events = JSON.parse(value) as Record<string,PracticeSession[]>;
        return Object.keys(events).every((id: string): boolean => Array.isArray(events[id]) &&
          events[id].every((s: PracticeSession): boolean => !!s.label && s.source.startsWith('https://') && s.rows.length > 0));
      };
      await ResultUpdates.load(context,'practice/' + (this.series.toLowerCase() + '-' + this.season).replace('-','/'),body,!this.offline,show,valid,!this.opened && !this.inline);
    } catch (_) { /* Current weekends and seasons without an archive use the regular schedule. */ }
  }

  private label(session: PracticeSession): string {
    if (this.series === 'WEC' && session.sessionKey === 'qualifying' &&
      /\/90_[^/]*Classification[^/]*\.(csv|pdf)$/i.test(session.source)) { return '排位总成绩'; }
    if (session.scope === 'daily-leaders') { return '练习日速度榜 · 前 ' + session.rows.length + ' 名'; }
    if (session.scope === 'daily') { return '练习日成绩'; }
    const name = sessionTitle(session.label);
    if (session.scope === 'partial') { return name + ' · 已收录前 ' + session.rows.length + ' 条'; }
    return name.replace(/^排位赛 ([AB])$/, '排位赛 $1 组');
  }


  @State private poles: PracticeSession[] = [];

  private practiceTables(sessions: PracticeSession[]): WeekendTable[] {
    this.poles = sessions.filter((s: PracticeSession): boolean => (this.series === 'F2' || this.series === 'F3') &&
      /^feature-race(?:-[12])?(?:-provisional)?-pole$/.test(s.sessionKey || '') && s.rows.length === 1 &&
      s.rows[0].polePoints === 2 && s.source.startsWith('https://www.fia.com/system/files/decision-document/'))
      .sort((a: PracticeSession, b: PracticeSession): number => Number(a.sessionKey!.endsWith('-provisional-pole')) - Number(b.sessionKey!.endsWith('-provisional-pole')));
    const visible = sessions.filter((s: PracticeSession): boolean => {
      if (s.sessionKey === 'entries' || ((this.series === 'F2' || this.series === 'F3') &&
        /^feature-race(?:-[12])?(?:-provisional)?-pole$/.test(s.sessionKey || ''))) { return false; }
      if ((this.series === 'F2' || this.series === 'F3') && !s.sessionKey && s.date &&
        s.label === 'Practice' && s.source.startsWith('https://f1pedia.com/')) {
        const complete = sessions.find((other: PracticeSession): boolean => other.sessionKey === 'practice' &&
          other.date === s.date && other.scope !== 'partial' && other.classificationStatus !== 'provisional' &&
          (other.source === s.source || other.source.startsWith('https://api.fia.com/') ||
            other.source.startsWith('https://www.fiaformula' + this.series.slice(1) + '.com/en/racing/')));
        if (complete && s.rows.length > 0 && complete.rows.length >= s.rows.length &&
          s.rows.every((r: PracticeRow): boolean => !!r.number && complete.rows.some((row: PracticeRow): boolean =>
            row.number === r.number && row.time === r.time))) { return false; }
      }
      // Al Kamel sometimes republishes the same classification under a second timetable timestamp.
      const repeated = this.series === 'WEC' ? s.sessionKey?.match(/^(.+)-\d{12}$/) : undefined;
      if (!repeated || !s.date || !s.source.startsWith('https://files.alkamelcloud.com/')) { return true; }
      return !sessions.some(other => other.sessionKey === repeated[1] && other.label === s.label && other.date === s.date &&
        other.classificationStatus === s.classificationStatus && other.source.startsWith('https://files.alkamelcloud.com/') &&
        other.rows.length === s.rows.length && JSON.stringify(other.rows) === JSON.stringify(s.rows));
    });
    return visible.map((s: PracticeSession): WeekendTable => {
      const label = this.label(s);
      return {
        key: 'archive-' + (s.sessionKey && (this.series === 'F2' || this.series === 'F3') ? juniorSessionId(s.sessionKey) :
          s.sessionKey || s.source + s.label), label: label, qualifying: /排位|超级杆位/.test(label),
        calendarDate: s.date, startAtUtc: s.timeSource?.startsWith('https://') ? s.startAtUtc : undefined,
        provisional: s.classificationStatus === 'provisional',
        fiaRevision: s.fiaDocument ? juniorFiaRevision('practice/' + this.series.toLowerCase() + '/' + this.season, this.eventKey, s) : undefined,
        officialTiming: (this.series === 'F2' || this.series === 'F3') && !!s.sessionKey && s.scope !== 'partial' &&
          s.source.startsWith('https://www.fiaformula' + this.series.slice(1) + '.com/en/racing/'),
        rows: s.rows.map((r: PracticeRow): SeriesClassificationRow => ({position: Number(r.position) || 0,
          positionText: r.position, number: r.number, drivers: r.drivers.split(/\s*\/\s*/).filter((name: string): boolean => !!name),
          team: r.team, className: r.group || '',
          laps: r.laps ? Number(r.laps) : null, gap: Number(r.position) === 1 && Number(r.gap) === 0 ? '' : r.gap,
          time: r.time || (r.speedMph ? r.speedMph + ' mph' : ''),
          points: r.racePoints || 0, pointsPublished: r.racePoints !== undefined, grid: '', result: r.status === 'OK' ? '' : r.status || '' }))
      };
    });
  }

  private poleFor(key: string): PracticeSession | undefined {
    const slot = key.match(/(?:qualifying|qual)-([12])$/);
    const race = slot ? 'feature-race-' + slot[1] : 'feature-race';
    return this.poles.find((s: PracticeSession): boolean => s.sessionKey!.replace(/(?:-provisional)?-pole$/, '') === race);
  }

  private menu(): ResultMenu {
    const published = this.tables.concat(this.f1).filter((t: WeekendTable): boolean => t.rows.length > 0);
    const tables = published.slice();
    for (const sheet of this.archived) {
      if (!sheet.rows.length) { continue; }
      const key = sheet.key.replace(/^archive-/, '');
      if (this.tables.some((table: WeekendTable): boolean => table.reviewed === true && table.key === key)) { continue; }
      const index = published.findIndex((t: WeekendTable): boolean => t.key === key);
      if (index >= 0) {
        const prior = published[index];
        if (prior.reviewed) { continue; }
        if (sheet.reviewed) {
          tables[index] = { key: prior.key, label: sheet.label, rows: sheet.rows, qualifying: sheet.qualifying, reviewed: true,
            provisional: sheet.provisional, officialTiming: sheet.officialTiming, calendarDate: sheet.calendarDate, startAtUtc: sheet.startAtUtc };
          continue;
        }
        if (prior.fiaRevision || sheet.fiaRevision) {
          if (sheet.fiaRevision && (!prior.fiaRevision || newerJuniorFia(sheet.fiaRevision, prior.fiaRevision))) {
            tables[index] = { key: prior.key, label: sheet.label, rows: sheet.rows, qualifying: sheet.qualifying,
              fiaRevision: sheet.fiaRevision, calendarDate: sheet.calendarDate, startAtUtc: sheet.startAtUtc };
          }
          continue;
        }
        const sameRace = /^(?:(?:feature|sprint)-)?race(?:-[123])?$/.test(key);
        if (sameRace && (sheet.officialTiming || sheet.provisional) &&
          (prior.provisional || prior.rows.some((r: SeriesClassificationRow): boolean => !!r.result && r.result.includes('暂定成绩')) ||
            (sheet.rows.length >= prior.rows.length && prior.rows.every((r: SeriesClassificationRow): boolean => !r.time && !r.gap && !r.pointsPublished)))) {
          tables[index] = { key: prior.key, label: sheet.label, rows: sheet.rows, calendarDate: sheet.calendarDate || prior.calendarDate,
            officialTiming: sheet.officialTiming, provisional: sheet.provisional };
        } else if (sameRace && !sheet.provisional && sheet.officialTiming && (this.series === 'F2' || this.series === 'F3')) {
          tables[index] = { key: prior.key, label: prior.label, rows: juniorRaceTiming(prior.rows, sheet.rows),
            calendarDate: sheet.calendarDate || prior.calendarDate };
        } else if (!sameRace && !sheet.provisional && sheet.officialTiming && sheet.rows.length >= prior.rows.length &&
          !prior.rows.some((r: SeriesClassificationRow): boolean => !!r.time || !!r.grid || !!r.q1)) {
          tables[index] = { key: prior.key, label: prior.label, qualifying: prior.qualifying, rows: sheet.rows,
            calendarDate: sheet.calendarDate || prior.calendarDate };
        } else if (sheet.calendarDate && !prior.calendarDate) {
          tables[index] = { key: prior.key, label: prior.label, rows: prior.rows, qualifying: prior.qualifying,
            provisional: prior.provisional, officialTiming: prior.officialTiming, calendarDate: sheet.calendarDate };
        }
        if (sheet.startAtUtc && !tables[index].startAtUtc && (!prior.calendarDate || prior.calendarDate === sheet.calendarDate)) {
          tables[index] = { key: tables[index].key, label: tables[index].label, rows: tables[index].rows,
            qualifying: tables[index].qualifying, provisional: tables[index].provisional, officialTiming: tables[index].officialTiming,
            calendarDate: tables[index].calendarDate || sheet.calendarDate, startAtUtc: sheet.startAtUtc };
        }
      } else if (!published.some((t: WeekendTable): boolean => t.label === sheet.label)) {
        tables.push(sheet);
      }
    }
    const counts = new Map<string,number>();
    for (const table of tables) { counts.set(table.label, (counts.get(table.label) || 0) + 1); }
    const labels = tables.map((t: WeekendTable): string =>
      t.calendarDate && /^\d{4}-\d{2}-\d{2}$/.test(t.calendarDate) && (counts.get(t.label) || 0) > 1 ?
        t.label + ' · ' + t.calendarDate.slice(5).replace('-','/') : t.label
    );
    const seen = new Map<string,number>();
    counts.clear();
    for (const label of labels) { counts.set(label, (counts.get(label) || 0) + 1); }
    const options = labels.map((label: string): SelectOption => {
      if ((counts.get(label) || 0) < 2) { return { value: label }; }
      const index = (seen.get(label) || 0) + 1;
      seen.set(label, index);
      return { value: label + ' · 成绩表 ' + index };
    });
    if (this.live) { options.push({ value: '详细统计与对比' }); }
    const requested = this.requestedSlot;
    const matched = requested ? weekendSlots(this.schedule, tables, this.series, this.timeZone).find((r: WeekendSlot): boolean => r.key === requested.key) : undefined;
    const selected = matched?.resultKey || this.selection;
    const index = this.live && selected === 'live' ? tables.length :
      Math.max(0, tables.findIndex((t: WeekendTable): boolean => t.key === selected));
    return { tables: tables, options: options, index: index, waiting: requested && !matched?.resultKey ? requested : undefined };
  }
  private onClock(): void {
    if ((!this.opened && !this.inline) || this.loading || this.offline || this.appForeground === false ||
      !this.readArchive || !PrivacyAccess.networkAllowed()) { return; }
    const menu = this.menu();
    if (this.series === 'F1') {
      // Calendar IDs include year and round. Match the current schedule to the archive's session IDs.
      const slots = weekendSlots(this.schedule, menu.tables, this.series, this.timeZone);
      const slot = this.requestedSlot ? slots.find(s => s.key === this.requestedSlot?.key) :
        this.selection ? slots.find(s => s.resultKey === this.selection) :
          slots.filter(s => !s.cancelled && recentResultStart(s.startAtUtc, this.now)).pop();
      if (!slot || slot.cancelled || !recentResultStart(slot.startAtUtc, this.now)) { return; }
      const result = menu.tables.find(t => t.key === slot.resultKey);
      if (!result || this.awaitingTiming(result)) { this.refreshResults(); }
      return;
    }
    const table = menu.tables[menu.index];
    const key = menu.waiting?.key || (table?.key || '').replace(/^archive-/, '');
    if (!key) { return; }
    const slot = this.schedule.find((s: WeekendSlot): boolean => s.key === key);
    const age = this.now - Date.parse(slot?.startAtUtc || '');
    const recent = age >= 0 && age <= 48 * 3600000;
    const incomplete = table?.rows.every((r: SeriesClassificationRow): boolean => !r.time && !r.gap && !r.pointsPublished);
    if (table?.provisional || table?.rows.some((r: SeriesClassificationRow): boolean => !!r.result && r.result.includes('暂定成绩')) ||
      (recent && (!!menu.waiting || incomplete))) { this.refreshResults(); }
  }

  private awaitingTiming(table: WeekendTable): boolean {
    return !!table.provisional || table.rows.some(r => !!r.result && r.result.includes('暂定成绩')) ||
      table.rows.every(r => !r.time && !r.gap && !r.pointsPublished && !r.q1 && !r.q2 && !r.q3);
  }

  private refreshResults(): void {
    this.onRefreshSeason?.();
    this.open();
  }

  private async open(): Promise<void> {
    const revision = ++this.revision;
    if (this.readArchive === false) { return; }
    this.loading = true;
    try { if (this.series === 'F1') { await this.readF1(); } else { await this.load(); } }
    finally { if (revision === this.revision) { this.loading = false; } }
  }
  @Builder
  private sheet() {
    SheetEntrance() { this.sheetContent({ menu: this.menu() }) }
  }

  @Builder
  private sheetContent($$: ResultSheetProps) {
    Column({ space: 8 }) {
      if ($$.menu.waiting) {
        Text($$.menu.waiting.label).fontSize(18).fontColor(palette(this.dark).text)
        Text(this.loading ? '正在读取成绩…' : '此场暂无已同步成绩').fontSize(14).fontColor(palette(this.dark).secondary)
        if (/排位|超级杆位/.test($$.menu.waiting.label) && $$.menu.tables.some((t: WeekendTable): boolean => t.key === 'qualifying')) {
          Button('查看本站排位总成绩').attributeModifier(glassAction(this.dark)).fontColor(palette(this.dark).accent)
            .onClick(() => { this.requestedSlot = undefined; this.selection = 'qualifying'; })
        }
        if (this.readArchive) {
          Button('刷新成绩').attributeModifier(glassAction(this.dark)).fontColor(palette(this.dark, this.accentChoice).accent)
            .enabled(!this.loading).height(44).onClick(() => { this.refreshResults(); })
        }
      } else if ($$.menu.options.length) {
        Select($$.menu.options).selected($$.menu.index).value($$.menu.options[$$.menu.index].value)
          .height(44).width('100%').onSelect((i: number) => { this.requestedSlot = undefined; this.selection = $$.menu.tables[i]?.key || 'live'; })
        Column() {
          ForEach($$.menu.tables.slice($$.menu.index, $$.menu.index + 1).map((t: WeekendTable): string => t.key), (key: string) => {
            Column() {
              SeriesResultRows({ series: this.series, season: this.season, rows: $$.menu.tables[$$.menu.index]?.rows || [],
                timingKind: classificationKind(key, $$.menu.tables[$$.menu.index].label, !!$$.menu.tables[$$.menu.index].qualifying),
                juniorPole: this.poleFor(key)?.rows[0]?.number || '', provisionalGrid: !!this.poleFor(key)?.sessionKey?.endsWith('-provisional-pole'),
                showRaceLaps: this.series === 'WEC' && /^(?:archive-)?race(?:-\d+)?$/.test(key),
                qualifying: !!$$.menu.tables[$$.menu.index]?.qualifying, sprintQualifying: key === 'sprint-qualifying', dark: this.dark })
            }.width('100%').height('100%').transition(contentReveal())
          }, (key: string) => key + JSON.stringify($$.menu.tables[$$.menu.index]))
          if (this.live && $$.menu.index === $$.menu.tables.length) {
            Scroll() {
              F1ResultsView({ season: Number(this.season), round: this.roundNumber, raceDate: this.raceDate, sessions: this.raceSessions,
                circuitId: this.circuitId, timeZone: this.timeZone, hasSprint: this.raceSessions.some((s: RaceSession): boolean => s.type === 'sprint'),
                realData: true, autoLoad: true, dark: this.dark, offline: this.offline, fontScale: this.fontScale,
                favoriteId: this.favoriteId, nameStyle: this.nameStyle, now: this.now })
            }.width('100%').height('100%').align(Alignment.TopStart)
          }
        }.layoutWeight(1).width('100%')
      } else {
        Text(this.loading ? '正在读取成绩…' : '本周末尚无已收录成绩').fontSize(14).fontColor(palette(this.dark).secondary)
      }
    }.width('100%').height('100%').padding({ left: 16, right: 16, bottom: 16 })
  }
  private selectSession(slot: WeekendSlot): void {
    if (slot.cancelled) { return; }
    this.requestedSlot = slot;
    this.selection = slot.resultKey || '';
    this.opened = true;
  }

  @Builder
  private sessionList() {
    Column() {
      ForEach([weekendSlots(this.schedule, this.menu().tables, this.series, this.timeZone)], (slots: WeekendSlot[]) => {
        if (this.itinerary) {
          this.itinerary({ slots: slots, select: (slot: WeekendSlot): void => this.selectSession(slot),
            remind: this.onReminder })
        }
      }, (slots: WeekendSlot[]) => JSON.stringify(slots))
      if (this.live && !this.menu().tables.length && !this.loading) {
        Button('详细统计与对比').attributeModifier(glassAction(this.dark))
          .onClick(() => { this.requestedSlot = undefined; this.selection = 'live'; this.opened = true; })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
      .bindSheet($$this.opened, this.sheet, detailSheet(this.dark, this.series + ' · 场次成绩'))
  }

  build() {
    if (this.inline) { this.sheet() }
    else if (this.itinerary) { this.sessionList() }
    else {
      Button('查看赛果').height(44).width('100%').fontColor(palette(this.dark, this.accentChoice).accent)
        .attributeModifier(glassAction(this.dark)).onClick(() => { this.opened = true; })
        .bindSheet($$this.opened, this.sheet, detailSheet(this.dark, this.series + ' · 周末赛果'))
    }
  }
}
