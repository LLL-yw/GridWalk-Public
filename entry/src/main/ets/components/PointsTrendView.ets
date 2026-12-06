import { cardMaterial } from '../common/GlassAction';
import { DriverDirectory, DirectoryDriver } from '../domain/DriverDirectory';
import { SeasonDrivers } from '../data/SeasonDrivers';
import { detailSheet } from '../common/DetailSheet';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { LengthMetrics } from '@kit.ArkUI';
import { palette } from '../common/Theme';
import { Corners } from '../common/InterfaceStyle';
import { Typography } from '../common/Typography';
import { PointsLine, PointsRound, PointsSeason, PointsTrend } from '../domain/PointsTrend';

@Component
export struct PointsTrendView {
  @Prop @Watch('load') series: string = '';
  @Prop @Watch('load') season: string = '';
  @Prop @Watch('selectTable') kind: string = 'drivers';
  @Prop @Watch('selectTable') group: string = '';
  @Prop @Watch('draw') dark: boolean = true;
  @StorageLink('appFontScale') @Watch('draw') fontScale: number = 1;
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @State private rounds: PointsRound[] = [];
  @State private lines: PointsLine[] = [];
  @State private selected: string[] = [];
  @State private roundIndex: number = 0;
  @State private picking: boolean = false;
  @State private query: string = '';
  @State private loading: boolean = true;
  private directory: DirectoryDriver[] = [];
  private archive: PointsSeason | undefined = undefined;
  private revision: number = 0;
  private active: boolean = false;
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private canvasWidth: number = 0;
  private dragOrigin: number = 0;
  private ready: boolean = false;

  aboutToAppear(): void { this.active = true; this.load(); }
  aboutToDisappear(): void { this.active = false; this.revision++; this.ready = false; }

