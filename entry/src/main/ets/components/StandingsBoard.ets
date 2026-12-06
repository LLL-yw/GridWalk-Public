import { teamArtwork } from '../data/TeamArtwork';
import { WidgetCompetitor } from '../forms/RegionalWidget';
import { TrendEntry } from './TrendEntry';
import { cardMaterial } from '../common/GlassAction';
import { common } from '@kit.AbilityKit';
import { SeasonDrivers, SeasonRoster } from '../data/SeasonDrivers';
import { DirectoryDriver, DriverDirectory } from '../domain/DriverDirectory';
import { SeasonWindow } from '../domain/SeasonWindow';
import { rosterArtwork } from '../data/RosterArtwork';
import { detailSheet } from '../common/DetailSheet';
import { SeasonProfile, seasonProfileRow } from './SeasonProfile';
import { championTitle, sharedTitleCrew, titleCrewLabel } from '../domain/ChampionTitle';
import { Corners, listPressEffect } from '../common/InterfaceStyle';
import { Typography } from '../common/Typography';
import { palette, alpha, podiumColor } from '../common/Theme';
import { StandingRowView } from '../domain/StandingRowView';
import { EntityArtwork } from './EntityArtwork';

interface StandingsTableProps { visible: StandingRowView[]; }

/** Shared season standings. Official positions and ties stay intact. */
@Component
export struct StandingsBoard {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @StorageLink('appFontScale') fontScale: number = 1;
  @StorageProp('seasonDirectoryChange') @Watch('directoryChanged') directoryChange: string = '';
  @Prop @Watch('resetSearch') identity: string = '';
  @Prop titleKey: string = '';
  @Prop titleRound: number = 0;
  @Prop @Watch('matchDirectory') rows: StandingRowView[] = [];
  @Prop dark: boolean = true;
  @Prop noun: string = '车手';
  @State query: string = '';
  @State private profileOpen: boolean = false;
  @State private selectedRow: StandingRowView | undefined = undefined;
  @State private widthVp: number = 0;
  onOpen?: (id: string) => void;

  @State private pendingEntries: StandingRowView[] = [];
  @State private projected: StandingRowView[] = [];
  @State private projectionLabel: string = '';
  private revision: number = 0;
  private active: boolean = false;
  private projectionScope: string = '';
  private roster: DirectoryDriver[] = [];
  @State private entrants: Record<string, DirectoryDriver> = {};
  private matchDirectory(): void {
    const group = this.titleKey.split('|')[3] || '';
    const entries: Record<string, DirectoryDriver> = {};
    for (const row of this.rows) {
      if (!row.portrait) { continue; }
      const entrant = DriverDirectory.resolve(this.roster, row.id) ||
        DriverDirectory.match(this.roster, group, row.originalName || row.name);
      if (entrant && entrant.group.toLowerCase() === group.toLowerCase()) { entries[row.id] = entrant; }
    }
    this.entrants = entries;
  }
  aboutToAppear(): void { this.active = true; this.loadProjection(); }
  aboutToDisappear(): void { this.active = false; this.revision++; }
  private displayRows(): StandingRowView[] {
    return this.projected.length ? this.projected : this.rows;
  }

  private directoryChanged(): void {
    const scope = this.titleKey.toLowerCase().split('|');
    const change = this.directoryChange.toLowerCase().split('/');
    if (scope[0] === change[0] && scope[1]?.slice(-4) === change[1]) { this.loadProjection(false); }
  }

