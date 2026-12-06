import { detailSheet } from '../common/DetailSheet';
import { teamArtwork } from '../data/TeamArtwork';
import { PracticeClassification } from './PracticeClassification';
import { RaceSession } from '../domain/F1Models';
import { recentResultStart } from '../domain/SessionTime';
import { Typography } from '../common/Typography';
import { ClassificationEntry, ClassificationRow } from './ClassificationRow';
import { startingGridBulletin } from '../data/OfficialStartingGrid';
import { SeasonWindow } from '../domain/SeasonWindow';
import { common } from '@kit.AbilityKit';
import { F1ResultKind, F1ResultRow, F1ResultSnapshot, F1Results } from '../domain/F1Results';
import { F1ResultsRepository } from '../data/F1ResultsRepository';
import { DataRateLimitError } from '../data/JolpicaDataSource';
import { PrivacyAccess } from '../common/PrivacyAccess';
import { f1DriverArtwork } from '../data/RosterArtwork';
import { F1Names } from '../common/F1Names';
import { NameStyle } from '../domain/DisplayPreferences';
import { palette } from '../common/Theme';
import { SnapshotStatus } from './SnapshotStatus';
import { SheetEntrance } from './SheetEntrance';
import { F1ResultComparison } from './F1ResultComparison';
import { classificationTiming, TimingInput, TimingDisplay } from '../domain/ClassificationTiming';
import { F1ResultInsights } from '../domain/F1ResultInsights';
import { F1ResultShare } from '../domain/F1ResultShare';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { SharePanelSession } from '../common/SharePanelSession';

interface ResultRowsProps {
  rows: F1ResultRow[];
  clocks: Map<string, TimingDisplay>;
}

/** Loads and displays a single session classification without changing standings. */
@Component
export struct F1ResultsView {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('reload') season: number = 2026;
  @Prop @Watch('reload') round: number = 1;
  @Prop @Watch('reload') circuitId: string = '';
  @Prop @Watch('reload') realData: boolean = false;
  @Prop @Watch('onSprintChanged') hasSprint: boolean = false;
  @Prop sessions: RaceSession[] = [];
  @Prop @Watch('resetPractice') raceDate: string = '';
  @State practiceId: string = '';
  private resetPractice(): void { this.practiceId = ''; }

  @Prop dark: boolean = true;
  @Prop fontScale: number = 1;
  @Prop nameStyle: NameStyle = 'zh';
  @Prop favoriteId: string = '';
  @Prop @Watch('checkWaiting') offline: boolean = false;
  @StorageProp('appForeground') @Watch('checkWaiting') appForeground: boolean = true;
  @Prop autoLoad: boolean = false;
  @Prop timeZone: string = '';
  @Prop @Watch('checkWaiting') now: number = Date.now();
  @State @Watch('reload') kind: F1ResultKind = 'race';
  @State snapshot: F1ResultSnapshot | undefined = undefined;
  @State loading: boolean = true;
  @State syncing: boolean = false;
  @State message: string = '';
  @State query: string = '';
  @State comparing: boolean = false;
  @State sharing: boolean = false;
  private sharePanel: SharePanelSession = new SharePanelSession();
  private shareRevision: number = 0;
  private repository: F1ResultsRepository = new F1ResultsRepository();
  private initializing: Promise<void> | undefined = undefined;
  private revision: number = 0;
  private alive: boolean = false;

