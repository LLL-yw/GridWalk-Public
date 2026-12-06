import { Corners } from '../common/InterfaceStyle';
import { Typography } from '../common/Typography';
import { F1ResultRow, F1ResultSnapshot, F1Results } from '../domain/F1Results';
import { F1ResultInsights, QualifyingDifference } from '../domain/F1ResultInsights';
import { NameStyle } from '../domain/DisplayPreferences';
import { F1Names } from '../common/F1Names';
import { palette, raceTime } from '../common/Theme';

@Component
export struct F1ResultComparison {
  @StorageProp('interfaceAccent') accentChoice: string = '';
  @Prop @Watch('reconcile') snapshot: F1ResultSnapshot | undefined = undefined;
  @Prop favoriteId: string = '';
  @Prop dark: boolean = true;
  @Prop fontScale: number = 1;
  @Prop nameStyle: NameStyle = 'zh';
  @Prop timeZone: string = '';
  @State leftId: string = '';
  @State rightId: string = '';

  aboutToAppear(): void { this.reconcile(); }
  private rows(): F1ResultRow[] { return this.snapshot?.rows || []; }
  private left(): F1ResultRow | undefined { return this.rows().find((row: F1ResultRow): boolean => row.driverId === this.leftId); }
  private right(): F1ResultRow | undefined { return this.rows().find((row: F1ResultRow): boolean => row.driverId === this.rightId); }
  private name(row: F1ResultRow): string { return F1Names.driver(row.driverId, row.name, this.nameStyle); }
  private reconcile(): void {
    const selection = F1ResultInsights.select(this.rows(), this.leftId, this.rightId, this.favoriteId);
    this.leftId = selection.leftId; this.rightId = selection.rightId;
  }
  private choose(left: boolean, index: number): void {
    const row = this.rows()[index]; if (!row) { return; }
    const selection = F1ResultInsights.choose(this.rows(), this.leftId, this.rightId, left, row.driverId);
    this.leftId = selection.leftId; this.rightId = selection.rightId;
  }
  private difference(): QualifyingDifference | undefined { return F1ResultInsights.qualifying(this.left(), this.right()); }
  private grid(row: F1ResultRow | undefined): string { return row?.grid && row.grid > 0 ? `P${row.grid}` : '—'; }
  private change(row: F1ResultRow | undefined): string {
    const value = F1ResultInsights.gridChange(row); return value === undefined ? '—' : value > 0 ? `+${value}` : value.toString();
  }
  private lap(row: F1ResultRow | undefined, phase: string): string { return (phase === 'Q1' ? row?.q1 : phase === 'Q2' ? row?.q2 : row?.q3) || '—'; }
  private deltaLabel(): string {
    const delta = this.difference(); if (!delta) { return '没有双方均提供有效用时的共同阶段'; }
    return delta.milliseconds === 0 ? `${delta.phase} 公布用时相同` :
      `${delta.phase} · ${delta.milliseconds < 0 ? 'A' : 'B'} 快 ${(Math.abs(delta.milliseconds) / 1000).toFixed(3)} 秒`;
  }