  private async loadProjection(network: boolean = true): Promise<void> {
    const revision = ++this.revision;
    if (this.titleKey !== this.projectionScope) {
      this.projectionScope = this.titleKey;
      this.roster = []; this.entrants = {};
      this.projected = []; this.pendingEntries = []; this.projectionLabel = '';
    }
    const parts = this.titleKey.split('|');
    const endYear = Number(parts[1]?.slice(-4));
    const current = SeasonWindow.currentSeason(Date.now());
    const currentSeason = endYear === current || (parts[0].toUpperCase() === 'FE' && endYear === current + 1);
    if (!this.active || !['drivers','teams','manufacturers'].includes(parts[2]) ||
      (!currentSeason && parts[2] !== 'drivers')) { return; }
    const series = parts[0].toLowerCase() === 'indycar' ? 'IndyCar' : parts[0].toUpperCase();
    try {
      await SeasonDrivers.onVisit(this.getUIContext().getHostContext() as common.UIAbilityContext, series, endYear, network && currentSeason, (data: SeasonRoster): void => {
      if (!this.active || revision !== this.revision) { return; }
      if (parts[2] === 'drivers') { this.roster = data.drivers; this.matchDirectory(); }
      if (!currentSeason) { return; }
      if ((series === 'F2' || series === 'F3') && parts[2] === 'drivers') {
        this.pendingEntries = data.drivers.filter((r): boolean => !r.score && !this.rows.some((s): boolean =>
          s.id === r.id || r.aliases.includes(s.id) || s.name === r.name)).map((r): StandingRowView => ({
          id: r.id, name: r.name, number: r.number, position: 0, pending: true, points: 0, subtitle: r.team, teamMark: teamArtwork(series, endYear, r.team), code: r.number || '',
          color: r.color || palette(this.dark).accent, artworkKey: rosterArtwork(series, parts[1], r.name), portrait: true
        }));
      }
      const label = parts[2] === 'manufacturers' ? data.manufacturers?.labels[parts[3] || ''] : data.projection;
      this.projected = []; this.projectionLabel = '';
      if (!label) { return; }
      if (parts[2] === 'teams' || parts[2] === 'manufacturers') {
        const teams = data.teams.filter((r): boolean => !!r.provisional && r.kind === parts[2] &&
          r.group.toLowerCase() === (parts[3] || '').toLowerCase()).sort((a,b): number => a.position - b.position);
        if (teams.length) {
          this.projected = teams.map((r): StandingRowView => {
            const old = this.rows.find((o: StandingRowView): boolean => o.id === r.id || r.aliases?.includes(o.id) || o.name === r.name);
            return { id: old?.id || r.id, name: old?.name || r.name, originalName: r.name, number: r.number || old?.number,
              position: r.position, points: r.points, provisional: true, subtitle: old?.subtitle || '',
              code: old?.code || '', portrait: false, color: old?.color || palette(this.dark).accent, artworkKey: old?.artworkKey || '' };
          });
          this.projectionLabel = '暂计积分 · ' + label + ' · 同分暂并列';
        }
        return;
      }
      const scores = data.drivers.filter((r): boolean => !!r.score && r.group.toLowerCase() === (parts[3] || '').toLowerCase());
      if (!scores.some((r): boolean => !!r.score?.provisional)) { return; }
      this.projected = scores.sort((a,b): number => a.score!.position - b.score!.position).map((r): StandingRowView => {
        const old = this.rows.find((o: StandingRowView): boolean => r.aliases.includes(o.id) || o.originalName === r.name || o.name === r.name);
        return { id: old?.id || r.id, name: old?.name || r.name, originalName: r.name, number: r.number || old?.number,
          position: r.score!.position, points: r.score!.points, provisional: true,
          subtitle: old?.subtitle || r.team, teamMark: old?.teamMark || teamArtwork(series, endYear, r.team), code: old?.code || '', portrait: true, color: old?.color || palette(this.dark).accent,
          artworkKey: old?.artworkKey || rosterArtwork(series, parts[1], r.name) };
      });
      this.projectionLabel = '暂计积分 · ' + label + ' · 同分暂并列';
      });
    } catch { /* The official table remains available. */ }
  }

  private stacked(): boolean {
    return this.fontScale >= 1.3 || (this.widthVp > 0 && this.widthVp < 300 * Math.max(1, this.fontScale));
  }

  private wide(): boolean {
    return this.widthVp >= 760 && this.fontScale < 1.3;
  }