  aboutToAppear(): void {
    this.alive = true;
    this.sharing = false; this.shareRevision++;
    this.initializing = this.repository.initialize(this.getUIContext().getHostContext() as common.UIAbilityContext);
    this.reload();
  }
  aboutToDisappear(): void {
    this.alive = false; this.comparing = false; this.shareRevision++; this.revision++;
    this.sharePanel.dispose();
  }
  private current(revision: number): boolean { return this.alive && this.revision === revision; }
  private checkWaiting(): void {
    if (!this.alive || !this.autoLoad || !this.realData || !this.appForeground || this.offline ||
      this.practiceId || this.snapshot || this.loading || this.syncing || !PrivacyAccess.networkAllowed()) { return; }
    if (this.sessions.some(s => s.type === this.kind && !s.cancelled && recentResultStart(s.startAtUtc, this.now))) { this.refresh(); }
  }
  private onSprintChanged(): void { if (!this.hasSprint && this.kind === 'sprint') { this.kind = 'race'; } }
  private reload(): void {
    if (!this.alive) { return; }
    this.comparing = false;
    const revision = ++this.revision; const season = this.season; const round = this.round; const kind = this.kind; const circuit = this.circuitId;
    this.snapshot = undefined; this.message = ''; this.loading = true; this.syncing = false; this.query = '';
    if (!this.realData) { this.message = '演示赛历不提供真实赛果'; this.loading = false; return; }
    this.loadCache(season, round, kind, circuit).then((cached: F1ResultSnapshot | undefined): void => {
      if (!this.current(revision)) { return; }
      this.snapshot = cached;
    }).catch((): void => { if (this.current(revision)) { this.message = '本地赛果暂不可用，可获取重试'; } })
      .finally((): void => {
        if (!this.current(revision)) { return; }
        this.loading = false;
        if (this.autoLoad && (!this.snapshot || (this.season === new Date(this.now).getFullYear() && !(Date.now() - Date.parse(this.snapshot.fetchedAt) < 60000))) && !this.offline && PrivacyAccess.networkAllowed()) { this.refresh(); }
      });
  }
  private async loadCache(season: number, round: number, kind: F1ResultKind, circuit: string): Promise<F1ResultSnapshot | undefined> {
    try { await this.initializing; } catch (error) { /* Repository retries opening on manual refresh. */ }
    return this.repository.read(season, round, kind, circuit);
  }
  private async refresh(): Promise<void> {
    if (!this.alive || !this.realData || this.loading || this.syncing) { return; }
    const revision = this.revision; const season = this.season; const round = this.round; const kind = this.kind; const circuit = this.circuitId;
    if (!PrivacyAccess.networkAllowed()) {
      this.message = this.snapshot ? '未同意隐私声明，已保留缓存赛果' : '未同意隐私声明，暂不联网获取赛果';
      return;
    }
    this.syncing = true; this.message = '';
    try {
      const next = await this.repository.refresh(season, round, kind, circuit);
      if (!this.current(revision)) { return; }
      this.snapshot = next; this.message = next ? '赛果已更新' : '该场次暂无已发布成绩，或该周末不适用';
    } catch (error) {
      if (this.current(revision)) { this.message = error instanceof DataRateLimitError ? error.publicMessage() :
        this.snapshot ? '获取未完成，已保留缓存赛果，可稍后重试' : '暂未获取到赛果，可稍后重试'; }
    } finally { if (this.current(revision)) { this.syncing = false; } }
  }
  private practiceArchiveId(): string {
    const suffix = this.practiceId.match(/(?:fp|practice-?)([1-4])$/i);
    const index = this.sessions.filter((s: RaceSession): boolean => s.type === 'practice').findIndex((s: RaceSession): boolean => s.id === this.practiceId);
    return 'free-practice-' + (suffix ? suffix[1] : String(index + 1));
  }