  @Builder
  private selector(left: boolean) {
    Column({ space: 6 }) {
      Text(`${left ? 'A' : 'B'} · 车手`).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
      Select(this.rows().map((row: F1ResultRow): SelectOption => ({ value: this.name(row) })))
        .selected(this.rows().findIndex((row: F1ResultRow): boolean => row.driverId === (left ? this.leftId : this.rightId)))
        .value((left ? this.left() : this.right()) ? this.name((left ? this.left() : this.right())!) : '选择车手')
        .font({ size: 16, family: Typography.regular }).optionFont({ size: 16, family: Typography.regular }).selectedOptionFont({ size: 16, family: Typography.strong }).fontColor(palette(this.dark).text).backgroundColor(palette(this.dark).elevated)
        .accessibilityText(`${left ? 'A' : 'B'} 车手，${(left ? this.left() : this.right()) ? this.name((left ? this.left() : this.right())!) : '请选择'}`)
        .width('100%').constraintSize({ minHeight: 48 }).borderRadius(Corners.control).onSelect((index: number) => this.choose(left, index))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private metric(label: string, left: string, right: string) {
    Column({ space: 8 }) {
      Text(label).fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
      Flex({ direction: this.fontScale >= 1.3 ? FlexDirection.Column : FlexDirection.Row }) {
        Text(`A · ${left}`).fontSize(17).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
          .layoutWeight(this.fontScale >= 1.3 ? 0 : 1).width(this.fontScale >= 1.3 ? '100%' : undefined)
        Text(`B · ${right}`).fontSize(17).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text)
          .layoutWeight(this.fontScale >= 1.3 ? 0 : 1).width(this.fontScale >= 1.3 ? '100%' : undefined)
          .textAlign(this.fontScale >= 1.3 ? TextAlign.Start : TextAlign.End).margin({ top: this.fontScale >= 1.3 ? 8 : 0 })
      }.width('100%')
    }.width('100%').padding({ top: 10, bottom: 10, left: 4, right: 4 })
      .border({ width: { bottom: 0.5 }, color: palette(this.dark).line }).accessibilityGroup(true)
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        if (this.snapshot) {
          Text(F1Names.race(this.snapshot.circuitId, this.snapshot.raceName, this.nameStyle)).fontSize(18).fontFamily(Typography.strong)
            .fontWeight(FontWeight.Medium).fontColor(palette(this.dark).text).width('100%')
          Text(`F1 · ${this.snapshot.season} · R${this.snapshot.round} · ${F1Results.label(this.snapshot.kind)}`)
            .fontSize(14).fontFamily(Typography.regular).fontColor(palette(this.dark).text).width('100%')
          Text(`同一份赛果 · 获取 ${raceTime(this.snapshot.fetchedAt, this.timeZone)}`)
            .fontSize(12).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
        }
        if (this.left() && this.right()) {
          this.selector(true)
          this.selector(false)
          this.metric('名次 / 分类', F1ResultInsights.classification(this.left()), F1ResultInsights.classification(this.right()))
          if (this.snapshot?.kind === 'qualifying') {
            this.metric('Q1', this.lap(this.left(), 'Q1'), this.lap(this.right(), 'Q1'))
            this.metric('Q2', this.lap(this.left(), 'Q2'), this.lap(this.right(), 'Q2'))
            this.metric('Q3', this.lap(this.left(), 'Q3'), this.lap(this.right(), 'Q3'))
            Text(this.deltaLabel()).fontSize(16).fontFamily(Typography.strong).fontWeight(FontWeight.Medium).fontColor(palette(this.dark, this.accentChoice).accent).width('100%')
            Text('比较双方最后共同提供有效用时的阶段；不跨 Q1 / Q2 / Q3 比较，也不代表最终发车位或相同赛道条件。')
              .fontSize(12).fontFamily(Typography.regular).lineHeight('19fp').fontColor(palette(this.dark).secondary).width('100%')
          } else {
            this.metric('本场积分', this.left()!.points?.toString() || '—', this.right()!.points?.toString() || '—')
            this.metric('发车位', this.grid(this.left()), this.grid(this.right()))
            this.metric('名次净变化', this.change(this.left()), this.change(this.right()))
            this.metric('完赛状态', F1Results.status(this.left()!.status) || '—', F1Results.status(this.right()!.status) || '—')
            Text('名次净变化按发车位减去最终分类位置计算。').fontSize(12)
              .fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
          }
        } else {
          Text('至少需要两位已公布成绩的车手').fontSize(16).fontFamily(Typography.regular).fontColor(palette(this.dark).secondary).width('100%')
        }
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 20, right: 20, top: 16, bottom: 48 }).alignItems(HorizontalAlign.Start)
    }.width('100%').height('100%').scrollBar(BarState.Auto).backgroundColor(palette(this.dark).background)
  }
}