  private stackedLeader(): boolean {
    const available = this.wide() ? this.widthVp * 0.39 : this.widthVp;
    const artWidth = !this.wide() && this.displayRows()[0]?.artworkKey ? 68 : 0;
    const digits = this.displayRows()[0]?.points.toString().length || 1;
    const minimum = 32 + artWidth + 14 + (126 + 22 * digits) * Math.max(1, this.fontScale);
    return this.stacked() || (available > 0 && available < minimum);
  }

  private resetSearch(): void { this.loadProjection(); this.query = ''; this.profileOpen = false; this.selectedRow = undefined; }

  @State private linked: WidgetCompetitor | undefined = undefined;
  private follow(row: WidgetCompetitor): void {
    const scope = this.titleKey.split('|');
    this.linked = row;
    this.selectedRow = seasonProfileRow(scope[0], scope[1], row, palette(this.dark).accent);
  }

  private openRow(row: StandingRowView): void {
    if (this.onOpen && !row.provisional) { this.onOpen(row.id); return; }
    this.linked = undefined;
    this.selectedRow = row;
    this.profileOpen = true;
  }

  @Builder
  private profile() {
    Scroll() {
      Column({ space: 12 }) {
        SeasonProfile({ row: this.selectedRow, series: this.titleKey.split('|')[0], season: this.titleKey.split('|')[1],
          kind: this.linked?.kind || this.titleKey.split('|')[2], group: this.linked?.group ?? (this.titleKey.split('|')[3] || ''),
          dark: this.dark, onLink: (entity: WidgetCompetitor): void => this.follow(entity) })
      }.width('100%').padding(24)
    }.width('100%').height('100%').align(Alignment.TopStart)
  }

  private visibleRows(): StandingRowView[] {
    return this.displayRows().filter((row: StandingRowView): boolean => this.matchesQuery(row));
  }

  private matchesQuery(row: StandingRowView): boolean {
    const normalize = (text: string): string => text.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
    const query = normalize(this.query.trim());
    if (!query) { return true; }
    const entrant = this.entrants?.[row.id];
    return normalize([row.name, row.subtitle, row.code, row.originalName, entrant?.name, entrant?.team, this.entryDetail(row)].join(' ')).includes(query);
  }

  private entryDetail(row: StandingRowView): string {
    const entrant = this.entrants?.[row.id];
    const number = row.number || entrant?.number;
    const detail = row.subtitle || entrant?.team || '';
    if (!number || detail.split(/\s+/).includes('#' + number)) { return detail; }
    return ['#' + number, detail].filter((value: string): boolean => !!value).join(' · ');
  }

  private champion(row: StandingRowView): string {
    if (this.projected.length) { return ''; }
    return championTitle(this.titleKey, this.titleRound, row);
  }

  @Builder
  private titleMark(label: string) {
    Column({ space: 2 }) {
      Image(label.startsWith('Drivers') ? $r('app.media.champion_drivers') :
        label.startsWith('Teams') ? $r('app.media.champion_teams') :
        label.startsWith('Constructors') ? $r('app.media.champion_constructors') : $r('app.media.champion_manufacturers'))
        .objectFit(ImageFit.Contain)
        .constraintSize({ maxWidth: '100%' }).width(label.startsWith('Manufacturers') ? 158 : label.startsWith('Constructors') ? 147 : 125)
        .height(30).fillColor(this.dark ? '#F1CB85' : '#784817').accessibilityText(label)
      Row().width(32).height(1.5).backgroundColor(this.dark ? '#D6AD65' : '#A47439')
    }.alignItems(HorizontalAlign.Start).constraintSize({ maxWidth: '100%' }).accessibilityText(label)
  }

  private gap(row: StandingRowView): string {
    const gap = Math.max(0, (this.displayRows()[0]?.points || 0) - row.points);
    return row.position === 1 ? (this.champion(row) ? '冠军' : '领跑') : gap === 0 ? '同分' : `−${Math.round(gap * 1000000) / 1000000}`;
  }

  private rowDescription(row: StandingRowView): string {
    const detail = this.entryDetail(row);
    return `${row.positionLabel || ('第 ' + row.position + ' 名')}，${row.name}${detail ? '，' + detail : ''}，${row.points} 积分，${this.gap(row)}，查看详情`;
  }