  private kinds(): F1ResultKind[] { return this.hasSprint ? ['race', 'qualifying', 'sprint'] : ['race', 'qualifying']; }
  private async share(): Promise<void> {
    if (!this.alive || !this.realData || !this.snapshot || this.sharing || this.loading || this.syncing) { return; }
    const revision = this.revision;
    const shareRevision = ++this.shareRevision;
    const snapshot = JSON.parse(JSON.stringify(this.snapshot)) as F1ResultSnapshot;
    const nameStyle = this.nameStyle;
    this.sharing = true;
    try {
      const text = F1ResultShare.text(snapshot, nameStyle);
      const data = new systemShare.SharedData({ utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT, content: text,
        title: `${F1Names.race(snapshot.circuitId, snapshot.raceName, nameStyle)} · ${F1Results.label(snapshot.kind)}` });
      await this.sharePanel.show(data, this.getUIContext().getHostContext() as common.UIAbilityContext,
        (): void => { if (this.alive && this.shareRevision === shareRevision) { this.sharing = false; } });
      // show() acknowledges showing the panel; only dismiss releases its UI lock.
    } catch (error) {
      if (this.alive && this.shareRevision === shareRevision) { this.sharing = false; }
      if (this.current(revision) && this.shareRevision === shareRevision) { this.message = '分享面板暂不可用，请稍后重试'; }
    }
  }
  private name(row: F1ResultRow): string { return F1Names.driver(row.driverId, row.name, this.nameStyle); }
  private team(row: F1ResultRow): string { return row.teamName ? F1Names.team(row.teamId, row.teamName, this.nameStyle) : ''; }
  private rows(): F1ResultRow[] {
    const query = this.query.trim().toLowerCase();
    const rows = this.snapshot?.rows || [];
    if (!query) { return rows; }
    return rows.filter((row: F1ResultRow): boolean =>
      `${row.name} ${row.code} ${row.teamName} ${this.name(row)} ${this.team(row)}`.toLowerCase().includes(query));
  }
  private classificationLabel(row: F1ResultRow): string {
    return F1ResultInsights.classification(row);
  }

  private gridLabel(row: F1ResultRow): string {
    const places = startingGridBulletin(this.season, this.circuitId)?.penalties?.[row.code];
    return places ? `罚退 ${places} 位` : '';
  }

  @Builder
  private comparisonSheet() {
    SheetEntrance() {
      F1ResultComparison({ snapshot: this.snapshot, favoriteId: this.favoriteId, dark: this.dark,
        fontScale: this.fontScale, nameStyle: this.nameStyle, timeZone: this.timeZone })
    }
  }

  private clocks(): Map<string, TimingDisplay> {
    const rows = this.snapshot?.rows || [];
    const inputs = rows.map((r: F1ResultRow): TimingInput => ({
      position: r.positionText || r.position, time: r.time, status: r.status, laps: r.laps,
      stages: this.kind === 'qualifying' ? [r.q1, r.q2, r.q3] : undefined, stageLabels: ['Q1', 'Q2', 'Q3'] }));
    const times = classificationTiming(inputs, this.kind === 'qualifying' ? 'lap' : this.kind === 'sprint' ? 'sprint' : 'race');
    const result = new Map<string, TimingDisplay>();
    rows.forEach((r: F1ResultRow, i: number): void => { result.set(r.driverId, times[i]); });
    return result;
  }

  private entry(row: F1ResultRow, clock: TimingDisplay): ClassificationEntry {
    const qualifying = this.kind === 'qualifying';
    const current = this.season === SeasonWindow.currentSeason(this.now);
    const details = qualifying ? [this.gridLabel(row)] : [
      row.status && !/^(finished|classified)$/i.test(row.status) ? F1Results.status(row.status) : '',
      row.points !== undefined ? row.points + ' 分' : ''];
    return { position: this.classificationLabel(row), competitors: [{ name: this.name(row),
      artwork: f1DriverArtwork(this.season, row.driverId, row.name, row.teamName),
      fallback: current ? row.code || row.name : '', portrait: true }], subtitle: this.team(row),
      teamMark: teamArtwork('F1', this.season, row.teamId) || teamArtwork('F1', this.season, row.teamName),
      timing: qualifying ? '' : clock.clock, gaps: clock.gaps, stageGaps: clock.stages, details: details.filter((text: string): boolean => !!text),
      qualifying: qualifying ? [row.q1, row.q2, row.q3] : [] };
  }