  private async load(): Promise<void> {
    if (!this.active) { return; }
    const revision = ++this.revision;
    const series = this.series;
    const season = this.season;
    this.loading = true;
    this.directory = [];
    this.archive = undefined;
    this.selectTable();
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (this.kind === 'drivers') {
        SeasonDrivers.onVisit(context, series, Number(season.slice(-4)), true, (data): void => {
          if (revision !== this.revision) { return; }
          this.directory = data.drivers;
          this.mergeRoster();
        }).catch((): void => {});
      }
      const bytes = await context.resourceManager.getRawFileContent(`points-trends/${series.toLowerCase()}-${season}.json`);
      if (revision === this.revision) {
        this.archive = PointsTrend.read(new util.TextDecoder().decodeToString(bytes), series, season);
      }
    } catch (error) {
      // A future season can have a standings table before its first reviewed history.
    } finally {
      if (revision === this.revision) { this.loading = false; this.selectTable(); }
    }
  }

  private selectTable(): void {
    this.picking = false;
    this.query = '';
    this.lines = this.archive ? PointsTrend.rows(this.archive, this.kind, this.group) : [];
    let last = (this.archive?.rounds.length || 0) - 1;
    while (last >= 0 && !this.lines.some((line: PointsLine): boolean => line.values[last] !== null)) { last--; }
    this.rounds = this.archive?.rounds.slice(0, last + 1) || [];
    this.roundIndex = Math.max(0, last);
    this.mergeRoster();
    this.reset();
  }

  private mergeRoster(): void {
    if (this.kind !== 'drivers' || !this.rounds.length) { return; }
    const roster = this.directory.filter((r: DirectoryDriver): boolean => r.group.toLowerCase() === this.group.toLowerCase());
    const ids = new Set<string>();
    for (const line of this.lines) {
      const row = DriverDirectory.resolve(roster, line.id) || DriverDirectory.match(roster, this.group, line.name);
      if (row) { ids.add(row.id); }
    }
    const extra = roster.filter((r: DirectoryDriver): boolean => !ids.has(r.id));
    this.lines = this.lines.concat(extra.map((r: DirectoryDriver): PointsLine =>
      ({ id: r.id, name: r.name, values: this.rounds.map((): null => null) })));
  }

  private reset(): void {
    this.selected = PointsTrend.comparisonLeaders(this.lines, this.rounds.length - 1);
    this.draw();
  }

  private toggle(id: string): void {
    this.selected = this.selected.includes(id) ? this.selected.filter((x: string): boolean => x !== id) : this.selected.concat(id);
    this.draw();
  }

  private chosen(): PointsLine[] {
    const rows: PointsLine[] = [];
    this.selected.forEach((id: string) => {
      const row = this.lines.find((line: PointsLine): boolean => line.id === id);
      if (row) { rows.push(row); }
    });
    return rows;
  }

  private color(index: number): string {
    const colors: string[] = this.dark ? ['#39C7BC', '#6892FF', '#FF737D', '#EAB856', '#C798FA', '#8BC75D'] :
      ['#007E76', '#305BC6', '#B92B40', '#8E600A', '#7946AA', '#48752F'];
    return colors[index % colors.length];
  }

  private roundTag(index: number): string {
    const prefix = this.rounds[index]?.label?.match(/^R\d+\b/i);
    return prefix ? prefix[0].toUpperCase() : `R${index + 1}`;
  }

  private roundLabel(index: number): string {
    const label = this.rounds[index]?.label || '';
    return /^R\d+\b/i.test(label) ? label : `${this.roundTag(index)} · ${label}`;
  }

  private chooseRound(i: number): void {
    const index = Math.max(0, Math.min(i, this.rounds.length - 1));
    if (index === this.roundIndex) { return; }
    this.roundIndex = index;
    this.draw();
  }

  private pickAt(x: number): void {
    if (Number.isFinite(x) && this.canvasWidth >= 100 && this.rounds.length) {
      this.chooseRound(Math.round((x - 46) / (this.canvasWidth - 58) * (this.rounds.length - 1)));
    }
  }

  private x(index: number): number {
    const left = 46;
    return this.rounds.length === 1 ? (left + this.canvasWidth - 12) / 2 :
      left + (this.canvasWidth - left - 12) * index / (this.rounds.length - 1);
  }

  private draw(): void {
    if (!this.ready || this.canvasWidth < 100) { return; }
    const ctx = this.canvas;
    const colors = palette(this.dark);
    const height = 250;
    const top = 12;
    const bottom = height - 31;
    ctx.clearRect(0, 0, this.canvasWidth, height);
    if (!this.rounds.length) { return; }
    const lines = this.chosen();
    let low = 0;
    let high = 0;
    lines.forEach((line: PointsLine) => line.values.forEach((n: number | null) => {
      if (n !== null) { low = Math.min(low, n); high = Math.max(high, n); }
    }));
    if (low === high) { high = low + 1; }
    const y = (n: number): number => bottom - (n - low) / (high - low) * (bottom - top);
    ctx.font = '11px sans-serif';
    ctx.textAlign = 'right';
    [low, (low + high) / 2, high].forEach((n: number) => {
      ctx.fillStyle = colors.secondary;
      ctx.fillText(String(Math.round(n * 100) / 100), 40, y(n) + 4);
      ctx.beginPath(); ctx.strokeStyle = colors.line; ctx.lineWidth = 1;
      ctx.moveTo(46, y(n)); ctx.lineTo(this.canvasWidth - 12, y(n)); ctx.stroke();
    });
    ctx.textAlign = 'center';
    ctx.fillStyle = colors.secondary;
    const stride = Math.max(1, Math.ceil(this.rounds.length / Math.max(2, Math.floor((this.canvasWidth - 58) / 37))));
    const last = this.rounds.length - 1;
    for (let i = 0; i <= last; i++) {
      if (i === 0 || i === last || (i % stride === 0 && last - i >= stride)) {
        ctx.fillText(this.roundTag(i), this.x(i), height - 9);
      }
    }
    ctx.beginPath(); ctx.strokeStyle = colors.line; ctx.lineWidth = 1;
    ctx.moveTo(this.x(this.roundIndex), top); ctx.lineTo(this.x(this.roundIndex), bottom); ctx.stroke();
    lines.forEach((line: PointsLine, index: number) => {
      ctx.strokeStyle = this.color(index); ctx.lineWidth = 2.4;
      ctx.beginPath();
      let connected = false;
      for (let i = 0; i <= last; i++) {
        const n = line.values[i];
        if (n === null) { connected = false; continue; }
        if (connected) { ctx.lineTo(this.x(i), y(n)); } else { ctx.moveTo(this.x(i), y(n)); }
        connected = true;
      }
      ctx.stroke();
      for (let i = 0; i <= last; i++) {
        const n = line.values[i];
        if (n !== null) {
          ctx.beginPath(); ctx.fillStyle = colors.surface; ctx.lineWidth = i === this.roundIndex ? 2.4 : 1.6;
          ctx.arc(this.x(i), y(n), i === this.roundIndex ? 4 : 2.5, 0, 2 * Math.PI);
          ctx.fill(); ctx.stroke();
        }
      }
    });
  }

  @Builder
  private picker() {
    Column({ space: 8 }) {
      TextInput({ placeholder: '搜索名称', text: this.query }).onChange((v: string) => { this.query = v; })
      List() {
        ForEach(this.lines.filter((line: PointsLine): boolean =>
          line.name.toLowerCase().includes(this.query.trim().toLowerCase())), (line: PointsLine) => {
          ListItem() {
            Row({ space: 8 }) {
              Text(line.name).layoutWeight(1).fontSize(15).fontColor(palette(this.dark).text)
              Text(this.selected.includes(line.id) ? '已选' : '选择').fontSize(13)
                .fontColor(this.selected.includes(line.id) ? palette(this.dark, this.accentChoice).accent : palette(this.dark).secondary)
            }.width('100%').constraintSize({ minHeight: 48 }).onClick(() => this.toggle(line.id))
              .accessibilityGroup(true).accessibilitySelected(this.selected.includes(line.id))
          }
        }, (row: PointsLine): string => row.id)
      }.width('100%').layoutWeight(1)
      Button('完成').width('100%').onClick(() => { this.picking = false; })
    }.padding(16).width('100%').height('100%')
  }

  build() {
    Column({ space: 10 }) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        Text('积分走势对比').fontSize(18).fontFamily(Typography.strong).fontColor(palette(this.dark).text)
        if (this.lines.length) {
          Button('恢复默认').height(44).fontSize(13).fontColor(palette(this.dark, this.accentChoice).accent)
            .backgroundColor(Color.Transparent).onClick(() => this.reset())
        }
      }.width('100%')
      if (this.rounds.length > 0) {
        if (this.selected.length > 0) {
          Canvas(this.canvas).width('100%').height(250).accessibilityLevel('no')
            .onReady(() => { this.ready = true; this.draw(); })
            .onAreaChange((before: Area, after: Area) => { const width = Number(after.width);
              if (width !== this.canvasWidth) { this.canvasWidth = width; this.draw(); } })
            .gesture(GestureGroup(GestureMode.Exclusive,
              PanGesture({ direction: PanDirection.Horizontal, distance: 6 })
                .onActionStart((event: GestureEvent) => {
                  if (event.fingerList.length) {
                    this.dragOrigin = event.fingerList[0].localX - event.offsetX;
                    this.pickAt(this.dragOrigin + event.offsetX);
                  }
                })
                .onActionUpdate((event: GestureEvent) => this.pickAt(this.dragOrigin + event.offsetX)),
              TapGesture().onAction((event: GestureEvent) => {
                if (event.fingerList.length) { this.pickAt(event.fingerList[0].localX); }
              })))
        }
        Select(this.rounds.map((round: PointsRound, i: number): SelectOption => ({ value: this.roundLabel(i) })))
          .value(this.roundLabel(this.roundIndex)).selected(this.roundIndex)
          .width('100%').constraintSize({ minHeight: 44 }).font({ size: 13 }).fontColor(palette(this.dark).text)
          .backgroundColor(palette(this.dark).elevated).accessibilityText('选择分站查看累计积分')
          .onSelect((i: number) => this.chooseRound(i))
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(6) } }) {
          ForEach(this.chosen(), (line: PointsLine, i: number) => {
            Row({ space: 6 }) {
              Row().width(16).height(3).borderRadius(2).backgroundColor(this.color(i))
              Text(`${line.name}  ${line.values[this.roundIndex] === null ? '暂无记录' : line.values[this.roundIndex] + ' 分'}`)
                .fontSize(13).fontColor(palette(this.dark).text)
            }.constraintSize({ maxWidth: '100%' }).padding(8).borderRadius(Corners.badge).backgroundColor(palette(this.dark).elevated)
          }, (line: PointsLine, i: number): string => `${this.series}:${this.season}:${this.kind}:${this.group}:${i}:${line.id}`)
        }.width('100%')
        Button('选择对比对象').height(44).fontSize(13).fontColor(palette(this.dark).text)
          .backgroundColor(palette(this.dark).elevated).onClick(() => { this.query = ''; this.picking = true; })
          .bindSheet($$this.picking, this.picker, detailSheet(this.dark, '选择对比对象'))
        Text(`${this.season} 赛季档案 · 截至 ${this.roundLabel(this.rounds.length - 1)}`)
          .fontSize(11).fontColor(palette(this.dark).secondary).width('100%')
      } else {
        Text(this.loading ? '正在读取逐站积分…' : '该榜暂无已核对的逐站积分。')
          .fontSize(13).fontColor(palette(this.dark).secondary)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).attributeModifier(cardMaterial(this.dark))
  }
}