  private rowKey(row: StandingRowView): string {
    // ArkUI ForEach reuses keyed nodes. Include displayed values so ordinary interface
    // objects cannot leave builder arguments stale after switching or refreshing tables.
    return `${this.identity}:${row.id}:${row.positionLabel || row.position}:${row.points}:${row.name}:${row.subtitle}:` +
      `${this.entryDetail(row)}:${row.artworkKey}:${row.portrait}:${row.color}:${this.displayRows()[0]?.points}:${this.dark}:${this.champion(row)}`;
  }

  @Builder
  private leaderIdentity() {
      Column({ space: 8 }) {
        if (this.champion(this.displayRows()[0])) { this.titleMark(this.champion(this.displayRows()[0])) } else {
        Text(this.noun + '榜首').fontSize(12).fontFamily(Typography.strong).fontWeight(FontWeight.Bold).fontColor(palette(this.dark, this.accentChoice).accent)
        }
        Text(this.displayRows()[0].name).fontSize(23).fontFamily(Typography.strong).fontWeight(FontWeight.Medium)
          .fontColor(palette(this.dark).text)
        if (this.displayRows().length > 1) {
          Text(this.displayRows()[0].points === this.displayRows()[1].points ?
            (this.displayRows()[1].position === 1 ? '并列榜首' : '与第二名同分') :
            `领先第二名 ${Math.round((this.displayRows()[0].points - this.displayRows()[1].points) * 1000000) / 1000000} 分`)
            .fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        }
      }.alignItems(HorizontalAlign.Start).width('100%')
  }

  @Builder
  private leaderPoints() {
      Column({ space: 4 }) {
        Text(this.displayRows()[0].points.toString()).fontSize(38).fontFamily(Typography.strong).fontWeight(FontWeight.Bold)
          .fontColor(palette(this.dark).text)
        Text('积分').fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
      }.alignItems(this.stackedLeader() ? HorizontalAlign.Start : HorizontalAlign.End)
  }

  private crew(): StandingRowView[] {
    return sharedTitleCrew(this.titleKey, this.titleRound, this.displayRows());
  }

  @Builder
  private crewMember(row: StandingRowView) {
    if (this.stacked()) {
      Row({ space: 10 }) {
        this.artwork(row, 42)
        Text(row.name).fontSize(16).fontFamily(Typography.strong).fontColor(palette(this.dark).text).layoutWeight(1)
      }.width('100%').padding({ bottom: 8 })
    } else {
      Column({ space: 8 }) {
        this.artwork(row, 52)
        Text(row.name).fontSize(15).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
          .width('100%').textAlign(TextAlign.Center)
      }.layoutWeight(1).padding({ left: 3, right: 3 })
    }
  }