  @Builder
  private resultList($$: ResultRowsProps) {
    ForEach($$.rows, (row: F1ResultRow) => { ClassificationRow({ entry: this.entry(row, $$.clocks.get(row.driverId)!), dark: this.dark }) },
      (row: F1ResultRow) => `${this.season}:${this.round}:${this.kind}:${row.driverId}:${JSON.stringify(row)}:${JSON.stringify($$.clocks.get(row.driverId))}`)
    if ($$.rows.length === 0) { Text('没有匹配的车手').fontSize(14).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary) }
  }

  build() {
    Column({ space: 12 }) {
      if (this.offline) { Text('网络未连接；已保存成绩仍可查看与对比，获取失败会保留原记录。')
        .fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%') }
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.sessions.filter((session: RaceSession): boolean => session.type === 'practice'), (session: RaceSession) => {
          Button(session.label).height(44).fontSize(13).margin({ right: 8, bottom: 8 })
            .accessibilitySelected(this.practiceId === session.id)
            .backgroundColor(this.practiceId === session.id ? palette(this.dark).elevated : palette(this.dark).surface)
            .fontColor(this.practiceId === session.id ? palette(this.dark).text : palette(this.dark).secondary)
            .enabled(this.realData).onClick(() => { this.practiceId = session.id; })
        }, (session: RaceSession) => session.id)
        ForEach(this.kinds(), (kind: F1ResultKind) => {
          Button(F1Results.label(kind)).height(44).fontSize(13).fontFamily(Typography.regular).margin({ right: 8, bottom: 8 })
            .accessibilitySelected(!this.practiceId && this.kind === kind)
            .backgroundColor(!this.practiceId && this.kind === kind ? palette(this.dark).elevated : palette(this.dark).surface)
            .fontColor(!this.practiceId && this.kind === kind ? palette(this.dark).text : palette(this.dark).secondary)
            .enabled(!this.syncing && !this.loading && !this.sharing && this.realData).onClick(() => { this.practiceId = ''; this.kind = kind; })
        })
      }.width('100%')
      if (this.practiceId) {
        PracticeClassification({ season: this.season, round: this.round, raceDate: this.raceDate,
          sessionId: this.practiceArchiveId(), startAtUtc: this.sessions.find(s => !s.cancelled && s.id === this.practiceId)?.startAtUtc || '', now: this.now,
          offline: this.offline, dark: this.dark })
      } else {
        if (this.snapshot) {
          SnapshotStatus({ caption: `F1 · ${this.season} · R${this.round} · ${F1Results.label(this.kind)}`,
            syncing: this.syncing, dark: this.dark })
        } else if (!this.loading) {
          Text('比赛成绩公布后即可获取。').fontSize(13).fontFamily(Typography.regular).lineHeight('20fp').fontColor(palette(this.dark).secondary).width('100%')
          Button(this.syncing ? '正在获取…' : '获取赛果').height(48).width('100%').fontSize(14).fontFamily(Typography.regular)
            .backgroundColor(palette(this.dark).elevated).fontColor(palette(this.dark, this.accentChoice).accent)
            .enabled(this.realData && !this.syncing).onClick(() => { this.refresh(); })
        }
        if (this.loading) { LoadingProgress().width(24).height(24).color(palette(this.dark).secondary) }
        if (this.message) { Text(this.message).fontSize(13).fontFamily(Typography.regular).lineHeight('20fp').fontColor(palette(this.dark).secondary).width('100%') }
        if (this.snapshot) {
          Button('对比本场车手').height(48).width('100%').fontSize(14).fontFamily(Typography.regular)
            .fontColor(palette(this.dark).text).backgroundColor(palette(this.dark).elevated)
              .enabled(this.snapshot.rows.length >= 2 && !this.syncing && !this.sharing).onClick(() => this.comparing = true)
            .bindSheet($$this.comparing, this.comparisonSheet, detailSheet(this.dark, '本场车手对比'))
          Button(this.sharing ? '正在打开分享…' : '分享本场成绩').height(48).width('100%').fontSize(14).fontFamily(Typography.regular)
            .fontColor(palette(this.dark, this.accentChoice).accent).backgroundColor(palette(this.dark).elevated)
            .enabled(!this.sharing && !this.syncing).onClick(() => { this.share(); })
          TextInput({ placeholder: '搜索车手或车队', text: this.query }).fontSize(15).fontFamily(Typography.regular).constraintSize({ minHeight: 44 }).width('100%')
            .backgroundColor(palette(this.dark).elevated).fontColor(palette(this.dark).text).onChange((query: string) => this.query = query)
          this.resultList({ rows: this.rows(), clocks: this.clocks() })
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