  @Builder
  private crewLeader() {
    Column({ space: 14 }) {
      this.titleMark(this.champion(this.displayRows()[0]))
      Text(titleCrewLabel(this.titleKey)).fontSize(14).fontFamily(Typography.strong).fontColor(palette(this.dark).secondary)
      Flex({ direction: this.stacked() ? FlexDirection.Column : FlexDirection.Row, alignItems: ItemAlign.Start }) {
        ForEach(this.crew(), (member: StandingRowView) => { this.crewMember(member) },
          (member: StandingRowView) => this.rowKey(member))
      }.width('100%')
      Text(this.displayRows()[0].points + ' 积分 · 车组共同夺冠').fontSize(14).fontFamily(Typography.strong)
        .fontColor(palette(this.dark).text)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
  }

  @Builder
  private leaderContent() {
    Column() {
      if (this.crew().length > 1) {
        this.crewLeader()
      } else {
        if (this.wide() && this.displayRows()[0].artworkKey) {
          Row() { this.artwork(this.displayRows()[0], 112) }
            .width('100%').height(148).justifyContent(FlexAlign.Center)
            .backgroundColor(this.displayRows()[0].portrait && this.dark ? '#242622' : Color.Transparent)
            .border({ width: { bottom: 1 }, color: alpha(this.displayRows()[0].color, '48') })
        }
        if (this.stackedLeader()) {
          Column({ space: 12 }) {
            if (!this.wide() && this.displayRows()[0].artworkKey) { this.artwork(this.displayRows()[0], 56) }
            this.leaderIdentity()
            this.leaderPoints()
          }.alignItems(HorizontalAlign.Start).width('100%')
            .padding({ top: 20, bottom: 20, left: 16, right: 16 })
        } else {
          Row({ space: 12 }) {
            if (!this.wide() && this.displayRows()[0].artworkKey) { this.artwork(this.displayRows()[0], 56) }
            Column() { this.leaderIdentity() }.layoutWeight(1)
            this.leaderPoints()
          }.width('100%').padding({ top: 20, bottom: 20, left: 16, right: 16 })
        }
      }
    }.width('100%')
      .linearGradient({ angle: 100, colors: [[alpha(this.displayRows()[0].color, this.dark ? '29' : '19'), 0],
        [palette(this.dark).surface, 0.88]] })
      .backgroundColor(palette(this.dark).surface)
      .border({ radius: Corners.card, width: { top: 3, bottom: 0.5 }, color: { top: this.displayRows()[0].color, bottom: palette(this.dark).line } }).clip(true)
  }

  @Builder
  private leader() {
    ForEach([this.rowKey(this.displayRows()[0]) + this.crew().map((member: StandingRowView): string => this.rowKey(member)).join('|')], (key: string) => {
      this.leaderContent()
    }, (key: string) => key)
  }

  @Builder
  private artwork(row: StandingRowView, size: number = 38) {
    if (row.artworkKey) {
      EntityArtwork({ artworkKey: row.artworkKey, fallbackText: row.code, color: row.color,
        dark: this.dark, artworkSize: size, portrait: row.portrait, omitMissing: true })
    }
  }

  @Builder
  private identityText(row: StandingRowView) {
    Column({ space: 5 }) {
      Text(row.name).fontSize(16).fontFamily(Typography.directoryName).fontColor(palette(this.dark).text)
      if (this.champion(row)) { this.titleMark(this.champion(row)) }
      if (this.entryDetail(row)) {
        Text(this.entryDetail(row)).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private pointsBar(row: StandingRowView) {
    if (this.displayRows()[0].points > 0) {
      Stack({ alignContent: Alignment.Start }) {
        Row().width(`${Math.min(100, Math.max(0, 100 * row.points / this.displayRows()[0].points))}%`)
          .height(3).backgroundColor(row.color)
      }.width(58).height(3).backgroundColor(palette(this.dark).line).accessibilityLevel('no')
    }
  }

  @Builder
  private standingRow(row: StandingRowView) {
    Row({ space: 10 }) {
      Text(row.positionLabel || row.position.toString().padStart(2, '0')).fontSize(14).fontFamily(Typography.figures)
        .fontColor(podiumColor(row.position, this.dark)).width((row.positionLabel ? 36 : 26) * Math.max(1, this.fontScale))
      if (this.stacked()) {
        Column({ space: 12 }) {
          Row({ space: 10 }) {
            this.artwork(row)
            Column() { this.identityText(row) }.layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Top)
          Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
            Text(`${row.points} 积分`).fontSize(20).fontFamily(Typography.figures).fontColor(palette(this.dark).text)
              .margin({ right: 12 })
            Text(row.position === 1 ? (this.champion(row) ? '冠军' : '领跑') : `距榜首 ${this.gap(row)}`).fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
          }.width('100%')
          this.pointsBar(row)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      } else {
        this.artwork(row)
        Column() { this.identityText(row) }.layoutWeight(1)
        Column({ space: 4 }) {
        Text(row.points.toString()).fontSize(20).fontFamily(Typography.figures).fontColor(palette(this.dark).text)
        Text(this.gap(row)).fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        this.pointsBar(row)
        }.alignItems(HorizontalAlign.End).constraintSize({ minWidth: 50 })
      }
    }.width('100%').alignItems(VerticalAlign.Top)
      .padding({ left: 16, right: 16, top: 11, bottom: 11 })
      .accessibilityGroup(true)
      .accessibilityLevel('no-hide-descendants')
      .accessibilityText(this.rowDescription(row))
  }

  @Builder
  private search() {
    TextInput({ placeholder: `搜索${this.noun}名称`, text: this.query })
      .width('100%').height(Math.max(44, 24 * this.fontScale + 12)).fontSize(14).fontFamily(Typography.regular).fontColor(palette(this.dark).text)
      .placeholderColor(palette(this.dark).secondary).backgroundColor(palette(this.dark).surface)
      .borderRadius(Corners.control).maxLength(60).onChange((value: string) => { this.query = value; })
      .accessibilityText(`搜索${this.noun}名称`)
  }

  @Builder
  private table($$: StandingsTableProps) {
    Column({ space: 12 }) {
      Row() {
        Text(`${this.query.trim() ? $$.visible.length + ' / ' : ''}${this.displayRows().length} ${this.noun === '车队' ? '支' : this.noun === '车手' ? '位' : this.noun === '积分对象' ? '个' : '家'}${this.noun}`)
          .fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).layoutWeight(1)
        Text('积分 / 距榜首').fontSize(11).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
      }.width('100%').padding({ left: 16, right: 16 })
      if ($$.visible.length > 0) {
        Column() {
          ForEach($$.visible, (row: StandingRowView, index: number) => {
            if (index > 0) {
              Divider().color(palette(this.dark).line).strokeWidth(0.5).margin({ left: 16, right: 16 })
            }
            Button() { this.standingRow(row) }.type(ButtonType.Normal).height('auto').width('100%').padding(0)
              .backgroundColor(Color.Transparent).borderRadius(0).clickEffect(listPressEffect()).onClick(() => this.openRow(row))
              .accessibilityText(this.rowDescription(row))
          }, (row: StandingRowView) => this.rowKey(row))
        }.width('100%').attributeModifier(cardMaterial(this.dark, true)).clip(true)
      } else {
        Text('没有匹配结果，试试其他名称或缩写').fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
          .padding(24).width('100%')
      }
    }.width('100%')
  }

  build() {
    Column({ space: 14 }) {
      if (this.titleKey) {
        TrendEntry({ series: this.titleKey.split('|')[0].toLowerCase() === 'f1' ? 'F1' : this.titleKey.split('|')[0],
          season: this.titleKey.split('|')[1], kind: this.titleKey.split('|')[2],
          group: this.titleKey.split('|')[3] || '', dark: this.dark })
      }
      if (this.projectionLabel) { Text(this.projectionLabel).fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary) }
      if (this.displayRows().length > 0) {
        if (this.wide()) {
          Row({ space: 24 }) {
            Column({ space: 14 }) {
              this.leader()
              this.search()
            }.width('39%')
            Column() { this.table({ visible: this.visibleRows() }) }.layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Top)
        } else {
          this.leader()
          this.search()
          this.table({ visible: this.visibleRows() })
        }
      } else {
        Text('暂无已核验积分').fontSize(13).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
      }
      ForEach(this.pendingEntries.filter((r: StandingRowView): boolean => this.matchesQuery(r)), (row: StandingRowView) => {
        Row({ space: 10 }) {
          this.artwork(row)
          Column() { this.identityText(row) }.layoutWeight(1)
          Text('积分待公布').fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary)
        }.width('100%').padding(12).onClick(() => {
          this.linked = undefined; this.selectedRow = row; this.profileOpen = true;
        })
      }, (row: StandingRowView) => row.id + row.artworkKey)
    }.width('100%').alignItems(HorizontalAlign.Start)
      .bindSheet($$this.profileOpen, this.profile, detailSheet(this.dark, '积分详情'))
      .onAreaChange((_old: Area, area: Area) => {
        const width = Number(area.width);
        if (Number.isFinite(width) && width > 0 && width !== this.widthVp) { this.widthVp = width; }
      })
  }
}
